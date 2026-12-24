import os, sys, unittest
sys.path.insert(0, os.path.dirname(__file__))
import make_ios as m


class IosTest(unittest.TestCase):
    def test_info_has_photo_texts_and_keeps_existing(self):
        i = m.patch_info({"CFBundleDisplayName": "Spike", "LSRequiresIPhoneOS": True})
        self.assertEqual(i["CFBundleDisplayName"], "PinPiece")
        self.assertTrue(i["LSRequiresIPhoneOS"])
        self.assertTrue(i["NSPhotoLibraryUsageDescription"])
        self.assertTrue(i["NSPhotoLibraryAddUsageDescription"])
        self.assertEqual(i["CFBundleLocalizations"], ["ko", "en"])

    def test_pbxproj(self):
        s = ("PRODUCT_BUNDLE_IDENTIFIER = dev.pinpiece.spike;\n"
             "PRODUCT_BUNDLE_IDENTIFIER = dev.pinpiece.spike.RunnerTests;\n"
             "IPHONEOS_DEPLOYMENT_TARGET = 13.0;\n")
        want = ("PRODUCT_BUNDLE_IDENTIFIER = app.travels.pinpiece;\n"
                "PRODUCT_BUNDLE_IDENTIFIER = app.travels.pinpiece.RunnerTests;\n"
                "IPHONEOS_DEPLOYMENT_TARGET = 16.0;\n")
        self.assertEqual(m.patch_pbxproj(s), want)
        self.assertEqual(m.patch_pbxproj(want), want)

    def test_podfile(self):
        want = "platform :ios, '16.0'\nuse_frameworks!\n"
        self.assertEqual(m.patch_podfile("# platform :ios, '13.0'\nuse_frameworks!\n"), want)
        self.assertEqual(m.patch_podfile(want), want)


if __name__ == "__main__":
    unittest.main()
