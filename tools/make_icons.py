#!/usr/bin/env python3
"""PinPiece 로고와 안드로이드 런처 아이콘을 그린다(Pillow 필요: pip install pillow).

모양: 파랑~하늘 그라데이션 지도 핀이 퍼즐 조각으로 나뉘어 있고, 오른쪽 위에 사진 카드가 걸려 있다.
아이콘 바탕은 남색 둥근 사각형에 옅은 지도 선.

만드는 파일(저장소에 넣어 두고 빌드 때 복사만 한다):
  spike/assets/logo.png                                  앱 안 머리글 로고(투명 바탕)
  spike/native/android/res/mipmap-*/ic_launcher.png      예전 방식 아이콘
  spike/native/android/res/mipmap-*/ic_launcher_round.png
  spike/native/android/res/mipmap-*/ic_launcher_foreground.png  적응형 아이콘 앞면
  spike/native/android/res/mipmap-*/ic_launcher_background.png  적응형 아이콘 바탕
  spike/native/android/res/mipmap-anydpi-v26/ic_launcher(.xml, _round.xml)
사용법: python3 tools/make_icons.py
"""
import math
import os
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPIKE = os.path.join(ROOT, "spike")
RES = os.path.join(SPIKE, "native", "android", "res")

S = 1024  # 그리는 크기(작게 줄일 때 계단이 안 생기게 크게 그린다)

CYAN = (102, 216, 250)
BLUE = (64, 140, 246)
DEEP = (44, 104, 214)
SEAM = (30, 78, 160)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def gradient(size, stops, angle_deg):
    """선형 그라데이션. stops = [(위치 0~1, (r,g,b)), ...]"""
    w, h = size
    img = Image.new("RGB", size)
    px = img.load()
    a = math.radians(angle_deg)
    dx, dy = math.cos(a), math.sin(a)
    proj = [x * dx + y * dy for x, y in ((0, 0), (w, 0), (0, h), (w, h))]
    lo, hi = min(proj), max(proj)
    for y in range(h):
        for x in range(w):
            t = ((x * dx + y * dy) - lo) / (hi - lo)
            for i in range(len(stops) - 1):
                if stops[i][0] <= t <= stops[i + 1][0]:
                    u = (t - stops[i][0]) / max(1e-6, stops[i + 1][0] - stops[i][0])
                    px[x, y] = lerp(stops[i][1], stops[i + 1][1], u)
                    break
            else:
                px[x, y] = stops[-1][1] if t > 0.5 else stops[0][1]
    return img


def pin_mask(cx, cy, r):
    """둥근 머리 + 아래 뾰족한 끝. 가운데에 둥근 구멍."""
    m = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(m)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    tip = (cx, cy + r * 1.78)
    # 끝점에서 원에 닿는 접선
    dist = tip[1] - cy
    ang = math.asin(r / dist)
    pts = [tip]
    for s in (-1, 1):
        a = math.pi / 2 + s * (math.pi / 2 - ang)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    d.polygon([pts[0], pts[1], pts[2]], fill=255)
    # 끝을 살짝 둥글게
    m = m.filter(ImageFilter.GaussianBlur(S * 0.004))
    m = m.point(lambda v: 255 if v > 128 else 0)
    hole = r * 0.36
    d = ImageDraw.Draw(m)
    d.ellipse((cx - hole, cy - hole, cx + hole, cy + hole), fill=0)
    return m


def seam_points(p0, p1, side, knob):
    """p0→p1 직선 가운데에 퍼즐 혹(반원보다 큰 원호)을 낸 선."""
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
    # a 에서 c 를 중심으로 바깥쪽을 돌아 b 로
    a0 = math.atan2(a[1] - c[1], a[0] - c[0])
    a1 = math.atan2(b[1] - c[1], b[0] - c[0])
    rr = math.hypot(a[0] - c[0], a[1] - c[1])
    # 혹이 바깥(노멀 방향)으로 나오도록 도는 방향을 고른다
    sweep = (a1 - a0) % (2 * math.pi)
    mid_test = a0 + sweep / 2
    if (math.cos(mid_test) * nx + math.sin(mid_test) * ny) < 0:
        sweep = sweep - 2 * math.pi
    for i in range(1, 40):
        t = a0 + sweep * i / 40
        pts.append((c[0] + rr * math.cos(t), c[1] + rr * math.sin(t)))
    pts += [b, p1]
    return pts


def draw_pin(img, cx, cy, r):
    mask = pin_mask(cx, cy, r)
    grad = gradient((S, S), [(0, CYAN), (0.55, BLUE), (1, DEEP)], 70).convert("RGBA")
    # 위쪽 빛 반사
    shine = Image.new("L", (S, S), 0)
    ImageDraw.Draw(shine).ellipse((cx - r * 0.95, cy - r * 1.05, cx + r * 0.35, cy + r * 0.1), fill=70)
    shine = shine.filter(ImageFilter.GaussianBlur(r * 0.25))
    white = Image.new("RGBA", (S, S), (255, 255, 255, 255))
    grad = Image.composite(white, grad, shine)
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    layer.paste(grad, (0, 0), mask)

    # 퍼즐 조각: 구멍에서 바깥으로 네 갈래 이음선(가운데에 혹)으로 나누고, 조각마다 밝기를 조금 다르게.
    hole = r * 0.36
    w = max(2, int(S * 0.012))
    knob = r * 0.15
    spec = ((25, 1), (92, -1), (200, 1), (300, -1))
    lines = []
    for ang_deg, side in spec:
        a = math.radians(ang_deg)
        length = 2.2
        p0 = (cx + hole * 0.5 * math.cos(a), cy + hole * 0.5 * math.sin(a))
        p1 = (cx + r * length * math.cos(a), cy + r * length * math.sin(a))
        # 혹은 핀 안쪽 가운데쯤(구멍과 가장자리 사이)에 오도록 선을 둘로 나눠 앞쪽에만 낸다
        edge = r * (1.55 if ang_deg == 92 else 1.0)
        mid_r = (hole + edge) / 2
        q0 = (cx + (mid_r - knob * 1.3) * math.cos(a), cy + (mid_r - knob * 1.3) * math.sin(a))
        q1 = (cx + (mid_r + knob * 1.3) * math.cos(a), cy + (mid_r + knob * 1.3) * math.sin(a))
        lines.append([p0] + seam_points(q0, q1, side, knob) + [p1])
    tints = [(255, 255, 255, 28), (0, 20, 60, 30), (255, 255, 255, 0), (0, 20, 60, 14)]
    for i in range(4):
        a0 = math.radians(spec[i][0])
        a1 = math.radians(spec[(i + 1) % 4][0])
        if a1 <= a0:
            a1 += 2 * math.pi
        arc = [(cx + r * 2.4 * math.cos(a0 + (a1 - a0) * k / 30), cy + r * 2.4 * math.sin(a0 + (a1 - a0) * k / 30)) for k in range(31)]
        poly = [(cx, cy)] + lines[i] + arc + list(reversed(lines[(i + 1) % 4]))
        pm = Image.new("L", (S, S), 0)
        ImageDraw.Draw(pm).polygon(poly, fill=255)
        pm = ImageChops.multiply(pm, mask)
        tint = Image.new("RGBA", (S, S), tints[i])
        piece = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        piece.paste(tint, (0, 0), pm)
        layer = Image.alpha_composite(layer, piece)
    seams = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(seams)
    for pts in lines:
        d.line(pts, fill=(26, 66, 150, 255), width=w, joint="curve")
        d.line([(x + w * 0.7, y + w * 0.7) for x, y in pts], fill=(180, 236, 255, 90), width=max(1, w // 2), joint="curve")
    seams_masked = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    seams_masked.paste(seams, (0, 0), ImageChops.multiply(mask, seams.getchannel("A")))
    layer = Image.alpha_composite(layer, seams_masked)

    # 구멍 안쪽 그림자 테두리
    ring = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(ring).ellipse((cx - hole, cy - hole, cx + hole, cy + hole), outline=(20, 60, 140, 160), width=w)
    layer = Image.alpha_composite(layer, ring)

    # 그림자
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sh.paste((5, 15, 40, 150), (0, 0), mask)
    sh = sh.filter(ImageFilter.GaussianBlur(S * 0.02))
    img.alpha_composite(sh, (int(S * 0.008), int(S * 0.02)))
    img.alpha_composite(layer)


def draw_photo(img, cx, cy, size, angle):
    """하얀 테두리 사진 카드: 하늘, 산, 해."""
    w = int(size)
    h = int(size * 0.86)
    card = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(card)
    rad = int(size * 0.1)
    d.rounded_rectangle((0, 0, w - 1, h - 1), radius=rad, fill=(255, 255, 255, 255))
    pad = int(size * 0.1)
    inner = (pad, pad, w - pad, h - pad)
    iw, ih = inner[2] - inner[0], inner[3] - inner[1]
    sky = gradient((iw, ih), [(0, (150, 214, 255)), (1, (214, 238, 255))], 90).convert("RGBA")
    sd = ImageDraw.Draw(sky)
    sd.ellipse((iw * 0.6, ih * 0.12, iw * 0.84, ih * 0.38), fill=(255, 186, 74, 255))
    sd.polygon([(0, ih), (iw * 0.38, ih * 0.38), (iw * 0.72, ih)], fill=(74, 146, 236, 255))
    sd.polygon([(iw * 0.35, ih), (iw * 0.68, ih * 0.55), (iw, ih * 0.9), (iw, ih)], fill=(50, 116, 214, 255))
    m = Image.new("L", (iw, ih), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, iw - 1, ih - 1), radius=int(rad * 0.5), fill=255)
    card.paste(sky, (inner[0], inner[1]), m)
    card = card.rotate(angle, resample=Image.BICUBIC, expand=True)
    pad = int(size * 0.3)
    shadow = Image.new("RGBA", (card.width + pad * 2, card.height + pad * 2), (0, 0, 0, 0))
    shadow.paste((5, 15, 40, 140), (pad, pad), card.getchannel("A"))
    shadow = shadow.filter(ImageFilter.GaussianBlur(size * 0.06))
    x, y = int(cx - card.width / 2), int(cy - card.height / 2)
    img.alpha_composite(shadow, (x - pad + int(size * 0.03), y - pad + int(size * 0.06)))
    img.alpha_composite(card, (x, y))


def logo(scale=1.0, off=(0, 0)):
    """투명 바탕에 퍼즐 핀 + 사진 카드."""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    r = S * 0.25 * scale
    cx = S * 0.45 + off[0]
    cy = S * 0.40 + off[1] - (1 - scale) * S * 0.02
    draw_pin(img, cx, cy, r)
    draw_photo(img, cx + r * 0.92, cy - r * 0.62, r * 0.95, 12)
    return img


def background():
    """남색 바탕 + 옅은 지도 선."""
    bg = gradient((S, S), [(0, (40, 62, 100)), (1, (18, 30, 54))], 60).convert("RGBA")
    lines = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(lines)
    rnd = random.Random(7)
    for _ in range(16):
        x, y = rnd.uniform(-100, S + 100), rnd.uniform(-100, S + 100)
        a = rnd.uniform(0, math.pi)
        pts = []
        for _ in range(6):
            pts.append((x, y))
            a += rnd.uniform(-0.5, 0.5)
            step = rnd.uniform(120, 260)
            x += math.cos(a) * step
            y += math.sin(a) * step
        d.line(pts, fill=(110, 150, 210, 60), width=int(S * 0.012), joint="curve")
    bg.alpha_composite(lines)
    return bg


def rounded(img, radius):
    m = Image.new("L", img.size, 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, img.width - 1, img.height - 1), radius=radius, fill=255)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), m)
    return out


def full_icon(round_shape=False):
    bg = background()
    bg.alpha_composite(logo(0.92, (S * 0.035, S * 0.07)))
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
    lg = logo()
    bbox = lg.getbbox()
    side = max(bbox[2] - bbox[0], bbox[3] - bbox[1])
    cx, cy = (bbox[0] + bbox[2]) // 2, (bbox[1] + bbox[3]) // 2
    pad = side // 2 + 8
    sq = lg.crop((cx - pad, cy - pad, cx + pad, cy + pad))
    save(sq, os.path.join(SPIKE, "assets", "logo.png"), 256)

    icon = full_icon()
    icon_round = full_icon(True)
    # 적응형 아이콘: 앞면은 가운데 66% 안전 영역 안에 로고
    fg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    small = logo(0.92, (S * 0.035, S * 0.07)).resize((int(S * 0.66), int(S * 0.66)), Image.LANCZOS)
    fg.alpha_composite(small, (int(S * 0.17), int(S * 0.17)))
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
    # 확인용 큰 그림
    preview = Image.new("RGBA", (S * 2, S), (14, 22, 38, 255))
    preview.alpha_composite(icon.resize((S - 80, S - 80)), (40, 40))
    preview.alpha_composite(sq.resize((S - 200, S - 200)), (S + 100, 100))
    preview.convert("RGB").save("/tmp/pinpiece_icon_preview.png")


if __name__ == "__main__":
    main()
