import 'package:flutter_test/flutter_test.dart';
import 'package:spike/store/organize_journal.dart';

JournalEntry mv(String key, String from, String to) =>
    JournalEntry(key: key, kind: JournalKind.move, fromRel: from, toRel: to);
JournalEntry cp(String key, String from, String to, String copyKey, {bool created = true}) =>
    JournalEntry(key: key, kind: JournalKind.copy, fromRel: from, toRel: to, copyKey: copyKey, created: created);

OrganizeJournal journal(List<JournalEntry> e) => OrganizeJournal(id: 'j1', at: DateTime(2026, 12, 20, 9), entries: e);

void main() {
  const cam = 'DCIM/Camera/';
  const jp = 'Pictures/여행사진/일본/';

  test('기록은 JSON으로 저장했다 그대로 읽힌다', () {
    final j = journal([mv('1', cam, jp), cp('2', cam, jp, '90')]);
    final back = OrganizeJournal.fromJson(j.toJson());
    expect(back.id, 'j1');
    expect(back.at, DateTime(2026, 12, 20, 9));
    expect(back.entries.length, 2);
    expect(back.entries[1].copyKey, '90');
    expect(back.entries[1].kind, JournalKind.copy);
    expect(back.moved, 1);
    expect(back.copied, 1);
  });

  test('기록 목록은 최근 10개만 남기고 새 것이 앞에 온다', () {
    var list = <OrganizeJournal>[];
    for (var i = 0; i < 12; i++) {
      list = keepRecent(list, OrganizeJournal(id: 'j$i', at: DateTime(2026, 1, 1 + i), entries: [mv('$i', cam, jp)]));
    }
    expect(list.length, 10);
    expect(list.first.id, 'j11');
    expect(list.last.id, 'j2');
  });

  test('빈 기록은 남기지 않는다', () {
    expect(keepRecent([], journal([])), isEmpty);
  });

  test('partial move: 확인 창 거절로 일부만 옮겨졌으면 옮겨진 것만 되돌린다', () {
    final plan = planUndo(journal([mv('1', cam, jp), mv('2', cam, jp)]), {
      jp: {'1'},
      cam: {'2'},
    });
    expect(plan.moveBack, {cam: ['1']});
    expect(plan.skipped, 1);
  });

  test('moved elsewhere is skipped: 정리 뒤 다른 폴더로 옮긴 사진은 건드리지 않는다', () {
    final plan = planUndo(journal([mv('1', cam, jp)]), {jp: {}, cam: {}});
    expect(plan.moveBack, isEmpty);
    expect(plan.skipped, 1);
    expect(plan.isEmpty, isTrue);
  });

  test('cannot return to Download: 안드로이드가 사진을 둘 수 없는 원래 폴더(Download 등)로는 되돌리지 않는다', () {
    const dl = 'Download/';
    final plan = planUndo(journal([mv('1', dl, jp), mv('v2', 'Movies/', jp), mv('3', 'Movies/', jp), mv('4', cam, jp)]), {
      jp: {'1', 'v2', '3', '4'},
    });
    expect(plan.moveBack, {'Movies/': ['v2'], cam: ['4']});
    expect(plan.cantReturn, 2);
    expect(canReturnTo('5', 'Pictures/KakaoTalk/'), isTrue);
    expect(canReturnTo('5', 'pictures/x/'), isTrue);
    expect(canReturnTo('v5', 'Download/Quick Share/'), isFalse);
  });

  test('복사본은 원본이 남아 있을 때만 휴지통으로', () {
    final plan = planUndo(journal([cp('1', cam, jp, '90')]), {
      jp: {'90'},
      cam: {'1'},
    });
    expect(plan.trash, ['90']);
  });

  test('only copy is kept: 원본이 없어졌으면 복사본을 남긴다', () {
    final plan = planUndo(journal([cp('1', cam, jp, '90')]), {
      jp: {'90'},
      cam: {},
    });
    expect(plan.trash, isEmpty);
    expect(plan.keptOnlyCopy, 1);
  });

  test('existing copy not trashed: 이번에 만들지 않은(이미 있던) 사본은 지우지 않는다', () {
    final plan = planUndo(journal([cp('1', cam, jp, '90', created: false)]), {
      jp: {'90'},
      cam: {'1'},
    });
    expect(plan.trash, isEmpty);
    expect(plan.skipped, 0);
  });

  test('되돌릴 폴더 목록: 확인해야 할 폴더를 모두 모은다', () {
    final j = journal([mv('1', cam, jp), cp('2', 'Pictures/KakaoTalk/', jp, '91')]);
    expect(j.foldersToCheck(), {cam, jp, 'Pictures/KakaoTalk/'});
  });

  test('되돌린 기록은 undone으로 표시된다', () {
    final list = markUndone([journal([mv('1', cam, jp)])], 'j1');
    expect(list.single.undone, isTrue);
    expect(OrganizeJournal.fromJson(list.single.toJson()).undone, isTrue);
  });

  test('기록기: 원래 폴더를 모르는 항목은 남기지 않는다', () {
    final r = JournalRecorder();
    r.moved([('1', cam), ('2', null)], jp);
    r.copied('3', null, jp, '93', created: true);
    r.copied('4', cam, jp, null, created: true);
    final j = r.finish(DateTime(2026, 12, 20));
    expect(j.entries.map((e) => e.key), ['1']);
  });

  test('폴더 이름 바꾸기 되돌리기: 새 이름 폴더가 있고 옛 이름이 비어 있을 때만 옛 이름으로', () {
    const old = 'SdCardBackUp/세부여행/';
    const now = 'SdCardBackUp/18.10_필리핀_세부/';
    JournalEntry rn(String from, String to) => JournalEntry(key: '', kind: JournalKind.rename, fromRel: from, toRel: to);
    var plan = planUndo(journal([rn(old, now)]), {now: {'1', 'v2'}, old: {}});
    expect(plan.renames, {now: '세부여행'});
    expect(plan.isEmpty, isFalse);
    plan = planUndo(journal([rn(old, now)]), {now: {'1'}, old: {'9'}});
    expect(plan.renames, isEmpty);
    expect(plan.skipped, 1);
    plan = planUndo(journal([rn(old, now)]), {now: {}, old: {}});
    expect(plan.renames, isEmpty);
    expect(plan.skipped, 1);
    final j = journal([rn(old, now)]);
    expect(OrganizeJournal.fromJson(j.toJson()).renamed, 1);
    expect(j.foldersToCheck(), {old, now});
  });

  test('기록기: 이름 바꾼 폴더를 남긴다', () {
    final r = JournalRecorder();
    r.renamed('Pictures/일본여행', 'Pictures/24.10_일본');
    final j = r.finish(DateTime(2026, 12, 20));
    expect(j.entries.single.kind, JournalKind.rename);
    expect(j.entries.single.fromRel, 'Pictures/일본여행/');
    expect(j.renamed, 1);
  });
}
