#!/usr/bin/env python3
"""PinPiece iOS 프로젝트를 준비하고 빌드한다(맥 전용).

필요한 것: Flutter(최신 stable), Xcode, Python 3.
사용법 (PinPiece 폴더에서):
    python3 tools/make_ios.py --geonames ~/geonames              # 시뮬레이터용 .app
    python3 tools/make_ios.py --geonames ~/geonames --device     # 아이폰용(서명 없이 빌드만 확인)
    python3 tools/make_ios.py --geonames ~/geonames --no-build   # 프로젝트만 준비(그 뒤 Xcode 로 연다)
도시 DB(spike/assets/cities.sqlite)를 이미 만들었다면 --geonames 는 빼도 된다.
"""
import argparse
import json
import os
import plistlib
import re
import shutil
import sys

import make_apk as common

SPIKE = common.SPIKE
IOS = os.path.join(SPIKE, "ios")
NATIVE = os.path.join(SPIKE, "native", "ios")

BUNDLE_ID = common.APP_ID  # 안드로이드와 같은 이름. App Store 에 한 번 올리면 바꿀 수 없다.
MIN_IOS = "16.0"  # README 의 지원 범위


def additions():
    """Info.plist-additions.xml 은 <dict> 안쪽 조각이라 감싸서 읽는다."""
    s = open(os.path.join(NATIVE, "Info.plist-additions.xml"), encoding="utf-8").read()
    return plistlib.loads(f'<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>{s}</dict></plist>'.encode())


def patch_info(info):
    out = dict(info)
    out.update(additions())
    out["CFBundleDisplayName"] = "PinPiece"
    return out


def patch_pbxproj(s):
    """앱·테스트 묶음 이름과 최소 iOS 버전."""
    s = re.sub(r"PRODUCT_BUNDLE_IDENTIFIER = [^;]*\.RunnerTests;", f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}.RunnerTests;", s)
    s = re.sub(r"PRODUCT_BUNDLE_IDENTIFIER = (?![^;]*\.RunnerTests;)[^;]*;", f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};", s)
    return re.sub(r"IPHONEOS_DEPLOYMENT_TARGET = [\d.]+;", f"IPHONEOS_DEPLOYMENT_TARGET = {MIN_IOS};", s)


def patch_podfile(s):
    return re.sub(r"^#?\s*platform :ios.*$", f"platform :ios, '{MIN_IOS}'", s, count=1, flags=re.M)


def edit(path, fn):
    s = open(path, encoding="utf-8").read()
    s2 = fn(s)
    if s2 != s:
        open(path, "w", encoding="utf-8").write(s2)


def patch_pods():
    """Flutter 버전에 따라 Podfile 이 없을 수도 있다(Swift Package Manager)."""
    path = os.path.join(IOS, "Podfile")
    if os.path.exists(path):
        edit(path, patch_podfile)


def copy_icon():
    d = os.path.join(IOS, "Runner", "Assets.xcassets", "AppIcon.appiconset")
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    shutil.copy(os.path.join(NATIVE, "AppIcon-1024.png"), d)
    with open(os.path.join(d, "Contents.json"), "w", encoding="utf-8") as fp:
        json.dump({"images": [{"filename": "AppIcon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
                   "info": {"author": "xcode", "version": 1}}, fp, indent=2)


def prepare():
    if not os.path.isdir(IOS):
        common.run(["flutter", "create", "--org", "dev.pinpiece", "--project-name", "spike", "--platforms", "ios", "."])
        default_test = os.path.join(SPIKE, "test", "widget_test.dart")
        if os.path.exists(default_test):
            os.remove(default_test)
    path = os.path.join(IOS, "Runner", "Info.plist")
    with open(path, "rb") as fp:
        info = plistlib.load(fp)
    with open(path, "wb") as fp:
        plistlib.dump(patch_info(info), fp, sort_keys=False)
    edit(os.path.join(IOS, "Runner.xcodeproj", "project.pbxproj"), patch_pbxproj)
    copy_icon()
    print(f"iOS 프로젝트: {BUNDLE_ID}, iOS {MIN_IOS} 이상")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--geonames", help="cities1000.txt 등이 있는 폴더")
    ap.add_argument("--device", action="store_true", help="시뮬레이터 대신 아이폰용 release 빌드(서명 없음)")
    ap.add_argument("--no-build", action="store_true", help="프로젝트만 준비")
    ap.add_argument("--build-number", help="빌드 번호(올릴수록 새 버전)")
    a = ap.parse_args()

    if sys.platform != "darwin":
        sys.exit("iOS 빌드는 맥에서만 돼요.")
    if shutil.which("flutter") is None:
        sys.exit("flutter 명령을 찾지 못했어요. Flutter 설치 후 새 터미널에서 다시 실행해 주세요.")

    common.prepare_assets(a.geonames)
    prepare()
    common.get_fonts()
    common.get_serif()
    common.run(["flutter", "pub", "get"])
    common.run(["flutter", "gen-l10n"])
    patch_pods()
    if a.no_build:
        print("\n준비 끝. spike/ios/Runner.xcworkspace 를 Xcode 로 여세요.")
        return
    build = ["flutter", "build", "ios"] + (["--release", "--no-codesign"] if a.device else ["--debug", "--simulator"])
    num = a.build_number or os.environ.get("GITHUB_RUN_NUMBER")
    if num:
        build += [f"--build-number={int(num)}", f"--dart-define=APP_BUILD=ios-{int(num)}"]
    common.run(build)
    print("\n완료: " + os.path.join(SPIKE, "build", "ios", "iphoneos" if a.device else "iphonesimulator", "Runner.app"))


if __name__ == "__main__":
    main()
