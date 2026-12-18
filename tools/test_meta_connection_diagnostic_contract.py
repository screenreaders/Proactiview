#!/usr/bin/env python3
"""Supplemental source contracts for the Meta connection diagnostic UI."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
ANDROID_ACTIVITY = ROOT / "app/src/main/java/pl/proactivelive/app/MainActivity.java"
ANDROID_INTERFACE = ROOT / "app/src/main/java/pl/proactivelive/app/WearablesIntegration.java"
ANDROID_PL = ROOT / "app/src/main/res/values-pl/strings.xml"
ANDROID_EN = ROOT / "app/src/main/res/values/strings.xml"
IOS_VIEW = ROOT / "Apple/Sources/App/RootView.swift"
IOS_CONTROLLER = ROOT / "Apple/Sources/Services/MetaWearablesController.swift"
IOS_PL = ROOT / "Apple/Resources/pl.lproj/Localizable.strings"
IOS_EN = ROOT / "Apple/Resources/en.lproj/Localizable.strings"


class MetaConnectionDiagnosticContractTests(unittest.TestCase):
    def test_android_registration_button_does_not_claim_to_pair_glasses(self) -> None:
        strings = ANDROID_PL.read_text(encoding="utf-8")
        self.assertTrue(
            'name="meta_glasses_register">Zarejestruj Vena AI w Meta AI<' in strings,
            "Android must label this action as app registration, not pairing.",
        )
        self.assertFalse(
            'name="meta_glasses_register">Połącz okulary' in strings,
            "Android must not claim that opening Meta AI connects glasses.",
        )

    def test_android_unregistration_button_names_the_app_not_glasses(self) -> None:
        polish = ANDROID_PL.read_text(encoding="utf-8")
        english = ANDROID_EN.read_text(encoding="utf-8")
        self.assertTrue(
            'name="meta_glasses_unregister">Wyrejestruj aplikację z Meta AI<' in polish,
            "Android must label the action as app unregistration, not glasses unpairing.",
        )
        self.assertTrue(
            'name="meta_glasses_unregister">Unregister the Proactiview app from Meta AI<' in english,
            "English fallback must identify the app being unregistered.",
        )

    def test_android_settings_expose_the_first_frame_connection_test(self) -> None:
        activity = ANDROID_ACTIVITY.read_text(encoding="utf-8")
        integration = ANDROID_INTERFACE.read_text(encoding="utf-8")
        polish = ANDROID_PL.read_text(encoding="utf-8")
        english = ANDROID_EN.read_text(encoding="utf-8")

        self.assertTrue("runConnectionDiagnostic" in activity, "Android settings must call the diagnostic path.")
        self.assertTrue("runConnectionDiagnostic" in integration, "Android integration must expose diagnostics.")
        self.assertTrue('name="meta_glasses_diagnostic">Testuj połączenie z okularami<' in polish, "Missing Polish Android button label.")
        self.assertTrue("nie wysyła obrazu do Gemini" in polish, "Missing Polish privacy explanation.")
        self.assertTrue('name="meta_glasses_diagnostic">Test glasses connection<' in english, "Missing English Android button label.")
        self.assertTrue("does not send images to Gemini" in english, "Missing English privacy explanation.")

    def test_android_report_contains_ordered_meta_diagnostic_trace_after_run(self) -> None:
        activity = ANDROID_ACTIVITY.read_text(encoding="utf-8")
        interface = ANDROID_INTERFACE.read_text(encoding="utf-8")
        controller = (ROOT / "meta-wearables/src/main/java/pl/screenreaders/metawearables/MetaWearablesController.kt").read_text(encoding="utf-8")
        self.assertIn("lastConnectionDiagnosticTrace()", interface)
        self.assertIn("Meta DAT diagnostic steps: ", activity)
        self.assertIn("lastConnectionDiagnosticTrace()", activity)
        self.assertIn("diagnosticTrace.reset()", controller)
        ordered = [
            "CameraDiagnosticStage.APP_REGISTRATION",
            "CameraDiagnosticStage.DEVICE_MONITORING",
            "CameraDiagnosticStage.DEVICE_CONNECTION",
            "CameraDiagnosticStage.CAMERA_PERMISSION_CHECK",
            "verifyCameraFirstFrame(quality)",
        ]
        positions = [controller.index(item, controller.index("fun runConnectionDiagnostic")) for item in ordered]
        self.assertEqual(sorted(positions), positions, "The one-button diagnostic must execute checks in order.")

    def test_ios_settings_expose_the_first_frame_connection_test(self) -> None:
        view = IOS_VIEW.read_text(encoding="utf-8")
        controller = IOS_CONTROLLER.read_text(encoding="utf-8")
        polish = IOS_PL.read_text(encoding="utf-8")
        english = IOS_EN.read_text(encoding="utf-8")

        self.assertTrue("runConnectionDiagnostic" in view, "iOS settings must call the diagnostic path.")
        self.assertTrue("runConnectionDiagnostic" in controller, "iOS controller must implement diagnostics.")
        self.assertTrue('"settings.meta_connection_test" = "Testuj połączenie z okularami";' in polish, "Missing Polish iOS button label.")
        self.assertTrue("nie wysyła obrazu do Gemini" in polish, "Missing Polish iOS privacy explanation.")
        self.assertTrue('"settings.meta_connection_test" = "Test glasses connection";' in english, "Missing English iOS button label.")
        self.assertTrue("does not send images to Gemini" in english, "Missing English iOS privacy explanation.")


if __name__ == "__main__":
    unittest.main()
