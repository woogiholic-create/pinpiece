#!/usr/bin/env python3
# 2026-12-21부터 아이콘은 tools/make_icons_from_art.py(Lian이 준 보라색 그림)로 만든다. 이 파일을 돌리면 예전 우표 아이콘으로 돌아간다.
"""PinPiece 로고와 안드로이드 런처 아이콘을 그린다(Pillow 필요: pip install pillow).

모양(빈티지 파스텔 우표): 피치색 둥근 사각형 바탕 위에 톱니 구멍이 난 크림색 우표.
우표 안은 하늘·민트·크림으로 나뉜 풍경, 가운데에 퍼즐 조각으로 나뉜 지도 핀과 기울어진 사진 카드.
오른쪽 위에 'TRAVEL MEMORIES' 동그란 소인, 왼쪽에 물결 소인 선.
그림은 모두 이 코드로 새로 그린다(참고 이미지를 복사하지 않는다).

만드는 파일(저장소에 넣어 두고 빌드 때 복사만 한다):
  spike/assets/logo.png                                  앱 안 머리글 로고(투명 바탕의 작은 우표)
  spike/native/android/res/mipmap-*/ic_launcher.png      예전 방식 아이콘
  spike/native/android/res/mipmap-*/ic_launcher_round.png
  spike/native/android/res/mipmap-*/ic_launcher_foreground.png  적응형 아이콘 앞면
  spike/native/android/res/mipmap-*/ic_launcher_background.png  적응형 아이콘 바탕
  spike/native/android/res/mipmap-anydpi-v26/ic_launcher(.xml, _round.xml)
사용법: python3 tools/make_icons.py
"""
import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPIKE = os.path.join(ROOT, "spike")
RES = os.path.join(SPIKE, "native", "android", "res")

S = 1024  # 그리는 크기(작게 줄일 때 계단이 안 생기게 크게 그린다)

PEACH_BG = (246, 200, 172)
PEACH_BG2 = (240, 182, 150)
CREAM = (255, 247, 234)
PAPER = (251, 241, 224)
BROWN = (122, 90, 68)
INK = (110, 84, 66)
SKY = (196, 225, 240)
MINT = (190, 226, 205)
SAND = (247, 232, 205)
PEACH = (243, 166, 135)
MINT_P = (150, 207, 176)
SKY_P = (150, 196, 230)
SUN = (246, 196, 120)

FONT_PATHS = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
]


def font(px):
    for p in FONT_PATHS:
        if os.path.exists(p):
            return ImageFont.truetype(p, int(px))
    return None


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def vgrad(size, top, bottom):
    w, h = size
    g = Image.new("RGB", (1, h))
    for y in range(h):
        g.putpixel((0, y), lerp(top, bottom, y / max(1, h - 1)))
    return g.resize((w, h)).convert("RGBA")


# ───────────── 우표 ─────────────


def stamp_mask(w, h, hole, pitch):
    """직사각형 가장자리에 동그란 구멍(톱니)."""
    m = Image.new("L", (w, h), 255)
    d = ImageDraw.Draw(m)
    nx = max(2, round(w / pitch))
    ny = max(2, round(h / pitch))
    for i in range(nx + 1):
        x = w * i / nx
        for y in (0, h):
            d.ellipse((x - hole, y - hole, x + hole, y + hole), fill=0)
    for j in range(1, ny):
        y = h * j / ny
        for x in (0, w):
            d.ellipse((x - hole, y - hole, x + hole, y + hole), fill=0)
    return m


def dashed_rect(d, box, color, width, dash, gap, radius=0):
    x0, y0, x1, y1 = box

    def seg(p, q):
        L = math.hypot(q[0] - p[0], q[1] - p[1])
        ux, uy = (q[0] - p[0]) / L, (q[1] - p[1]) / L
        t = 0
        while t < L:
            e = min(L, t + dash)
            d.line((p[0] + ux * t, p[1] + uy * t, p[0] + ux * e, p[1] + uy * e), fill=color, width=width)
            t += dash + gap

    seg((x0, y0), (x1, y0))
    seg((x1, y0), (x1, y1))
    seg((x1, y1), (x0, y1))
    seg((x0, y1), (x0, y0))


# ───────────── 퍼즐 지도 핀 ─────────────


def pin_mask(size, cx, cy, r):
    m = Image.new("L", size, 0)
    d = ImageDraw.Draw(m)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    tip = (cx, cy + r * 1.78)
    dist = tip[1] - cy
    ang = math.asin(r / dist)
    pts = [tip]
    for s in (-1, 1):
        a = math.pi / 2 + s * (math.pi / 2 - ang)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    d.polygon(pts, fill=255)
    m = m.filter(ImageFilter.GaussianBlur(r * 0.02))
    m = m.point(lambda v: 255 if v > 128 else 0)
    return m


def seam_points(p0, p1, side, knob):
    (x0, y0), (x1, y1) = p0, p1
    L = math.hypot(x1 - x0, y1 - y0)
    ux, uy = (x1 - x0) / L, (y1 - y0) / L
    nx, ny = -uy * side, ux * side
    mx, my = (x0 + x1) / 2, (y0 + y1) / 2
    neck = knob * 0.55
    a = (mx - ux * neck, my - uy * neck)
    b = (mx + ux * neck, my + uy * neck)
    c = (mx + nx * knob * 0.95, my + ny * knob * 0.95)
    pts = [p0, a]
    a0 = math.atan2(a[1] - c[1], a[0] - c[0])
    a1 = math.atan2(b[1] - c[1], b[0] - c[0])
    rr = math.hypot(a[0] - c[0], a[1] - c[1])
    sweep = (a1 - a0) % (2 * math.pi)
    mid = a0 + sweep / 2
    if (math.cos(mid) * nx + math.sin(mid) * ny) < 0:
        sweep -= 2 * math.pi
    for i in range(1, 40):
        t = a0 + sweep * i / 40
        pts.append((c[0] + rr * math.cos(t), c[1] + rr * math.sin(t)))
    return pts + [b, p1]


def draw_pin(img, cx, cy, r):
    size = img.size
    mask = pin_mask(size, cx, cy, r)
    hole = r * 0.34
    lw = max(2, int(r * 0.075))
    knob = r * 0.16
    spec = ((20, 1), (95, -1), (200, 1), (305, -1))
    lines = []
    for ang_deg, side in spec:
        a = math.radians(ang_deg)
        p0 = (cx + hole * math.cos(a), cy + hole * math.sin(a))
        p1 = (cx + r * 2.4 * math.cos(a), cy + r * 2.4 * math.sin(a))
        edge = r * (1.6 if ang_deg == 95 else 1.0)
        mid_r = (hole + edge) / 2
        q0 = (cx + (mid_r - knob * 1.3) * math.cos(a), cy + (mid_r - knob * 1.3) * math.sin(a))
        q1 = (cx + (mid_r + knob * 1.3) * math.cos(a), cy + (mid_r + knob * 1.3) * math.sin(a))
        lines.append([p0] + seam_points(q0, q1, side, knob) + [p1])
    colors = [MINT_P, PEACH, SKY_P, (250, 226, 190)]
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    for i in range(4):
        a0 = math.radians(spec[i][0])
        a1 = math.radians(spec[(i + 1) % 4][0])
        if a1 <= a0:
            a1 += 2 * math.pi
        arc = [(cx + r * 2.6 * math.cos(a0 + (a1 - a0) * k / 30), cy + r * 2.6 * math.sin(a0 + (a1 - a0) * k / 30))
               for k in range(31)]
        poly = [(cx, cy)] + lines[i] + arc + list(reversed(lines[(i + 1) % 4]))
        pm = Image.new("L", size, 0)
        ImageDraw.Draw(pm).polygon(poly, fill=255)
        pm = ImageChops.multiply(pm, mask)
        layer.paste(colors[i] + (255,), (0, 0), pm)
    # 이음선
    seams = Image.new("L", size, 0)
    d = ImageDraw.Draw(seams)
    for pts in lines:
        d.line(pts, fill=255, width=lw, joint="curve")
    seams = ImageChops.multiply(seams, mask)
    layer.paste(BROWN + (255,), (0, 0), seams)
    # 바깥 테두리
    grow = mask.filter(ImageFilter.MaxFilter(lw * 2 + 1 if lw % 2 == 0 else lw * 2 + 1))
    outline = ImageChops.subtract(grow, mask)
    layer.paste(BROWN + (255,), (0, 0), outline)
    # 가운데 구멍(크림) + 테두리
    d = ImageDraw.Draw(layer)
    d.ellipse((cx - hole, cy - hole, cx + hole, cy + hole), fill=CREAM + (255,), outline=BROWN + (255,), width=lw)
    # 부드러운 그림자
    full = ImageChops.lighter(grow, mask)
    sh = Image.new("RGBA", size, (0, 0, 0, 0))
    sh.paste((120, 85, 50, 90), (0, 0), full)
    sh = sh.filter(ImageFilter.GaussianBlur(r * 0.08))
    img.alpha_composite(sh, (int(r * 0.04), int(r * 0.08)))
    img.alpha_composite(layer)


def draw_photo(img, cx, cy, size, angle):
    """크림 테두리 사진 카드: 하늘, 언덕, 해."""
    w = int(size)
    h = int(size * 0.84)
    lw = max(2, int(size * 0.035))
    card = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(card)
    rad = int(size * 0.07)
    d.rounded_rectangle((lw, lw, w - lw, h - lw), radius=rad, fill=CREAM + (255,), outline=BROWN + (255,), width=lw)
    pad = int(size * 0.13)
    iw, ih = w - pad * 2, h - pad * 2
    sky = vgrad((iw, ih), (176, 214, 236), (220, 238, 246))
    sd = ImageDraw.Draw(sky)
    sd.ellipse((iw * 0.62, ih * 0.14, iw * 0.86, ih * 0.42), fill=SUN + (255,))
    sd.polygon([(0, ih), (iw * 0.36, ih * 0.42), (iw * 0.74, ih)], fill=(150, 205, 176, 255))
    sd.polygon([(iw * 0.34, ih), (iw * 0.7, ih * 0.6), (iw, ih * 0.86), (iw, ih)], fill=(120, 184, 152, 255))
    m = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, iw - 1, ih - 1), radius=int(rad * 0.4), fill=255)
    card.paste(sky, (pad, pad), m)
    ImageDraw.Draw(card).rounded_rectangle((pad, pad, pad + iw, pad + ih), radius=int(rad * 0.4),
                                           outline=BROWN + (255,), width=max(1, lw // 2))
    card = card.rotate(angle, resample=Image.BICUBIC, expand=True)
    sp = int(size * 0.25)
    shadow = Image.new("RGBA", (card.width + sp * 2, card.height + sp * 2), (0, 0, 0, 0))
    shadow.paste((120, 85, 50, 90), (sp, sp), card.getchannel("A"))
    shadow = shadow.filter(ImageFilter.GaussianBlur(size * 0.05))
    x, y = int(cx - card.width / 2), int(cy - card.height / 2)
    img.alpha_composite(shadow, (x - sp + int(size * 0.03), y - sp + int(size * 0.05)))
    img.alpha_composite(card, (x, y))


# ───────────── 소인 ─────────────


def postmark(size, text="TRAVEL MEMORIES", color=INK + (235,)):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = size / 2
    r = size / 2 - 3
    lw = max(2, int(size * 0.035))
    d.ellipse((c - r, c - r, c + r, c + r), outline=color, width=lw)
    ri = r * 0.6
    d.ellipse((c - ri, c - ri, c + ri, c + ri), outline=color, width=max(1, lw - 1))
    f = font(size * 0.105)
    if f is not None:
        tr = r * 0.8
        widths = [f.getlength(ch) for ch in text]
        total = sum(widths) * 1.08
        sweep = total / tr
        a = -math.pi / 2 - sweep / 2
        for ch, cw in zip(text, widths):
            half = cw * 1.08 / 2 / tr
            a += half
            g = Image.new("RGBA", (int(size * 0.2), int(size * 0.2)), (0, 0, 0, 0))
            ImageDraw.Draw(g).text((g.width / 2, g.height / 2), ch, font=f, fill=color, anchor="mm")
            g = g.rotate(-math.degrees(a + math.pi / 2), resample=Image.BICUBIC)
            x = c + tr * math.cos(a) - g.width / 2
            y = c + tr * math.sin(a) - g.height / 2
            img.alpha_composite(g, (int(x), int(y)))
            a += half
        # 아래쪽 별 세 개
        for k in (-1, 0, 1):
            aa = math.pi / 2 + k * 0.32
            x, y = c + tr * math.cos(aa), c + tr * math.sin(aa)
            s = size * 0.025
            d.ellipse((x - s, y - s, x + s, y + s), fill=color)
    # 가운데 비행기: 몸통 + 큰 날개 + 꼬리 날개(오른쪽 위로 날아가는 모양)
    s = ri * 0.62
    pl = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pl)
    pd.rounded_rectangle((c - s, c - s * 0.12, c + s, c + s * 0.12), radius=s * 0.12, fill=color)
    pd.polygon([(c + s * 0.15, c), (c - s * 0.25, c - s * 0.85), (c - s * 0.45, c - s * 0.85), (c - s * 0.2, c)], fill=color)
    pd.polygon([(c + s * 0.15, c), (c - s * 0.25, c + s * 0.85), (c - s * 0.45, c + s * 0.85), (c - s * 0.2, c)], fill=color)
    pd.polygon([(c - s * 0.7, c), (c - s * 0.9, c - s * 0.38), (c - s * 1.0, c - s * 0.38), (c - s * 0.92, c)], fill=color)
    pd.polygon([(c - s * 0.7, c), (c - s * 0.9, c + s * 0.38), (c - s * 1.0, c + s * 0.38), (c - s * 0.92, c)], fill=color)
    img.alpha_composite(pl.rotate(35, resample=Image.BICUBIC, center=(c, c)))
    return img.rotate(-14, resample=Image.BICUBIC)


def wavy(d, x, y, w, amp, lines, gap, color, width):
    for k in range(lines):
        pts = []
        yy = y + k * gap
        for i in range(61):
            t = i / 60
            pts.append((x + w * t, yy + amp * math.sin(t * math.pi * 4)))
        d.line(pts, fill=color, width=width, joint="curve")


# ───────────── 조립 ─────────────


def stamp_art(size):
    """투명 바탕의 우표 한 장(그림자 포함). 정사각 size 안에 들어간다."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sw, sh = int(size * 0.74), int(size * 0.84)
    hole = size * 0.022
    pitch = size * 0.062
    body = Image.new("RGBA", (sw, sh), PAPER + (255,))
    # 안쪽 풍경: 하늘 + 민트 언덕 + 크림 모래
    m = int(size * 0.07)
    iw, ih = sw - m * 2, sh - m * 2
    scene = vgrad((iw, ih), SKY, (226, 240, 246))
    sd = ImageDraw.Draw(scene)
    sd.ellipse((-iw * 0.3, ih * 0.58, iw * 0.9, ih * 1.3), fill=MINT + (255,))
    sd.ellipse((iw * 0.35, ih * 0.66, iw * 1.4, ih * 1.4), fill=(206, 234, 214, 255))
    sd.rectangle((0, ih * 0.9, iw, ih), fill=SAND + (255,))
    for cxx, cyy, rr in ((0.22, 0.16, 0.07), (0.3, 0.14, 0.05), (0.78, 0.3, 0.06), (0.86, 0.28, 0.045)):
        sd.ellipse((iw * (cxx - rr), ih * (cyy - rr * 0.6), iw * (cxx + rr), ih * (cyy + rr * 0.6)), fill=(250, 252, 252, 255))
    body.paste(scene, (m, m))
    bd = ImageDraw.Draw(body)
    lw = max(2, int(size * 0.008))
    bd.rectangle((m, m, m + iw, m + ih), outline=BROWN + (200,), width=lw)
    dashed_rect(bd, (m * 0.5, m * 0.5, sw - m * 0.5, sh - m * 0.5), (196, 168, 130, 255), max(1, lw), size * 0.02, size * 0.014)
    # 핀 + 사진
    pr = iw * 0.25
    pcx, pcy = m + iw * 0.45, m + ih * 0.38
    draw_pin(body, pcx, pcy, pr)
    draw_photo(body, pcx + pr * 1.12, pcy - pr * 0.55, pr * 0.95, -10)
    # 톱니 모양으로 자르기
    mask = stamp_mask(sw, sh, hole, pitch)
    alpha = ImageChops.multiply(body.getchannel("A"), mask)
    body.putalpha(alpha)
    edge = ImageChops.subtract(mask.filter(ImageFilter.MaxFilter(3)), mask.filter(ImageFilter.MinFilter(3)))
    body.paste((214, 190, 156, 255), (0, 0), ImageChops.multiply(edge, mask))
    body = body.rotate(4, resample=Image.BICUBIC, expand=True)
    ox, oy = (size - body.width) // 2, (size - body.height) // 2 + int(size * 0.01)
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shadow.paste((120, 80, 50, 110), (ox, oy), body.getchannel("A"))
    shadow = shadow.filter(ImageFilter.GaussianBlur(size * 0.02))
    img.alpha_composite(shadow, (int(size * 0.008), int(size * 0.018)))
    img.alpha_composite(body, (ox, oy))
    # 왼쪽 물결 소인 선 + 오른쪽 위 소인
    d = ImageDraw.Draw(img)
    wavy(d, size * 0.04, size * 0.2, size * 0.22, size * 0.012, 4, size * 0.035, INK + (190,), max(2, int(size * 0.008)))
    pm = postmark(int(size * 0.34))
    img.alpha_composite(pm, (int(size * 0.64), int(size * 0.02)))
    return img


def background():
    bg = vgrad((S, S), PEACH_BG, PEACH_BG2)
    # 아주 옅은 점 무늬
    d = ImageDraw.Draw(bg)
    for y in range(0, S, 48):
        for x in range((y // 48 % 2) * 24, S, 48):
            d.ellipse((x - 3, y - 3, x + 3, y + 3), fill=(255, 236, 222, 70))
    return bg


def rounded(img, radius):
    m = Image.new("L", img.size, 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, img.width - 1, img.height - 1), radius=radius, fill=255)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), m)
    return out


def full_icon(art, round_shape=False):
    bg = background()
    a = art.resize((int(S * 0.9), int(S * 0.9)), Image.LANCZOS)
    bg.alpha_composite(a, (int(S * 0.05), int(S * 0.05)))
    if round_shape:
        m = Image.new("L", (S, S), 0)
        ImageDraw.Draw(m).ellipse((0, 0, S - 1, S - 1), fill=255)
        out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        out.paste(bg, (0, 0), m)
        return out
    return rounded(bg, int(S * 0.22))


def save(img, path, px):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.resize((px, px), Image.LANCZOS).save(path, optimize=True)
    print(path, px)


def main():
    art = stamp_art(S)
    save(art, os.path.join(SPIKE, "assets", "logo.png"), 256)

    icon = full_icon(art)
    icon_round = full_icon(art, True)
    # 적응형 아이콘: 앞면은 가운데 안전 영역(약 66%) 안에 우표
    fg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    small = art.resize((int(S * 0.7), int(S * 0.7)), Image.LANCZOS)
    fg.alpha_composite(small, (int(S * 0.15), int(S * 0.15)))
    bg = background()
    for name, px, apx in (("mdpi", 48, 108), ("hdpi", 72, 162), ("xhdpi", 96, 216), ("xxhdpi", 144, 324), ("xxxhdpi", 192, 432)):
        d = os.path.join(RES, f"mipmap-{name}")
        save(icon, os.path.join(d, "ic_launcher.png"), px)
        save(icon_round, os.path.join(d, "ic_launcher_round.png"), px)
        save(fg, os.path.join(d, "ic_launcher_foreground.png"), apx)
        save(bg, os.path.join(d, "ic_launcher_background.png"), apx)
    any_dir = os.path.join(RES, "mipmap-anydpi-v26")
    os.makedirs(any_dir, exist_ok=True)
    xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""
    for n in ("ic_launcher.xml", "ic_launcher_round.xml"):
        open(os.path.join(any_dir, n), "w").write(xml)
    # 확인용 큰 그림: 아이콘, 적응형(원형 잘림), 머리글 로고 크기
    preview = Image.new("RGBA", (S * 2, S), (251, 246, 238, 255))
    preview.alpha_composite(icon.resize((S - 80, S - 80)), (40, 40))
    ad = bg.copy()
    ad.alpha_composite(fg)
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).ellipse((0, 0, S - 1, S - 1), fill=255)
    circ = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    circ.paste(ad, (0, 0), m)
    preview.alpha_composite(circ.resize((560, 560)), (S + 40, 40))
    preview.alpha_composite(art.resize((96, 96), Image.LANCZOS), (S + 660, 200))
    preview.alpha_composite(icon.resize((144, 144), Image.LANCZOS), (S + 660, 360))
    preview.convert("RGB").save("/tmp/pinpiece_icon_preview.png")


if __name__ == "__main__":
    main()
