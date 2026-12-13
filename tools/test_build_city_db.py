import os, sqlite3, sys, tempfile, unittest
sys.path.insert(0, os.path.dirname(__file__))
import build_city_db as b

FIX = os.path.join(os.path.dirname(__file__), "fixtures")

class BuildTest(unittest.TestCase):
    def test_build(self):
        out = os.path.join(tempfile.mkdtemp(), "c.sqlite")
        n_country, n_city = b.build(FIX, out, ["en", "ko", "ja", "zh"])
        self.assertEqual((n_country, n_city), (2, 3))
        db = sqlite3.connect(out)
        q = lambda s, *a: db.execute(s, a).fetchone()
        self.assertEqual(q("SELECT name_ko, name_ja FROM city WHERE id=1853909"), ("오사카", "大阪市"))
        # 약칭(교)은 건너뛰고, 옛 이름(京都市 historic)은 빠진다
        self.assertEqual(q("SELECT name_ko, name_ja FROM city WHERE id=1857910"), ("교토", None))
        self.assertEqual(q("SELECT name_ko, name_en FROM country WHERE code='JP'"), ("일본", "Japan"))
        # 앱이 쓰는 질의 모양 그대로
        row = q("SELECT COALESCE(c.name_ko, c.name_en), COALESCE(k.name_ko, k.name_en) FROM city c "
                "JOIN country k ON k.code=c.country_code WHERE c.lat BETWEEN 34 AND 36 AND c.lon BETWEEN 128.5 AND 129.5")
        self.assertEqual(row, ("부산", "대한민국"))

if __name__ == "__main__":
    unittest.main()
