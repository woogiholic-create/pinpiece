import 'package:flutter_test/flutter_test.dart';
import 'package:spike/scan/scan_range.dart';

void main() {
  final now = DateTime(2026, 12, 13, 15, 30);

  test('지난 7일은 오늘 포함 7일', () {
    final p = ScanPeriod.resolve(PeriodPreset.last7Days, now: now);
    expect(p.from, DateTime(2026, 12, 7));
    expect(p.contains(DateTime(2026, 12, 7, 0, 1)), isTrue);
    expect(p.contains(DateTime(2026, 12, 6, 23, 59)), isFalse);
  });

  test('지난 1달은 한 달 전 같은 날부터, 3월 31일은 2월 마지막 날부터', () {
    expect(ScanPeriod.resolve(PeriodPreset.lastMonth, now: now).from, DateTime(2026, 11, 13));
    expect(ScanPeriod.resolve(PeriodPreset.lastMonth, now: DateTime(2027, 3, 31)).from, DateTime(2027, 2, 28));
    expect(ScanPeriod.resolve(PeriodPreset.lastMonth, now: DateTime(2027, 1, 10)).from, DateTime(2026, 12, 10));
  });

  test('날짜 고르기는 마지막 날 끝까지 포함하고, 거꾸로 골라도 된다', () {
    final p = ScanPeriod.resolve(PeriodPreset.custom,
        now: now, customStart: DateTime(2026, 12, 6), customEnd: DateTime(2026, 11, 26));
    expect(p.from, DateTime(2026, 11, 26));
    expect(p.contains(DateTime(2026, 12, 6, 23, 0)), isTrue);
    expect(p.contains(DateTime(2026, 12, 7, 0, 0)), isFalse);
  });

  test('받은 날짜가 기간 밖이어도 파일 이름 날짜가 안이면 포함', () {
    final p = ScanPeriod.resolve(PeriodPreset.custom,
        now: now, customStart: DateTime(2026, 11, 26), customEnd: DateTime(2026, 12, 6));
    expect(p.contains(DateTime(2026, 12, 10), nameDate: DateTime(2026, 12, 1)), isTrue);
    expect(p.contains(DateTime(2026, 12, 1), nameDate: DateTime(2026, 12, 10)), isFalse);
  });

  test('전체는 제한 없음', () {
    expect(ScanPeriod.resolve(PeriodPreset.all, now: now).isAll, isTrue);
  });
}
