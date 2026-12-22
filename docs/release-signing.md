# 출시 서명 (Google Play)

PinPiece 는 **Play 앱 서명**을 씁니다. Google 이 앱 서명 키를 보관하고, 우리는 **업로드 키**로 서명한 AAB 를 올립니다.
업로드 키를 잃어버려도 Play Console 에서 새 업로드 키로 바꿀 수 있지만, 며칠 걸리고 그동안 업데이트를 못 올립니다.

## 1. 업로드 키 만들기 (한 번, 본인 PC 에서)

JDK 의 `keytool` 이 필요합니다(Android Studio 를 깔았다면 들어 있어요).

윈도우 PowerShell:
```
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v -keystore pinpiece-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
```
맥:
```
keytool -genkeypair -v -keystore pinpiece-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
```
비밀번호 두 개(키 저장소, 키)와 이름·조직(웰링에셋 등)을 묻습니다. 키 저장소 비밀번호와 키 비밀번호는 같게 해도 됩니다.

**보관:** `pinpiece-upload.jks` 파일과 비밀번호를 두 곳 이상(예: 비밀번호 관리자 + 오프라인 USB)에 둡니다. 저장소·메일·채팅에는 올리지 않습니다.

## 2. GitHub Secrets 에 넣기

키 파일을 base64 글로 바꿉니다.

윈도우 PowerShell:
```
[Convert]::ToBase64String([IO.File]::ReadAllBytes("pinpiece-upload.jks")) | Set-Clipboard
```
맥:
```
base64 -i pinpiece-upload.jks | pbcopy
```

github.com/woogiholic-create/pinpiece → Settings → Secrets and variables → Actions → New repository secret 에서 4개를 만듭니다.

| 이름 | 값 |
|---|---|
| `PINPIECE_UPLOAD_KEYSTORE_BASE64` | 위에서 복사한 base64 글 |
| `PINPIECE_UPLOAD_STORE_PASSWORD` | 키 저장소 비밀번호 |
| `PINPIECE_UPLOAD_KEY_ALIAS` | `upload` |
| `PINPIECE_UPLOAD_KEY_PASSWORD` | 키 비밀번호 |

## 3. 출시 빌드 만들기

Actions → **출시 빌드(AAB)** → Run workflow. 끝나면 실행 화면 아래 Artifacts 에서 `pinpiece-release-…-upload` 를 받습니다.
- `.aab`: Play Console 에 올리는 파일
- `.apk`: 같은 코드의 release 빌드(폰에서 DEBUG 표시·개발자 메뉴가 없는지 확인용)
- Summary 에 패키지 이름, 버전, targetSdk, AD_ID 권한 여부, 서명 인증서 SHA-256 이 나옵니다.

Secrets 가 없으면 테스트 키로 서명하고 이름에 `-test` 가 붙습니다. 그 AAB 는 올리지 않습니다.

## 4. Play Console 에서

앱을 처음 만들 때 Play 앱 서명이 기본으로 켜집니다. 첫 AAB 를 올리면 그 AAB 의 서명이 업로드 키로 등록됩니다.
Summary 의 SHA-256 과 Play Console → 앱 무결성 → 앱 서명의 '업로드 키 인증서' SHA-256 이 같은지 확인합니다.
