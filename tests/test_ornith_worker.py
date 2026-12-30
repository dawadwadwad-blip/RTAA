import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / ".ai"))
import ornith_worker as ow
import dispatch


class DirectWorkerTests(unittest.TestCase):
    def setUp(self):
        self.cfg = {"ornith_direct": {"enabled": True}}
        orders = json.loads((ROOT / ".ai/work-orders/batches/20261227-street-review.json").read_text())
        self.local = [w for w in orders["work_orders"] if w["lane"] == "local"]
        self.order = next(w for w in self.local if w["id"]=="street-jp-profile")
        self.target = self.order["owned_files"][0]

    def test_routing_and_context(self):
        for order in self.local:
            target = ow.target_for(order, ow.MODEL, self.cfg)
            self.assertEqual(target, order["owned_files"][0])
            body = ow.make_input(order,ROOT,target,None)
            self.assertLess(len(body),10000)
            self.assertNotIn("git status",body)
            self.assertIsNone(ow.target_for(order,"google/gemini-3.8-flash",self.cfg))
            self.assertIsNone(ow.target_for(order,ow.MODEL,{}))
            self.assertIsNone(ow.target_for(dict(order,isolation="workspace"),ow.MODEL,self.cfg))
        with self.assertRaises(ValueError):
            ow.safe_path(ROOT,"tools/../.env")

    def test_no_reasoning_or_session_and_no_invalid_overwrite(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(ow,"request") as request:
            root = Path(tmp)
            order = dict(self.order,context_files=[],owned_files=["tests/test_example.py"])
            target = order["owned_files"][0]
            def run():
                return ow.generate(order,root,target,ow.MODEL,None,60,root,"try",Mock(),None,{})
            request.return_value = {"output":[{"type":"reasoning","content":"discard"},
                {"type":"message","content":"```python\nprint(42)\n```"}]}
            self.assertEqual(run()["returncode"],0)
            body = request.call_args.args[0]
            self.assertEqual(body["reasoning"],"off")
            self.assertFalse(body["store"])
            self.assertNotIn("tools",body)
            request.return_value = {"output":[{"type":"message","content":"broken("}]}
            self.assertNotEqual(run()["returncode"],0)
            self.assertEqual((root/target).read_text(),"print(42)\n")
            self.assertTrue((root/(order["id"]+".draft.txt")).exists())
            request.side_effect = TimeoutError()
            self.assertTrue(run()["timed_out"])

    def test_dispatch_repairs_then_checks_and_promotes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ws = dispatch.Workspace(root)
            ws.ensure_layout()
            order = dict(self.order, context_files=[], verify=[{
                "name":"fixture", "command":["{python}", "-c",
                "from pathlib import Path; assert Path('reports/street_review/jp_profile.json').read_text() == '42'"]}])
            workspace = ws.worktrees / order["id"]
            (workspace/"tools").mkdir(parents=True)
            (workspace/"tools/verify_world_batch.py").write_text("")
            order["execution"] = {"workspace":str(workspace),"baseline":dispatch.scan_manifest(workspace)}
            catalog = {"eligible_workers":[{"source":"lmstudio","model":ow.MODEL}]}
            run_dir = ws.runs / "trial"
            code = ("from pathlib import Path\np=Path('reports/street_review')\n"
                    "p.mkdir(exist_ok=True,parents=True)\n"
                    "(p/'jp_profile.json').write_text('42')\n"
                    "(p/'jp_profile.svg').write_text('<svg/>')")
            logger = Mock(run_id="trial")
            def message(body):
                return {"output":[{"type":"message","content":body}]}
            with patch.object(ow,"request",side_effect=[message("bad("),message(code)]) as req:
                flow = dispatch.process_record(ws,self.cfg,{},catalog,order,logger,run_dir)
                first = next(flow)()
                self.assertNotEqual(first["returncode"],0)
                second = flow.send(first)()
                self.assertIn("Rejected draft:",req.call_args.args[0]["input"])
                with self.assertRaises(StopIteration) as finished:
                    flow.send(second)
            self.assertEqual(finished.exception.value["status"],"completed")
            self.assertEqual((root/self.target).read_text().strip(),code)
            self.assertEqual(len(finished.exception.value["verification"]),2)
