from __future__ import annotations

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CASE_FILE = ROOT / "core/live/tests/video_model_policy_cases.csv"
CORE_INCLUDE = ROOT / "core/live/include"
CORE_SOURCE = ROOT / "core/live/vena_live_video_model_policy.c"
CORE_TEST = ROOT / "core/live/tests/test_live_video_model_policy.c"
EXPECTED_CASE_IDS = (
    "allows_gemini_live_1",
    "allows_gemini_4_live",
    "rejects_unknown_live",
    "rejects_unconfirmed_flash",
    "rejects_model_prefix",
    "rejects_case_variant",
    "rejects_embedded_nul",
    "rejects_empty",
)


class SharedLiveVideoModelPolicyTests(unittest.TestCase):
    def test_native_c_policy_matches_the_canonical_corpus(self) -> None:
        compiler = shutil.which("cc")
        if compiler is None:
            self.skipTest("No C compiler is available")
        lines = CASE_FILE.read_text(encoding="utf-8").splitlines()
        self.assertEqual("case,id_hex,expected", lines[0])
        case_ids = [line.split(",", 1)[0] for line in lines[1:] if line]
        self.assertEqual(list(EXPECTED_CASE_IDS), case_ids)
        self.assertEqual(len(case_ids), len(set(case_ids)))

        scratch = Path(os.environ.get("TMPDIR", "/home/ubuntu/.hermes/cache/scratch"))
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="vena-live-video-model-policy-", dir=scratch) as temp_dir:
            executable = Path(temp_dir) / "live-video-model-tests"
            build = subprocess.run(
                [compiler, "-std=c11", "-Wall", "-Wextra", "-Werror",
                 "-fsanitize=address,undefined", "-fno-omit-frame-pointer",
                 "-I", str(CORE_INCLUDE), str(CORE_TEST), str(CORE_SOURCE),
                 "-o", str(executable)],
                check=False, capture_output=True, text=True,
            )
            self.assertEqual(build.returncode, 0, msg=build.stdout + build.stderr)
            result = subprocess.run([str(executable), str(CASE_FILE)],
                                    check=False, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, msg=result.stdout + result.stderr)
        for case_id in case_ids:
            self.assertIn(f"PASS {case_id}\n", result.stdout)
        self.assertIn("SUMMARY 8 live video model cases passed\n", result.stdout)


if __name__ == "__main__":
    unittest.main()
