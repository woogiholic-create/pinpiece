#!/usr/bin/env python3
"""에뮬레이터 자동 테스트용 시험 사진을 만든다(가짜 위치·날짜, 실제 사진 없음).

사용법: python3 tools/e2e/make_test_photos.py --out /tmp/e2e [--lang ko --home KR] [--take-received]
  /tmp/e2e/files/<기기 폴더>/<파일>  : adb push 로 /sdcard/<기기 폴더>/ 에 넣을 사진
  /tmp/e2e/spec.json                 : 사진마다 넣을 폴더, 기대 결과, 이유(integration_test 에 넘김)

날짜는 오늘 기준 며칠 전으로 정한다(앱 기본 기간 '지난 1달' 안에 들도록).
집 나라는 에뮬레이터 지역을 따른다(기본 미국, 한국어 환경은 한국). 일본·프랑스 사진은 언제나 '여행'.
--lang 은 폴더 이름 언어(앱 언어), --take-received 는 설정 "받은 사진도 여행 폴더에 넣기"(카톡·퀵쉐어)를 켠 경우.
"""
import argparse
import json
import os
import struct
from datetime import datetime, timedelta, timezone

from PIL import Image, ImageDraw

TOKYO = (35.6812, 139.7671)
OSAKA = (34.6937, 135.5023)
PARIS = (48.8566, 2.3522)
NEWYORK = (40.7128, -74.0060)
SEOUL = (37.5665, 126.9780)
# 공항(터미널 근처). 앱은 큰 공항 5km 안을 공항으로 본다.
JFK = (40.6413, -73.7781)
ICN = (37.4492, 126.4508)
DXB = (25.2528, 55.3644)


def _dms(v):
    v = abs(v)
    d = int(v)
    m = int((v - d) * 60)
    s = round(((v - d) * 60 - m) * 60, 2)
    return (float(d), float(m), float(s))


def make(path, when, gps=None, exif_date=True, png=False, label=""):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img = Image.new("RGB", (640, 480), (90 + hash(label) % 120, 140, 200))
    ImageDraw.Draw(img).text((20, 20), label or os.path.basename(path), fill=(255, 255, 255))
    if png:
        img.save(path, "PNG")
    else:
        exif = Image.Exif()
        stamp = when.strftime("%Y:%m:%d %H:%M:%S")
        if exif_date:
            exif[0x0132] = stamp  # DateTime
            ifd = exif.get_ifd(0x8769)
            ifd[0x9003] = stamp  # DateTimeOriginal
            ifd[0x9004] = stamp  # DateTimeDigitized
        if gps:
            lat, lon = gps
            g = exif.get_ifd(0x8825)
            g[0] = b"\x02\x02\x00\x00"
            g[1] = "N" if lat >= 0 else "S"
            g[2] = _dms(lat)
            g[3] = "E" if lon >= 0 else "W"
            g[4] = _dms(lon)
        img.save(path, "JPEG", exif=exif, quality=80)
    ts = when.replace(tzinfo=timezone.utc).timestamp()
    os.utime(path, (ts, ts))


VIDEO_TEMPLATE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "clip_blank.mp4")


def make_video(path, when, gps=None, label=""):
    """1초짜리 시험 동영상. 찍은 날짜(mvhd 등)와 위치(udta/©xyz, ISO 6709)를 넣는다.
    폰 카메라처럼 동영상 안에 위치를 적는다. ffmpeg 없이 견본 파일 바이트만 고친다."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    d = bytearray(open(VIDEO_TEMPLATE, "rb").read())
    secs = int((when.replace(tzinfo=timezone.utc) - datetime(1904, 1, 1, tzinfo=timezone.utc)).total_seconds())
    for box in (b"mvhd", b"tkhd", b"mdhd"):
        i = d.find(box)
        assert i > 0 and d[i + 4] == 0, box  # 버전 0: 4바이트 날짜
        d[i + 8:i + 16] = struct.pack(">II", secs, secs)
    if gps:
        txt = ("%+08.4f%+09.4f/" % gps).encode()
        xyz = struct.pack(">I4sHH", 12 + len(txt), b"\xa9xyz", len(txt), 0x15C7) + txt
        moov = d.find(b"moov") - 4
        udta = d.find(b"udta") - 4
        moov_size = struct.unpack(">I", d[moov:moov + 4])[0]
        udta_size = struct.unpack(">I", d[udta:udta + 4])[0]
        assert moov + moov_size == len(d) and udta + udta_size == len(d), "udta must end the file"
        d[moov:moov + 4] = struct.pack(">I", moov_size + len(xyz))
        d[udta:udta + 4] = struct.pack(">I", udta_size + len(xyz))
        d += xyz
    open(path, "wb").write(d)
    ts = when.replace(tzinfo=timezone.utc).timestamp()
    os.utime(path, (ts, ts))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--lang", default="en", choices=["en", "ko"])
    ap.add_argument("--home", default="US", choices=["US", "KR"])
    ap.add_argument("--take-received", action="store_true")
    a = ap.parse_args()
    names = {"en": {"JP": "Japan", "FR": "France", "US": "United States"},
             "ko": {"JP": "일본", "FR": "프랑스", "US": "미국"}}[a.lang]
    JP, FR, US = names["JP"], names["FR"], names["US"]
    take = a.take_received
    files = os.path.join(a.out, "files")
    today = datetime.now(timezone.utc).replace(tzinfo=None, hour=0, minute=0, second=0, microsecond=0)

    def day(n, h, m=0):
        return today - timedelta(days=n) + timedelta(hours=h, minutes=m)

    def ymd(t, sep="_"):
        return t.strftime("%Y%m%d") + sep + t.strftime("%H%M%S")

    spec = []

    def add(dir_, name, when, expect, why, **kw):
        if name.endswith(".mp4"):
            make_video(os.path.join(files, dir_, name), when, label=name, **kw)
        else:
            make(os.path.join(files, dir_, name), when, label=name, **kw)
        spec.append({"name": name, "dir": dir_, "expect": expect, "why": why})

    cam = "DCIM/Camera"
    # 일본 여행(20~18일 전): 카메라 GPS 사진
    for n, h, m, at in [(20, 10, 0, TOKYO), (20, 10, 5, TOKYO), (20, 15, 0, TOKYO), (18, 12, 0, OSAKA), (18, 12, 10, OSAKA)]:
        t = day(n, h, m)
        add(cam, f"IMG_{ymd(t)}.jpg", t, JP, "카메라 GPS 사진(일본 여행)", gps=at)
    # 일본 여행 중 GPS 없이 찍은 카메라 사진 3장(연달아) → 위치 없는 묶음으로 일본 여행에 맞춰져 들어가야 함
    for m in (0, 3, 6):
        t = day(19, 11, m)
        add(cam, f"IMG_{ymd(t)}.jpg", t, JP, "GPS 없는 카메라 사진(일본 여행 중)")
    # 일본 여행 중 찍은 동영상: 위치가 동영상 안에 적힌 것과 없는 것 → 둘 다 사진과 같이 일본 폴더로
    t = day(20, 10, 2)
    add(cam, f"VID_{ymd(t)}.mp4", t, JP, "카메라 동영상(위치 있음, 일본 여행)", gps=TOKYO)
    t = day(19, 11, 4)
    add(cam, f"VID_{ymd(t)}.mp4", t, JP, "카메라 동영상(위치 없음, 일본 여행 중)")
    # 일본 여행 중 화면 캡처 → 옮기면 안 됨
    t = day(19, 13)
    add("Pictures/Screenshots", f"Screenshot_{ymd(t, '-')}.png", t, "stay", "화면 캡처(일본 여행 중)", png=True)
    # 일본 여행 중 위치가 붙은 캡처(이름이 '캡처') → 위치가 있어도 옮기면 안 됨
    t = day(19, 14)
    add("Pictures", f"캡처_{ymd(t)}.jpg", t, "stay", "위치 있는 캡처(일본 여행 중)", gps=TOKYO)
    # 내려받은 폴더에 복사된 GPS 사진(일본 여행 중) → 위치가 있으니 일본 폴더
    t = day(19, 9)
    add("Download", "tokyo_copy.jpg", t, JP, "다운로드 폴더의 복사본(GPS 있음)", gps=TOKYO)

    # 프랑스 여행(8~6일 전): 픽셀 카메라 이름
    for n, h, m in [(8, 9, 0), (8, 13, 0), (7, 10, 0), (6, 16, 0), (6, 17, 0)]:
        t = day(n, h, m)
        add(cam, f"PXL_{ymd(t)}000.jpg", t, FR, "카메라 GPS 사진(프랑스 여행)", gps=PARIS)
    # 출국·귀국 공항 사진 → 공항 나라가 아니라 그 앞뒤에 다녀온 프랑스 여행 폴더로
    home_airport = JFK if a.home == "US" else ICN
    t = day(9, 20)
    add(cam, f"IMG_{ymd(t)}.jpg", t, FR, "출국 공항 사진(집 나라 공항, 프랑스 여행 전날)", gps=home_airport)
    t = day(8, 3)
    add(cam, f"IMG_{ymd(t)}.jpg", t, FR, "경유지 공항 사진(두바이, 프랑스 가는 길)", gps=DXB)
    t = day(5, 9)
    add(cam, f"IMG_{ymd(t)}.jpg", t, FR, "귀국 공항 사진(집 나라 공항, 프랑스 여행 다음 날)", gps=home_airport)
    # 공항으로 안 잡히는 집 나라 사진: 출국·귀국 날 가까운 시간이면 프랑스 여행, 하루보다 멀면 그대로
    home_city = NEWYORK if a.home == "US" else SEOUL
    t = day(9, 17)
    add(cam, f"IMG_{ymd(t)}.jpg", t, FR, "출국 날 공항 가는 길(집 나라 시내, 공항 사진 3시간 전)", gps=home_city)
    t = day(5, 12)
    add(cam, f"IMG_{ymd(t)}.jpg", t, FR, "귀국 날 집에 와서(집 나라 시내, 공항 사진 3시간 뒤)", gps=home_city)
    t = day(7, 12)
    add(cam, f"IMG_{ymd(t)}.jpg", t, FR, "여행 중 위치가 집 나라로 잡힌 사진", gps=home_city)
    t = day(10, 8)
    add(cam, f"IMG_{ymd(t)}.jpg", t, "stay", "출국 이틀 전 집 나라 사진(여행과 무관)", gps=home_city)
    # 여행 중 카톡으로 받은 사진(위치·사진 정보 없음, 이름에 날짜) → 설정을 켜면 프랑스, 끄면(기본) 그대로
    for s in ("140000123", "140100456"):
        t = day(7, 14)
        add("Pictures/KakaoTalk", f"KakaoTalk_{t.strftime('%Y%m%d')}_{s}.jpg", t, FR if take else "stay",
            f"카톡으로 받은 사진(프랑스 여행 중, 받은 사진 넣기 {'켬' if take else '끔'})", exif_date=False)
    # 여행 중 퀵쉐어로 받은 사진(위치 있음) → 설정을 켜면 프랑스, 끄면(기본) 그대로
    t = day(7, 11)
    add("Download/Quick Share", f"IMG_{ymd(t)}_qs.jpg", t, FR if take else "stay",
        f"퀵쉐어로 받은 GPS 사진(프랑스 여행 중, 받은 사진 넣기 {'켬' if take else '끔'})", gps=PARIS)
    # 여행 끝나고 3일 뒤 카톡으로 받은 사진 → 처음엔 빼 두므로 그대로
    for s in ("200000111", "200030222"):
        t = day(3, 20)
        add("Pictures/KakaoTalk", f"KakaoTalk_{t.strftime('%Y%m%d')}_{s}.jpg", t, "stay",
            "여행 끝나고 받은 카톡 사진(처음엔 빼 둠)", exif_date=False)
    # 사진 정보가 지워진 카메라 사진(이름에만 날짜, 파일 시각은 오늘) → 이름 날짜로 프랑스 여행
    t = day(7, 15)
    path_name = f"IMG_{ymd(t)}.jpg"
    make(os.path.join(files, cam, path_name), datetime.now(timezone.utc).replace(tzinfo=None) - timedelta(hours=1),
         label=path_name, exif_date=False)
    spec.append({"name": path_name, "dir": cam, "expect": FR, "why": "사진 정보 없는 사진(파일 이름 날짜로 맞춤)"})

    # 두 여행 사이 뉴욕 GPS 사진 → 집이 미국이면 국내라 그대로, 집이 한국이면 미국 여행
    for m in (0, 5):
        t = day(12, 12, m)
        if a.home == "US":
            add(cam, f"IMG_{ymd(t)}.jpg", t, "stay", "집(국내) GPS 사진", gps=NEWYORK)
        else:
            add(cam, f"IMG_{ymd(t)}.jpg", t, US, "미국 GPS 사진(집이 한국이라 해외 여행)", gps=NEWYORK)
    # 처음엔 고르지 않는 다른 폴더의 파리 GPS 사진(25일 전): 정리를 마친 뒤 '정리한 폴더 + 이 폴더'를 고르면
    # '이대로 정리 실행'은 새로 정리할 폴더 1개만 세야 한다(정리한 폴더는 세지 않음). 결과 목록에는 넣지 않는다.
    t = day(25, 11)
    make(os.path.join(files, "Pictures/e2e_more", f"IMG_{ymd(t)}_more.jpg"), t, label="more", gps=PARIS)

    # 두 여행 사이에 내려받은 위치 없는 그림 → 어느 여행인지 모르니 그대로
    t = day(12, 18)
    add("Download", "flyer_sale.jpg", t, "stay", "다운로드한 위치 없는 그림(여행과 무관)")
    # 기간 밖(60일 전) 도쿄 사진 → 지난 1달만 보므로 그대로
    t = day(60, 10)
    add(cam, f"IMG_{ymd(t)}.jpg", t, "stay", "기간 밖(60일 전) 일본 사진", gps=TOKYO)

    with open(os.path.join(a.out, "spec.json"), "w", encoding="utf-8") as f:
        json.dump(spec, f, ensure_ascii=False, indent=1)
    print(f"시험 사진 {len(spec)}장 → {files}")


if __name__ == "__main__":
    main()
