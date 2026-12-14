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

  Size _viewport = Size.zero; // 지도 카드 크기
  Size _map = Size.zero; // 지도 전체 크기(카드보다 넓다)
  bool _placed = false;

  /// 확대 s, 이동 (tx, ty)로 보기. 지도가 카드를 늘 꽉 채우도록 맞춘다.
  void _setView(double s, double tx, double ty) {
    s = s.clamp(1.0, 60.0).toDouble();
    final w = _viewport.width, h = _viewport.height;
    tx = tx.clamp(w - _map.width * s, 0.0).toDouble();
    ty = ty.clamp(h - _map.height * s, 0.0).toDouble();
    _tc.value = Matrix4.translationValues(tx, ty, 0)..multiply(Matrix4.diagonal3Values(s, s, 1));
  }

  /// 경도·위도 → 지도 위치(확대 전).
  Offset _at(double lon, double lat) => NaturalEarth.unit(lon, lat) * _map.width;

  /// 처음 화면: 사진을 찍은 곳들의 가운데(없으면 한국 쪽)를 보여 준다.
  void _home() {
    if (_viewport.isEmpty) return;
    final ps = widget.photos;
    final lon = ps.isEmpty ? 127.0 : ps.map((p) => p.lon).reduce((a, b) => a + b) / ps.length;
    final c = _at(lon, 0);
    _setView(1, _viewport.width / 2 - c.dx, 0);
  }

  /// +/- 버튼: 카드 가운데를 기준으로 확대·축소.
  void _zoomBy(double f) {
    final m = _tc.value;
    final s = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    final cx = _viewport.width / 2, cy = _viewport.height / 2;
    final ns = (s * f).clamp(1.0, 60.0).toDouble();
    final k = ns / s;
    _setView(ns, cx - (cx - t.x) * k, cy - (cy - t.y) * k);
  }

  /// 나라를 누르면 그 나라 사진들이 카드 가운데 오도록 확대한다.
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
    final a = _at(minLon, maxLat), b = _at(maxLon, minLat);
    final spanX = math.max(w * 0.06, (b.dx - a.dx).abs() * 1.6);
    final spanY = math.max(h * 0.06, (b.dy - a.dy).abs() * 1.6);
    final s = math.min(w / spanX, h / spanY);
    final c = _at((minLon + maxLon) / 2, (minLat + maxLat) / 2);
    final ns = s.clamp(1.0, 60.0).toDouble();
    _setView(ns, w / 2 - c.dx * ns, h / 2 - c.dy * ns);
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
    final visited = <String, (String, int)>{};
    final cities = <String>{};
    final cityPos = <String, (double, double, int, String)>{};
    for (final p in widget.photos) {
      final old = visited[p.countryCode];
      visited[p.countryCode] = (p.countryName, (old?.$2 ?? 0) + 1);
      if (p.city.isNotEmpty) {
        final k = '${p.countryCode}/${p.city}';
        cities.add(k);
        final c = cityPos[k];
        cityPos[k] = c == null ? (p.lat, p.lon, 1, p.city) : (c.$1 + p.lat, c.$2 + p.lon, c.$3 + 1, p.city);
      }
    }
    // 사진을 찍은 도시 이름: 핀 아래에 굵게
    final pinLabels = [
      for (final c in cityPos.values)
        MapLabel(
          lon: c.$2 / c.$3,
          lat: c.$1 / c.$3,
          names: {'en': c.$4},
          minZoom: 0,
          city: true,
          pin: true,
        ),
    ];
    final rows = visited.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    final most = rows.isEmpty ? 1 : rows.first.value.$2;
    final scheme = Theme.of(context).colorScheme;
    final lc = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(l.mapTitle), centerTitle: true, scrolledUnderElevation: 0),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              // 숫자 세 개: 사진, 나라, 도시
              Row(children: [
                _Stat(value: '${widget.photos.length}', label: l.mapPhotos),
                const SizedBox(width: 8),
                _Stat(value: '${visited.length}', label: l.mapCountries),
                const SizedBox(width: 8),
                _Stat(value: '${cities.length}', label: l.mapCities),
              ]),
              const SizedBox(height: 14),
              if (_shapes == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(l.mapNoOutline, style: Theme.of(context).textTheme.bodySmall),
                ),
              // 애플 지도처럼 밝은 지도 카드. 세로를 꽉 채우고 옆으로 끌어 본다.
              LayoutBuilder(builder: (c, box) {
                final vw = box.maxWidth;
                final vh = math.min(vw * 0.95, 460.0);
                final mw = math.max(vh * NaturalEarth.aspect, vw);
                final mh = mw / NaturalEarth.aspect;
                _viewport = Size(vw, vh);
                _map = Size(mw, mh);
                if (!_placed) {
                  _placed = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) => _home());
                }
                return Container(
                  height: vh,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: Pin.line, width: 1.5),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 10))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(27),
                    child: Stack(fit: StackFit.expand, children: [
                      const ColoredBox(color: Color(0xFF7CCCF3)),
                      InteractiveViewer(
                        transformationController: _tc,
                        constrained: false,
                        minScale: 1,
                        maxScale: 60,
                        child: SizedBox(
                          width: mw,
                          height: mh,
                          child: CustomPaint(
                            painter: _MapPainter(
                              shapes: _shapes,
                              visited: visited.keys.toSet(),
                              photos: widget.photos,
                              scale: _scale,
                            ),
                          ),
                        ),
                      ),
                      // 나라·도시 이름: 앱 언어로
                      IgnorePointer(
                        child: CustomPaint(
                          painter: _LabelPainter(
                            tc: _tc,
                            labels: [...pinLabels, ..._labels],
                            lang: const ['ko', 'en', 'ja', 'zh'].contains(lc) ? lc : 'en',
                            visited: visited.keys.toSet(),
                            mapWidth: mw,
                            viewWidth: vw,
                          ),
                        ),
                      ),
                      // 오른쪽 위: 확대·축소, 나침반(처음 화면으로)
                      Positioned(
                        right: 12,
                        top: 12,
                        child: Column(children: [
                          _MapButtonColumn(children: [
                            _MapButton(icon: Icons.add, onTap: () => _zoomBy(2)),
                            const SizedBox(width: 26, child: Divider(height: 1, thickness: 1, color: Color(0xFFE3E6EA))),
                            _MapButton(icon: Icons.remove, onTap: () => _zoomBy(0.5)),
                          ]),
                          const SizedBox(height: 10),
                          _MapButtonColumn(round: true, children: [
                            _MapButton(onTap: _home, child: const _Compass()),
                          ]),
                        ]),
                      ),
                      // 오른쪽 아래: 지도 자료 안내
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: _MapButtonColumn(round: true, small: true, children: [
                          _MapButton(
                            small: true,
                            icon: Icons.info,
                            onTap: () => ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(SnackBar(content: Text(l.mapCredit))),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                );
              }),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(l.mapHelp, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, height: 1.5)),
              ),
              const SizedBox(height: 16),
              if (widget.photos.isEmpty)
                Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(l.mapNoData)))
              else
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: Pin.card,
                      borderRadius: BorderRadius.circular(22),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () {
                          _focus(r.key);
                          _openCountry(r.key, r.value.$1);
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
                          child: Row(children: [
                            Text(flagEmoji(r.key), style: const TextStyle(fontSize: 26)),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(r.value.$1,
                                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Pin.text)),
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: r.value.$2 / most,
                                    minHeight: 4,
                                    color: Pin.sky,
                                    backgroundColor: Pin.cardHi,
                                  ),
                                ),
                              ]),
                            ),
                            const SizedBox(width: 14),
                            Text(l.previewCount(r.value.$2),
                                style: const TextStyle(color: Pin.skyText, fontWeight: FontWeight.w800, fontSize: 17)),
                            const Icon(Icons.chevron_right, color: Pin.sub),
                          ]),
                        ),
                      ),
                    ),
                  ),
            ]),
    );
  }
}

/// 숫자 칩: "20 장", "4 나라".
class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: Pin.card, borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic, children: [
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Pin.text)),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(color: Pin.sub, fontSize: 13)),
          ]),
        ),
      );
}

/// 지도 위 흰 둥근 버튼 묶음.
class _MapButtonColumn extends StatelessWidget {
  const _MapButtonColumn({required this.children, this.round = false, this.small = false});
  final List<Widget> children;
  final bool round;
  final bool small;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(round ? 40 : 22),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      );
}

class _MapButton extends StatelessWidget {
  const _MapButton({this.icon, this.child, required this.onTap, this.small = false});
  final IconData? icon;
  final Widget? child;
  final VoidCallback onTap;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final s = small ? 34.0 : 44.0;
    return InkResponse(
      onTap: onTap,
      radius: s / 2,
      child: SizedBox(
        width: s,
        height: s,
        child: Center(child: child ?? Icon(icon, size: small ? 22 : 24, color: const Color(0xFF1D1D1F))),
      ),
    );
  }
}

/// 나침반: 빨간 북쪽, 회색 남쪽.
class _Compass extends StatelessWidget {
  const _Compass();

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(18, 26), painter: _CompassPainter());
}

class _CompassPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final north = Path()
      ..moveTo(w / 2, 0)
      ..lineTo(w, h / 2)
      ..lineTo(0, h / 2)
      ..close();
    final south = Path()
      ..moveTo(0, h / 2)
      ..lineTo(w, h / 2)
      ..lineTo(w / 2, h)
      ..close();
    canvas.drawPath(north, Paint()..color = const Color(0xFFE5343D));
    canvas.drawPath(
        south,
        Paint()
          ..color = const Color(0xFF1D1D1F)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// 사막(크림색)으로 칠할 곳: 경도, 위도, 가로 반지름, 세로 반지름(도).
const _deserts = [
  (8.0, 23.0, 22.0, 8.0), // 사하라
  (-6.0, 22.0, 9.0, 6.0),
  (26.0, 24.0, 9.0, 7.0),
  (47.0, 23.0, 9.0, 7.0), // 아라비아
  (58.0, 30.0, 9.0, 4.0), // 이란
  (70.0, 27.0, 4.0, 3.0), // 타르
  (62.0, 42.0, 9.0, 4.0), // 카자흐 남부
  (84.0, 39.5, 9.0, 3.5), // 타클라마칸
  (104.0, 42.0, 10.0, 4.0), // 고비
  (132.0, -25.0, 14.0, 7.0), // 호주 내륙
  (19.0, -24.0, 6.0, 6.0), // 칼라하리
  (-70.0, -23.0, 2.0, 6.0), // 아타카마
  (-112.0, 34.0, 7.0, 5.0), // 미국 남서부
  (-68.0, -44.0, 3.5, 5.0), // 파타고니아
];

class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.shapes,
    required this.visited,
    required this.photos,
    required this.scale,
  });

  final List<_Shape>? shapes;
  final Set<String> visited;
  final List<MapPhoto> photos;
  final double scale;

  static final _outline = NaturalEarth.outline();
  static const _land = Color(0xFFC6EAAE);
  static const _landVisited = Color(0xFFADE192);
  static const _sand = Color(0xFFF1EDCF);
  static const _ice = Color(0xFFF6F9FA);
  static const _pin = Color(0xFF0B6BEF);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final unit = 1 / (w * scale); // 화면에서 1px 이 되는 두께
    final box = Rect.fromLTWH(0, 0, 1, 1 / NaturalEarth.aspect);
    canvas.save();
    canvas.scale(w);
    // 바다: 맑은 하늘색, 아래로 갈수록 조금 짙게
    canvas.drawRect(
      box,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF93D6F6), Color(0xFF6FC3EF)],
        ).createShader(box),
    );
    if (shapes != null) {
      canvas.saveLayer(box, Paint());
      for (final sh in shapes!) {
        final ice = sh.iso == 'GL' || sh.iso == 'SJ';
        canvas.drawPath(sh.path, Paint()..color = ice ? _ice : (visited.contains(sh.iso) ? _landVisited : _land));
      }
      // 사막은 땅 위에만 부드럽게 번지게
      for (final d in _deserts) {
        final c = NaturalEarth.unit(d.$1, d.$2);
        final rx = (NaturalEarth.unit(d.$1 + d.$3, d.$2).dx - NaturalEarth.unit(d.$1 - d.$3, d.$2).dx) / 2;
        final ry = (NaturalEarth.unit(d.$1, d.$2 - d.$4).dy - NaturalEarth.unit(d.$1, d.$2 + d.$4).dy) / 2;
        canvas.drawOval(
          Rect.fromCenter(center: c, width: rx * 2, height: ry * 2),
          Paint()
            ..color = _sand
            ..blendMode = BlendMode.srcATop
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.min(rx, ry) * 0.45),
        );
      }
      canvas.restore();
      // 나라 경계: 흰 실선
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = unit * 0.9
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white.withValues(alpha: 0.75);
      for (final sh in shapes!) {
        canvas.drawPath(sh.path, stroke);
      }
    } else {
      // 경계선 파일이 없을 때: 옅은 위도·경도 선
      final grid = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = unit * 0.8
        ..color = Colors.white.withValues(alpha: 0.4);
      for (var lon = -150; lon <= 150; lon += 30) {
        final pts = [for (var lat = NaturalEarth.latBottom; lat <= NaturalEarth.latTop; lat += 4) NaturalEarth.unit(lon.toDouble(), lat)];
        canvas.drawPoints(ui.PointMode.polygon, pts, grid);
      }
    }
    // 가까운 사진은 한 핀으로 모은다. 파란 점에 흰 테두리.
    final cell = 1.0 / scale; // 확대할수록 잘게 나눈다(도 단위)
    final groups = <(int, int), (double, double, int)>{};
    for (final p in photos) {
      final k = ((p.lat / cell).floor(), (p.lon / cell).floor());
      final g = groups[k];
      groups[k] = g == null ? (p.lat, p.lon, 1) : (g.$1, g.$2, g.$3 + 1);
    }
    final pinShadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.25)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * 2.5);
    final white = Paint()..color = Colors.white;
    final blue = Paint()..color = _pin;
    for (final g in groups.values) {
      final r = unit * (7 + math.min(4, math.log(g.$3) * 1.2));
      final c = NaturalEarth.unit(g.$2, g.$1);
      canvas.drawCircle(c + Offset(0, unit * 1.5), r + unit * 2.5, pinShadow);
      canvas.drawCircle(c, r + unit * 2.5, white);
      canvas.drawCircle(c, r, blue);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) =>
      old.scale != scale || old.shapes != shapes || old.photos != photos || old.visited != visited;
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
                      child: _AssetImage(id: list[i].id, size: 420),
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
    this.pin = false,
  });

  /// 사진을 찍은 도시(핀 아래에 굵게).
  final bool pin;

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

/// 나라·도시 이름을 지도 위에 쓴다. 확대·이동해도 글자 크기는 그대로이고,
/// 확대할수록 작은 나라와 도시가 더 나온다. 겹치는 이름은 건너뛴다.
/// 사진을 찍은 도시는 핀 아래에 굵게, 나라는 갈색으로 자간을 넓게, 다른 도시는 옅게.
class _LabelPainter extends CustomPainter {
  _LabelPainter({
    required this.tc,
    required this.labels,
    required this.lang,
    required this.visited,
    required this.mapWidth,
    required this.viewWidth,
  }) : super(repaint: tc);

  final TransformationController tc;
  final List<MapLabel> labels;
  final String lang;
  final Set<String> visited;
  final double mapWidth;
  final double viewWidth;

  static final _cache = <String, (TextPainter, TextPainter)>{};

  /// 흰 외곽선(뒤)과 글자(앞) 두 장.
  (TextPainter, TextPainter) _text(String s, MapLabel lb, bool on) {
    final kind = lb.pin ? 'p' : (lb.city ? 'c' : (on ? 'v' : 'n'));
    return _cache['$s|$kind'] ??= () {
      final TextStyle style;
      if (lb.pin) {
        style = const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, letterSpacing: -0.2);
      } else if (lb.city) {
        style = const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600);
      } else {
        style = TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: s.runes.first < 0x1100 ? 2.2 : 1.2);
      }
      final Color fill = lb.pin
          ? const Color(0xFF111111)
          : lb.city
              ? const Color(0xFF3A3A3C).withValues(alpha: 0.72)
              : const Color(0xFF6E4423).withValues(alpha: on ? 0.95 : 0.72);
      final halo = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = lb.pin ? 3.5 : 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white.withValues(alpha: lb.pin ? 1 : 0.8);
      TextPainter make(TextStyle st) => TextPainter(
            text: TextSpan(text: s, style: st),
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            maxLines: 2,
          )..layout(maxWidth: 140);
      return (make(style.copyWith(foreground: halo)), make(style.copyWith(color: fill)));
    }();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = tc.value;
    final s = m.getMaxScaleOnAxis();
    // 배율 단계: 세계 전체가 가로에 들어오는 크기가 2, 두 배 확대마다 +1.4. 도시는 한 단계 늦게.
    final zoom = s * mapWidth / viewWidth;
    final level = 2.0 + math.log(zoom) / math.ln2 * 1.4;
    final placed = <Rect>[];
    final dot = Paint()..color = const Color(0xFF3A3A3C).withValues(alpha: 0.6);
    final dotRing = Paint()..color = Colors.white.withValues(alpha: 0.9);
    // 사진 찍은 도시 → 다녀온 나라 → 나라 → 도시 순서로 자리를 잡는다.
    int pr(MapLabel x) => x.pin ? 0 : (!x.city && visited.contains(x.iso)) ? 1 : (x.city ? 3 : 2);
    final ordered = [...labels]..sort((a, b) {
        final c = pr(a).compareTo(pr(b));
        return c != 0 ? c : a.minZoom.compareTo(b.minZoom);
      });
    for (final lb in ordered) {
      final on = !lb.city && visited.contains(lb.iso);
      if (!lb.pin && !on && lb.minZoom + (lb.city ? 1.0 : 0) > level) continue;
      final p = MatrixUtils.transformPoint(m, NaturalEarth.unit(lb.lon, lb.lat) * mapWidth);
      if (p.dx < -60 || p.dy < -30 || p.dx > size.width + 60 || p.dy > size.height + 30) continue;
      var name = lb.name(lang);
      if (name.isEmpty) continue;
      if (!lb.city && lang == 'en') name = name.toUpperCase();
      final (halo, t) = _text(name, lb, on);
      final Offset topLeft;
      if (lb.pin) {
        topLeft = p + Offset(-t.width / 2, 10);
      } else if (lb.city) {
        topLeft = p + Offset(6, -t.height / 2);
      } else {
        topLeft = p - Offset(t.width / 2, t.height / 2);
      }
      final r = (topLeft & t.size).inflate(2);
      if (placed.any((o) => o.overlaps(r))) continue;
      placed.add(r);
      if (lb.city && !lb.pin) {
        canvas.drawCircle(p, 3, dotRing);
        canvas.drawCircle(p, 2, dot);
      }
      halo.paint(canvas, topLeft);
      t.paint(canvas, topLeft);
    }
  }

  @override
  bool shouldRepaint(covariant _LabelPainter old) =>
      old.labels != labels || old.lang != lang || old.visited != visited || old.mapWidth != mapWidth;
}
