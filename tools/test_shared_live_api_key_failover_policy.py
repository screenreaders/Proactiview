from __future__ import annotations

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
CASE_FILE = ROOT / "core/live/tests/api_key_failover_policy_cases.csv"
CORE_INCLUDE = ROOT / "core/live/include"
CORE_SOURCE = ROOT / "core/live/vena_live_api_key_failover_policy.c"
CORE_TEST = ROOT / "core/live/tests/test_live_api_key_failover_policy.c"
EXPECTED_CASE_IDS = (
    "pre_setup_402_with_next",
    "pre_setup_402_exhausted",
    "post_setup_402",
    "resumption_402",
    "unauthorized_401",
    "forbidden_403",
    "quota_429",
    "server_500",
    "missing_status",
    "setup_and_resume_402",
)


class SharedLiveAPIKeyFailoverPolicyTests(unittest.TestCase):
    def test_native_c_policy_matches_the_canonical_corpus(self) -> None:
        compiler = shutil.which("cc")
        if compiler is None:
            self.skipTest("No C compiler is available")
        case_ids = [line.split(",", 1)[0] for line in CASE_FILE.read_text(encoding="utf-8").splitlines()[1:] if line]
        self.assertEqual(case_ids, list(EXPECTED_CASE_IDS))
        self.assertEqual(len(case_ids), len(set(case_ids)))

        scratch = Path(os.environ.get("TMPDIR", "/home/ubuntu/.hermes/cache/scratch"))
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="vena-live-api-key-policy-", dir=scratch) as temp_dir:
            executable = Path(temp_dir) / "api-key-failover-tests"
            build = subprocess.run(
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
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(build.returncode, 0, msg=build.stdout + build.stderr)
            result = subprocess.run(
                [str(executable), str(CASE_FILE)],
                check=False,
                capture_output=True,
                text=True,
            )
        self.assertEqual(result.returncode, 0, msg=result.stdout + result.stderr)
        for case_id in case_ids:
            self.assertIn(f"PASS {case_id}\n", result.stdout)
        self.assertIn("SUMMARY 10 API-key failover cases passed\n", result.stdout)


if __name__ == "__main__":
    unittest.main()
