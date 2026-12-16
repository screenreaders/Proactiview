#!/usr/bin/env python3
"""Static source contracts for iOS CI and accessibility wiring.

These checks do not replace Xcode/XCTest runtime verification.
"""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
WORKFLOW_PATH = ROOT / ".github/workflows/ios-meta-build.yml"


def workflow_step(name: str) -> str:
    workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
    marker = f"      - name: {name}\n"
    _, remainder = workflow.split(marker, 1)
    return remainder.split("\n      - name: ", 1)[0]


def release_properties() -> dict[str, str]:
    path = ROOT / "version.properties"
    values: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.lstrip().startswith("#"):
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip()
    return values


class MetaSimulatorSigningTests(unittest.TestCase):
    def test_both_xctest_schemes_pass_before_archive_and_ipa_packaging(self) -> None:
        workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
        test_step = workflow_step("Run both iOS test targets on an iOS simulator")
        archive_step = workflow_step("Archive unsigned iPhone app")
        package_step = workflow_step("Validate archive and package unsigned IPA")
        upload_step = workflow_step("Upload IPA and verification records")

        self.assertLess(workflow.index("Run both iOS test targets on an iOS simulator"), workflow.index("Archive unsigned iPhone app"))
        self.assertLess(workflow.index("Archive unsigned iPhone app"), workflow.index("Validate archive and package unsigned IPA"))
        self.assertIn("SCHEMES=(Proactiview-iOS Proactiview-iOS-Meta)", test_step)
        self.assertIn("exit \"$OVERALL_STATUS\"", test_step)
        failure_upload_step = workflow_step("Upload XCTest logs after failure")
        self.assertIn("if: success()", upload_step, "IPA upload must require success of every prior step.")
        self.assertIn(".ipa", upload_step)
        self.assertIn("if: failure()", failure_upload_step)
        self.assertNotIn(".ipa", failure_upload_step, "Failure-path upload must never include IPA.")
        self.assertIn("Proactiview-iOS-tests.log", failure_upload_step)
        self.assertIn("Proactiview-iOS-Meta-tests.log", failure_upload_step)
        self.assertIn("test -s \"$IPA\"", package_step)

    def test_simulator_tests_use_ad_hoc_signing_without_disabling_signing(self) -> None:
        test_step = workflow_step("Run both iOS test targets on an iOS simulator")

        self.assertIn('CODE_SIGN_IDENTITY="-"', test_step)
        self.assertNotIn("CODE_SIGNING_ALLOWED=NO", test_step)
        self.assertNotIn("CODE_SIGNING_REQUIRED=NO", test_step)

    def test_unsigned_archive_remains_unsigned(self) -> None:
        archive_step = workflow_step("Archive unsigned iPhone app")

        self.assertIn("CODE_SIGNING_ALLOWED=NO", archive_step)
        self.assertIn("CODE_SIGNING_REQUIRED=NO", archive_step)
        self.assertIn("CODE_SIGN_IDENTITY=", archive_step)


class MobileVersionContractTests(unittest.TestCase):
    def test_gradle_accepts_only_semantic_zero_major_versions(self) -> None:
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        match = re.search(r"def appVersionPattern = ~/([^/]+)/", gradle)
        self.assertIsNotNone(match, "Gradle must define a strict 0.x.y version pattern.")
        if match is None:
            return
        pattern = re.compile(match.group(1))
        for valid in ("0.0.0", "0.1.0", "0.999999.2"):
            with self.subTest(valid=valid):
                self.assertIsNotNone(pattern.fullmatch(valid))
        for invalid in ("1.0.0", "0.01.0", "0.1", "0.1.0-beta", "0.x.0"):
            with self.subTest(invalid=invalid):
                self.assertIsNone(pattern.fullmatch(invalid))
        self.assertIn("appVersion ==~ appVersionPattern", gradle)

    def test_gradle_requires_positive_decimal_build_and_android_version_code(self) -> None:
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        match = re.search(r"def positiveIntegerPattern = ~/([^/]+)/", gradle)
        self.assertIsNotNone(match, "Gradle must define a strict positive-integer pattern.")
        if match is None:
            return
        pattern = re.compile(match.group(1))
        for valid in ("1", "4", "25", "2147483647"):
            with self.subTest(valid=valid):
                self.assertIsNotNone(pattern.fullmatch(valid))
        for invalid in ("", "0", "-1", "+4", "04", "4.0", "abc"):
            with self.subTest(invalid=invalid):
                self.assertIsNone(pattern.fullmatch(invalid))
        self.assertIn("buildNumber ==~ positiveIntegerPattern", gradle)
        self.assertIn("androidVersionCodeText ==~ positiveIntegerPattern", gradle)

    def test_mobile_platforms_use_version_zero_and_an_explicit_build_number(self) -> None:
        properties_path = ROOT / "version.properties"
        self.assertTrue(properties_path.is_file(), "The shared mobile version.properties file is missing.")
        properties = release_properties()
        app_version = properties.get("appVersion", "")
        build_number = properties.get("buildNumber", "")
        android_version_code = properties.get("androidVersionCode", "")

        self.assertTrue(app_version.startswith("0."), "Mobile app versioning must start in major version 0.")
        self.assertTrue(build_number.isdigit() and int(build_number) > 0, "A positive build number is required.")
        self.assertTrue(
            android_version_code.isdigit() and int(android_version_code) > 0,
            "Android versionCode must remain a positive monotonic integer.",
        )

        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        gradle = (ROOT / "app/build.gradle").read_text(encoding="utf-8")
        workflow = WORKFLOW_PATH.read_text(encoding="utf-8")
        self.assertTrue(f"MARKETING_VERSION: {app_version}" in project, "Xcode marketing version is out of sync.")
        self.assertTrue(f"CURRENT_PROJECT_VERSION: {build_number}" in project, "Apple build number is out of sync.")
        macos_target = project.split("  Proactiview-macOS:\n", 1)[1].split("\n  Proactiview-iOSTests:\n", 1)[0]
        self.assertIn("MARKETING_VERSION: 4.1.0", macos_target, "Mobile versioning must not change macOS.")
        self.assertIn("CURRENT_PROJECT_VERSION: 3", macos_target, "Mobile versioning must not change macOS build number.")
        self.assertTrue("rootProject.file('version.properties')" in gradle, "Gradle must load the shared version file.")
        self.assertTrue("versionCode androidVersionCode" in gradle, "Android must use the monotonic versionCode.")
        self.assertTrue('versionName "${appVersion}+build.${buildNumber}"' in gradle, "Android versionName must expose its build number.")
        self.assertTrue('VERSION_FILE="$GITHUB_WORKSPACE/version.properties"' in workflow, "Apple CI must load the shared version file.")
        self.assertTrue("MARKETING_VERSION=\"$APP_VERSION\"" in workflow, "Apple CI must build with the shared marketing version.")
        self.assertTrue("CURRENT_PROJECT_VERSION=\"$BUILD_NUMBER\"" in workflow, "Apple CI must build with the shared build number.")
        self.assertTrue("Print :CFBundleShortVersionString" in workflow, "The archived marketing version must be read back.")
        self.assertTrue("Print :CFBundleVersion" in workflow, "The archived build number must be read back.")
        self.assertTrue("test \"$APP_VERSION_ACTUAL\" = \"$APP_VERSION\"" in workflow, "The archived marketing version must be validated.")
        self.assertTrue("test \"$BUILD_NUMBER_ACTUAL\" = \"$BUILD_NUMBER\"" in workflow, "The archived build number must be validated.")
        self.assertTrue(
            'PROACTIVIEW-META-${APP_VERSION}-build-${BUILD_NUMBER}-unsigned.ipa' in workflow,
            "The IPA filename must include both version and build number.",
        )


class AccessibilitySelectorContractTests(unittest.TestCase):
    def test_ui_tests_use_stable_identifiers_and_keep_the_audit(self) -> None:
        root_view = (ROOT / "Apple/Sources/App/RootView.swift").read_text(encoding="utf-8")
        ui_tests = (ROOT / "Apple/UITests/AccessibilityAuditTests.swift").read_text(encoding="utf-8")
        source_patterns = {
            "home.start": '.accessibilityIdentifier("home.start")',
            "home.history": '.accessibilityIdentifier("home.history")',
            "home.favorites": '.accessibilityIdentifier("home.favorites")',
            "home.settings": '.accessibilityIdentifier("home.settings")',
            "history.empty": '.accessibilityIdentifier(favoritesOnly ? "favorites.empty" : "history.empty")',
            "settings.api-key": '.accessibilityIdentifier("settings.api-key")',
        }

        for identifier, source_pattern in source_patterns.items():
            with self.subTest(identifier=identifier):
                self.assertTrue(
                    source_pattern in root_view,
                    f"RootView is missing the accessibility identifier {identifier}.",
                )
                self.assertTrue(
                    f'"{identifier}"' in ui_tests,
                    f"UI tests do not query the identifier {identifier}.",
                )

        self.assertTrue(
            "app.descendants(matching: .any)" in ui_tests,
            "UI tests must query controls without assuming a specific XCUI element type.",
        )
        self.assertIn(
            "try app.performAccessibilityAudit()",
            ui_tests,
            "The complete Apple accessibility audit must remain enabled.",
        )
        self.assertNotIn(
            ".all.subtracting(.dynamicType)",
            ui_tests,
            "The accessibility audit must not exclude Dynamic Type checks.",
        )
        self.assertIn('"-ProactiviewAppLanguage", "pl"', ui_tests)
        self.assertIn('"-AppleLanguages", "(pl)"', ui_tests)
        self.assertIn('"-AppleLocale", "pl_PL"', ui_tests)
        self.assertIn('XCTAssertEqual(start.label, "Rozpocznij rozmowę")', ui_tests)
        self.assertTrue(
            'app.buttons["Rozpocznij rozmowę"]' not in ui_tests,
            "The start NavigationLink must not be queried as a Button by localized label.",
        )


if __name__ == "__main__":
    unittest.main()
