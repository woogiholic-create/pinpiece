import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/gen/app_localizations.dart';
import '../storage/folder_rules.dart';

/// 지도에 찍을 사진 한 장의 위치.
class MapPhoto {
  const MapPhoto(this.lat, this.lon, this.countryCode, this.countryName, {this.city = ''});
  final double lat;
  final double lon;
  final String countryCode;
  final String countryName;
  final String city;
}

/// 아이폰 느낌의 부드러운 색. 다녀온 나라마다 하나씩 돌려 쓴다.
const _pastels = [
  Color(0xFFFF8FAB), // 핑크
  Color(0xFF7FC8F8), // 하늘
  Color(0xFFFFC56E), // 살구
  Color(0xFF8EDCB8), // 민트
  Color(0xFFB79CF2), // 라벤더
  Color(0xFFFF9F80), // 코랄
  Color(0xFF7ED6D6), // 청록
  Color(0xFFF5D76E), // 레몬
];

/// 나라 코드 → 색. 같은 나라는 늘 같은 색.
Color countryColor(String iso) {
  var h = 0;
  for (final c in iso.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _pastels[h % _pastels.length];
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

  Size _viewport = Size.zero;

  /// 나라를 누르면 그 나라 사진들이 화면 가운데 오도록 확대한다.
  void _focus(String iso) {
    final ps = widget.photos.where((p) => p.countryCode == iso).toList();
    if (ps.isEmpty || _viewport.isEmpty) return;
    var minLat = 90.0, maxLat = -90.0, minLon = 180.0, maxLon = -180.0;
    for (final p in ps) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLon = math.min(minLon, p.lon);
      maxLon = math.max(maxLon, p.lon);
    }
    final w = _viewport.width, h = _viewport.height;
    final spanX = math.max(4.0, (maxLon - minLon) * 1.6) / 360 * w;
    final spanY = math.max(3.0, (maxLat - minLat) * 1.6) / 180 * h;
    final s = math.min(40.0, math.max(1.0, math.min(w / spanX, h / spanY)));
    final cx = ((minLon + maxLon) / 2 + 180) / 360 * w;
    final cy = (90 - (minLat + maxLat) / 2) / 180 * h;
    final tx = (w / 2 - cx * s).clamp(w - w * s, 0.0).toDouble();
    final ty = (h / 2 - cy * s).clamp(h - h * s, 0.0).toDouble();
    _tc.value = Matrix4.translationValues(tx, ty, 0)..multiply(Matrix4.diagonal3Values(s, s, 1));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final visited = <String, (String, int)>{};
    final cities = <String>{};
    for (final p in widget.photos) {
      final old = visited[p.countryCode];
      visited[p.countryCode] = (p.countryName, (old?.$2 ?? 0) + 1);
      if (p.city.isNotEmpty) cities.add('${p.countryCode}/${p.city}');
    }
    final rows = visited.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    final most = rows.isEmpty ? 1 : rows.first.value.$2;
    final scheme = Theme.of(context).colorScheme;
    final ocean = dark
        ? const [Color(0xFF0F1B2D), Color(0xFF16263D)]
        : const [Color(0xFFEAF4FD), Color(0xFFD9EAF8)];
    final land = dark ? const Color(0xFF2A3445) : const Color(0xFFF7F3EE);
    final border = dark ? const Color(0x33FFFFFF) : const Color(0xFFFFFFFF);
    final title = const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.5);
    return Scaffold(
      appBar: AppBar(title: Text(l.mapTitle), centerTitle: true, scrolledUnderElevation: 0),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              // 숫자 세 개: 나라, 도시, 사진
              Row(children: [
                _Stat(value: '${visited.length}', label: l.mapCountries, style: title),
                _Stat(value: '${cities.length}', label: l.mapCities, style: title),
                _Stat(value: '${widget.photos.length}', label: l.mapPhotos, style: title),
              ]),
              const SizedBox(height: 12),
              if (_shapes == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(l.mapNoOutline, style: Theme.of(context).textTheme.bodySmall),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.4 : 0.08), blurRadius: 24, offset: const Offset(0, 8)),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: AspectRatio(
                    aspectRatio: 1.6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: ocean),
                      ),
                      child: LayoutBuilder(builder: (c, box) {
                        _viewport = box.biggest;
                        return InteractiveViewer(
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
                              land: land,
                              border: border,
                              dark: dark,
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              if (widget.photos.isEmpty)
                Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(l.mapNoData)))
              else
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _focus(r.key),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          child: Row(children: [
                            Container(
                              width: 44,
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: countryColor(r.key).withValues(alpha: 0.25),
                                shape: BoxShape.circle,
                              ),
                              child: Text(flagEmoji(r.key), style: const TextStyle(fontSize: 24)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(r.value.$1, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: r.value.$2 / most,
                                    minHeight: 6,
                                    color: countryColor(r.key),
                                    backgroundColor: countryColor(r.key).withValues(alpha: 0.15),
                                  ),
                                ),
                              ]),
                            ),
                            const SizedBox(width: 12),
                            Text(l.previewCount(r.value.$2),
                                style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500)),
                          ]),
                        ),
                      ),
                    ),
                  ),
            ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.style});
  final String value;
  final String label;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value, style: style),
          Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13)),
        ]),
      );
}

class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.shapes,
    required this.visited,
    required this.photos,
    required this.scale,
    required this.land,
    required this.border,
    required this.dark,
  });

  final List<_Shape>? shapes;
  final Set<String> visited;
  final List<MapPhoto> photos;
  final double scale;
  final Color land, border;
  final bool dark;

  Offset _xy(double lon, double lat, Size s) => Offset((lon + 180) / 360 * s.width, (90 - lat) / 180 * s.height);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7 / scale
      ..strokeJoin = StrokeJoin.round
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
        final on = visited.contains(sh.iso);
        final fill = Paint()..color = on ? countryColor(sh.iso).withValues(alpha: dark ? 0.75 : 0.85) : land;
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
    final groups = <(int, int), (double, double, int, String)>{};
    for (final p in photos) {
      final k = ((p.lat / cell).floor(), (p.lon / cell).floor());
      final g = groups[k];
      groups[k] = g == null ? (p.lat, p.lon, 1, p.countryCode) : (g.$1, g.$2, g.$3 + 1, g.$4);
    }
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.18)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2 / scale);
    final white = Paint()..color = Colors.white;
    for (final g in groups.values) {
      final r = (4 + math.min(6, math.log(g.$3) * 1.5)) / scale;
      final c = _xy(g.$2, g.$1, size);
      canvas.drawCircle(c + Offset(0, 1 / scale), r + 1.5 / scale, shadow);
      canvas.drawCircle(c, r + 1.5 / scale, white);
      canvas.drawCircle(c, r, Paint()..color = HSLColor.fromColor(countryColor(g.$4)).withLightness(0.55).toColor());
    }
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) =>
      old.scale != scale || old.shapes != shapes || old.photos != photos || old.visited != visited || old.dark != dark;
}
