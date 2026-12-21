import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spike/ui/palette.dart';

void main() {
  test('스타일: 저장한 값으로 고르고, 모르면 종이 우표', () {
    expect(lookById('clean').flat, isTrue);
    expect(lookById('paper').flat, isFalse);
    expect(lookById('???').id, 'paper');
  });

  test('색: 무채색·선명한 파랑, 사진색은 저장한 색으로', () {
    expect(skinById('mono').id, 'mono');
    expect(skinById('system').id, 'system');
    final s = skinFromSetting('photo', 'ff2a7fd4');
    expect(s.id, 'photo');
    // 버튼 색은 너무 옅거나 진하지 않게, 진한 글자색은 더 어둡게, 바탕은 옅게.
    final main = HSLColor.fromColor(s.main), deep = HSLColor.fromColor(s.deep), soft = HSLColor.fromColor(s.soft);
    expect(main.lightness, closeTo(0.55, 0.02));
    expect(deep.lightness, lessThan(main.lightness));
    expect(soft.lightness, greaterThan(0.85));
    // 사진색을 못 읽으면 기본색
    expect(skinFromSetting('photo', null).id, 'purple');
  });

  test('기본 색은 앱 아이콘의 보라', () {
    expect(skins.first.id, 'purple');
    expect(skinById(null).id, 'purple');
    expect(skinById('pink').id, 'pink');
    expect(skinNotifier.value.id, 'purple');
  });

  test('스타일을 바꾸면 Pin 색도 바뀐다', () {
    lookNotifier.value = lookById('clean');
    expect(Pin.card, const Color(0xFFFFFFFF));
    lookNotifier.value = lookById('paper');
    expect(Pin.card, const Color(0xFFF8F0E3));
  });
}
