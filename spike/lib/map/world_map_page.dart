import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/gen/app_localizations.dart';
import '../storage/folder_rules.dart';

/// 지도에 찍을 사진 한 장의 위치.
class MapPhoto {
  const MapPhoto(this.lat, this.lon, this.countryCode, this.countryName);
  final double lat;
  final double lon;
  final String countryCode;
  final String countryName;
}

/// 나라 경계선 한 개(경도·위도 꼭짓점들).
class _Shape {
  _Shape(this.iso, this.rings);
  final String iso;
  final List<List<Offset>> rings; // Offset(lon, lat)
}

/// 간단한 여행 지도: 인터넷 없이 Natural Earth 경계선(assets/world.geojson)을 그리고,
/// 사진을 찍은 곳에 점을 찍는다. 두 손가락으로 확대·축소한다.
/// 경계선 파일이 없으면 위도·경도 격자 위에 점만 보여 준다.
class WorldMapPage extends StatefulWidget {
  const WorldMapPage({super.key, required this.photos});
  final List<MapPhoto> photos;

  @override
  State<WorldMapPage> createState() => _WorldMapPageState();
}

class _WorldMapPageState extends State<WorldMapPage> {
  final _tc = TransformationController();
  List<_Shape>? _shapes;
  bool _loaded = false;
  double _scale = 1;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      final s = _tc.value.getMaxScaleOnAxis();
      if ((s - _scale).abs() > 0.05) setState(() => _scale = s);
    });
    _load();
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    List<_Shape>? shapes;
    try {
      final raw = await rootBundle.loadString('assets/world.geojson');
      shapes = parseShapes(raw);
    } catch (_) {
      shapes = null; // 파일이 없으면 격자만
    }
    if (mounted) {
      setState(() {
        _shapes = shapes;
        _loaded = true;
      });
    }
  }

  static List<_Shape> parseShapes(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final out = <_Shape>[];
    for (final f in j['features'] as List) {
      final props = (f['properties'] as Map?) ?? const {};
      // Natural Earth 110m 은 프랑스·노르웨이 등의 ISO_A2 가 -99 라서 ISO_A2_EH 를 먼저 본다.
      final iso = '${props['ISO_A2_EH'] ?? props['ISO_A2'] ?? ''}';
      final g = f['geometry'] as Map?;
      if (g == null) continue;
      final polys = switch (g['type']) {
        'Polygon' => [g['coordinates'] as List],
        'MultiPolygon' => (g['coordinates'] as List).cast<List>(),
        _ => <List>[],
      };
      final rings = <List<Offset>>[];
      for (final poly in polys) {
        for (final ring in poly) {
          rings.add([
            for (final pt in ring as List) Offset((pt[0] as num).toDouble(), (pt[1] as num).toDouble()),
          ]);
        }
      }
      out.add(_Shape(iso, rings));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final visited = <String, (String, int)>{};
    for (final p in widget.photos) {
      final old = visited[p.countryCode];
      visited[p.countryCode] = (p.countryName, (old?.$2 ?? 0) + 1);
    }
    final rows = visited.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l.mapTitle)),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              if (_shapes == null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(l.mapNoOutline, style: Theme.of(context).textTheme.bodySmall),
                ),
              AspectRatio(
                aspectRatio: 2,
                child: ClipRect(
                  child: ColoredBox(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    child: InteractiveViewer(
                      transformationController: _tc,
                      minScale: 1,
                      maxScale: 60,
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _MapPainter(
                          shapes: _shapes,
                          visited: visited.keys.toSet(),
                          photos: widget.photos,
                          scale: _scale,
                          land: scheme.surfaceContainerHigh,
                          border: scheme.outlineVariant,
                          visitedFill: scheme.primaryContainer,
                          pin: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: widget.photos.isEmpty
                    ? Center(child: Text(l.mapNoData))
                    : ListView(children: [
                        for (final r in rows)
                          ListTile(
                            dense: true,
                            leading: Text(flagEmoji(r.key), style: const TextStyle(fontSize: 22)),
                            title: Text(r.value.$1),
                            trailing: Text(l.previewCount(r.value.$2)),
                          ),
                      ]),
              ),
            ]),
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.shapes,
    required this.visited,
    required this.photos,
    required this.scale,
    required this.land,
    required this.border,
    required this.visitedFill,
    required this.pin,
  });

  final List<_Shape>? shapes;
  final Set<String> visited;
  final List<MapPhoto> photos;
  final double scale;
  final Color land, border, visitedFill, pin;

  Offset _xy(double lon, double lat, Size s) => Offset((lon + 180) / 360 * s.width, (90 - lat) / 180 * s.height);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6 / scale
      ..color = border;
    if (shapes == null) {
      for (var lon = -180; lon <= 180; lon += 30) {
        canvas.drawLine(_xy(lon.toDouble(), 90, size), _xy(lon.toDouble(), -90, size), stroke);
      }
      for (var lat = -90; lat <= 90; lat += 30) {
        canvas.drawLine(_xy(-180, lat.toDouble(), size), _xy(180, lat.toDouble(), size), stroke);
      }
    } else {
      for (final sh in shapes!) {
        final fill = Paint()..color = visited.contains(sh.iso) ? visitedFill : land;
        final path = Path()..fillType = PathFillType.evenOdd;
        for (final ring in sh.rings) {
          if (ring.isEmpty) continue;
          path.addPolygon([for (final o in ring) _xy(o.dx, o.dy, size)], true);
        }
        canvas.drawPath(path, fill);
        canvas.drawPath(path, stroke);
      }
    }
    // 가까운 사진은 한 점으로 모으고, 장수가 많을수록 조금 크게 그린다.
    final cell = 2.0 / scale; // 확대할수록 잘게 나눈다(도 단위)
    final groups = <(int, int), (double, double, int)>{};
    for (final p in photos) {
      final k = ((p.lat / cell).floor(), (p.lon / cell).floor());
      final g = groups[k];
      groups[k] = g == null ? (p.lat, p.lon, 1) : (g.$1, g.$2, g.$3 + 1);
    }
    final dot = Paint()..color = pin;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / scale
      ..color = Colors.white;
    for (final g in groups.values) {
      final r = (3 + math.min(6, math.log(g.$3) * 1.5)) / scale;
      final c = _xy(g.$2, g.$1, size);
      canvas.drawCircle(c, r, dot);
      canvas.drawCircle(c, r, ring);
    }
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) =>
      old.scale != scale || old.shapes != shapes || old.photos != photos || old.visited != visited;
}
