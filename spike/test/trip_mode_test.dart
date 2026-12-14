import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:spike/plan/plan_page.dart' show PlanAction;
import 'package:spike/trip/trip_mode.dart';

void main() {
  test('여행 모드 저장·불러오기', () {
    final t = TripPlan(
      name: '도쿄 여행',
      start: DateTime(2026, 12, 20),
      end: DateTime(2026, 12, 24),
      action: PlanAction.moveToApp,
    );
    final back = TripPlan.fromJson(jsonEncode(t.toJson()))!;
    expect(back.name, t.name);
    expect(back.action, PlanAction.moveToApp);
    expect(back.to, DateTime(2026, 12, 24, 23, 59, 59, 999));
    expect(TripPlan.fromJson(''), isNull);
  });

  test('여행 시작 전·중·후', () {
    final t = TripPlan(name: 'x', start: DateTime(2026, 12, 20), end: DateTime(2026, 12, 24));
    expect(t.started(DateTime(2026, 12, 19, 23)), isFalse);
    expect(t.started(DateTime(2026, 12, 20, 0, 1)), isTrue);
    expect(t.over(DateTime(2026, 12, 24, 22)), isFalse);
    expect(t.over(DateTime(2026, 12, 25, 0, 1)), isTrue);
    expect(TripPlan.defaultName(DateTime(2026, 12, 20), '여행'), '여행 26.12');
  });
}
