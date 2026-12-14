import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../ui/palette.dart';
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
  });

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
    if (_sig(old.pins) != _sig(widget.pins) || _sig(old.route) != _sig(widget.route)) _pushData();
  }

  static String _sig(List<MapPinData> l) => l.map((p) => '${p.lat},${p.lon},${p.label}').join('|');

  Future<void> _pushData() async {
    final c = _c;
    if (c == null || !_ready) return;
    try {
      await c.setGeoJsonSource('pins', MapStyle.pinsGeoJson(widget.pins));
      await c.setGeoJsonSource('route', MapStyle.routeGeoJson(widget.route));
    } catch (_) {}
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
    await _pushData();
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
    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(children: [
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xFFA9D9F3),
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
              _MapButton(icon: Icons.add, onTap: () => _go(CameraUpdate.zoomIn(), ms: 300)),
              const SizedBox(height: 8),
              _MapButton(icon: Icons.remove, onTap: () => _go(CameraUpdate.zoomOut(), ms: 300)),
              const SizedBox(height: 8),
              _MapButton(icon: Icons.explore_outlined, onTap: home),
            ]),
          ),
          if (_offline && widget.offlineText.isNotEmpty)
            Positioned(
              left: 12,
              right: 64,
              top: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text(widget.offlineText,
                      style: const TextStyle(color: Color(0xFF39424E), fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 2,
        shadowColor: Colors.black26,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 40, height: 40, child: Icon(icon, size: 22, color: Pin.navy)),
        ),
      );
}
