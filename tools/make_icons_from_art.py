#!/usr/bin/env python3
"""Lian이 준 우표 아이콘 그림(tools/icon-art/pinpiece-icon-stamp.png)으로 로고와 안드로이드 런처 아이콘을 만든다.

그림: 2048px 정사각형, 옅은 바탕 위에 톱니 테두리 우표(지도 + 밝은 보라 퍼즐 핀). 오른쪽 아래 작은 표시는 버린다.
우표만 떼어 내(바탕을 투명하게) 쓰고, 적응형 아이콘은 바탕 색 위에 우표를 가운데 둔다.

만드는 파일(저장소에 넣어 두고 빌드 때 복사만 한다):
  spike/assets/logo.png                                   앱 안 로고(투명 바탕 우표)
  spike/native/android/res/mipmap-*/ic_launcher.png       예전 방식 아이콘(둥근 사각형 바탕 + 우표)
  spike/native/android/res/mipmap-*/ic_launcher_round.png 동그란 아이콘
  spike/native/android/res/mipmap-*/ic_launcher_background.png  적응형 바탕(그림의 바탕 색)
  spike/native/android/res/mipmap-*/ic_launcher_foreground.png  적응형 앞면(우표, 투명 바탕)
  tools/icon-art/play-store-512.png                       스토어 등록용 512px
  spike/native/ios/AppIcon-1024.png                       iOS 앱 아이콘 1024px
사용법: python3 tools/make_icons_from_art.py
"""
import os
from collections import deque

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPIKE = os.path.join(ROOT, "spike")
RES = os.path.join(SPIKE, "native", "android", "res")
ART = os.path.join(ROOT, "tools", "icon-art", "pinpiece-icon-stamp.png")

CROP = (263, 265, 1783, 1785)  # 우표(톱니 포함)를 담는 정사각형(픽셀을 재서 정함)
BG = (245, 244, 239)  # 그림 바탕 색

LEGACY = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
ADAPTIVE = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}


def stamp():
    """바탕(따뜻한 기가 없는 옅은 색)을 가장자리부터 채워 나가 투명하게 하고, 우표만 남긴다."""
    im = Image.open(ART).convert("RGB").crop(CROP)
    small = im.resize((im.width // 2, im.height // 2), Image.LANCZOS)
    w, h = small.size
    px = small.load()

    def bg_like(p):
        r, g, b = p
        return (r - b) < 9 and r > 150  # 바탕·그림자: 노란 기가 거의 없음(우표 종이는 r-b 가 15 이상)

    seen = bytearray(w * h)
    q = deque()
    for x in range(w):
        q.extend([(x, 0), (x, h - 1)])
    for y in range(h):
        q.extend([(0, y), (w - 1, y)])
    while q:
        x, y = q.popleft()
        i = y * w + x
        if seen[i] or not bg_like(px[x, y]):
            continue
        seen[i] = 1
        if x > 0: q.append((x - 1, y))
        if x < w - 1: q.append((x + 1, y))
        if y > 0: q.append((x, y - 1))
        if y < h - 1: q.append((x, y + 1))
    mask = Image.new("L", (w, h), 0)
    mp = mask.load()
    for y in range(h):
        for x in range(w):
            if not seen[y * w + x]:
                mp[x, y] = 255
    # 우표 안쪽 작은 구멍(테두리에 닿은 소인 줄 등)은 메우고, 가장자리는 부드럽게.
    mask = mask.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.MinFilter(5)).filter(ImageFilter.GaussianBlur(0.8))
    mask = mask.resize(im.size, Image.LANCZOS)
    out = im.convert("RGBA")
    out.putalpha(mask)
    return out


def with_shadow(st, size, scale):
    """size 정사각형 투명 캔버스 가운데에 우표를 scale 비율로 두고 옅은 그림자를 단다."""
    s = int(size * scale)
    art = st.resize((s, s), Image.LANCZOS)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sh = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    a = art.getchannel("A").point(lambda v: int(v * 0.22))
    off = (size - s) // 2
    sh.paste((60, 50, 40, 255), (off, off + max(1, size // 60)), a)
    sh = sh.filter(ImageFilter.GaussianBlur(max(1, size / 70)))
    canvas.alpha_composite(sh)
    canvas.alpha_composite(art, (off, off))
    return canvas


def rounded_bg(px, radius_ratio=0.22):
    m = Image.new("L", (px * 4, px * 4), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, px * 4 - 1, px * 4 - 1), radius=int(px * 4 * radius_ratio), fill=255)
    img = Image.new("RGBA", (px, px), BG + (255,))
    img.putalpha(m.resize((px, px), Image.LANCZOS))
    return img


def circle_bg(px):
    m = Image.new("L", (px * 4, px * 4), 0)
    ImageDraw.Draw(m).ellipse((0, 0, px * 4 - 1, px * 4 - 1), fill=255)
    img = Image.new("RGBA", (px, px), BG + (255,))
    img.putalpha(m.resize((px, px), Image.LANCZOS))
    return img


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)


def main():
    st = stamp()
    for d, px in LEGACY.items():
        sq = rounded_bg(px)
        sq.alpha_composite(with_shadow(st, px, 0.84))
        save(sq, os.path.join(RES, f"mipmap-{d}", "ic_launcher.png"))
        rd = circle_bg(px)
        rd.alpha_composite(with_shadow(st, px, 0.68))  # 원 안에 우표 모서리까지 들어가게
        save(rd, os.path.join(RES, f"mipmap-{d}", "ic_launcher_round.png"))
    for d, px in ADAPTIVE.items():
        save(Image.new("RGB", (px, px), BG), os.path.join(RES, f"mipmap-{d}", "ic_launcher_background.png"))
        # 108dp 중 보이는 72dp 원 안에 우표가 들어가게 54dp 크기로.
        save(with_shadow(st, px, 54 / 108), os.path.join(RES, f"mipmap-{d}", "ic_launcher_foreground.png"))
    logo = st.resize((256, 256), Image.LANCZOS)
    save(logo, os.path.join(SPIKE, "assets", "logo.png"))
    store = Image.new("RGBA", (512, 512), BG + (255,))
    store.alpha_composite(with_shadow(st, 512, 0.84))
    save(store.convert("RGB"), os.path.join(ROOT, "tools", "icon-art", "play-store-512.png"))
    ios = Image.new("RGBA", (1024, 1024), BG + (255,))
    ios.alpha_composite(with_shadow(st, 1024, 0.84))
    save(ios.convert("RGB"), os.path.join(SPIKE, "native", "ios", "AppIcon-1024.png"))  # 애플은 투명 바탕을 받지 않는다
    print("아이콘: 우표 모양 밝은 보라 퍼즐 핀")


if __name__ == "__main__":
    main()
