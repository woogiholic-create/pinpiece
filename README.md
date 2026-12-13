# PinPiece — 1주차 확인용 코드

PinPiece(지도 핀 + 조각): 폰 사진의 GPS로 여행 사진을 나라·방문·도시별로 정리하는 앱.

> 이 코드는 아직 한 번도 빌드하지 않았습니다. 코드를 만든 환경에 Flutter가 없었기 때문입니다.
> 처음 `flutter analyze` 에서 작은 오류가 나올 수 있으니, 오류 메시지를 그대로 보내 주면 고칩니다.
> 도시 DB 변환 스크립트(`tools/`)만 견본 데이터로 테스트를 통과했습니다.

## 들어 있는 것
| 경로 | 내용 |
|---|---|
| `spike/lib/main.dart` | 확인용 화면: 기간 고르기(전체·지난 7일·지난 1달·날짜 구간), 사진 스캔, 방문별 묶음, 표지 고르기, 그때 마음 적기, 복사·이동, 로그 복사 |
| `spike/lib/geo/` | 오프라인 도시 판정(`city_db.dart`), 같은 나라 여러 번 방문 묶기(`visits.dart`) |
| `spike/lib/clues/` | 파일 이름 속 날짜(`filename_date.dart`), GPS 없는 사진 추천(`suggest.dart`) |
| `spike/lib/scan/` | 기간 계산과 판정(`scan_range.dart`) |
| `spike/lib/storage/` | 폴더 이름 규칙, 폴더 샘플(미리보기), 앱 폴더·고른 폴더 정리, 안드로이드 채널 |
| `spike/lib/store/` | 표지·기록 저장(앱 안 SQLite), 여행기록.txt 내용 만들기 |
| `spike/lib/l10n/` | 한국어·영어 문구 |
| `spike/native/` | `flutter create` 후 덮어쓸 안드로이드 코드, 권한·Info.plist 조각 |
| `spike/test/` | 파일명 날짜, 방문 묶기, 폴더 이름·샘플, 추천, 기록 파일, 기간 테스트 |
| `spike/lib/plan/` | 정리 전 검토 화면: 폴더 이름 고치기, 순서·번호, 합치기 |
| `tools/` | GeoNames → 앱용 도시 DB 변환 스크립트, PC용 APK 빌드 스크립트 |
| `.github/workflows/build-apk.yml` | GitHub에서 APK 자동 빌드 (같은 내용이 `github-workflow/` 에도 있음) |
| `docs/week1-device-checklist.md` | 실기기 점검표 |

## 폰에서 테스트하기: GitHub가 APK를 만들어 줌 (PC에 설치할 것 없음)
1. 압축을 풀고, **PinPiece 폴더 안의 내용물**을 개인 저장소 `woogiholic-create/pinpiece` 에 올립니다. 저장소 첫 화면 → **Add file → Upload files** → 폴더 안의 파일과 폴더를 모두 끌어다 놓고 **Commit changes**.
2. 끌어다 놓기로는 이름이 점(.)으로 시작하는 `.github` 폴더가 빠질 수 있습니다. 그래서 설정 파일은 손으로 한 번 만듭니다. **Add file → Create new file** → 파일 이름 칸에 `.github/workflows/build-apk.yml` 을 입력 → 내용 칸에 `github-workflow/build-apk.yml` 파일 내용을 그대로 붙여 넣고 **Commit changes**. (이미 `.github/workflows/build-apk.yml` 이 보이면 건너뜁니다.)
3. 저장소 위쪽 **Actions** 탭을 엽니다. "Build APK"가 돌기 시작하고, 처음에는 도시 DB까지 만들어서 시간이 좀 걸립니다. 안 돌면 왼쪽 **Build APK → Run workflow** 를 누릅니다.
4. 초록 체크가 뜨면 그 실행을 눌러 아래 **Artifacts** 의 `pinpiece-apk` 를 받습니다. 압축을 풀면 `app-debug.apk` 가 있습니다.
5. 폰에서 그 APK를 열어 설치합니다. 처음 한 번 "출처를 알 수 없는 앱 설치"를 허용해야 합니다.
6. 빨간 X가 뜨면 그 실행을 열고 실패한 단계의 마지막 줄들을 복사해 보내 주세요. 고친 파일을 다시 올리면 새 APK가 만들어집니다.

## PC에서 직접 APK 만들기 (명령 한 줄)
1. Flutter(https://docs.flutter.dev/get-started/install)와 Android Studio를 설치하고, Android Studio를 한 번 열어 SDK 설치를 마칩니다. 새 터미널에서 `flutter doctor --android-licenses` 로 라이선스에 동의합니다.
2. https://download.geonames.org/export/dump/ 에서 `cities1000.zip`, `alternateNamesV2.zip`, `countryInfo.txt` 를 받아 한 폴더에 풉니다.
3. 이 폴더(PinPiece)에서 실행합니다.
```
python tools/make_apk.py --geonames C:\geonames     (윈도우)
python3 tools/make_apk.py --geonames ~/geonames      (맥·리눅스)
```
4. 끝나면 `spike/build/app/outputs/flutter-apk/app-debug.apk` 가 생깁니다. 폰으로 옮겨 설치합니다(처음 한 번 "출처를 알 수 없는 앱 설치"를 허용).

중간에 오류가 나면 메시지를 그대로 보내 주세요. 아래는 같은 일을 손으로 하는 순서입니다.

## 내 컴퓨터에서 실행하기

### 1. 준비물
- Flutter stable 최신(3.32 이상 권장): https://docs.flutter.dev/get-started/install
- 안드로이드: Android Studio + USB 디버깅 켠 폰(Android 11 이상)
- 아이폰: Mac + Xcode + 아이폰(iOS 16 이상), Apple ID로 개인 서명 가능
- Python 3 (도시 DB 만들기)

### 2. 도시 DB 만들기 (한 번만)
https://download.geonames.org/export/dump/ 에서 아래 세 파일을 받아 한 폴더(예: `~/geonames`)에 풉니다.
- `cities1000.zip` → `cities1000.txt` (약 10MB)
- `alternateNamesV2.zip` → `alternateNamesV2.txt` (압축 풀면 약 700MB, 변환 때만 필요)
- `countryInfo.txt`

```
cd PinPiece
python3 tools/test_build_city_db.py          # 견본 데이터 테스트
python3 tools/build_city_db.py --dump ~/geonames --out spike/assets/cities.sqlite
```
마지막 줄에 `countries=… cities=… size=…MB` 가 나오면 성공입니다.
GeoNames는 CC BY 4.0이라 출시 앱에는 출처 표기가 필요합니다.

### 3. Flutter 프로젝트 만들기
```
cd spike
flutter create --org dev.pinpiece --project-name spike --platforms android,ios .
```
기존 `lib/`, `test/`, `pubspec.yaml` 은 그대로 둡니다(덮어쓰기를 물으면 아니오).

### 4. 안드로이드 설정
- `native/android/MainActivity.kt` → `android/app/src/main/kotlin/dev/pinpiece/spike/MainActivity.kt` 로 복사(덮어쓰기)
- `native/android/AndroidManifest-additions.xml` 의 `<uses-permission>` 줄을 `android/app/src/main/AndroidManifest.xml` 의 `<manifest>` 바로 아래에 추가
- `android/app/build.gradle(.kts)` 의 `minSdk` 를 29로

### 5. iOS 설정 (Mac)
- `native/ios/Info.plist-additions.xml` 내용을 `ios/Runner/Info.plist` 의 `<dict>` 안에 추가
- `ios/Podfile` 첫 줄 근처 `platform :ios, '14.0'`
- Xcode에서 `ios/Runner.xcworkspace` 를 열고 Signing에서 본인 Apple ID 팀 선택

### 6. 확인하고 실행
```
flutter pub get
flutter gen-l10n
flutter analyze
flutter test
flutter run           # 폰을 연결한 상태
```

### 7. 실기기 점검
`docs/week1-device-checklist.md` 를 따라 확인하고, 앱 오른쪽 위 복사 버튼으로 로그를 복사해 결과와 함께 보내 주세요.

## 폴더 구조와 샘플 보기
- 폴더 규칙 메뉴: **나라 → 날짜**(기본, `여행사진/그리스/26.01`), **날짜_나라**(`여행사진/26.01_그리스`), 그리고 도시까지 나누는 예전 규칙 3가지. 고른 규칙은 기억합니다.
- 달이 바뀌어도 이어진 여행은 한 폴더(`26.02~03`, 해가 바뀌면 `25.12~26.01`). 집에서 찍은 사진 없이 10일 안에 이어지면 같은 여행이고, 중간에 다른 나라를 거쳐도 됩니다.
- 월은 두 자리(`26.01`)라 이름순이 시간순과 같습니다. 같은 나라를 같은 달에 두 번 가면 `26.05.02~05.04`처럼 날짜까지 붙습니다.
- "폴더 샘플 보기"를 누르면 정리될 폴더 트리를 보여 주고, 다시 누르면 닫힙니다. 스캔 전에는 예시 여행으로 보여 줍니다.

## 정리 전에 검토하기
- 스캔 후 "폴더 샘플 보기" 아래 **검토하고 정리하기**를 누르면 만들어질 폴더 목록이 뜹니다. 이 화면에서는 아직 아무것도 바뀌지 않습니다.
- 폴더를 눌러 이름을 고칠 수 있고(원래대로 되돌리기 가능), 고친 이름은 다음에도 기억합니다.
- 오른쪽 손잡이를 끌어 순서를 바꿉니다. "이 순서대로 번호 붙이기"를 켜면 `01_스위스`, `02_그리스`처럼 번호가 붙어 갤러리·파일 앱에서도 그 순서로 보입니다.
- 두 폴더 이름을 같게 바꾸면 한 폴더로 합쳐지고 "합쳐짐"이 표시됩니다.
- 앱 폴더로 복사 / 앱 폴더로 이동 / 고른 폴더로 복사 중 하나를 고르고 **이대로 정리**를 눌러야 실제로 정리됩니다.

## 권한을 한 번만 묻기
- 사진 권한과 위치 정보 권한은 이미 허용돼 있으면 다시 묻지 않습니다.
- 고른 저장 폴더는 기억하고(안드로이드 영구 권한), 다음 실행 때도 다시 고르지 않습니다. 바꾸려면 "저장 폴더 바꾸기".
- 안드로이드 12 이상: "이동할 때 묻지 않기"를 눌러 설정에서 "미디어 관리"를 한 번 켜면, 다른 앱 사진을 옮기거나 휴지통에 넣을 때 확인 창이 뜨지 않습니다. 켜지 않으면 이동할 때마다 시스템 확인 창이 뜹니다(안드로이드 정책).

## 기간으로 골라 정리하기
- 화면 위 기간 메뉴에서 전체 사진, 지난 7일(오늘 포함), 지난 1달(한 달 전 같은 날부터), 날짜 고르기(마지막 날 끝까지 포함) 중 고릅니다.
- 판정은 촬영 시각 기준입니다. 메신저로 받은 사진처럼 파일 이름 날짜가 촬영 시각과 하루 넘게 다르면 파일 이름 날짜를 씁니다.
- 기기 목록에서는 앞뒤 31일을 넓혀 빠르게 거른 뒤, 사진마다 정확히 다시 판정합니다.
- 기간을 좁히면 "집" 나라를 그 기간 사진으로 정하지 않습니다(여행 중 7일만 고르면 여행지가 1등이 되므로). 전체 스캔 때 저장한 나라, 없으면 폰 지역 설정을 씁니다.

## 알려진 제한
- 안드로이드 앱 폴더(Pictures/여행사진)에는 텍스트 파일을 둘 수 없습니다. 미디어 저장소가 사진·영상만 받기 때문입니다. 여행기록.txt는 "고른 폴더"로 정리할 때만 함께 저장합니다.
- 아이폰 사진 앱 앨범에도 파일을 둘 수 없어서, 기록은 앱 안 또는 파일 앱 폴더에만 저장합니다.
- 확인용 앱은 표지와 기록만 앱 DB에 저장하고, 스캔 결과는 매번 다시 계산합니다(2주차에 색인 저장).
- 날짜변경선 근처(피지, 알래스카 서쪽 등) 도시 판정은 아직 처리하지 않았습니다.
