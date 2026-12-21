#!/usr/bin/env python3
"""Lian이 준 아이콘 그림(tools/icon-art/pinpiece-icon-violet.png, 밝은 보라)으로 로고와 안드로이드 런처 아이콘을 만든다.

그림: 1024px 정사각형 안에 둥근 사각형(지도 바탕 + 보라색 퍼즐 핀)이 있고, 바깥은 옅은 회색이다.
둥근 사각형만 잘라 쓴다(바깥 회색과 오른쪽 아래 작은 표시는 버린다).

만드는 파일(저장소에 넣어 두고 빌드 때 복사만 한다):
  spike/assets/logo.png                                  앱 안 로고(둥근 사각형, 투명 모서리)
  spike/native/android/res/mipmap-*/ic_launcher.png      예전 방식 아이콘(둥근 사각형)
  spike/native/android/res/mipmap-*/ic_launcher_round.png 동그란 아이콘
  spike/native/android/res/mipmap-*/ic_launcher_background.png  적응형 아이콘 바탕(그림을 줄여 가운데에)
  spike/native/android/res/mipmap-*/ic_launcher_foreground.png  적응형 아이콘 앞면(투명)
  tools/icon-art/play-store-512.png                      스토어 등록용 512px
사용법: python3 tools/make_icons_from_art.py
"""
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPIKE = os.path.join(ROOT, "spike")
RES = os.path.join(SPIKE, "native", "android", "res")
ART = os.path.join(ROOT, "tools", "icon-art", "pinpiece-icon-violet.png")  # 12/21 밝은 보라(짙은 보라 그림은 안 씀)

# 원본 1024px 기준 둥근 사각형 자리와 모서리 반지름(픽셀을 재서 정함)
BOX = (161, 161, 863, 863)
RADIUS = 150
PAPER = (248, 248, 250)  # 지도 종이 색(그림에서 잰 값)

LEGACY = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
ADAPTIVE = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}


def crop():
    im = Image.open(ART).convert("RGB")
    return im.crop(BOX)


def mask_rounded(size, radius, scale=4):
    big = Image.new("L", (size * scale, size * scale), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, size * scale - 1, size * scale - 1), radius=radius * scale, fill=255)
    return big.resize((size, size), Image.LANCZOS)


def mask_circle(size, scale=4):
    big = Image.new("L", (size * scale, size * scale), 0)
    ImageDraw.Draw(big).ellipse((0, 0, size * scale - 1, size * scale - 1), fill=255)
    return big.resize((size, size), Image.LANCZOS)


def rounded_icon(art, px):
    img = art.resize((px, px), Image.LANCZOS).convert("RGBA")
    img.putalpha(mask_rounded(px, RADIUS * px / art.width))
    return img


def round_icon(art, px):
    img = art.resize((px, px), Image.LANCZOS).convert("RGBA")
    img.putalpha(mask_circle(px))
    return img


def adaptive_background(art, px):
    """108dp 중 그림(둥근 사각형)을 84dp 크기로 양옆 12dp·위 16dp 띄워 놓는다.
    그러면 보이는 72dp 안에서 핀이 가운데, 폭의 절반쯤으로 보인다.
    나머지는 지도 종이 색으로 채운다(둥근 모서리 밖 그림자도 이 색으로 덮는다)."""
    dp = px / 108.0
    inner = int(round(84 * dp))
    left = int(round(12 * dp))
    top = int(round(16 * dp))
    img = Image.new("RGB", (px, px), PAPER)
    img.paste(art.resize((inner, inner), Image.LANCZOS), (left, top), mask_rounded(inner, RADIUS * inner / art.width))
    return img


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)


def main():
    art = crop()
    for d, px in LEGACY.items():
        save(rounded_icon(art, px), os.path.join(RES, f"mipmap-{d}", "ic_launcher.png"))
        save(round_icon(art, px), os.path.join(RES, f"mipmap-{d}", "ic_launcher_round.png"))
    for d, px in ADAPTIVE.items():
        save(adaptive_background(art, px), os.path.join(RES, f"mipmap-{d}", "ic_launcher_background.png"))
        save(Image.new("RGBA", (px, px), (0, 0, 0, 0)), os.path.join(RES, f"mipmap-{d}", "ic_launcher_foreground.png"))
    save(rounded_icon(art, 256), os.path.join(SPIKE, "assets", "logo.png"))
    save(art.resize((512, 512), Image.LANCZOS), os.path.join(ROOT, "tools", "icon-art", "play-store-512.png"))
    print("아이콘: 보라색 퍼즐 핀(지도 바탕)")


if __name__ == "__main__":
    main()
