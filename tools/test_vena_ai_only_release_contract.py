from pathlib import Path
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


class VenaAiOnlyReleaseContractTests(unittest.TestCase):
    def test_android_builds_only_vena_meta_application(self):
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        self.assertNotIn("productFlavors", gradle)
        self.assertIn("applicationId = 'info.screenreaders.vena'", gradle)
        self.assertIn("implementation project(':meta-wearables')", gradle)
        self.assertNotIn("metaImplementation", gradle)
        self.assertIn("minSdk = 29", gradle)
        self.assertIn("testInstrumentationRunner = 'androidx.test.runner.AndroidJUnitRunner'", gradle)
        self.assertIn("sourceSets", gradle)
        self.assertIn("main.java.setSrcDirs(['src/main/java', 'src/meta/java'])", gradle)
        self.assertIn("main.res.setSrcDirs(['src/main/res'])", gradle)
        self.assertTrue((ROOT / "app/src/main/AndroidManifest.xml").is_file())
        self.assertIn("main.manifest.srcFile 'src/main/AndroidManifest.xml'", gradle)
        self.assertTrue((ROOT / "app/src/meta/AndroidManifest.xml").is_file())
        self.assertIn("androidTest.java.srcDir 'src/androidTestMeta/java'", gradle)
        self.assertIn("androidTestImplementation 'com.meta.wearable:mwdat-mockdevice:1.1.1'", gradle)

    def test_android_no_longer_builds_standard_source_or_main_app_resources(self):
        standard_source = ROOT / "app/src/standard"
        self.assertFalse(standard_source.exists(), "Android Standard flavor sources/resources remain.")
        main_resources = ROOT / "app/src/main/res"
        self.assertTrue(main_resources.is_dir())
        self.assertIn('<string name="app_name" translatable="false">Vena AI</string>',
                      (main_resources / "values/strings.xml").read_text(encoding="utf-8"))
        meta_resources = ROOT / "app/src/meta/res"
        self.assertTrue(meta_resources.is_dir())

    def test_android_fallback_localizations_match_vena_ai_brand(self):
        for path in [ROOT / "app/src/meta/res/values/strings.xml"]:
            root = ET.parse(path).getroot()
            app_name = next((node.text for node in root if node.attrib.get("name") == "app_name"), None)
            self.assertEqual("Vena AI", app_name, f"Wrong app label in {path}")

    def test_apple_exposes_vena_meta_and_preserves_desktop_target(self):
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        self.assertIn("Proactiview-iOS-Meta:", project)
        self.assertNotIn("Proactiview-iOS:\n", project)
        self.assertNotIn("Proactiview-iOSTests:", project)
        self.assertNotIn("Proactiview-iOSUITests:", project)
        self.assertIn("Proactiview-iOS-MetaTests:", project)
        self.assertIn("Proactiview-iOS-MetaUITests:", project)
        target = project.split("Proactiview-iOS-Meta:", 1)[1].split("Proactiview-macOS:", 1)[0]
        self.assertIn("product: MWDATCore", target)
        self.assertIn("product: MWDATCamera", target)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: info.screenreaders.vena", target)
        self.assertIn("- Proactiview-iOS-MetaUITests", target)
        ui_test_target = project.split("Proactiview-iOS-MetaUITests:", 1)[1]
        self.assertIn("- UITests", ui_test_target)
        self.assertIn("TEST_TARGET_NAME: Proactiview-iOS-Meta", ui_test_target)
        self.assertIn("performAccessibilityAudit", (ROOT / "Apple/UITests/AccessibilityAuditTests.swift").read_text(encoding="utf-8"))
        desktop = project.split("Proactiview-macOS:\n", 1)[1]
        self.assertIn("platform: macOS", desktop)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: pl.proactivelive.app", desktop)
        self.assertIn("MARKETING_VERSION: 4.1.0", desktop)

    def test_apple_workflow_runs_only_the_meta_scheme(self):
        workflow = (ROOT / ".github/workflows/ios-meta-build.yml").read_text(encoding="utf-8")
        self.assertIn("SCHEMES=(Proactiview-iOS-Meta)", workflow)
        self.assertNotIn("SCHEMES=(Proactiview-iOS Proactiview-iOS-Meta)", workflow)
        self.assertIn("Proactiview-iOS-Meta-tests.log", workflow)
        self.assertIn("Proactiview-iOS-Meta-tests.xcresult", workflow)
        self.assertNotIn("Proactiview-iOS-tests.log", workflow)
        self.assertNotIn("Proactiview-iOS-tests.xcresult", workflow)

    def test_repo_build_docs_no_longer_direct_to_standard_mobile_apps(self):
        root_readme = (ROOT / "README.md").read_text(encoding="utf-8")
        apple_readme = (ROOT / "Apple/README.md").read_text(encoding="utf-8")
        self.assertNotIn(":app:assembleStandard", root_readme + apple_readme)
        self.assertNotIn("Proactiview-iOS`", apple_readme)
        self.assertIn("-scheme Proactiview-macOS", apple_readme)
        self.assertIn("Proactiview-iOS-Meta`", apple_readme)
        self.assertIn("macOS desktop target is retained separately", apple_readme)
        self.assertNotIn("pl.proactivelive.app.debug", apple_readme)
        self.assertIn("one mobile Android application: Vena AI", root_readme)


if __name__ == "__main__":
    unittest.main(verbosity=2)
