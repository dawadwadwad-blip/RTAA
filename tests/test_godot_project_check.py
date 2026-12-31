import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import godot_project_check as checker


class GodotProjectCheckTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.project = Path(directory.name) / "sample"
        self.project.mkdir()
        self.write("project.godot", "\n".join([
            "config_version=5",
            "",
            "[application]",
            "",
            'config/name="Sample"',
            'run/main_scene="res://main.tscn"',
            'config/features=PackedStringArray("4.7", "GL Compatibility")',
            "",
        ]))
        self.write("main.tscn", "\n".join([
            '[gd_scene load_steps=2 format=3]',
            "",
            '[ext_resource type="Script" path="res://main.gd" id="1"]',
            "",
            '[node name="Main" type="Node3D"]',
            'script = ExtResource("1")',
            "",
        ]))
        self.write("main.gd", 'extends Node3D\nconst DATA := preload("res://data/entry.json")\n')
        self.write("data/entry.json", '{"ok": true}\n')

    def write(self, name, text):
        path = self.project / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def check(self, prefixes=()):
        return checker.check_project(self.project, tuple(prefixes) or checker.DEFAULT_LOCAL_PREFIXES)

    def test_complete_project_has_no_problems(self):
        result = self.check()
        self.assertEqual(result["problems"], [])
        self.assertEqual(result["files_checked"], 2)
        self.assertEqual(result["references_checked"], 2)
        self.assertEqual(result["main_scene"], "res://main.tscn")

    def test_missing_preloaded_data_is_a_problem(self):
        (self.project / "data/entry.json").unlink()
        result = self.check()
        self.assertEqual(len(result["problems"]), 1)
        self.assertIn("data/entry.json", result["problems"][0])

    def test_missing_scene_script_is_a_problem(self):
        (self.project / "main.gd").unlink()
        result = self.check()
        self.assertTrue(any("main.gd" in problem for problem in result["problems"]))

    def test_missing_main_scene_is_a_problem(self):
        (self.project / "main.tscn").unlink()
        result = self.check()
        self.assertTrue(any("main scene is missing" in problem for problem in result["problems"]))

    def test_project_without_main_scene_is_a_problem(self):
        self.write("project.godot", 'config_version=5\n\n[application]\n\nconfig/name="Sample"\n')
        result = self.check()
        self.assertTrue(any("run/main_scene" in problem for problem in result["problems"]))

    def test_project_must_pin_godot_4(self):
        self.write("project.godot", "\n".join([
            "config_version=5",
            "",
            "[application]",
            "",
            'run/main_scene="res://main.tscn"',
            'config/features=PackedStringArray("4.7")',
            "",
        ]))
        self.assertEqual(self.check()["problems"], [])
        self.write("project.godot", "\n".join([
            "config_version=5",
            "",
            "[application]",
            "",
            'run/main_scene="res://main.tscn"',
            'config/features=PackedStringArray("3.6")',
            "",
        ]))
        self.assertTrue(any("Godot 4" in problem for problem in self.check()["problems"]))

    def test_local_only_asset_is_a_warning_not_a_defect(self):
        self.write("main.tscn", "\n".join([
            '[gd_scene load_steps=3 format=3]',
            "",
            '[ext_resource type="Script" path="res://main.gd" id="1"]',
            '[ext_resource type="PackedScene" path="res://assets/street.glb" id="2"]',
            "",
            '[node name="Main" type="Node3D"]',
            'script = ExtResource("1")',
            "",
        ]))
        result = self.check(prefixes=("assets/",))
        self.assertEqual(result["problems"], [])
        self.assertEqual(result["missing_local_assets"], ["assets/street.glb"])

    def test_reference_outside_allowed_prefixes_still_fails(self):
        self.write("main.tscn", '[ext_resource type="PackedScene" path="res://art/missing.glb" id="2"]\n')
        result = self.check(prefixes=("assets/",))
        self.assertTrue(any("art/missing.glb" in problem for problem in result["problems"]))

    def test_generated_asset_reference_is_a_warning(self):
        self.write("tools/helper.gd", 'const X := preload("res://assets/foo.glb")\n')
        result = self.check()
        self.assertEqual(result["problems"], [])
        self.assertIn("assets/foo.glb", result["missing_local_assets"])

    def test_development_tool_reference_is_a_warning(self):
        self.write("tools/helper.gd", 'const X := "res://tools/%s.gd"\n')
        result = self.check()
        self.assertEqual(result["problems"], [])
        self.assertIn("tools/%s.gd", result["missing_local_assets"])

    def test_generated_cooked_asset_is_reported_not_silently_ignored(self):
        self.write("main.gd", 'extends Node3D\nconst CHUNK := preload("res://assets/rva_gis/pilot/cooked_chunks/block_a.tscn")\n')
        result = self.check()
        self.assertEqual(result["problems"], [])
        self.assertIn("assets/rva_gis/pilot/cooked_chunks/block_a.tscn", result["missing_local_assets"])
        details = [d for d in result["warning_details"]
                   if d["reference"] == "res://assets/rva_gis/pilot/cooked_chunks/block_a.tscn"]
        self.assertEqual(len(details), 1)
        self.assertEqual(details[0]["kind"], "local-dependency")
        self.assertEqual(details[0]["owner"], "main.gd")

    def test_missing_committed_cooked_asset_is_a_defect(self):
        import subprocess
        self.write("main.gd", 'extends Node3D\nconst CHUNK := preload("res://assets/rva_gis/pilot/cooked_chunks/block_a.tscn")\n')
        chunk = self.write("assets/rva_gis/pilot/cooked_chunks/block_a.tscn", "# cooked chunk\n")
        for command in (["git", "init", "-q"],
                        ["git", "config", "user.email", "fixture@example.invalid"],
                        ["git", "config", "user.name", "Fixture"],
                        ["git", "add", "."],
                        ["git", "commit", "-q", "-m", "fixture", "--no-gpg-sign"]):
            subprocess.run(command, cwd=self.project, check=True, capture_output=True, timeout=120)
        chunk.unlink()
        original_root = checker.ROOT
        checker.ROOT = self.project
        try:
            result = checker.check_project(self.project, checker.DEFAULT_LOCAL_PREFIXES)
        finally:
            checker.ROOT = original_root
        self.assertTrue(any("block_a.tscn" in problem for problem in result["problems"]))
        self.assertEqual(result["missing_local_assets"], [])

    def test_missing_committed_tool_reference_is_a_defect(self):
        self.write("tools/helper.gd", 'const X := preload("res://tools/run_preflight.py")\n')
        result = self.check()
        self.assertTrue(any("tools/run_preflight.py" in problem for problem in result["problems"]))
        self.assertEqual(result["missing_local_assets"], [])

    def test_custom_local_prefix_is_respected(self):
        self.write("main.gd", 'extends Node3D\nconst X := "res://custom/thing.json"\n')
        result = self.check(prefixes=("custom/",))
        self.assertEqual(result["problems"], [])
        self.assertIn("custom/thing.json", result["missing_local_assets"])

    def test_repository_projects_pass(self):
        results = [checker.check_project(path) for path in checker.discover_projects()]
        self.assertGreaterEqual(len(results), 2)
        for result in results:
            self.assertEqual(result["problems"], [], result["project"])


if __name__ == "__main__":
    unittest.main()
