# PinPiece — 1주차 확인용 코드

PinPiece(지도 핀 + 조각): 폰 사진의 GPS로 여행 사진을 나라·방문·도시별로 정리하는 앱.

> GitHub Actions 에서 안드로이드 debug APK 빌드가 통과했습니다(2026-12-13). 실기기 동작은 아직 확인 전이고, iOS 는 빌드해 보지 않았습니다.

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

## 폰에서 테스트하기
- 저장소: `woogiholic-create/pinpiece` (개인 계정, 비공개)
- main 에 올리면 GitHub Actions 가 APK를 만들어 **Releases → "PinPiece 테스트 빌드"** 에 `pinpiece-debug.apk` 로 올립니다. 폰 브라우저에서 GitHub에 로그인한 채 그 파일을 눌러 받고 설치합니다(처음 한 번 "출처를 알 수 없는 앱 설치" 허용).
- 빌드가 실패하면 Actions 탭에서 실패한 단계의 마지막 줄들을 확인합니다.
- 압축 파일로 받아 새 저장소에 올릴 때는 `.github` 폴더가 빠지지 않게 **Add file → Create new file** 로 `.github/workflows/build-apk.yml` 을 만들고 `github-workflow/build-apk.yml` 내용을 붙여 넣습니다.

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
- 폴더 규칙 메뉴: **나라 → 날짜**(기본)와 **날짜_나라** 두 가지. 고른 규칙은 기억합니다.
- 폴더 깊이 메뉴: **나라까지만**(기본) 또는 **나라 안에 도시**.

  | | 나라까지만 | 나라 안에 도시 |
  |---|---|---|
  | 나라 → 날짜 | `여행사진/그리스/26.01_그리스` | `여행사진/그리스/26.01_그리스_아테네` |
  | 날짜_나라 | `여행사진/26.01_그리스` | `여행사진/26.01_그리스/26.01_그리스_아테네` |

- 안드로이드 갤러리 앱은 폴더를 계층 없이 맨 끝 폴더 이름만으로 나열합니다. 그래서 맨 끝 폴더 이름에 날짜·나라(도시 모드면 도시까지)를 모두 넣어, 갤러리에서도 `26.01_그리스_아테네`처럼 바로 알아보게 했습니다.
- 폴더 이름 언어 메뉴: **앱 언어 따라가기**(기본), 한국어, English, 日本語, 中文. 앱 화면은 한국어로 두고 폴더 이름만 영어로 만들 수 있습니다(`Travel Photos/Greece/26.01_Greece`). 맨 위 폴더 이름도 함께 바뀝니다. 스캔한 뒤에 바꾸면 다시 스캔하지 않고 이름만 새 언어로 찾습니다.
- 언어를 바꾸기 전에 정리해 둔 폴더는 그대로 남습니다(옮기거나 이름을 바꾸지 않음).
- 달이 바뀌어도 이어진 여행은 한 폴더(`26.02~03`, 해가 바뀌면 `25.12~26.01`). 집에서 찍은 사진 없이 10일 안에 이어지면 같은 여행이고, 중간에 다른 나라를 거쳐도 됩니다.
- 월은 두 자리(`26.01`)라 이름순이 시간순과 같습니다. 같은 나라를 같은 달에 두 번 가면 `26.05.02~05.04`처럼 날짜까지 붙습니다.
- "폴더 샘플 보기"를 누르면 정리될 폴더 트리를 보여 주고, 다시 누르면 닫힙니다. 스캔 전에는 예시 여행으로 보여 줍니다.

## 사진 고르기 (앨범·기간)
- 전체 사진을 한꺼번에 훑는 "사진 스캔" 버튼은 없앴습니다. 첫 화면의 "어떤 사진을 정리할까요?"에서 고릅니다.
- **앨범:** 갤러리 앱처럼 앨범마다 표지 사진과 사진 수를 보여 주고, 여러 개를 고를 수 있습니다. 사진 하나하나를 다 띄우지 않습니다. 아무것도 고르지 않으면 "모든 사진".
- **기간:** 지난 7일, 지난 1달(기본), 날짜 고르기(달력), 전체. 앨범이나 기간을 바꾸면 바로 그 사진만 불러옵니다. 고른 앨범과 기간은 기억합니다.

## 여행 모드
- 위쪽 가방 아이콘에서 여행 기간, 폴더 이름(기본 `여행 26.12`), 모으는 방법(앱 폴더로 복사·이동, 고른 폴더로 복사)을 정합니다.
- 앱을 열거나 앱으로 돌아올 때마다 그 기간에 찍은 새 사진만 `여행사진/<폴더 이름>`(또는 고른 폴더 안)에 모읍니다. 이미 모은 사진은 다시 모으지 않습니다. "지금 모으기"로 바로 모을 수도 있습니다.
- 아직 앱이 꺼져 있을 때는 모으지 않습니다(안드로이드 백그라운드 작업은 다음 단계).

## 여행 지도
- 나라·도시·사진 수, 다녀온 나라마다 다른 파스텔 색, 둥근 카드, 흰 테두리 핀. 아래 나라 목록을 누르면 그 나라로 확대합니다. 다크 모드에서도 색이 맞춰집니다.

## 정리 전에 검토하기
- 스캔 후 "폴더 샘플 보기" 아래 **검토하고 정리하기**를 누르면 만들어질 폴더 목록이 뜹니다. 이 화면에서는 아직 아무것도 바뀌지 않습니다.
- 폴더를 눌러 이름을 고칠 수 있고(원래대로 되돌리기 가능), 고친 이름은 다음에도 기억합니다.
- 오른쪽 손잡이를 끌어 순서를 바꿉니다. "이 순서대로 번호 붙이기"를 켜면 `01_스위스`, `02_그리스`처럼 번호가 붙어 갤러리·파일 앱에서도 그 순서로 보입니다.
- 두 폴더 이름을 같게 바꾸면 한 폴더로 합쳐지고 "합쳐짐"이 표시됩니다.
- 앱 폴더로 복사 / 앱 폴더로 이동 / 고른 폴더로 복사 중 하나를 고르고 **이대로 정리**를 눌러야 실제로 정리됩니다.

## 정리하기 버튼과 여행 지도
- 화면 맨 아래 **정리하기** 버튼이 늘 있습니다. 누르면 검토 화면이 열리고, 거기서 **이대로 정리**를 눌러야 실제로 정리됩니다.
- 정리할 여행이 없으면 이유를 보여 줍니다(이 기간 사진 없음, 위치 없음, 모두 집 나라 사진 등). 집 나라 사진만 있으면 **국내 사진도 정리하기**를 켜면 됩니다(3일 안으로 이어진 사진끼리 묶음).
- 사진 접근이 "일부만 허용"이면 보이는 사진만 정리되므로, 안내 버튼으로 설정에서 "모두 허용"을 고릅니다.
- 위쪽 지구 아이콘은 **여행 지도**입니다. 사진 찍은 곳에 점이 찍히고, 다녀온 나라는 색이 칠해지며, 두 손가락으로 확대합니다. 인터넷 없이 Natural Earth 경계선(퍼블릭 도메인)을 그리며, 이 파일은 빌드할 때 받습니다.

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
