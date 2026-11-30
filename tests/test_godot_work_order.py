import os
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "godot/gameplay_core"
GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")


@unittest.skipUnless(GODOT, "Set GODOT to a Godot 4 binary to run the engine cases.")
class GodotWorkOrderTest(unittest.TestCase):
    def test_headless_cases_pass_in_the_engine(self):
        result = subprocess.run(
            [GODOT, "--headless", "--path", str(PROJECT), "--script", "res://tests/run_cases.gd"],
            capture_output=True, text=True, timeout=180,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertIn("PASS: Work Order core cases", output)
        self.assertNotIn("FAIL:", output)
        self.assertNotIn("SCRIPT ERROR", output)


if __name__ == "__main__":
    unittest.main()
