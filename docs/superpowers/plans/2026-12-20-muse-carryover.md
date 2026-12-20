# 뮤즈 작업·검토 결과 반영 계획 (travel-photo-app / PinPiece)

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. 체크박스(`- [ ]`)로 진행을 표시한다.

**Goal:** 뮤즈 앱(woogiholic-create/pinpiece-app, 0.5.35까지)에서 정한 기능·고친 점과 검토(#8~#46)에서 나온 항목 중 이 앱 구조에 해당하는 것을 이 앱(woogiholic-create/pinpiece, spike/)에 넣는다.

**Architecture:** 두 앱은 코드가 따로다(뮤즈 앱은 main.dart 1.2만 줄, EXIF 직접 읽기, 복사 후 원본 삭제. 이 앱은 photo_manager + MediaStore 경로 바꾸기로 이동). 그래서 코드를 옮기지 않고 결정과 규칙을 옮긴다. 새 규칙은 순수 Dart 파일에 두고 단위 테스트로 고정한 뒤 화면·안드로이드 코드에 잇는다.

**Tech Stack:** Flutter 3.50 / Dart 3.14, photo_manager, sqflite, Kotlin(MainActivity), GitHub Actions(빌드·단위 테스트·E2E).

**Spec:** 뮤즈 저장소 docs/review/*.md, *-muse-reply.md, 이슈 #8~#46, 이 채널 검토 스레드 기록.

## 두 앱 비교 (무엇을 옮기나)

| 뮤즈 앱에서 정한 것 (이슈) | 이 앱 상태 | 이번에 |
|---|---|---|
| 개발자 메뉴 릴리스에서 숨김 (#45 D-1) | 항상 보임 | 옮김 (Task 1) |
| 여행 모드 저장값이 릴리스에서도 적용 (#46 E-1) | 같은 문제 | 고침 (Task 1) |
| 문의용 로그 복사 때 경로·파일명·좌표 가리기 (#45) | 그대로 복사 | 옮김 (Task 1) |
| 자동 백업 끄기 (#44 L-2) | allowBackup 기본값(켜짐) | 옮김 (Task 2) |
| 개인정보처리방침 (#38 S-1, #45 D-2, #46 E-2) | 없음 | 문서 + 주소 있을 때만 설정에 표시 (Task 3) |
| 다시 정리할 때 같은 사진 중복 복사 막기 (0.5.18 중복 방지) | 복사할 때마다 "(1)" 사본 생김 | 옮김 (Task 4) |
| 정리 기록과 되돌리기 (#40~#43, U-1~U-3, N-1) | 없음 | 옮김 (Task 5) |
| 정리 중 화면 켜 두기 (#37 K-2) | 없음 | 옮김 (Task 6) |
| 먼 국내 여행(제주·오키나와 등) 정리 (#33, #35) | 국내는 전부 넣기/전부 빼기뿐 | 옮김 (Task 7) |
| 국경·섬 판정 (#18, #28) | GeoNames cities1000 가장 가까운 마을(촘촘함) | 이미 나음, 그대로 |
| 공항 사진 출국·귀국 붙이기 (#27) | 있음(OurAirports) | 그대로 |
| 큰 묶음 동의 나누기 (#37 K-4) | 400장씩, 창 안 뜨면 반으로 | 그대로 |
| 앨범 3000장 상한 (#37 K-1) | 상한 없음 | 해당 없음 |
| 새 기기 지도 도시 정밀도 (#45 D-3) | 지도는 스캔할 때마다 GPS로 다시 만듦 | 해당 없음 |
| 무료 2,000장 한도·결제·Block Store (#10, #20, #45) | 없음 | 이번엔 안 함: 무료/유료 정책을 이 앱에 넣을지 Lian 결정 필요 |
| 폴더 이름 바꾸기 되돌리기 | 해당 기능은 이 앱에만 있음 | 이번엔 안 함(기록만 대상: 이동·복사) |
| 다크 모드·글자 크기·TalkBack (#39) | 일부 | 출시 후 |

## Global Constraints
- 문구는 lib/l10n/app_ko.arb, app_en.arb 둘 다에 넣는다(하드코딩 한국어 금지, #30·#32).
- 사진 위치(좌표)는 기록·로그에 남기지 않는다.
- 되돌리기는 원본이 없어질 수 있는 동작을 하지 않는다: 원본이 남아 있을 때만 복사본을 휴지통으로, 이동은 지금 그 폴더에 있는 것만 되돌린다.
- 기존 단위 테스트 104개는 계속 통과해야 한다.

## Review Focus
1. 일부만 옮겨진 정리(확인 창 거절로 중간에 멈춤)를 되돌릴 때: 실제로 옮겨진 것만 돌아가야 한다 → Task 5 테스트 `partial move`.
2. 정리 뒤 사용자가 사진을 다른 폴더로 옮긴 경우: 되돌리기가 그 사진을 건드리지 않아야 한다 → Task 5 `moved elsewhere is skipped`.
3. 원본을 지운 뒤 복사본 되돌리기: 하나뿐인 사본을 휴지통에 넣지 않아야 한다 → Task 5 `only copy is kept`.
4. 같은 폴더로 두 번 정리: 두 번째는 새 사본을 만들지 않고, 되돌리기는 먼저 있던 사본을 지우지 않는다 → Task 4·5 `existing copy not trashed`.
5. 제주에 사는 사람: 제주 일상 사진이 여행이 되면 안 된다 → Task 7 `residence-like region is not a trip`.

---

### Task 1: 릴리스 빌드에서 개발자 메뉴·여행 모드 숨김, 로그 가리기
**Files:** Create `spike/lib/app_flags.dart`, Test `spike/test/app_flags_test.dart`, Modify `spike/lib/main.dart`
**Produces:** `const bool kDevMenuEnabled` (= !kReleaseMode || bool.fromEnvironment('PINPIECE_DEV')), `bool devMenuVisible({required bool releaseMode, required bool devFlag})`, `bool travelModeVisible({required bool devMenuEnabled, required bool savedEnabled})`, `String sanitizeLogForSharing(String log)` (content:// → [uri], /storage|/data|/sdcard… 경로 → [path], 사진·동영상 파일명 → [file], 소수 4자리 이상 좌표쌍 → [coord]).
- [ ] 테스트: 릴리스+플래그 없음 → 숨김, 디버그 → 보임, 릴리스+플래그 → 보임 / 저장값 켜짐이어도 메뉴 없으면 여행 모드 꺼짐 / 로그 4종 가리기.
- [ ] 구현 후 main.dart: 설정의 개발자 메뉴 ExpansionTile은 kDevMenuEnabled일 때만, `_devTrip = travelModeVisible(...)`, 로그 복사는 sanitize 후.
- [ ] `flutter test` 통과, 커밋.

### Task 2: 자동 백업 끄기
**Files:** Modify `tools/make_apk.py` (`patch_backup(manifest: str) -> str`: `<application`에 `android:allowBackup="false" android:fullBackupContent="false"` 넣기, 이미 있으면 값 바꿈), Test `tools/test_make_apk.py`.
- [ ] 테스트: 속성 없음 → 넣음 / allowBackup="true" → "false" / 두 번 적용해도 한 번만.
- [ ] make_apk.py 매니페스트 패치 단계에서 호출, 커밋.

### Task 3: 개인정보처리방침
**Files:** Create `docs/privacy-policy.md`(한국어·영어: 기기 안에서만 처리, 계정 없음, 지도 조각 요청은 OpenFreeMap으로 나감, 사진·위치는 전송 안 함, 삭제 방법, 문의처 자리), Modify `app_flags.dart` (`const kPrivacyPolicyUrl = ''`), main.dart 설정(주소가 비어 있지 않을 때만 항목), arb `privacyPolicy`.
- [ ] 테스트: `privacyPolicyVisible('')` false, `privacyPolicyVisible('https://…')` true. 커밋.

### Task 4: 같은 폴더로 다시 정리할 때 중복 복사 막기
**Files:** Modify `spike/native/android/MainActivity.kt` (copyToAppFolder: 대상 RELATIVE_PATH에 같은 DISPLAY_NAME·SIZE가 있으면 복사하지 않고 `"exists:" + uri` 반환), Create `spike/lib/storage/copy_result.dart` (`class CopyResult {final String? uri; final bool created;}`, `CopyResult parseCopyResult(String? raw)`, `String? mediaKeyFromUri(String uri)` → images/media/12 → "12", video/media/12 → "v12"), Test `spike/test/copy_result_test.dart`, Modify `organizer.dart` (copyToAppFolder/copyToRel이 parse 결과 사용).
- [ ] 테스트: null→실패, "content://…/images/media/5"→created, "exists:…"→created false, 동영상 키 "v12". 커밋.

### Task 5: 정리 기록과 되돌리기
**Files:** Create `spike/lib/store/organize_journal.dart`, Test `spike/test/organize_journal_test.dart`, Modify `organizer.dart`, `plan_page.dart`, `trip_mode.dart`, `main.dart`(설정 > 정리 되돌리기), arb.
**Produces:**
- `enum JournalKind { move, copy }`, `class JournalEntry { String key; JournalKind kind; String fromRel; String toRel; String? copyKey; bool created; }`
- `class OrganizeJournal { String id; DateTime at; List<JournalEntry> entries; bool undone; Map toJson(); factory fromJson }`
- `class JournalStore { JournalStore(AppStore); Future<List<OrganizeJournal>> load(); Future<void> save(OrganizeJournal); Future<void> markUndone(String id) }` — 설정 키 `organize_journals`, 최근 10개만.
- `class UndoPlan { Map<String, List<String>> moveBack; List<String> trash; int skipped; int keptOnlyCopy; }`
- `UndoPlan planUndo(OrganizeJournal j, Map<String, Set<String>> folderKeys)` — folderKeys = 폴더(rel) → 지금 그 폴더에 있는 키. move: key가 toRel에 있으면 fromRel로(없으면 skipped). copy: created이고 copyKey가 toRel에 있고 원본 key가 fromRel에 있을 때만 trash, 원본이 없으면 keptOnlyCopy, created=false면 건드리지 않음.
- Organizer: `JournalRecorder? recorder` — 이동은 성공한 묶음의 (key, 원래 relativePath, 새 rel)을, 복사는 (key, 원래 rel, 새 rel, copyKey, created)를 기록. 원래 경로를 모르면(iOS·고른 폴더 복사) 기록하지 않음.
- [ ] 테스트: 직렬화 왕복, 10개 넘으면 오래된 것 버림, `partial move`, `moved elsewhere is skipped`, `only copy is kept`, `existing copy not trashed`, 되돌리면 undone.
- [ ] 화면: 설정 "정리 되돌리기" → 최근 기록(날짜, 옮긴 n·복사 n) → 확인 창(되돌릴 수·건너뛸 수, 복사본은 휴지통으로 간다는 안내) → moveGroups + trash → 결과. 커밋.

### Task 6: 정리 중 화면 켜 두기
**Files:** MainActivity.kt `"keepScreenOn"`(FLAG_KEEP_SCREEN_ON 켜고 끄기), storage_channel.dart `AndroidStorage.keepScreenOn(bool)`, plan_page.dart `_run`·trip 정리 앞뒤(try/finally). 네이티브라 단위 테스트 없음, E2E에서 정리 통과로 확인. 커밋.

### Task 7: 먼 국내 여행
**Files:** Modify `spike/lib/geo/visits.dart`, `main.dart`(PhotoPoint에 lat/lng 넣기, 설정 스위치 `far_domestic` 기본 켬), arb. Test `spike/test/far_domestic_test.dart`.
**Produces:** `PhotoPoint`에 `double? lat, lng`. `({double lat, double lng})? inferHomeBase(List<PhotoPoint> photos, String home)` (집 나라 사진 중 촬영일 수가 가장 많은 도시, 8일 이상 또는 90일 이상이면 그 도시 사진 GPS 중앙값). `Set<String> farDomesticIds(List<PhotoPoint> photos, String home, {double km = 300})` — 기준 좌표가 있으면 300km 넘는 사진, 없으면 먼 지역 상자(제주, 하와이, 알래스카, 오키나와·사키시마, 홋카이도) 안이고 그 도시 촬영일 21일 이하·기간 45일 이하. 한 도시 30일 이상·90일 이상이면 두 번째 거주지로 보고 제외. `groupVisits(..., double? farDomesticKm)` — includeHome이 꺼져 있을 때 먼 국내 사진만으로 국내 방문을 만들어 더한다(공항 사진으로 붙은 사진은 뺌).
- [ ] 테스트: 서울 기준 제주 3일 → 여행 1개 / 서울→강릉(약 160km) → 없음 / 앨범이 제주 여행뿐(기준 없음) → 여행 / 제주 거주(40일·120일) → 없음 / includeHome 켜면 결과 그대로 / 해외 여행 결과는 안 바뀜.
- [ ] 커밋.

### 마무리
- [ ] `flutter analyze`, `flutter test` 전체, main에 푸시 → Build APK 실행 확인, 원하면 E2E.
- [ ] README 변경 사항, 프로젝트 폴더 사본(/mnt/project-files/travel-photo-app) 갱신.
