#!/usr/bin/env python3
"""PinPiece 확인용 앱을 안드로이드 APK로 한 번에 만든다.

필요한 것: Flutter(최신 stable), Android Studio(안드로이드 SDK 포함), Python 3.
사용법 (PinPiece 폴더에서):
    python tools/make_apk.py --geonames C:\\geonames      # 윈도우
    python3 tools/make_apk.py --geonames ~/geonames       # 맥·리눅스
--geonames 폴더에는 cities1000.txt, alternateNamesV2.txt, countryInfo.txt 가 있어야 한다.
도시 DB(spike/assets/cities.sqlite)를 이미 만들었다면 --geonames 는 빼도 된다.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPIKE = os.path.join(ROOT, "spike")
WIN = os.name == "nt"


def run(cmd, cwd=SPIKE):
    print("\n$ " + " ".join(cmd), flush=True)
    r = subprocess.run(cmd, cwd=cwd, shell=WIN)
    if r.returncode != 0:
        sys.exit(f"\n실패: {' '.join(cmd)}\n위 오류 메시지를 그대로 보내 주세요.")


def patch_manifest():
    path = os.path.join(SPIKE, "android", "app", "src", "main", "AndroidManifest.xml")
    s = open(path, encoding="utf-8").read()
    b = patch_backup(s)
    if b != s:
        open(path, "w", encoding="utf-8").write(b)
        s = b
    if "ACCESS_MEDIA_LOCATION" in s and "android.permission.INTERNET" in s:
        return
    if "ACCESS_MEDIA_LOCATION" in s:
        s = re.sub(r"(<manifest[^>]*>)", lambda m: m.group(1) + '\n    <uses-permission android:name="android.permission.INTERNET" />', s, count=1)
        open(path, "w", encoding="utf-8").write(s)
        return
    add = open(os.path.join(SPIKE, "native", "android", "AndroidManifest-additions.xml"), encoding="utf-8").read()
    perms = "\n".join("    " + l.strip() for l in add.splitlines() if l.strip().startswith("<uses-permission"))
    s = re.sub(r"(<manifest[^>]*>)", lambda m: m.group(1) + "\n" + perms, s, count=1)
    open(path, "w", encoding="utf-8").write(s)
    print("권한 추가: AndroidManifest.xml")


def patch_backup(s):
    """자동 백업(구글 드라이브·기기 이전)을 끈다(뮤즈 #44 L-2). 정리 기록·메모는 이 기기에서만 쓴다.
    새 기기에서 옛 정리 기록이 살아나면 없는 사진을 되돌리려 할 수 있어서다."""
    for attr in ("allowBackup", "fullBackupContent"):
        if re.search(r'android:%s="[^"]*"' % attr, s):
            s = re.sub(r'android:%s="[^"]*"' % attr, 'android:%s="false"' % attr, s)
        else:
            s = re.sub(r"<application\b", '<application android:%s="false"' % attr, s, count=1)
    return s


WORLD_URL = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_110m_admin_0_countries.geojson"
PLACES_URL = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_110m_populated_places.geojson"


def _short(name, lang):
    """지도에 쓸 짧은 도시 이름: 서울특별시 → 서울, 東京都 → 東京."""
    name = (name or "").strip()
    if not name:
        return ""
    for suf in {"ko": ["특별시", "광역시", "직할시", "시"], "ja": ["特別市", "都", "市"], "zh": ["特别市", "市"]}.get(lang, []):
        if name.endswith(suf) and len(name) > len(suf) + 1:
            return name[: -len(suf)]
    if lang == "ko" and name == "도쿄도":
        return "도쿄"
    return name


def make_places(out):
    """지도 위에 옅게 쓸 주요 도시(Natural Earth, 퍼블릭 도메인). 필요한 값만 남겨 작게 저장한다."""
    with urllib.request.urlopen(PLACES_URL) as r:
        j = json.load(r)
    rows = []
    for f in j["features"]:
        p = f["properties"]
        lon, lat = f["geometry"]["coordinates"][:2]
        names = {lang: _short(p.get("NAME_" + lang.upper()) or "", lang) for lang in ("ko", "en", "ja", "zh")}
        names["en"] = names["en"] or p.get("NAME", "")
        rows.append({"lon": round(lon, 3), "lat": round(lat, 3), "z": p.get("MIN_ZOOM", 5), "iso": p.get("ISO_A2", ""), **names})
    rows.sort(key=lambda r: r["z"])
    with open(out, "w", encoding="utf-8") as fp:
        json.dump(rows, fp, ensure_ascii=False, separators=(",", ":"))


FONT_WEIGHTS = {"Regular": 400, "SemiBold": 600, "Bold": 700, "ExtraBold": 800}
FONT_URLS = [
    "https://cdn.jsdelivr.net/npm/pretendard@1.3.9/dist/public/static/Pretendard-{w}.otf",
    "https://unpkg.com/pretendard@1.3.9/dist/public/static/Pretendard-{w}.otf",
]
FONT_ZIP = "https://github.com/orioncactus/pretendard/releases/download/v1.3.9/Pretendard-1.3.9.zip"


def get_fonts():
    """Pretendard(SIL OFL 1.1) 를 받아 spike/fonts 에 두고 pubspec 에 등록한다. 못 받으면 기본 글꼴."""
    d = os.path.join(SPIKE, "fonts")
    os.makedirs(d, exist_ok=True)
    ok = []
    for w in FONT_WEIGHTS:
        out = os.path.join(d, f"Pretendard-{w}.otf")
        if os.path.exists(out) and os.path.getsize(out) > 10000:
            ok.append(w)
            continue
        for u in FONT_URLS:
            try:
                urllib.request.urlretrieve(u.format(w=w), out)
                if os.path.getsize(out) > 10000:
                    ok.append(w)
                    break
            except Exception:  # noqa: BLE001
                pass
    if len(ok) < len(FONT_WEIGHTS):
        try:
            import io
            import zipfile
            with urllib.request.urlopen(FONT_ZIP) as r:
                z = zipfile.ZipFile(io.BytesIO(r.read()))
            for w in FONT_WEIGHTS:
                name = next((n for n in z.namelist() if n.endswith(f"public/static/Pretendard-{w}.otf")), None)
                if name and w not in ok:
                    open(os.path.join(d, f"Pretendard-{w}.otf"), "wb").write(z.read(name))
                    ok.append(w)
        except Exception as e:  # noqa: BLE001
            print(f"Pretendard 압축을 받지 못했어요({e}).")
    pub = os.path.join(SPIKE, "pubspec.yaml")
    s = open(pub, encoding="utf-8").read()
    if not ok:
        print("Pretendard 를 받지 못했어요. 기본 글꼴로 만들어요.")
        return
    if "family: Pretendard" not in s:
        block = "  fonts:\n    - family: Pretendard\n      fonts:\n" + "".join(
            f"        - asset: fonts/Pretendard-{w}.otf\n          weight: {FONT_WEIGHTS[w]}\n" for w in FONT_WEIGHTS if w in ok)
        s = s.rstrip() + "\n" + block
        open(pub, "w", encoding="utf-8").write(s)
    print(f"Pretendard 글꼴: {', '.join(ok)}")


SERIF_URLS = [
    "https://cdn.jsdelivr.net/gh/google/fonts@main/ofl/dmserifdisplay/DMSerifDisplay-Regular.ttf",
    "https://raw.githubusercontent.com/google/fonts/main/ofl/dmserifdisplay/DMSerifDisplay-Regular.ttf",
    "https://cdn.jsdelivr.net/fontsource/fonts/dm-serif-display@latest/latin-400-normal.ttf",
]


def get_serif():
    """머리글 'PinPiece' 글씨에 쓰는 세리프 글꼴(DM Serif Display, SIL OFL 1.1)을 PinSerif 로 등록.
    못 받으면 등록하지 않고, 앱은 기본 글꼴로 글씨를 쓴다."""
    d = os.path.join(SPIKE, "fonts")
    os.makedirs(d, exist_ok=True)
    out = os.path.join(d, "PinSerif-Regular.ttf")
    if not (os.path.exists(out) and os.path.getsize(out) > 10000):
        for u in SERIF_URLS:
            try:
                urllib.request.urlretrieve(u, out)
                if os.path.getsize(out) > 10000:
                    break
            except Exception:  # noqa: BLE001
                pass
    if not (os.path.exists(out) and os.path.getsize(out) > 10000):
        print("세리프 글꼴을 받지 못했어요. 로고 글씨는 기본 글꼴로 써요.")
        return
    pub = os.path.join(SPIKE, "pubspec.yaml")
    s = open(pub, encoding="utf-8").read()
    if "family: PinSerif" not in s:
        if "\n  fonts:\n" not in s:
            s = s.rstrip() + "\n  fonts:\n"
        s = s.rstrip() + "\n    - family: PinSerif\n      fonts:\n        - asset: fonts/PinSerif-Regular.ttf\n"
        open(pub, "w", encoding="utf-8").write(s)
    print("세리프 글꼴: PinSerif(DM Serif Display)")


def copy_icons():
    """tools/make_icons_from_art.py 로 만든 런처 아이콘을 넣고, 앱 이름을 PinPiece 로."""
    src = os.path.join(SPIKE, "native", "android", "res")
    dst = os.path.join(SPIKE, "android", "app", "src", "main", "res")
    if os.path.isdir(src):
        shutil.copytree(src, dst, dirs_exist_ok=True)
        print("런처 아이콘: PinPiece 보라색 퍼즐 핀")
    path = os.path.join(SPIKE, "android", "app", "src", "main", "AndroidManifest.xml")
    s = open(path, encoding="utf-8").read()
    s2 = re.sub(r'android:label="[^"]*"', 'android:label="PinPiece"', s, count=1)
    if 'android:roundIcon' not in s2:
        s2 = s2.replace('android:icon="@mipmap/ic_launcher"', 'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"', 1)
    if s2 != s:
        open(path, "w", encoding="utf-8").write(s2)


def patch_signing():
    """매 빌드 같은 테스트 키로 서명한다(키가 바뀌면 폰에서 '업데이트'로 설치가 안 된다).
    키: spike/native/android/pinpiece-test.keystore (테스트 전용. 스토어 출시 키는 따로 만들어 저장소 밖에 둔다)."""
    ks = os.path.join(SPIKE, "native", "android", "pinpiece-test.keystore")
    if not os.path.exists(ks):
        return
    ks_path = ks.replace("\\", "/")
    for name in ("build.gradle.kts", "build.gradle"):
        path = os.path.join(SPIKE, "android", "app", name)
        if not os.path.exists(path):
            continue
        s = open(path, encoding="utf-8").read()
        if "pinpiece-test.keystore" in s:
            return
        if name.endswith("kts"):
            block = (
                '    signingConfigs {\n'
                '        getByName("debug") {\n'
                f'            storeFile = file("{ks_path}")\n'
                '            storePassword = "android"\n'
                '            keyAlias = "androiddebugkey"\n'
                '            keyPassword = "android"\n'
                '        }\n'
                '    }\n'
            )
        else:
            block = (
                '    signingConfigs {\n'
                '        debug {\n'
                f"            storeFile file('{ks_path}')\n"
                "            storePassword 'android'\n"
                "            keyAlias 'androiddebugkey'\n"
                "            keyPassword 'android'\n"
                '        }\n'
                '    }\n'
            )
        s2 = re.sub(r"(\nandroid\s*\{\n)", lambda m: m.group(1) + block, s, count=1)
        if s2 == s:
            sys.exit("android/app/build.gradle 에 서명 설정을 넣지 못했어요.")
        open(path, "w", encoding="utf-8").write(s2)
        print(f"서명: 고정 테스트 키 ({name})")
        return


APP_ID = "app.travels.pinpiece"


def patch_app_id():
    """플레이 스토어 패키지 이름(applicationId). 코드 안 패키지(dev.pinpiece.spike)는 그대로 둔다.
    한 번 스토어에 올리면 바꿀 수 없다. 예전 테스트 앱(dev.pinpiece.spike)과는 다른 앱으로 깔린다."""
    for name in ("build.gradle.kts", "build.gradle"):
        path = os.path.join(SPIKE, "android", "app", name)
        if not os.path.exists(path):
            continue
        s = open(path, encoding="utf-8").read()
        s2 = re.sub(r'applicationId\s*=?\s*"[^"]*"', f'applicationId = "{APP_ID}"' if name.endswith("kts") else f'applicationId "{APP_ID}"', s, count=1)
        if s2 == s and APP_ID not in s:
            sys.exit("android/app/build.gradle 에서 applicationId 를 찾지 못했어요.")
        if s2 != s:
            open(path, "w", encoding="utf-8").write(s2)
            print(f"패키지 이름: {APP_ID} ({name})")
        return
    sys.exit("android/app/build.gradle 을 찾지 못했어요.")


def patch_billing():
    """구글 플레이 결제 라이브러리(PlayBilling.kt 가 쓴다). 일회성 상품의 할인 혜택(정가·할인가)은 8.0 부터."""
    for name in ("build.gradle.kts", "build.gradle"):
        path = os.path.join(SPIKE, "android", "app", name)
        if not os.path.exists(path):
            continue
        s = open(path, encoding="utf-8").read()
        if "com.android.billingclient" in s:
            return
        line = 'implementation("com.android.billingclient:billing:8.0.0")' if name.endswith("kts") \
            else "implementation 'com.android.billingclient:billing:8.0.0'"
        s = s.rstrip() + "\n\ndependencies {\n    " + line + "\n}\n"
        open(path, "w", encoding="utf-8").write(s)
        print(f"결제 라이브러리: billing 8.0.0 ({name})")
        return
    sys.exit("android/app/build.gradle 을 찾지 못했어요.")


def patch_release_signing():
    """출시(release) 빌드 서명. 업로드 키는 저장소에 넣지 않는다(공개 저장소).
    환경 변수 PINPIECE_UPLOAD_KEYSTORE(키 파일 경로)와 비밀번호·별칭이 있으면 그 키로,
    없으면 테스트 키로 서명한다(테스트 키 빌드는 Play 에 올리지 않는다).
    CI 에서는 저장소 Secrets 에서 키를 꺼내 이 환경 변수를 채운다(.github/workflows/release.yml)."""
    path = os.path.join(SPIKE, "android", "app", "build.gradle.kts")
    if not os.path.exists(path):
        return
    s = open(path, encoding="utf-8").read()
    if "PINPIECE_UPLOAD_KEYSTORE" in s:
        return
    release_cfg = (
        '        create("release") {\n'
        '            val ks = System.getenv("PINPIECE_UPLOAD_KEYSTORE")\n'
        '            if (!ks.isNullOrEmpty()) {\n'
        '                storeFile = file(ks)\n'
        '                storePassword = System.getenv("PINPIECE_UPLOAD_STORE_PASSWORD")\n'
        '                keyAlias = System.getenv("PINPIECE_UPLOAD_KEY_ALIAS")\n'
        '                keyPassword = System.getenv("PINPIECE_UPLOAD_KEY_PASSWORD")\n'
        '            }\n'
        '        }\n'
    )
    if "signingConfigs {" in s:
        s = s.replace("signingConfigs {\n", "signingConfigs {\n" + release_cfg, 1)
    else:
        s = re.sub(r"(\nandroid\s*\{\n)", lambda m: m.group(1) + "    signingConfigs {\n" + release_cfg + "    }\n", s, count=1)
    use = ('signingConfig = if (System.getenv("PINPIECE_UPLOAD_KEYSTORE").isNullOrEmpty()) '
           'signingConfigs.getByName("debug") else signingConfigs.getByName("release")')
    s2 = re.sub(r'(buildTypes\s*\{\s*release\s*\{[^}]*?)signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
                lambda m: m.group(1) + use, s, count=1, flags=re.S)
    if s2 == s:
        sys.exit("android/app/build.gradle.kts 의 release 서명 줄을 찾지 못했어요.")
    open(path, "w", encoding="utf-8").write(s2)
    print("출시 서명: 업로드 키(환경 변수) 또는 테스트 키")


# 라이브러리가 몰래 넣는 권한 가운데 앱이 쓰지 않는 것. 광고·분석이 없고, 기기 위치도 쓰지 않는다
# (지도 라이브러리가 '내 위치' 표시용으로 위치 권한을 넣지만 앱은 그 기능을 쓰지 않는다). 데이터 보안 답과 맞춘다.
BLOCKED_PERMISSIONS = [
    "com.google.android.gms.permission.AD_ID",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
]


def patch_no_ad_id():
    """[BLOCKED_PERMISSIONS] 를 tools:node="remove" 로 막는다."""
    path = os.path.join(SPIKE, "android", "app", "src", "main", "AndroidManifest.xml")
    s = open(path, encoding="utf-8").read()
    missing = [p for p in BLOCKED_PERMISSIONS if f'"{p}" tools:node="remove"' not in s]
    if not missing:
        return
    if "xmlns:tools" not in s:
        s = s.replace("<manifest ", '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
    lines = "".join(f'\n    <uses-permission android:name="{p}" tools:node="remove" />' for p in missing)
    s = re.sub(r"(<manifest[^>]*>)", lambda m: m.group(1) + lines, s, count=1)
    open(path, "w", encoding="utf-8").write(s)
    print("쓰지 않는 권한 막음: " + ", ".join(p.split(".")[-1] for p in missing))


def patch_min_sdk():
    for name in ("build.gradle.kts", "build.gradle"):
        path = os.path.join(SPIKE, "android", "app", name)
        if not os.path.exists(path):
            continue
        s = open(path, encoding="utf-8").read()
        s2 = re.sub(r"minSdk(Version)?\s*=?\s*[\w.]+", lambda m: "minSdk = 29" if name.endswith("kts") else "minSdkVersion 29", s, count=1)
        # permission_handler 최신판은 Android SDK 37 이상으로 컴파일해야 한다(설치 기기 범위와는 무관).
        s2 = re.sub(r"compileSdk(Version)?\s*=?\s*[\w.]+", lambda m: "compileSdk = 37" if name.endswith("kts") else "compileSdkVersion 37", s2, count=1)
        # Play 가 요구하는 대상 SDK. Flutter 기본값에 맡기지 않고 36으로 고정한다(출시 체크리스트).
        s2 = re.sub(r"targetSdk(Version)?\s*=?\s*[\w.]+", lambda m: "targetSdk = 36" if name.endswith("kts") else "targetSdkVersion 36", s2, count=1)
        if s2 != s:
            open(path, "w", encoding="utf-8").write(s2)
            print(f"minSdk 29, compileSdk 37, targetSdk 36: {name}")
        return
    sys.exit("android/app/build.gradle 을 찾지 못했어요.")


def prepare_assets(geonames):
    """도시 DB·세계지도·주요 도시를 준비한다(안드로이드·iOS 공용)."""
    db = os.path.join(SPIKE, "assets", "cities.sqlite")
    if not os.path.exists(db):
        if not geonames:
            sys.exit("도시 DB가 없어요. --geonames 로 GeoNames 파일 폴더를 알려 주세요.")
        run([sys.executable, os.path.join(ROOT, "tools", "build_city_db.py"), "--dump", geonames, "--out", db], cwd=ROOT)

    # 여행 지도용 나라 경계선(Natural Earth, 퍼블릭 도메인). 받지 못해도 지도는 점만으로 뜬다.
    world = os.path.join(SPIKE, "assets", "world.geojson")
    if not os.path.exists(world):
        try:
            urllib.request.urlretrieve(WORLD_URL, world)
            print(f"세계지도 받음: {os.path.getsize(world) // 1024}KB")
        except Exception as e:  # noqa: BLE001
            print(f"세계지도를 받지 못했어요({e}). 지도에는 점만 보여요.")
    places = os.path.join(SPIKE, "assets", "places.json")
    if not os.path.exists(places):
        try:
            make_places(places)
            print(f"주요 도시 받음: {os.path.getsize(places) // 1024}KB")
        except Exception as e:  # noqa: BLE001
            print(f"주요 도시를 받지 못했어요({e}). 지도에 도시 이름은 빠져요.")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--geonames", help="cities1000.txt 등이 있는 폴더")
    ap.add_argument("--release", action="store_true", help="debug 대신 release APK (디버그 서명)")
    ap.add_argument("--build-number", help="안드로이드 versionCode(올릴수록 새 버전)")
    ap.add_argument("--no-build", action="store_true", help="안드로이드 프로젝트만 준비하고 APK는 만들지 않음(자동 테스트용)")
    a = ap.parse_args()

    if shutil.which("flutter") is None:
        sys.exit("flutter 명령을 찾지 못했어요. Flutter 설치 후 새 터미널에서 다시 실행해 주세요.")

    prepare_assets(a.geonames)

    if not os.path.isdir(os.path.join(SPIKE, "android")):
        run(["flutter", "create", "--org", "dev.pinpiece", "--project-name", "spike", "--platforms", "android,ios", "."])
        # flutter create 가 만든 기본 테스트는 우리 앱과 맞지 않아 지운다.
        default_test = os.path.join(SPIKE, "test", "widget_test.dart")
        if os.path.exists(default_test):
            os.remove(default_test)

    kt_dir = os.path.join(SPIKE, "android", "app", "src", "main", "kotlin", "dev", "pinpiece", "spike")
    os.makedirs(kt_dir, exist_ok=True)
    shutil.copy(os.path.join(SPIKE, "native", "android", "MainActivity.kt"), os.path.join(kt_dir, "MainActivity.kt"))
    shutil.copy(os.path.join(SPIKE, "native", "android", "PlayBilling.kt"), os.path.join(kt_dir, "PlayBilling.kt"))
    patch_billing()
    patch_app_id()
    patch_manifest()
    copy_icons()
    patch_min_sdk()
    patch_signing()
    patch_release_signing()
    patch_no_ad_id()

    get_fonts()
    get_serif()
    run(["flutter", "pub", "get"])
    run(["flutter", "gen-l10n"])
    run(["flutter", "analyze", "--no-fatal-infos", "--no-fatal-warnings"])
    if a.no_build:
        print("\n준비 끝(APK는 만들지 않음).")
        return
    build = ["flutter", "build", "apk", "--release" if a.release else "--debug"]
    # 버전 번호(versionCode)는 GitHub 빌드 번호로 매번 올린다. 직접 빌드할 때는 --build-number 로.
    num = a.build_number or os.environ.get("GITHUB_RUN_NUMBER")
    if num:
        build.append(f"--build-number={int(num) + 100}")
        # 앱 안 기록(설정 > 개발자 메뉴)에 같은 번호를 보여 주려고 함께 넣는다.
        build.append(f"--dart-define=APP_BUILD={int(num) + 100}")
        print(f"버전 번호(versionCode): {int(num) + 100}")
    run(build)
    kind = "release" if a.release else "debug"
    apk = os.path.join(SPIKE, "build", "app", "outputs", "flutter-apk", f"app-{kind}.apk")
    print(f"\n완료: {apk}\n이 파일을 폰으로 옮겨 설치하세요.")


if __name__ == "__main__":
    main()
