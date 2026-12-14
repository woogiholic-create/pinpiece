import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../geo/city_db.dart';
import '../l10n/gen/app_localizations.dart';
import '../storage/folder_rules.dart';
import '../ui/palette.dart';
import '../view/map_style.dart';

/// 지도에서 고른 곳.
class PinnedPlace {
  const PinnedPlace(this.lat, this.lon, this.place);
  final double lat;
  final double lon;
  final Place place;
}

/// 위치 없는 사진을 어디서 찍었는지 지도에 핀을 꽂아 고르는 화면.
/// 누른 곳의 나라·도시는 기기 안 도시 목록으로 찾는다(위치를 어디로도 보내지 않는다).
class PinPlacePage extends StatefulWidget {
  const PinPlacePage({super.key, required this.lang, required this.lookup, this.center, this.title = ''});
  final String lang;
  final Future<Place?> Function(double lat, double lon) lookup;

  /// 처음 보여 줄 곳(짐작한 여행). 없으면 세계 지도.
  final LatLng? center;

  /// 무엇의 장소를 고르는지(예: "12.20 사진 12장").
  final String title;

  @override
  State<PinPlacePage> createState() => _PinPlacePageState();
}

class _PinPlacePageState extends State<PinPlacePage> {
  MapLibreMapController? _c;
  bool _ready = false;
  late final String _style = MapStyle.build(lang: widget.lang);
  PinnedPlace? _picked;
  bool _looking = false;
  bool _noCity = false;

  Future<void> _tap(LatLng at) async {
    setState(() {
      _looking = true;
      _noCity = false;
    });
    final p = await widget.lookup(at.latitude, at.longitude);
    if (!mounted) return;
    setState(() {
      _looking = false;
      _picked = p == null ? null : PinnedPlace(at.latitude, at.longitude, p);
      _noCity = p == null;
    });
    await _show();
  }

  Future<void> _show() async {
    final c = _c, p = _picked;
    if (c == null || !_ready) return;
    try {
      await c.setGeoJsonSource(
          'pins',
          MapStyle.pinsGeoJson([
            if (p != null) MapPinData(p.lat, p.lon, p.place.cityName),
          ]));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = _picked;
    return Scaffold(
      appBar: AppBar(title: Text(l.pinTitle)),
      body: Column(children: [
        Expanded(
          child: ColoredBox(
            color: const Color(0xFFB5D8DC),
            child: MapLibreMap(
              styleString: _style,
              initialCameraPosition: CameraPosition(
                target: widget.center ?? const LatLng(25, 20),
                zoom: widget.center == null ? 0.8 : 4.5,
              ),
              onMapCreated: (c) => _c = c,
              onStyleLoadedCallback: () {
                _ready = true;
                _show();
              },
              onMapClick: (_, at) => _tap(at),
              rotateGesturesEnabled: false,
              tiltGesturesEnabled: false,
              compassEnabled: false,
              logoEnabled: false,
              attributionButtonPosition: AttributionButtonPosition.bottomRight,
              minMaxZoomPreference: const MinMaxZoomPreference(0, 14),
            ),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Pin.paper, border: Border(top: BorderSide(color: Pin.line))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (widget.title.isNotEmpty)
                  Text(widget.title, style: const TextStyle(color: Pin.sub, fontSize: 12.5)),
                const SizedBox(height: 4),
                Text(
                  _looking
                      ? l.pinLooking
                      : p != null
                          ? '${flagEmoji(p.place.countryCode)} ${p.place.countryName} · ${p.place.cityName}'
                          : _noCity
                              ? l.pinNoCity
                              : l.pinHint,
                  style: TextStyle(
                    fontWeight: p != null ? FontWeight.w800 : FontWeight.w600,
                    fontSize: p != null ? 17 : 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 10),
                PinButton(
                  icon: Icons.check_rounded,
                  label: l.pinUse,
                  onPressed: p == null ? null : () => Navigator.pop(context, p),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
