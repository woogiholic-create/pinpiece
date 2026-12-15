#!/usr/bin/env python3
"""GeoNames 덤프를 앱에 넣을 오프라인 도시 DB(SQLite)로 바꾼다.

입력 (https://download.geonames.org/export/dump/ 에서 받기, CC BY 4.0 — 앱 안에 출처 표기 필요):
  cities1000.txt      인구 1000명 이상 도시
  alternateNamesV2.txt 다국어 이름 (alternateNamesV2.zip 압축 해제)
  countryInfo.txt     나라 정보
  airports.csv        (선택) 공항 위치, https://raw.githubusercontent.com/davidmegginson/ourairports-data/main/airports.csv (퍼블릭 도메인)

사용:
  python3 build_city_db.py --dump DIR --out ../spike/assets/cities.sqlite [--langs ko,en,ja,zh]
"""
import argparse
import csv
import os
import sqlite3
import sys

csv.field_size_limit(sys.maxsize)


def read_tsv(path):
    with open(path, encoding="utf-8", newline="") as f:
        for row in csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE):
            if not row or row[0].startswith("#"):
                continue
            yield row


def load_countries(path):
    """countryInfo.txt: 0 ISO, 4 Country, 16 geonameid."""
    countries = {}
    for r in read_tsv(path):
        if len(r) < 17 or not r[16]:
            continue
        countries[r[0]] = {"geonameid": int(r[16]), "name_en": r[4]}
    return countries


def load_cities(path):
    """cities1000.txt: 0 geonameid, 1 name, 4 lat, 5 lon, 7 feature code, 8 country, 14 population, 17 timezone."""
    cities = {}
    for r in read_tsv(path):
        if len(r) < 18:
            continue
        cities[int(r[0])] = {
            "name_en": r[1],
            "lat": float(r[4]),
            "lon": float(r[5]),
            "feature": r[7],
            "country": r[8],
            "population": int(r[14] or 0),
            "timezone": r[17],
        }
    return cities


def load_alt_names(path, wanted_ids, langs):
    """alternateNamesV2.txt: 1 geonameid, 2 lang, 3 name, 4 preferred, 5 short, 6 colloquial, 7 historic.

    언어별로 하나만 고른다: 대표 이름(preferred) > 일반 이름. 약칭·구어·옛 이름은 건너뜀.
    """
    best = {}  # (id, lang) -> (score, name)
    for r in read_tsv(path):
        if len(r) < 8:
            continue
        lang = r[2]
        if lang not in langs:
            continue
        gid = int(r[1])
        if gid not in wanted_ids:
            continue
        if r[5] == "1" or r[6] == "1" or r[7] == "1":
            continue
        score = 2 if r[4] == "1" else 1
        key = (gid, lang)
        if key not in best or score > best[key][0]:
            best[key] = (score, r[3])
    out = {k: v[1] for k, v in best.items()}
    # 한국어 이름 끝의 " 시"(오사카 시, 뉴욕 시)는 떼어 둔다. 붙여 쓴 "서울특별시"는 그대로.
    for k, v in out.items():
        if k[1] == "ko" and len(v) > 3 and v.endswith(" 시"):
            out[k] = v[:-2]
    return out


def load_airports(path):
    """OurAirports airports.csv → (iata, lat, lon, 나라, 크기). 정기 노선이 있는 large/medium 공항만."""
    if not os.path.exists(path):
        print("airports.csv 없음: 공항 표는 비워 둠")
        return []
    out = []
    with open(path, encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            if r.get("type") not in ("large_airport", "medium_airport"):
                continue
            if r.get("scheduled_service") != "yes" or not r.get("iata_code"):
                continue
            try:
                lat, lon = float(r["latitude_deg"]), float(r["longitude_deg"])
            except (KeyError, ValueError):
                continue
            out.append((r["iata_code"], lat, lon, r.get("iso_country", ""), "large" if r["type"] == "large_airport" else "medium"))
    print(f"공항 {len(out)}곳")
    return out


def build(dump_dir, out_path, langs):
    countries = load_countries(os.path.join(dump_dir, "countryInfo.txt"))
    cities = load_cities(os.path.join(dump_dir, "cities1000.txt"))
    wanted = set(cities) | {c["geonameid"] for c in countries.values()}
    alt = load_alt_names(os.path.join(dump_dir, "alternateNamesV2.txt"), wanted, set(langs))

    if os.path.exists(out_path):
        os.remove(out_path)
    db = sqlite3.connect(out_path)
    name_cols = ", ".join(f"name_{l} TEXT" for l in langs if l != "en")
    db.execute(f"CREATE TABLE country (code TEXT PRIMARY KEY, name_en TEXT NOT NULL, {name_cols})")
    db.execute(
        "CREATE TABLE city (id INTEGER PRIMARY KEY, lat REAL NOT NULL, lon REAL NOT NULL, "
        f"country_code TEXT NOT NULL, timezone TEXT, population INTEGER, name_en TEXT NOT NULL, {name_cols})"
    )
    other = [l for l in langs if l != "en"]
    for code, c in countries.items():
        en = alt.get((c["geonameid"], "en"), c["name_en"])
        db.execute(
            f"INSERT INTO country (code, name_en{''.join(', name_' + l for l in other)}) VALUES (?, ?{', ?' * len(other)})",
            [code, en] + [alt.get((c["geonameid"], l)) for l in other],
        )
    for gid, c in cities.items():
        db.execute(
            "INSERT INTO city (id, lat, lon, country_code, timezone, population, name_en"
            f"{''.join(', name_' + l for l in other)}) VALUES (?, ?, ?, ?, ?, ?, ?{', ?' * len(other)})",
            [gid, c["lat"], c["lon"], c["country"], c["timezone"], c["population"], c["name_en"]]
            + [alt.get((gid, l)) for l in other],
        )
    db.execute("CREATE INDEX city_latlon ON city (lat, lon)")
    # 출국·귀국 때 공항에서 찍은 사진을 여행에 묶으려고 쓰는 공항 위치(OurAirports, 퍼블릭 도메인).
    # 정기 노선이 있는 큰·중간 공항만. 파일이 없으면 빈 표(앱은 공항 묶기를 건너뛴다).
    db.execute("CREATE TABLE airport (iata TEXT, lat REAL NOT NULL, lon REAL NOT NULL, country_code TEXT, size TEXT)")
    for a in load_airports(os.path.join(dump_dir, "airports.csv")):
        db.execute("INSERT INTO airport (iata, lat, lon, country_code, size) VALUES (?, ?, ?, ?, ?)", a)
    db.execute("CREATE INDEX airport_latlon ON airport (lat, lon)")
    db.commit()
    db.execute("VACUUM")
    db.close()
    return len(countries), len(cities)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--dump", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--langs", default="ko,en,ja,zh")
    a = p.parse_args()
    langs = a.langs.split(",")
    if "en" not in langs:
        langs.insert(0, "en")
    n_country, n_city = build(a.dump, a.out, langs)
    size = os.path.getsize(a.out) / 1e6
    print(f"countries={n_country} cities={n_city} size={size:.1f}MB -> {a.out}")


if __name__ == "__main__":
    main()
