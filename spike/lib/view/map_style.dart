import 'dart:convert';

/// 지도 앨범에 쓰는 지도 모양(MapLibre 스타일).
///
/// - 지도 조각은 OpenFreeMap(무료, 상업 사용 가능, API 키 없음)의 OpenStreetMap 데이터.
/// - 도로·건물·가게 표시는 넣지 않고, 파스텔 바다와 크림·연두 땅, 부드러운 국경선만.
/// - 나라·도시 이름은 앱 언어로 옅게, 확대할수록 작은 도시까지.
/// - 사진 핀은 앱 안에서만 그린다(사진 위치는 어디로도 보내지 않는다).
class MapStyle {
  static const tiles = 'https://tiles.openfreemap.org/planet';
  static const glyphs = 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf';

  static const sea = '#A9D9F3';
  static const land = '#F3F0DF';
  static const green = '#DCEFCB';
  static const sand = '#F2EACB';
  static const border = '#C8B79B';
  static const pin = '#0B6BEF';

  /// [lang] 의 이름이 있으면 그걸, 없으면 로마자, 그것도 없으면 현지 이름.
  static List<Object> _name(String lang) => [
        'coalesce',
        ['get', 'name:$lang'],
        ['get', 'name:latin'],
        ['get', 'name'],
      ];

  static Map<String, Object> emptyGeoJson() => {'type': 'FeatureCollection', 'features': <Object>[]};

  /// 사진 핀: 도시마다 하나(라벨은 도시 이름).
  static Map<String, Object> pinsGeoJson(List<MapPinData> pins) => {
        'type': 'FeatureCollection',
        'features': [
          for (final p in pins)
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [p.lon, p.lat],
              },
              'properties': {'label': p.label, 'count': p.count},
            },
        ],
      };

  /// 이동 경로: 사진을 찍은 순서대로 이은 선(설정에서 켰을 때만).
  static Map<String, Object> routeGeoJson(List<MapPinData> ordered) => ordered.length < 2
      ? emptyGeoJson()
      : {
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'LineString',
                'coordinates': [
                  for (final p in ordered) [p.lon, p.lat],
                ],
              },
              'properties': <String, Object>{},
            },
          ],
        };

  static String build({required String lang}) {
    final name = _name(lang);
    final style = {
      'version': 8,
      'name': 'PinPiece',
      'glyphs': glyphs,
      'sources': {
        'omt': {'type': 'vector', 'url': tiles},
        'pins': {'type': 'geojson', 'data': emptyGeoJson()},
        'route': {'type': 'geojson', 'data': emptyGeoJson()},
      },
      'layers': [
        {
          'id': 'bg',
          'type': 'background',
          'paint': {'background-color': land},
        },
        {
          'id': 'green',
          'type': 'fill',
          'source': 'omt',
          'source-layer': 'landcover',
          'filter': [
            'in',
            ['get', 'class'],
            ['literal', ['grass', 'wood', 'farmland', 'wetland']],
          ],
          'paint': {'fill-color': green, 'fill-opacity': 0.8},
        },
        {
          'id': 'sand',
          'type': 'fill',
          'source': 'omt',
          'source-layer': 'landcover',
          'filter': ['==', ['get', 'class'], 'sand'],
          'paint': {'fill-color': sand, 'fill-opacity': 0.9},
        },
        {
          'id': 'ice',
          'type': 'fill',
          'source': 'omt',
          'source-layer': 'landcover',
          'filter': ['==', ['get', 'class'], 'ice'],
          'paint': {'fill-color': '#FFFFFF', 'fill-opacity': 0.9},
        },
        {
          'id': 'park',
          'type': 'fill',
          'source': 'omt',
          'source-layer': 'park',
          'paint': {'fill-color': green, 'fill-opacity': 0.6},
        },
        {
          'id': 'water',
          'type': 'fill',
          'source': 'omt',
          'source-layer': 'water',
          'paint': {'fill-color': sea},
        },
        {
          'id': 'border',
          'type': 'line',
          'source': 'omt',
          'source-layer': 'boundary',
          'filter': [
            'all',
            ['==', ['get', 'admin_level'], 2],
            ['!=', ['get', 'maritime'], 1],
          ],
          'paint': {
            'line-color': border,
            'line-width': ['interpolate', ['linear'], ['zoom'], 1, 0.6, 6, 1.4],
            'line-opacity': 0.8,
          },
        },
        {
          'id': 'route',
          'type': 'line',
          'source': 'route',
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': pin,
            'line-width': 2.2,
            'line-opacity': 0.7,
            'line-dasharray': [2, 1.6],
          },
        },
        {
          'id': 'town',
          'type': 'symbol',
          'source': 'omt',
          'source-layer': 'place',
          'minzoom': 6,
          'filter': ['==', ['get', 'class'], 'town'],
          'layout': {
            'text-field': name,
            'text-font': ['Noto Sans Regular'],
            'text-size': 11,
          },
          'paint': {'text-color': '#8C969C', 'text-halo-color': land, 'text-halo-width': 1.2},
        },
        {
          'id': 'city',
          'type': 'symbol',
          'source': 'omt',
          'source-layer': 'place',
          'minzoom': 3,
          'filter': ['==', ['get', 'class'], 'city'],
          'layout': {
            'text-field': name,
            'text-font': ['Noto Sans Regular'],
            'text-size': ['interpolate', ['linear'], ['zoom'], 3, 10, 8, 13],
          },
          'paint': {'text-color': '#7D8890', 'text-halo-color': land, 'text-halo-width': 1.2},
        },
        {
          'id': 'country',
          'type': 'symbol',
          'source': 'omt',
          'source-layer': 'place',
          'maxzoom': 7,
          'filter': ['==', ['get', 'class'], 'country'],
          'layout': {
            'text-field': name,
            'text-font': ['Noto Sans Bold'],
            'text-size': ['interpolate', ['linear'], ['zoom'], 1, 10, 5, 15],
            'text-letter-spacing': 0.08,
            'text-max-width': 7,
          },
          'paint': {
            'text-color': '#8A6A4F',
            'text-opacity': 0.85,
            'text-halo-color': '#F7F4EA',
            'text-halo-width': 1.2,
          },
        },
        {
          'id': 'pin-dot',
          'type': 'circle',
          'source': 'pins',
          'paint': {
            'circle-color': pin,
            'circle-radius': 7,
            'circle-stroke-color': '#FFFFFF',
            'circle-stroke-width': 2.5,
          },
        },
        {
          'id': 'pin-label',
          'type': 'symbol',
          'source': 'pins',
          'layout': {
            'text-field': ['get', 'label'],
            'text-font': ['Noto Sans Bold'],
            'text-size': 12,
            'text-anchor': 'top',
            'text-offset': [0, 0.9],
            'text-allow-overlap': false,
          },
          'paint': {'text-color': '#111111', 'text-halo-color': '#FFFFFF', 'text-halo-width': 1.6},
        },
      ],
    };
    return jsonEncode(style);
  }
}

class MapPinData {
  const MapPinData(this.lat, this.lon, this.label, {this.count = 1});
  final double lat;
  final double lon;
  final String label;
  final int count;
}
