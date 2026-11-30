import os
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "godot/gameplay_core"
GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")
SUITES = ("run_cases", "run_systems")


@unittest.skipUnless(GODOT, "Set GODOT to a Godot 4 binary to run the engine suites.")
class GodotWorkOrderTest(unittest.TestCase):
    def run_suite(self, suite):
        return subprocess.run(
            [GODOT, "--headless", "--path", str(PROJECT), "--script", f"res://tests/{suite}.gd"],
            capture_output=True, text=True, timeout=180,
        )

    def test_headless_suites_pass_in_the_engine(self):
        for suite in SUITES:
            with self.subTest(suite=suite):
                result = self.run_suite(suite)
                output = result.stdout + result.stderr
                self.assertEqual(result.returncode, 0, output)
                self.assertIn("checks, 0 failures", output)
                self.assertNotIn("FAIL:", output)
                self.assertNotIn("SCRIPT ERROR", output)

    def test_campaign_cases_pass_in_the_engine(self):
        result = self.run_suite("run_cases")
        self.assertIn("PASS: Work Order core cases", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
