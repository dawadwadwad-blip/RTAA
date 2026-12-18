import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "tests/fixtures/godot_project_check"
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
        self.assertEqual(result["local_dependencies"]["local"], ["assets/street.glb"])
        self.assertEqual(result["missing_checked_in_assets"], [])

    def test_fixture_complete_project_has_no_problems(self):
        result = checker.check_project(FIXTURES / "complete")
        self.assertEqual(result["problems"], [])
        self.assertEqual(result["missing_local_assets"], [])
        self.assertEqual(result["missing_checked_in_assets"], [])
        self.assertEqual(sum(len(items) for items in result["local_dependencies"].values()), 0)

    def test_fixture_missing_gis_export_is_a_local_dependency(self):
        result = checker.check_project(FIXTURES / "missing_gis_export")
        self.assertEqual(result["problems"], [])
        self.assertEqual(result["missing_checked_in_assets"], [])
        expected = ["assets/rva_gis/pilot/richmond_free_drive.tscn"]
        self.assertEqual(result["missing_local_assets"], expected)
        self.assertEqual(result["local_dependencies"]["gis"], expected)
        self.assertEqual(result["local_dependencies"]["bake"], [])

    def test_fixture_missing_facade_bake_is_a_local_dependency(self):
        result = checker.check_project(FIXTURES / "missing_facade_bake")
        self.assertEqual(result["problems"], [])
        self.assertEqual(result["missing_checked_in_assets"], [])
        expected = ["assets/church_hill_facades/facades.tscn"]
        self.assertEqual(result["missing_local_assets"], expected)
        self.assertEqual(result["local_dependencies"]["bake"], expected)
        self.assertEqual(result["local_dependencies"]["gis"], [])

    def test_fixture_typo_in_checked_in_path_is_a_problem(self):
        result = checker.check_project(FIXTURES / "typo_checked_in_path")
        self.assertEqual(result["problems"], [
            "main.gd references a missing file: res://data/entery.json",
        ])
        self.assertEqual(result["missing_checked_in_assets"], [
            {"owner": "main.gd", "reference": "res://data/entery.json"},
        ])
        self.assertEqual(result["missing_local_assets"], [])
        self.assertEqual(sum(len(items) for items in result["local_dependencies"].values()), 0)

    def test_fixture_typo_still_exits_nonzero_with_report(self):
        with tempfile.TemporaryDirectory() as directory:
            report = Path(directory) / "report.json"
            argv = ["godot_project_check.py", "--project", str(FIXTURES / "typo_checked_in_path"),
                    "--report", str(report)]
            with patch.object(sys, "argv", argv), redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                code = checker.main()
            self.assertEqual(code, 1)
            data = json.loads(report.read_text(encoding="utf-8"))
            self.assertEqual(data["problem_count"], 1)
            self.assertEqual(data["projects"][0]["missing_checked_in_assets"], [
                {"owner": "main.gd", "reference": "res://data/entery.json"},
            ])

    def test_reference_outside_allowed_prefixes_still_fails(self):
        self.write("main.tscn", '[ext_resource type="PackedScene" path="res://art/missing.glb" id="2"]\n')
        result = self.check(prefixes=("assets/",))
        self.assertTrue(any("art/missing.glb" in problem for problem in result["problems"]))

    def test_repository_projects_pass(self):
        results = [checker.check_project(path) for path in checker.discover_projects()]
        self.assertGreaterEqual(len(results), 2)
        for result in results:
            self.assertEqual(result["problems"], [], result["project"])


if __name__ == "__main__":
    unittest.main()
