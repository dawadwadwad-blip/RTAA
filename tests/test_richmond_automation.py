"""Regression checks for queue isolation, dependency invalidation, and content compilation."""
from pathlib import Path
from types import SimpleNamespace
import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))

from atomic_output import write_text
from compile_pilot_work_orders import compile_catalog, SOURCE
from index_richmond_assets import compare, fingerprint_graph
from richmond_controller import Controller, codex_events, load_queue


class RichmondAutomationTests(unittest.TestCase):
    def temp(self):
        return tempfile.TemporaryDirectory(dir=ROOT/"outputs")

    def test_indirect_terrain_impact_crosses_scene_cells(self):
        rows = {"terrain":{"sha256":"old","dependencies":[]},
                "street":{"sha256":"same","dependencies":["terrain"]},
                "corner":{"sha256":"same","dependencies":["street"]},
                "independent":{"sha256":"same","dependencies":[]}}
        before = fingerprint_graph(rows)
        rows["terrain"]["sha256"]="new"
        result = compare(before,fingerprint_graph(rows))
        self.assertEqual(result,{"direct":["terrain"],"affected_by_dependencies":["corner","street"],
                                 "removed":[],"reused":1})

    def test_queue_rejects_cycles(self):
        with self.temp() as folder:
            path=Path(folder)/"tasks.json"
            task={"id":"loop","priority":1,"kind":"local","after":["loop"],"command":"context","timeout":1}
            path.write_text(json.dumps({"schema":"rva-development-tasks/1","tasks":[task]}),encoding="utf-8")
            with self.assertRaisesRegex(ValueError,"cycle"):
                load_queue(path)

    @unittest.skipUnless(os.name == "nt", "Windows sharing retry")
    def test_atomic_dashboard_write_recovers_from_a_sharing_conflict(self):
        with self.temp() as folder:
            report = Path(folder) / "index.html"
            report.write_text("old", encoding="utf-8")
            replace = os.replace
            conflicts = [PermissionError("locked")]

            def replace_after_conflict(source, target):
                if conflicts:
                    raise conflicts.pop()
                replace(source, target)

            with patch("atomic_output.os.replace", side_effect=replace_after_conflict) as attempt, patch("atomic_output.time.sleep"):
                write_text(report, "updated")
            self.assertEqual(attempt.call_count, 2)
            self.assertEqual(report.read_text(encoding="utf-8"), "updated")

    def test_independent_task_runs_after_failure_and_resume_uses_evidence(self):
        with self.temp() as folder:
            root=Path(folder)
            output=root/"outputs"
            tasks={
                "blocked":{"id":"blocked","kind":"local","title":"Depends on failure","priority":5,"after":["fails"],"command":"context","timeout":1},
                "fails":{"id":"fails","kind":"local","title":"Fails","priority":10,"after":[],"command":"tour","timeout":1},
                "free":{"id":"free","kind":"local","title":"Independent","priority":1,"after":[],"command":"context","timeout":1}}
            options=SimpleNamespace(limit=5,retry=[],allow_ai=False)
            calls=[]
            def execute(command,cwd,log,timeout):
                calls.append(command)
                log.write_text("test output",encoding="utf-8")
                return (1 if "tour" in command else 0),.1
            with patch("richmond_controller.execute",side_effect=execute),patch("richmond_controller.git",return_value="head\n"):
                first=Controller(root,output,tasks,options)
                self.assertEqual(first.run(),1)
                second=Controller(root,output,tasks,options)
                self.assertEqual(second.run(),1)
            self.assertEqual(len(calls),2)
            self.assertNotIn("blocked",second.state["tasks"])
            self.assertEqual(second.state["tasks"]["free"]["status"],"passed")

    def test_streamed_usage_and_rate_limit_are_reported(self):
        with self.temp() as folder:
            log=Path(folder)/"codex.jsonl"
            log.write_text('\n'.join([
                'a diagnostic',
                '{"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":50,"output_tokens":35}}',
                '{"type":"error","message":"rate_limit reached"}',
            ]),encoding="utf-8")
            self.assertEqual(codex_events(log),(True,135,True))

    def test_target_runs_prerequisite_and_reuses_unchanged_world_index(self):
        with self.temp() as folder:
            root = Path(folder)
            asset = root / "cell.scn"
            asset.write_bytes(b"original")
            tasks = {
                "world-prep": {"kind": "local", "title": "Refresh", "priority": 10, "after": [],
                               "command": "world-prep", "timeout": 1, "refresh": True},
                "world-index": {"kind": "local", "title": "Index", "priority": 5, "after": ["world-prep"],
                                "command": "world-index", "timeout": 1, "inputs": ["cell.scn"],
                                "artifacts": ["index.json"]},
                "package": {"kind": "local", "title": "Package", "priority": 1, "after": ["world-index"],
                            "command": "package", "timeout": 1},
            }
            options = SimpleNamespace(limit=5, retry=[], target=["world-index"], allow_ai=False)
            calls = []

            def execute(command, cwd, log, timeout):
                calls.append(command[1:])
                if "tools/index_richmond_assets.py" in command:
                    (cwd / "index.json").write_bytes(b"{}")
                log.write_text("ok", encoding="utf-8")
                return 0, .1

            with patch("richmond_controller.execute", side_effect=execute), patch("richmond_controller.git", return_value="head\n"):
                options.limit = 1
                for expected_calls in (1, 3, 4):
                    self.assertEqual(Controller(root, root / "outputs", tasks, options).run(), 0)
                    self.assertEqual(len(calls), expected_calls)
                asset.write_bytes(b"updated")
                result = Controller(root, root / "outputs", tasks, options)
                self.assertEqual(result.run(), 0)
                self.assertEqual(len(calls), 6)
                (root / "index.json").write_bytes(b"corrupt")
                self.assertEqual(result.run(), 0)
            self.assertEqual(len(calls), 8)
            self.assertEqual((root / "index.json").read_bytes(), b"{}")
            self.assertEqual(len(result.state["tasks"]), 2)
            self.assertEqual(calls[-1], ["tools/index_richmond_assets.py"])

    def test_git_checkpoint_cannot_land_on_the_source_branch(self):
        with self.temp() as folder:
            root=Path(folder)
            def git(*args):
                return subprocess.check_output(["git",*args],cwd=root,text=True).strip()
            git("init","-q")
            git("config","user.name","RVA Tests")
            git("config","user.email","rva-test@example.invalid")
            (root/"allowed.txt").write_text("old",encoding="utf-8")
            (root/".gitignore").write_text("/outputs/\n",encoding="utf-8")
            git("add",".")
            git("commit","-qm","Base")
            base=git("rev-parse","HEAD")
            run=root/"outputs"/"run"
            run.mkdir(parents=True)
            controller=Controller(root,root/"outputs",{},
                                  SimpleNamespace(allow_ai=True,ai_calls=1,token_budget=1000))
            task={"kind":"ai-edit","prompt":"Scoped fixture","title":"Fixture","allowed_paths":["allowed.txt"],"verify":"context"}
            def execute(command,cwd,log,timeout,**options):
                if options.get("prompt"):
                    (cwd/"allowed.txt").write_text("new",encoding="utf-8")
                    log.write_text('{"type":"turn.completed","usage":{"input_tokens":5,"output_tokens":4}}',encoding="utf-8")
                return 0,.1
            with patch.object(controller,"codex_auth",return_value={}),patch("richmond_controller.execute",side_effect=execute):
                result=controller.ai("example",task,run,10)
            self.assertEqual(result["status"],"passed")
            self.assertNotEqual(result["checkpoint"],base)
            self.assertEqual(result["tokens"],9)
            self.assertEqual(git("rev-parse","HEAD"),base)
            self.assertEqual((root/"allowed.txt").read_text(encoding="utf-8"),"old")

    def test_work_order_rejects_unknown_scene_reviewer(self):
        doc=json.loads(SOURCE.read_bytes())
        self.assertIn('"porch_care"',compile_catalog(doc))
        doc["districts"]["Church Hill"]["reviewers"][0]="unmapped_npc"
        with self.assertRaisesRegex(ValueError,"reviewers"):
            compile_catalog(doc)


if __name__=="__main__":
    unittest.main()
