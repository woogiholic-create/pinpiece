import os, sys, unittest
sys.path.insert(0, os.path.dirname(__file__))
import make_apk as m

BASE = '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <application\n        android:label="spike"\n        android:icon="@mipmap/ic_launcher">\n    </application>\n</manifest>\n'


class BackupTest(unittest.TestCase):
    def test_adds_backup_off(self):
        s = m.patch_backup(BASE)
        self.assertIn('android:allowBackup="false"', s)
        self.assertIn('android:fullBackupContent="false"', s)
        self.assertIn('android:label="spike"', s)

    def test_turns_existing_true_off(self):
        s = m.patch_backup(BASE.replace('<application', '<application android:allowBackup="true"'))
        self.assertNotIn('allowBackup="true"', s)
        self.assertEqual(s.count('android:allowBackup='), 1)

    def test_idempotent(self):
        once = m.patch_backup(BASE)
        self.assertEqual(m.patch_backup(once), once)


if __name__ == "__main__":
    unittest.main()
