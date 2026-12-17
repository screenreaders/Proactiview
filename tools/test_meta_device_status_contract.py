#!/usr/bin/env python3
"""Supplemental static contract for distinct Meta DAT device status on iOS."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
POLICY = ROOT / "Apple/Sources/Core/MetaConnectionDiagnosticPolicy.swift"
CONTROLLER = ROOT / "Apple/Sources/Services/MetaWearablesController.swift"
VIEW = ROOT / "Apple/Sources/App/RootView.swift"
TESTS = ROOT / "Apple/Tests/LocalTtsAndMetaPolicyTests.swift"
POLISH = ROOT / "Apple/Resources/pl.lproj/Localizable.strings"
ENGLISH = ROOT / "Apple/Resources/en.lproj/Localizable.strings"


class MetaDeviceStatusContractTests(unittest.TestCase):
    def test_discovery_status_preserves_unknown_and_differs_from_connection(self) -> None:
        policy = POLICY.read_text(encoding="utf-8")
        controller = CONTROLLER.read_text(encoding="utf-8")
        view = VIEW.read_text(encoding="utf-8")
        tests = TESTS.read_text(encoding="utf-8")

        self.assertIn("enum AvailabilityStatus", policy)
        self.assertIn("case unknown", policy)
        self.assertIn("case notDetected", policy)
        self.assertIn("case detected", policy)
        self.assertIn("availabilityStatus(deviceCount: Int?)", policy)
        self.assertIn("@Published private(set) var availabilityStatus", controller)
        self.assertIn("wearables.devicesStream()", controller)
        self.assertIn("controller.availabilityStatus", view)
        self.assertIn('L("meta.detection_unknown")', view)
        self.assertIn("testMetaDeviceAvailabilityDistinguishesUnknownFromNotDetected", tests)
        self.assertIn('"settings.meta_connection"', view)

    def test_unknown_status_is_localized_for_polish_and_english(self) -> None:
        polish = POLISH.read_text(encoding="utf-8")
        english = ENGLISH.read_text(encoding="utf-8")
        self.assertIn('"meta.detection_unknown" = "Nie ustalono";', polish)
        self.assertIn('"meta.detection_unknown" = "Unknown";', english)


if __name__ == "__main__":
    unittest.main()
