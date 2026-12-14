import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'map_style.dart';

/// 사진 핀이 꽂힌 지도. 손가락으로 끌고 벌려 움직이고, 코드로 애니메이션 이동도 한다.
/// 지도 조각만 인터넷에서 받고, 사진 위치는 이 기기 안에서만 그린다.
class PinMap extends StatefulWidget {
  const PinMap({
    super.key,
    required this.pins,
    required this.lang,
    this.route = const [],
    this.offlineText = '',
    this.height = 320,
    this.thumb,
  });

  /// 사진 id → 작은 사진(바이트). 있으면 도시마다 사진 말풍선을 띄운다.
  final Future<Uint8List?> Function(String id)? thumb;

  /// 도시마다 하나씩.
  final List<MapPinData> pins;

  /// 이동 경로(설정에서 켰을 때만, 비어 있으면 안 그린다).
  final List<MapPinData> route;
  final String lang;
  final String offlineText;
  final double height;

  @override
  State<PinMap> createState() => PinMapState();
}

class PinMapState extends State<PinMap> {
  MapLibreMapController? _c;
  bool _ready = false;
  bool _offline = false;
  late String _style = MapStyle.build(lang: widget.lang);
  CameraUpdate? _pending;
  final _images = <String>{}; // 지도에 올린 사진 말풍선
  bool _loadingImages = false;

  @override
  void initState() {
    super.initState();
    _checkOnline();
  }

  /// 지도 조각 서버에 닿는지만 본다(사진 정보는 보내지 않는다).
  Future<void> _checkOnline() async {
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client.headUrl(Uri.parse(MapStyle.tiles)).timeout(const Duration(seconds: 8));
      final res = await req.close().timeout(const Duration(seconds: 8));
      client.close(force: true);
      if (mounted) setState(() => _offline = res.statusCode >= 500);
    } catch (_) {
      if (mounted) setState(() => _offline = true);
    }
  }

  @override
  void didUpdateWidget(PinMap old) {
    super.didUpdateWidget(old);
    if (old.lang != widget.lang) _style = MapStyle.build(lang: widget.lang);
    if (_sig(old.pins) != _sig(widget.pins) || _sig(old.route) != _sig(widget.route)) {
      _pushData();
      _loadImages();
    }
  }

  static String _sig(List<MapPinData> l) => l.map((p) => '${p.lat},${p.lon},${p.label}').join('|');

  Future<void> _pushData() async {
    final c = _c;
    if (c == null || !_ready) return;
    try {
      await c.setGeoJsonSource('pins', MapStyle.pinsGeoJson(widget.pins, images: _images));
      await c.setGeoJsonSource('route', MapStyle.routeGeoJson(widget.route));
    } catch (_) {}
  }

  /// 도시 대표 사진을 하얀 테두리 말풍선 그림으로 만들어 지도에 올린다(많아도 40개까지).
  Future<void> _loadImages() async {
    final c = _c, f = widget.thumb;
    if (c == null || !_ready || f == null || _loadingImages) return;
    _loadingImages = true;
    var added = false;
    try {
      for (final p in widget.pins.take(40)) {
        final id = p.imageId, name = p.imageName;
        if (id == null || name == null || _images.contains(name)) continue;
        final raw = await f(id);
        if (raw == null || !mounted) continue;
        final png = await _callout(raw);
        if (png == null || !mounted) continue;
        try {
          await c.addImage(name, png);
          _images.add(name);
          added = true;
        } catch (_) {}
      }
    } finally {
      _loadingImages = false;
    }
    if (added && mounted) await _pushData();
  }

  /// 사진 → 톱니 테두리 크림색 우표 + 아래 꼬리 말풍선 PNG(휴대폰 안에서만 그린다).
  static Future<Uint8List?> _callout(Uint8List raw) async {
    try {
      final codec = await ui.instantiateImageCodec(raw, targetWidth: 200);
      final photo = (await codec.getNextFrame()).image;
      const w = 210.0, box = 180.0, tail = 22.0, m = 15.0, hole = 6.0;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      final stamp = Path()..addRect(const Rect.fromLTWH(m, m, box, box));
      final holes = Path();
      const n = 9;
      for (var i = 0; i <= n; i++) {
        final t = m + box * i / n;
        holes
          ..addOval(Rect.fromCircle(center: Offset(t, m), radius: hole))
          ..addOval(Rect.fromCircle(center: Offset(t, m + box), radius: hole))
          ..addOval(Rect.fromCircle(center: Offset(m, t), radius: hole))
          ..addOval(Rect.fromCircle(center: Offset(m + box, t), radius: hole));
      }
      final tailPath = Path()
        ..moveTo(w / 2 - 15, m + box - 4)
        ..lineTo(w / 2, m + box + tail)
        ..lineTo(w / 2 + 15, m + box - 4)
        ..close();
      final path = Path.combine(
          PathOperation.union, Path.combine(PathOperation.difference, stamp, holes), tailPath);
      canvas.drawPath(path.shift(const Offset(0, 4)),
          Paint()
            ..color = const Color(0x55785532)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawPath(path, Paint()..color = const Color(0xFFFCF7EE));
      canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0xFFD5C0A0)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
      final inner = RRect.fromRectAndRadius(const Rect.fromLTWH(m + 16, m + 16, box - 32, box - 32), const Radius.circular(6));
      canvas.save();
      canvas.clipRRect(inner);
      final pw = photo.width.toDouble(), ph = photo.height.toDouble();
      final s = math.min(pw, ph);
      canvas.drawImageRect(photo, Rect.fromLTWH((pw - s) / 2, (ph - s) / 2, s, s), inner.outerRect,
          Paint()..filterQuality = FilterQuality.medium);
      canvas.restore();
      final img = await rec.endRecording().toImage(w.toInt(), (m + box + tail + m).toInt());
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<void> _go(CameraUpdate u, {int ms = 900}) async {
    final c = _c;
    if (c == null || !_ready) {
      _pending = u;
      return;
    }
    try {
      await c.animateCamera(u, duration: Duration(milliseconds: ms));
    } catch (_) {}
  }

  /// 한 곳으로 날아가기.
  Future<void> flyTo(double lat, double lon, {double zoom = 7}) =>
      _go(CameraUpdate.newLatLngZoom(LatLng(lat, lon), zoom));

  /// 여러 곳이 다 보이게.
  Future<void> fit(List<MapPinData> pins, {double maxZoom = 9}) {
    if (pins.isEmpty) return _go(CameraUpdate.newLatLngZoom(const LatLng(25, 20), 0.6));
    if (pins.length == 1) return flyTo(pins.first.lat, pins.first.lon, zoom: math.min(maxZoom, 8));
    var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
    for (final p in pins) {
      s = math.min(s, p.lat);
      n = math.max(n, p.lat);
      w = math.min(w, p.lon);
      e = math.max(e, p.lon);
    }
    // 너무 가까우면 한 점처럼
    if ((n - s).abs() < 0.05 && (e - w).abs() < 0.05) return flyTo((n + s) / 2, (e + w) / 2, zoom: maxZoom);
    return _go(CameraUpdate.newLatLngBounds(
      LatLngBounds(southwest: LatLng(s, w), northeast: LatLng(n, e)),
      left: 48,
      top: 56,
      right: 56,
      bottom: 48,
    ));
  }

  Future<void> home() => fit(widget.pins);

  Future<void> _onStyle() async {
    _ready = true;
    _images.clear(); // 새 스타일에는 그림이 없다
    await _pushData();
    _loadImages();
    final p = _pending;
    _pending = null;
    if (p != null) {
      await _go(p);
    } else {
      await home();
    }
  }

  @override
  Widget build(BuildContext context) {
    // 크림색 액자 안의 지도
    return Container(
      height: widget.height,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F0E3),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFDCC9AC)),
        boxShadow: const [BoxShadow(color: Color(0x1F785532), blurRadius: 10, offset: Offset(0, 4))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(children: [
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xFFB5D8DC),
              child: MapLibreMap(
                styleString: _style,
                initialCameraPosition: const CameraPosition(target: LatLng(25, 20), zoom: 0.6),
                onMapCreated: (c) => _c = c,
                onStyleLoadedCallback: _onStyle,
                // 스크롤 화면 안에서도 끌기·벌리기가 지도에 바로 가도록
                gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                  Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
                },
                rotateGesturesEnabled: false,
                tiltGesturesEnabled: false,
                compassEnabled: false,
                logoEnabled: false,
                attributionButtonPosition: AttributionButtonPosition.bottomRight,
                minMaxZoomPreference: const MinMaxZoomPreference(0, 16),
              ),
            ),
          ),
          Positioned(
            right: 10,
            top: 10,
            child: Column(children: [
              // 크림색 세로 알약: + / −
              Material(
                color: const Color(0xFFF8F0E3),
                shape: const StadiumBorder(side: BorderSide(color: Color(0xFFD5C0A0))),
                elevation: 2,
                shadowColor: const Color(0x55785532),
                clipBehavior: Clip.antiAlias,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  _MapButton(icon: Icons.add, onTap: () => _go(CameraUpdate.zoomIn(), ms: 300)),
                  Container(width: 22, height: 1, color: const Color(0xFFDCC9AC)),
                  _MapButton(icon: Icons.remove, onTap: () => _go(CameraUpdate.zoomOut(), ms: 300)),
                ]),
              ),
              const SizedBox(height: 12),
              // 나침반: 누르면 모든 핀이 보이게
              Material(
                color: const Color(0xFFF8F0E3),
                shape: const CircleBorder(side: BorderSide(color: Color(0xFFD5C0A0))),
                elevation: 2,
                shadowColor: const Color(0x55785532),
                clipBehavior: Clip.antiAlias,
                child: _MapButton(icon: Icons.explore_outlined, color: const Color(0xFF6B4A35), onTap: home),
              ),
            ]),
          ),
          if (_offline && widget.offlineText.isNotEmpty)
            Positioned(
              left: 12,
              right: 64,
              top: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(color: const Color(0xEBFBF6EE), borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text(widget.offlineText,
                      style: const TextStyle(color: Color(0xFF3F3129), fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          // 지도 출처(아래 왼쪽)
          const Positioned(
            left: 8,
            bottom: 6,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0xCCFBF6EE), borderRadius: BorderRadius.all(Radius.circular(8))),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text('OpenFreeMap · © OpenMapTiles · © OpenStreetMap',
                      style: TextStyle(color: Color(0xFF6E5B4B), fontSize: 9.5)),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.onTap, this.color = const Color(0xFF3F3129)});
  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 24, color: color)),
      );
}
