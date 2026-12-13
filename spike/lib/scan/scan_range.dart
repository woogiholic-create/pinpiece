/// 스캔할 기간. 폴더(앨범)와 함께 "언제 찍은 사진만 정리할지"를 고른다.
enum PeriodPreset { all, last7Days, lastMonth, custom }

/// [from] 이상 [to] 이하(둘 다 포함). null이면 그쪽은 제한 없음.
class ScanPeriod {
  const ScanPeriod(this.preset, {this.from, this.to});

  final PeriodPreset preset;
  final DateTime? from;
  final DateTime? to;

  bool get isAll => from == null && to == null;

  /// 지금 시각 [now]를 기준으로 기간을 정한다.
  /// - 지난 7일: 오늘을 포함한 7일(6일 전 0시부터 지금까지)
  /// - 지난 1달: 한 달 전 같은 날 0시부터 지금까지. 3월 31일이면 2월 마지막 날부터.
  /// - 날짜 고르기: 시작일 0시부터 마지막 날 23:59:59.999까지
  static ScanPeriod resolve(
    PeriodPreset preset, {
    required DateTime now,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    switch (preset) {
      case PeriodPreset.all:
        return const ScanPeriod(PeriodPreset.all);
      case PeriodPreset.last7Days:
        final today = _day(now);
        return ScanPeriod(preset, from: today.subtract(const Duration(days: 6)), to: now);
      case PeriodPreset.lastMonth:
        return ScanPeriod(preset, from: _monthBefore(now), to: now);
      case PeriodPreset.custom:
        if (customStart == null || customEnd == null) {
          throw ArgumentError('날짜 고르기에는 시작일과 마지막 날이 필요해요');
        }
        var a = _day(customStart), b = _day(customEnd);
        if (b.isBefore(a)) {
          final t = a;
          a = b;
          b = t;
        }
        return ScanPeriod(preset, from: a, to: _endOfDay(b));
    }
  }

  /// 사진 한 장이 기간 안에 드는지. 촬영 시각을 먼저 쓰고,
  /// 촬영 시각이 없거나 믿기 어려우면(메신저로 받은 사진 등) 파일 이름 날짜를 쓴다.
  bool contains(DateTime takenAt, {DateTime? nameDate}) {
    final t = effectiveDate(takenAt, nameDate: nameDate);
    if (from != null && t.isBefore(from!)) return false;
    if (to != null && t.isAfter(to!)) return false;
    return true;
  }

  /// 기기 사진 목록에서 먼저 넓게 거를 때 쓰는 범위.
  /// 받은 날짜와 파일 이름 날짜가 다른 사진을 놓치지 않도록 앞뒤로 [slack]만큼 넓힌다.
  ScanPeriod widened({Duration slack = const Duration(days: 31)}) => ScanPeriod(
        preset,
        from: from?.subtract(slack),
        to: to?.add(slack),
      );

  static DateTime effectiveDate(DateTime takenAt, {DateTime? nameDate}) {
    if (nameDate != null && takenAt.difference(nameDate).inHours.abs() > 24) return nameDate;
    return takenAt;
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

  static DateTime _monthBefore(DateTime now) {
    final y = now.month == 1 ? now.year - 1 : now.year;
    final m = now.month == 1 ? 12 : now.month - 1;
    final lastDay = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, now.day > lastDay ? lastDay : now.day);
  }
}
