import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../l10n/gen/app_localizations.dart';
import '../storage/folder_rules.dart';
import '../ui/palette.dart';

/// 지도에 찍을 사진 한 장의 위치.
class MapPhoto {
  const MapPhoto(this.lat, this.lon, this.countryCode, this.countryName, {this.city = '', this.id = '', this.takenAt});
  final double lat;
  final double lon;
  final String countryCode;
  final String countryName;
  final String city;

  /// 사진(AssetEntity) id. 나라를 누르면 이 id 로 사진을 보여 준다.
  final String id;
  final DateTime? takenAt;
}

/// 나라 경계선 한 개. 미리 투영해 둔 경로(가로 1 기준 단위).
class _Shape {
  _Shape(this.iso, this.path, [this.label]);
  final String iso;
  final Path path;
  final MapLabel? label;
}

/// Natural Earth 투영(둥근 옆선의 세계지도). 남극 아래는 잘라 낸다.
/// 좌표는 가로 1, 세로 1/aspect 인 단위로 돌려준다.
class NaturalEarth {
  static const latTop = 84.0;
  static const latBottom = -57.0;

  static Offset raw(double lon, double lat) {
    final l = lon * math.pi / 180, p = lat * math.pi / 180;
    final p2 = p * p, p4 = p2 * p2;
    final x = l * (0.8707 - 0.131979 * p2 + p4 * (-0.013791 + p4 * (0.003971 * p2 - 0.001529 * p4)));
    final y = p * (1.007226 + p2 * (0.015085 + p4 * (-0.044475 + 0.028874 * p2 - 0.005916 * p4)));
    return Offset(x, y);
  }

  static final double _xMax = raw(180, 0).dx;
  static final double _yTop = raw(0, latTop).dy;
  static final double _yBot = raw(0, latBottom).dy;

  /// 가로 / 세로 비율.
  static double get aspect => 2 * _xMax / (_yTop - _yBot);

  static Offset unit(double lon, double lat) {
    final r = raw(lon, lat.clamp(-89.9, 89.9).toDouble());
    return Offset((r.dx + _xMax) / (2 * _xMax), (_yTop - r.dy) / (2 * _xMax));
  }

  /// 바다(지구 테두리) 모양.
  static Path outline() {
    final path = Path();
    final left = [for (var lat = latBottom; lat <= latTop; lat += 2) unit(-180, lat)];
    final right = [for (var lat = latTop; lat >= latBottom; lat -= 2) unit(180, lat)];
    path.addPolygon([...left, ...right], true);
    return path;
  }
}

/// 꼭짓점을 둥글게: Chaikin 한 번.
List<Offset> smoothRing(List<Offset> ring) {
  if (ring.length < 4) return ring;
  final out = <Offset>[];
  for (var i = 0; i < ring.length; i++) {
    final a = ring[i], b = ring[(i + 1) % ring.length];
    out
      ..add(a * 0.75 + b * 0.25)
      ..add(a * 0.25 + b * 0.75);
  }
  return out;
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
    var places = <MapLabel>[];
    try {
      places = MapLabel.parsePlaces(await rootBundle.loadString('assets/places.json'));
    } catch (_) {
      // 도시 파일이 없으면 나라 이름만
    }
    try {
      final raw = await rootBundle.loadString('assets/world.geojson');
      shapes = parseShapes(raw);
    } catch (_) {
      shapes = null; // 파일이 없으면 격자만
    }
    if (mounted) {
      setState(() {
        _shapes = shapes;
        _labels = [
          for (final sh in shapes ?? const <_Shape>[])
            if (sh.label != null) sh.label!,
          ...places,
        ];
        _loaded = true;
      });
    }
  }

  List<MapLabel> _labels = const [];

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
      if (iso == 'AQ') continue; // 남극은 그리지 않는다
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final poly in polys) {
        for (final ring in poly) {
          final pts = [
            for (final pt in ring as List)
              NaturalEarth.unit((pt[0] as num).toDouble(), (pt[1] as num).toDouble()),
          ];
          path.addPolygon(smoothRing(pts), true);
        }
      }
      final lx = props['LABEL_X'], ly = props['LABEL_Y'];
      final label = (lx is num && ly is num)
          ? MapLabel(
              lon: lx.toDouble(),
              lat: ly.toDouble(),
              iso: iso,
              minZoom: (props['MIN_LABEL'] as num?)?.toDouble() ?? 5,
              names: {
                for (final k in const ['ko', 'en', 'ja', 'zh'])
                  k: '${props['NAME_${k.toUpperCase()}'] ?? props['NAME'] ?? ''}',
              },
            )
          : null;
      out.add(_Shape(iso, path, label));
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
    final a = NaturalEarth.unit(minLon, maxLat) * w, b = NaturalEarth.unit(maxLon, minLat) * w;
    final spanX = math.max(w * 0.03, (b.dx - a.dx).abs() * 1.6);
    final spanY = math.max(h * 0.04, (b.dy - a.dy).abs() * 1.6);
    final s = math.min(40.0, math.max(1.0, math.min(w / spanX, h / spanY)));
    final c = NaturalEarth.unit((minLon + maxLon) / 2, (minLat + maxLat) / 2) * w;
    final cx = c.dx, cy = c.dy;
    final tx = (w / 2 - cx * s).clamp(w - w * s, 0.0).toDouble();
    final ty = (h / 2 - cy * s).clamp(h - h * s, 0.0).toDouble();
    _tc.value = Matrix4.translationValues(tx, ty, 0)..multiply(Matrix4.diagonal3Values(s, s, 1));
  }

  /// 나라를 누르면 그 나라에서 찍은 사진을 도시별로 보여 준다.
  void _openCountry(String iso, String name) {
    final ps = widget.photos.where((p) => p.countryCode == iso && p.id.isNotEmpty).toList()
      ..sort((a, b) => (a.takenAt ?? DateTime(0)).compareTo(b.takenAt ?? DateTime(0)));
    if (ps.isEmpty) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => CountryPhotosPage(iso: iso, name: name, photos: ps)));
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
    // 수채화 느낌의 부드러운 바다와 크림색 땅.
    final ocean = dark
        ? const [Color(0xFF2B3A5C), Color(0xFF1C2742)]
        : const [Color(0xFFCDEBFA), Color(0xFFA9D8F2)];
    final land = dark ? const Color(0xFF4A4558) : const Color(0xFFFFF6EA);
    final border = dark ? const Color(0x22FFFFFF) : const Color(0xFFF1DFC8);
    final paper = dark ? const Color(0xFF26232D) : Colors.white;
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
                    aspectRatio: NaturalEarth.aspect,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: paper),
                      child: LayoutBuilder(builder: (c, box) {
                        _viewport = box.biggest;
                        final lc = Localizations.localeOf(context).languageCode;
                        return Stack(fit: StackFit.expand, children: [
                          InteractiveViewer(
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
                              ocean: ocean,
                              dark: dark,
                            ),
                          ),
                          ),
                          // 나라·도시 이름: 앱 언어로, 옅게
                          IgnorePointer(
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _LabelPainter(
                                tc: _tc,
                                labels: _labels,
                                lang: const ['ko', 'en', 'ja', 'zh'].contains(lc) ? lc : 'en',
                                visited: visited.keys.toSet(),
                                dark: dark,
                              ),
                            ),
                          ),
                        ]);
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
                        onTap: () {
                          _focus(r.key);
                          _openCountry(r.key, r.value.$1);
                        },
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
                            Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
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
    required this.ocean,
    required this.dark,
  });

  final List<_Shape>? shapes;
  final Set<String> visited;
  final List<MapPhoto> photos;
  final double scale;
  final Color land, border;
  final List<Color> ocean;
  final bool dark;

  static final _outline = NaturalEarth.outline();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final unit = 1 / (w * scale); // 화면에서 1px 이 되는 두께
    canvas.save();
    canvas.scale(w);
    // 바다: 둥근 지구 모양에 위에서 아래로 번지는 색
    canvas.drawPath(
      _outline,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: ocean)
            .createShader(Rect.fromLTWH(0, 0, 1, 1 / NaturalEarth.aspect)),
    );
    canvas.clipPath(_outline);
    // 아주 옅은 위도·경도 선
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.8
      ..color = Colors.white.withValues(alpha: dark ? 0.06 : 0.35);
    for (var lon = -150; lon <= 150; lon += 30) {
      final pts = [for (var lat = NaturalEarth.latBottom; lat <= NaturalEarth.latTop; lat += 4) NaturalEarth.unit(lon.toDouble(), lat)];
      canvas.drawPoints(ui.PointMode.polygon, pts, grid);
    }
    for (var lat = -30; lat <= 60; lat += 30) {
      canvas.drawLine(NaturalEarth.unit(-180, lat.toDouble()), NaturalEarth.unit(180, lat.toDouble()), grid);
    }
    if (shapes != null) {
      // 땅 아래 살짝 그림자를 깔아 종이를 붙인 듯이
      final shadow = Paint()
        ..color = (dark ? Colors.black : const Color(0xFF6FA8C9)).withValues(alpha: dark ? 0.35 : 0.25)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * 3);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = unit * 0.8
        ..strokeJoin = StrokeJoin.round
        ..color = border;
      canvas.save();
      canvas.translate(0, unit * 1.5);
      for (final sh in shapes!) {
        canvas.drawPath(sh.path, shadow);
      }
      canvas.restore();
      for (final sh in shapes!) {
        final on = visited.contains(sh.iso);
        canvas.drawPath(sh.path, Paint()..color = on ? countryColor(sh.iso).withValues(alpha: dark ? 0.85 : 0.9) : land);
        canvas.drawPath(sh.path, stroke);
      }
    }
    // 가까운 사진은 한 핀으로 모으고, 장수가 많을수록 조금 크게 그린다.
    final cell = 2.0 / scale; // 확대할수록 잘게 나눈다(도 단위)
    final groups = <(int, int), (double, double, int, String)>{};
    for (final p in photos) {
      final k = ((p.lat / cell).floor(), (p.lon / cell).floor());
      final g = groups[k];
      groups[k] = g == null ? (p.lat, p.lon, 1, p.countryCode) : (g.$1, g.$2, g.$3 + 1, g.$4);
    }
    final pinShadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.2)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * 2);
    final white = Paint()..color = Colors.white;
    for (final g in groups.values) {
      final r = unit * (4 + math.min(6, math.log(g.$3) * 1.5));
      final c = NaturalEarth.unit(g.$2, g.$1);
      canvas.drawCircle(c + Offset(0, unit), r + unit * 2, pinShadow);
      canvas.drawCircle(c, r + unit * 2, white);
      canvas.drawCircle(c, r, Paint()..color = HSLColor.fromColor(countryColor(g.$4)).withLightness(0.6).toColor());
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) =>
      old.scale != scale || old.shapes != shapes || old.photos != photos || old.visited != visited || old.dark != dark;
}

/// 한 나라에서 찍은 사진: 도시별로 묶어 갤러리처럼 보여 주고, 누르면 크게 본다.
class CountryPhotosPage extends StatelessWidget {
  const CountryPhotosPage({super.key, required this.iso, required this.name, required this.photos});
  final String iso;
  final String name;
  final List<MapPhoto> photos;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final byCity = <String, List<MapPhoto>>{};
    for (final p in photos) {
      byCity.putIfAbsent(p.city, () => []).add(p);
    }
    final cities = byCity.keys.toList()..sort((a, b) => byCity[b]!.length.compareTo(byCity[a]!.length));
    final cols = MediaQuery.sizeOf(context).width >= 600 ? 4 : 2;
    return Scaffold(
      appBar: AppBar(title: Text('${flagEmoji(iso)} $name')),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(l.previewCount(photos.length), style: TextStyle(color: scheme.onSurfaceVariant)),
          ),
        ),
        for (final c in cities) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: countryColor(iso), shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Text(c.isEmpty ? name : c, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(width: 6),
                Text('${byCity[c]!.length}', style: TextStyle(color: scheme.onSurfaceVariant)),
              ]),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              delegate: SliverChildBuilderDelegate(
                (ctx, i) {
                  final list = byCity[c]!;
                  return GestureDetector(
                    onTap: () => Navigator.push(
                      ctx,
                      MaterialPageRoute(builder: (_) => _PhotoViewer(photos: list, index: i)),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: _AssetImage(id: list[i].id, size: 240),
                    ),
                  );
                },
                childCount: byCity[c]!.length,
              ),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ]),
    );
  }
}

/// id 로 사진을 찾아 그린다.
class _AssetImage extends StatefulWidget {
  const _AssetImage({required this.id, required this.size, this.fit = BoxFit.cover});
  final String id;
  final int size;
  final BoxFit fit;

  @override
  State<_AssetImage> createState() => _AssetImageState();
}

class _AssetImageState extends State<_AssetImage> {
  late final Future<Uint8List?> _bytes = _load();

  Future<Uint8List?> _load() async {
    final a = await AssetEntity.fromId(widget.id);
    return a?.thumbnailDataWithSize(ThumbnailSize(widget.size, widget.size));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (c, s) => s.data == null
            ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest)
            : Image.memory(s.data!, fit: widget.fit, gaplessPlayback: true),
      );
}

/// 사진을 크게: 옆으로 넘기며 본다.
class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.photos, required this.index});
  final List<MapPhoto> photos;
  final int index;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _ctrl = PageController(initialPage: widget.index);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: PageView.builder(
          controller: _ctrl,
          itemCount: widget.photos.length,
          itemBuilder: (c, i) => InteractiveViewer(
            maxScale: 5,
            child: Center(child: _AssetImage(id: widget.photos[i].id, size: 1600, fit: BoxFit.contain)),
          ),
        ),
      );
}

/// 지도 위에 옅게 쓰는 이름 하나(나라 또는 도시).
class MapLabel {
  const MapLabel({
    required this.lon,
    required this.lat,
    required this.names,
    required this.minZoom,
    this.iso = '',
    this.city = false,
  });

  final double lon;
  final double lat;

  /// 언어 코드(ko, en, ja, zh) → 이름
  final Map<String, String> names;

  /// 이 배율 단계부터 보인다(작을수록 먼저).
  final double minZoom;
  final String iso;
  final bool city;

  String name(String lang) {
    final n = names[lang];
    return (n == null || n.isEmpty) ? (names['en'] ?? '') : n;
  }

  static List<MapLabel> parsePlaces(String raw) => [
        for (final r in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
          MapLabel(
            lon: (r['lon'] as num).toDouble(),
            lat: (r['lat'] as num).toDouble(),
            names: {for (final k in const ['ko', 'en', 'ja', 'zh']) k: '${r[k] ?? ''}'},
            minZoom: (r['z'] as num?)?.toDouble() ?? 5,
            iso: '${r['iso'] ?? ''}',
            city: true,
          ),
      ];
}

/// 나라·도시 이름을 지도 위에 옅게 쓴다. 확대·이동해도 글자 크기는 그대로이고,
/// 확대할수록 작은 나라와 도시가 더 나온다. 겹치는 이름은 건너뛴다.
class _LabelPainter extends CustomPainter {
  _LabelPainter({
    required this.tc,
    required this.labels,
    required this.lang,
    required this.visited,
    required this.dark,
  }) : super(repaint: tc);

  final TransformationController tc;
  final List<MapLabel> labels;
  final String lang;
  final Set<String> visited;
  final bool dark;

  static final _cache = <String, TextPainter>{};

  TextPainter _text(String s, {required bool city, required bool on}) {
    final key = '$s|$city|$on|$dark';
    return _cache[key] ??= (TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: city ? 9.5 : 10.5,
          fontWeight: city ? FontWeight.w500 : (on ? FontWeight.w700 : FontWeight.w600),
          letterSpacing: city ? 0 : 0.6,
          color: (dark ? Colors.white : const Color(0xFF3D3440)).withValues(alpha: on ? 0.7 : (city ? 0.5 : 0.42)),
          shadows: [
            Shadow(color: (dark ? Colors.black : Colors.white).withValues(alpha: 0.7), blurRadius: 3),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout());
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = tc.value;
    final s = m.getMaxScaleOnAxis();
    // 배율 단계: 처음 화면 2(큰 나라만), 두 배 확대마다 +1.4. 도시는 한 단계 늦게 나온다.
    final level = 2.0 + math.log(s) / math.ln2 * 1.4;
    final w = size.width;
    final placed = <Rect>[];
    final dot = Paint()..color = (dark ? Colors.white : const Color(0xFF3D3440)).withValues(alpha: 0.45);
    // 다녀온 나라 이름을 먼저, 그다음 나라, 그다음 도시.
    final ordered = [...labels]..sort((a, b) {
        int pr(MapLabel x) => (!x.city && visited.contains(x.iso)) ? 0 : (x.city ? 2 : 1);
        final c = pr(a).compareTo(pr(b));
        return c != 0 ? c : a.minZoom.compareTo(b.minZoom);
      });
    for (final lb in ordered) {
      final on = !lb.city && visited.contains(lb.iso);
      if (!on && lb.minZoom + (lb.city ? 1.0 : 0) > level) continue;
      final p = MatrixUtils.transformPoint(m, NaturalEarth.unit(lb.lon, lb.lat) * w);
      if (p.dx < -40 || p.dy < -20 || p.dx > size.width + 40 || p.dy > size.height + 20) continue;
      final name = lb.name(lang);
      if (name.isEmpty) continue;
      final t = _text(name, city: lb.city, on: on);
      final topLeft = lb.city ? p + Offset(5, -t.height / 2) : p - Offset(t.width / 2, t.height / 2);
      final r = (topLeft & t.size).inflate(2);
      if (placed.any((o) => o.overlaps(r))) continue;
      placed.add(r);
      if (lb.city) canvas.drawCircle(p, 2, dot);
      t.paint(canvas, topLeft);
    }
  }

  @override
  bool shouldRepaint(covariant _LabelPainter old) =>
      old.labels != labels || old.lang != lang || old.visited != visited || old.dark != dark;
}
