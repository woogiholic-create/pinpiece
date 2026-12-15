import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spike/l10n/gen/app_localizations.dart';
import 'package:spike/storage/folder_rules.dart';
import 'package:spike/storage/organizer.dart';
import 'package:spike/storage/short_names.dart';

void main() {
  tearDown(folderShortNames.clear);

  test('긴 이름 알아보기(한글은 두 칸)', () {
    expect(isLongName('United States of America'), isTrue);
    expect(isLongName('United States'), isTrue);
    expect(isLongName('Switzerland'), isFalse);
    expect(isLongName('보스니아 헤르체고비나'), isTrue);
    expect(isLongName('대한민국'), isFalse);
    expect(nameWidth('일본'), 4);
  });

  test('줄인 이름 후보', () {
    expect(suggestShort('United States of America').first, 'USA');
    expect(suggestShort('united state of america').first, 'USA');
    expect(suggestShort('United States').first, 'USA');
    expect(suggestShort('United Kingdom').first, 'UK');
    expect(suggestShort('United Arab Emirates').first, 'UAE');
    expect(suggestShort('Bosnia and Herzegovina').first, 'Bosnia');
    expect(suggestShort('Ho Chi Minh City').first, 'HCMC');
    expect(suggestShort('Rio de Janeiro'), containsAll(['RJ', 'Rio']));
    expect(suggestShort('남아프리카 공화국').first, '남아공');
    expect(suggestShort('중앙아프리카 공화국'), contains('중앙아프리카'));
    expect(suggestShort('Japan'), isEmpty); // 짧으면 묻지 않음
    expect(suggestShort('Liechtenstein'), isEmpty); // 줄일 만한 게 없으면 묻지 않음
    for (final n in ['United States of America', 'Rio de Janeiro', 'Saint Pierre and Miquelon']) {
      expect(suggestShort(n).length, lessThanOrEqualTo(3));
      expect(suggestShort(n), isNot(contains(n)));
    }
  });

  test('고른 줄인 이름이 폴더 이름에 쓰인다', () {
    List<String> seg() => folderSegments(
        pattern: FolderStyle.dateCountry.pattern,
        countryCode: 'US',
        country: 'United States',
        city: 'San Francisco',
        visitStart: DateTime(2026, 12, 1),
        citySub: true);
    expect(seg(), ['26.12_United States', 'San Francisco']);
    folderShortNames['United States'] = 'USA';
    folderShortNames['San Francisco'] = 'SF';
    expect(seg(), ['26.12_USA', 'SF']);
    folderShortNames['United States'] = 'United States'; // 그대로 쓰기
    expect(seg().first, '26.12_United States');
  });

  test('SAF 트리 주소를 갤러리 경로로', () {
    expect(treeRel('content://com.android.externalstorage.documents/tree/primary%3APictures%2F%EB%82%B4%EC%97%AC%ED%96%89'),
        'Pictures/내여행/');
    expect(treeRel('content://com.android.externalstorage.documents/tree/1234-5678%3ADCIM'), isNull);
    expect(treeRel(null), isNull);
  });

  testWidgets('긴 이름 창: 줄이기 / 그대로 / 직접 입력', (t) async {
    String? got = 'none';
    await t.pumpWidget(MaterialApp(
      locale: const Locale('ko'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => got = await showShortNameDialog(c, 'United States of America', suggestShort('United States of America')),
          child: const Text('go'),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('short-name-dialog')), findsOneWidget);
    expect(find.text('이름이 길어요'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('short-name-USA')));
    await t.pumpAndSettle();
    expect(got, 'USA');

    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('short-name-keep')));
    await t.pumpAndSettle();
    expect(got, 'United States of America');

    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('short-name-type')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '미국');
    await t.tap(find.text('OK').evaluate().isEmpty ? find.byType(FilledButton) : find.text('OK'));
    await t.pumpAndSettle();
    expect(got, '미국');
  });
}
