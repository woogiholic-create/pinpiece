import 'city_db.dart' show haversineKm;

/// 정기 노선이 있는 공항 한 곳(앱에 들어 있는 오프라인 표에서 읽는다).
class Airport {
  const Airport(this.iata, this.lat, this.lon, {this.large = false});
  final String iata;
  final double lat;
  final double lon;
  final bool large;

  /// 터미널·주기장까지 들어가도록 큰 공항은 5km, 중간 공항은 3km.
  double get radiusKm => large ? 5 : 3;
}

/// 공항 근처에서 찍은 사진인가. 위치는 폰 안에서만 비교하고 어디로도 보내지 않는다.
class AirportIndex {
  AirportIndex(List<Airport> airports) {
    for (final a in airports) {
      (_cells[_key(a.lat, a.lon)] ??= []).add(a);
    }
  }

  static final empty = AirportIndex(const []);

  // 위도·경도 0.1도 칸. 반경이 5km라 이웃 칸까지만 보면 된다.
  final Map<int, List<Airport>> _cells = {};
  static int _key(double lat, double lon) => (lat * 10).floor() * 10000 + (lon * 10).floor();

  bool get isEmpty => _cells.isEmpty;

  Airport? near(double lat, double lon) {
    if (_cells.isEmpty) return null;
    final la = (lat * 10).floor(), lo = (lon * 10).floor();
    Airport? best;
    var bestKm = double.infinity;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        for (final a in _cells[(la + dy) * 10000 + lo + dx] ?? const <Airport>[]) {
          final km = haversineKm(lat, lon, a.lat, a.lon);
          if (km <= a.radiusKm && km < bestKm) {
            best = a;
            bestKm = km;
          }
        }
      }
    }
    return best;
  }
}
