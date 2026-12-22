from __future__ import annotations

from pathlib import Path
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
CASE_FILE = ROOT / "core/live/tests/frame_rate_policy_cases.csv"
CORE_INCLUDE = ROOT / "core/live/include"
CORE_SOURCE = ROOT / "core/live/vena_live_frame_rate_policy.c"
CORE_TEST = ROOT / "core/live/tests/test_live_frame_rate_policy.c"
EXPECTED_CASE_IDS = (
    "first_frame_at_zero",
    "first_frame_at_large_time",
    "same_timestamp",
    "before_one_second",
    "exactly_one_second",
    "seven_fps",
    "below_one_second",
    "exact_zero_boundary",
    "backwards_clock",
    "largest_valid_now",
    "reserved_now_sentinel",
    "near_max_clock_regression",
    "negative_now_without_last",
)


class SharedLiveFrameRatePolicyTests(unittest.TestCase):
    def test_native_c_policy_matches_the_canonical_boundary_corpus(self) -> None:
        compiler = shutil.which("cc")
        if compiler is None:
            self.skipTest("No C compiler is available")
        case_ids = [line.split(",", 1)[0] for line in CASE_FILE.read_text(encoding="utf-8").splitlines()[1:] if line]
        self.assertEqual(case_ids, list(EXPECTED_CASE_IDS))
        self.assertEqual(len(case_ids), len(set(case_ids)))

        with tempfile.TemporaryDirectory(prefix="vena-live-frame-rate-c-") as temp_dir:
            executable = Path(temp_dir) / "live-frame-rate-tests"
            subprocess.run(
                [
                    compiler,
                    "-std=c11",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                    "-fsanitize=address,undefined",
                    "-fno-omit-frame-pointer",
                    "-I",
                    str(CORE_INCLUDE),
                    str(CORE_TEST),
                    str(CORE_SOURCE),
                    "-o",
                    str(executable),
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            result = subprocess.run(
                [str(executable), str(CASE_FILE)],
                check=False,
                capture_output=True,
                text=True,
            )
        self.assertEqual(result.returncode, 0, msg=result.stdout + result.stderr)
        for case_id in case_ids:
            self.assertIn(f"PASS {case_id}\n", result.stdout)
        self.assertIn("PASS maximum FPS is 1\n", result.stdout)
        self.assertIn("SUMMARY 13 frame-rate cases passed\n", result.stdout)


    def test_ios_corpus_pins_the_exact_canonical_case_identifiers(self) -> None:
        swift_test = (ROOT / "Apple/Tests/GeminiLiveFrameRateCoreTests.swift").read_text(encoding="utf-8")
        marker = "let expectedCaseIDs = ["
        self.assertIn(marker, swift_test)
        if marker not in swift_test:
            return
        expected_block = swift_test.split(marker, 1)[1].split("]", 1)[0]
        swift_case_ids = re.findall(r'"([^"]+)"', expected_block)
        self.assertEqual(swift_case_ids, list(EXPECTED_CASE_IDS))

    def test_android_gemini_video_uses_shared_rate_policy(self) -> None:
        source = (ROOT / "app/src/main/java/pl/proactivelive/app/GeminiLive.java").read_text(encoding="utf-8")
        video = source.split("void video(", 1)[1].split("private boolean sendMedia", 1)[0]
        self.assertIn("PortableLiveFrameRateNative.canPublish(", video)
        self.assertIn("SystemClock.elapsedRealtimeNanos()", video)
        self.assertLess(video.index("PortableLiveFrameRateNative.canPublish("), video.index("sendMedia("))
        self.assertGreater(video.index("lastVideoFrameUptimeNanos = nowUptimeNanos;"), video.index("if (queued)"))

    def test_android_jni_binding_runs_the_canonical_corpus(self) -> None:
        compiler = shutil.which("cc")
        javac = shutil.which("javac")
        java = shutil.which("java")
        if compiler is None or javac is None or java is None:
            self.skipTest("C compiler and JDK are required for host JNI verification")

        java_home_text = os.environ.get("JAVA_HOME")
        java_home = Path(java_home_text) if java_home_text else Path(javac).resolve().parent.parent
        platform_include = "darwin" if sys.platform == "darwin" else "linux"
        jni_source = ROOT / "app/src/main/cpp/portable_live_frame_rate_jni.c"
        java_binding = ROOT / "app/src/main/java/pl/proactivelive/app/PortableLiveFrameRateNative.java"
        case_ids = [line.split(",", 1)[0] for line in CASE_FILE.read_text(encoding="utf-8").splitlines()[1:] if line]
        self.assertEqual(case_ids, list(EXPECTED_CASE_IDS))
        harness = r'''package pl.proactivelive.app;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
public final class PortableLiveFrameRateNativeHostTest {
    private static void expect(String name, boolean actual, boolean expected) {
        if (actual != expected) throw new AssertionError(name + ": expected " + expected + ", got " + actual);
        System.out.println("PASS " + name);
    }
    public static void main(String[] args) throws Exception {
        if (PortableLiveFrameRateNative.maximumFramesPerSecond() != 1) {
            throw new AssertionError("maximum FPS must be 1");
        }
        System.out.println("PASS maximum FPS is 1");
        var lines = Files.readAllLines(Path.of(args[0]), StandardCharsets.UTF_8);
        int cases = 0;
        for (String line : lines.subList(1, lines.size())) {
            if (line.isEmpty()) continue;
            String[] fields = line.split(",", -1);
            long last = fields[1].equals("no_frame") ? Long.MIN_VALUE : Long.parseLong(fields[1]);
            long now = Long.parseLong(fields[2]);
            boolean expected = fields[3].equals("allow");
            expect(fields[0], PortableLiveFrameRateNative.canPublish(last, now), expected);
            cases++;
        }
        if (cases != 13) throw new AssertionError("expected 13 corpus cases, got " + cases);
        System.out.println("SUMMARY " + cases + " frame-rate cases passed");
    }
}'''
        with tempfile.TemporaryDirectory(prefix="vena-live-frame-rate-jni-") as temp_dir:
            temp = Path(temp_dir)
            classes = temp / "classes"
            classes.mkdir()
            harness_path = temp / "PortableLiveFrameRateNativeHostTest.java"
            harness_path.write_text(harness, encoding="utf-8")
            library_name = "libvena_archive.dylib" if sys.platform == "darwin" else "libvena_archive.so"
            shared_library = temp / library_name
            native_build = subprocess.run(
                [
                    compiler,
                    "-std=c11",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                    "-shared",
                    "-fPIC",
                    "-I",
                    str(java_home / "include"),
                    "-I",
                    str(java_home / "include" / platform_include),
                    "-I",
                    str(CORE_INCLUDE),
                    str(jni_source),
                    str(CORE_SOURCE),
                    "-o",
                    str(shared_library),
                ],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(native_build.returncode, 0, msg=native_build.stdout + native_build.stderr)
            java_build = subprocess.run(
                [str(javac), "-d", str(classes), str(java_binding), str(harness_path)],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(java_build.returncode, 0, msg=java_build.stdout + java_build.stderr)
            result = subprocess.run(
                [
                    str(java),
                    f"-Djava.library.path={temp}",
                    "-cp",
                    str(classes),
                    "pl.proactivelive.app.PortableLiveFrameRateNativeHostTest",
                    str(CASE_FILE),
                ],
                check=False,
                capture_output=True,
                text=True,
            )
        self.assertEqual(result.returncode, 0, msg=result.stdout + result.stderr)
        for case_id in case_ids:
            self.assertIn(f"PASS {case_id}\n", result.stdout)
        self.assertIn("SUMMARY 13 frame-rate cases passed\n", result.stdout)

    def test_ios_frame_rate_wrapper_calls_the_shared_c_api(self) -> None:
        policy = (ROOT / "Apple/Sources/Core/GeminiLiveFrameRatePolicy.swift").read_text(encoding="utf-8")
        self.assertIn("import VenaLiveCore", policy)
        self.assertIn("vena_live_frame_rate_can_publish", policy)
        self.assertIn("vena_live_frame_rate_maximum_fps", policy)

    def test_apple_targets_build_the_shared_live_core_and_module(self) -> None:
        project = (ROOT / "Apple/project.yml").read_text(encoding="utf-8")
        module = ROOT / "core/live/include/module.modulemap"
        self.assertEqual(project.count("../core/live/vena_live_frame_rate_policy.c"), 2)
        self.assertIn("../core/live/include", project)
        self.assertTrue(module.exists())
        self.assertIn("module VenaLiveCore", module.read_text(encoding="utf-8"))

    def test_ios_camera_starts_with_an_empty_frame_timestamp(self) -> None:
        camera = (ROOT / "Apple/Sources/Services/LiveCameraController.swift").read_text(encoding="utf-8")
        self.assertIn("private var lastFrameUptime: TimeInterval?", camera)
        self.assertIn("lastFrameUptime = nil", camera)
        self.assertNotIn("lastFrameUptime = -Double.infinity", camera)


if __name__ == "__main__":
    unittest.main()
