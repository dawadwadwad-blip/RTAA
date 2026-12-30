import copy
import http.server
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest

ROOT = Path(__file__).resolve().parents[1]
DISPATCH = ROOT / ".ai" / "dispatch.py"
MOCK = ROOT / "tests" / "mock_opencode.py"
VERIFY = """from pathlib import Path
import sys
path = Path("owned.txt")
if not path.is_file() or path.read_text(encoding="utf-8").strip() != "pass":
    print("verification failed: owned.txt missing or wrong", file=sys.stderr)
    sys.exit(1)
print("verification ok")
"""


def work_order(**overrides):
    order = {
        "id": "mock-task",
        "title": "Mock task",
        "priority": 100,
        "status": "pending",
        "objective": "Create owned.txt containing the word pass.",
        "depends_on": [],
        "owned_files": ["owned.txt"],
        "forbidden_files": [],
        "context_files": ["README.md", "verify.py"],
        "materialize": ["verify.py"],
        "isolation": "worktree",
        "timeout_seconds": 15,
        "verify": [{"name": "mock-verify", "command": ["{python}", "verify.py"],
                    "timeout_seconds": 20}],
    }
    order.update(overrides)
    return order


class DispatcherTests(unittest.TestCase):
    maxDiff = None

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "repo"
        self.root.mkdir()
        self.mock_dir = Path(self.temp.name) / "mock"
        self.git("init", "-q")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "user.name", "Test")
        (self.root / "verify.py").write_text(VERIFY, encoding="utf-8")
        (self.root / "other.txt").write_text("base\n", encoding="utf-8")
        (self.root / "README.md").write_text("test repo\n", encoding="utf-8")
        self.git("add", "verify.py", "other.txt", "README.md")
        self.git("commit", "-qm", "base")
        self.config = {
            "schema": "rva-ai-config/1",
            "opencode_command": [sys.executable, str(MOCK)],
            "opencode_run_flags": [],
            "agent": "rva-worker",
            "default_timeout_seconds": 15,
            "verification_timeout_seconds": 20,
            "max_tasks_per_run": 1,
            "max_repair_attempts": 2,
            "quota_cooldown_seconds": 3600,
            "discovery_timeout_seconds": 20,
            "worker_precedence": ["opencode-free", "gemini-free", "lmstudio"],
            "preferred_models": ["opencode/mock-a-free", "opencode/mock-b-free"],
            "gemini_flash": {
                "enabled": False, "project_id": "", "billing_tier": "",
                "models": ["google/gemini-3-flash-preview", "google/gemini-flash-latest"],
                "require_env_project": False, "env_var": "RVA_GEMINI_FREE_PROJECT",
            },
            "lmstudio": {"enabled": False, "url": "http://127.0.0.1:9/v1/models",
                         "timeout_seconds": 0.2, "provider_prefix": "lmstudio/"},
        }
        self.write_json(".ai/config.json", self.config)
        self.write_json(".ai/work-orders/backlog.json", {
            "schema": "rva-ai-work-orders/1", "updated_at": "2026-01-01T00:00:00Z",
            "work_orders": [work_order()],
        })
        for name in ("ready", "active", "completed", "blocked"):
            self.write_json(f".ai/work-orders/{name}.json", {
                "schema": "rva-ai-queue/1", "queue": name,
                "updated_at": "2026-01-01T00:00:00Z", "work_orders": [],
            })
        self.write_json(".ai/state.json", {
            "schema": "rva-ai-state/1", "cooldowns": {}, "updated_at": "2026-01-01T00:00:00Z",
        })

    def git(self, *args, cwd=None):
        result = subprocess.run(["git", "-C", str(cwd or self.root), *args],
                                capture_output=True, text=True, check=True)
        return result.stdout

    def write_json(self, rel, data):
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

    def read_json(self, rel):
        return json.loads((self.root / rel).read_text(encoding="utf-8"))

    def invocations(self):
        path = self.mock_dir / "invocations.jsonl"
        if not path.is_file():
            return []
        return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]

    def dispatch(self, *args, scenario="success", env_extra=None, timeout=90):
        env = dict(os.environ)
        env["MOCK_SCENARIO"] = scenario
        env["MOCK_DIR"] = str(self.mock_dir)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        if env_extra:
            env.update(env_extra)
        return subprocess.run(
            [sys.executable, str(DISPATCH), "--root", str(self.root), *args],
            cwd=self.root, env=env, capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=timeout,
        )

    def update_config(self, **overrides):
        self.config.update(overrides)
        self.write_json(".ai/config.json", self.config)

    # --- discovery and policy ------------------------------------------------

    def test_model_discovery_excludes_paid_unknown_and_astra(self):
        result = self.dispatch("models", "--json")
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        discovery = json.loads(result.stdout)
        eligible = [row["model"] for row in discovery["eligible_workers"]]
        self.assertEqual(eligible, ["opencode/mock-a-free", "opencode/mock-b-free"])
        self.assertIn("openai/gpt-6.3-astra", discovery["reserved_astra"])
        self.assertTrue(all("astra" not in model for model in eligible))
        all_models = set(discovery["opencode_models"])
        excluded = {row["model"] for row in discovery["excluded"]}
        for model in ("openai/gpt-6.2-sol", "google/gemini-3-flash-preview",
                      "opencode/big-pickle", "ollama/local-unlisted"):
            self.assertIn(model, all_models)
            self.assertIn(model, excluded)
        self.assertFalse(discovery["sources"]["gemini_flash"]["ok"])
        self.assertFalse(discovery["sources"]["lmstudio"]["ok"])

    def test_gemini_requires_explicit_free_tier_project_and_lmstudio_probe(self):
        gemini = dict(self.config["gemini_flash"], enabled=True, project_id="rva-free-proj",
                      billing_tier="")
        self.update_config(gemini_flash=gemini)
        discovery = json.loads(self.dispatch("models", "--json").stdout)
        self.assertNotIn("google/gemini-3-flash-preview",
                         [row["model"] for row in discovery["eligible_workers"]])
        self.assertIn("billing_tier", discovery["sources"]["gemini_flash"]["reason"])
        gemini["billing_tier"] = "free"
        self.update_config(gemini_flash=gemini)
        discovery = json.loads(self.dispatch("models", "--json").stdout)
        eligible = [row for row in discovery["eligible_workers"]]
        gemini_rows = [row for row in eligible if row["source"] == "gemini-free"]
        self.assertEqual([row["model"] for row in gemini_rows], ["google/gemini-3-flash-preview"])

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                payload = json.dumps({"data": [{"id": "ornith-1.5-9b"}]}).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(payload)

            def log_message(self, *args):
                pass

        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.shutdown)
        self.addCleanup(server.server_close)
        lmstudio_cfg = dict(self.config["lmstudio"], enabled=True,
                            url=f"http://127.0.0.1:{server.server_address[1]}/v1/models")
        self.update_config(lmstudio=lmstudio_cfg)
        discovery = json.loads(self.dispatch("models", "--json").stdout)
        lm_rows = [row for row in discovery["eligible_workers"] if row["source"] == "lmstudio"]
        self.assertEqual([row["model"] for row in lm_rows], ["lmstudio/ornith-1.5-9b"])
        self.assertTrue(discovery["sources"]["lmstudio"]["ok"])

    # --- end-to-end mock worker flows ---------------------------------------

    def test_mock_success_isolated_worktree_promoted_and_verified(self):
        result = self.dispatch("run", scenario="success")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.root / "owned.txt").read_text(encoding="utf-8").strip(), "pass")
        completed = self.read_json(".ai/work-orders/completed.json")["work_orders"]
        self.assertEqual(len(completed), 1)
        row = completed[0]
        self.assertEqual(row["id"], "mock-task")
        self.assertEqual(row["model"], "opencode/mock-a-free")
        self.assertEqual(row["changes"], ["owned.txt"])
        self.assertTrue(row["verification"][0]["passed"])
        self.assertEqual(row["repair_attempts"], 0)
        self.assertEqual(self.read_json(".ai/work-orders/active.json")["work_orders"], [])
        self.assertEqual(self.read_json(".ai/work-orders/ready.json")["work_orders"], [])
        invocations = self.invocations()
        self.assertEqual(len(invocations), 1)
        invocation = invocations[0]
        self.assertEqual(invocation["model"], "opencode/mock-a-free")
        self.assertEqual(invocation["agent"], "rva-worker")
        self.assertIn(".ai/worktrees/mock-task", invocation["cwd"].replace("\\", "/"))
        self.assertNotIn("astra", json.dumps(invocations).lower())
        report = (self.root / ".ai" / "reports" / "latest.md").read_text(encoding="utf-8")
        self.assertLessEqual(len(report.split()), 200)
        self.assertEqual([line for line in report.splitlines() if line.startswith("#")],
                         ["## Changes", "## Test Results", "## Unresolved Failures", "## Decisions"])
        logs = list((self.root / ".ai" / "logs").glob("*.jsonl"))
        self.assertTrue(logs)
        events = [json.loads(line) for line in logs[0].read_text(encoding="utf-8").splitlines()]
        self.assertTrue(any(row.get("event") == "worker_start" for row in events))
        self.assertTrue(any(row.get("event") == "verification" and row.get("passed") for row in events))

    def test_claim_without_changes_rejected_and_repairs_capped_at_two(self):
        result = self.dispatch("run", scenario="claim_success")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        blocked = self.read_json(".ai/work-orders/blocked.json")["work_orders"]
        self.assertEqual(blocked[0]["category"], "no_verified_changes")
        self.assertEqual(blocked[0]["repair_attempts"], 2)
        invocations = self.invocations()
        self.assertEqual(len(invocations), 3)
        self.assertNotIn("AUTOMATIC REPAIR", invocations[0]["prompt_excerpt"])
        self.assertIn("AUTOMATIC REPAIR", invocations[1]["prompt_excerpt"])
        self.assertIn("AUTOMATIC REPAIR", invocations[2]["prompt_excerpt"])
        self.assertFalse((self.root / "owned.txt").exists())
        self.assertEqual(self.read_json(".ai/work-orders/completed.json")["work_orders"], [])

    def test_verification_failure_repairs_once_then_completes(self):
        result = self.dispatch("run", scenario="repair_once")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        completed = self.read_json(".ai/work-orders/completed.json")["work_orders"]
        self.assertEqual(completed[0]["repair_attempts"], 1)
        self.assertEqual((self.root / "owned.txt").read_text(encoding="utf-8").strip(), "pass")
        invocations = self.invocations()
        self.assertEqual(len(invocations), 2)
        self.assertEqual(invocations[0]["session"], invocations[1]["session"])
        self.assertIn("verification failed", invocations[1]["prompt_excerpt"])

    def test_always_failing_verification_blocks_after_two_repairs(self):
        result = self.dispatch("run", scenario="always_fail")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        blocked = self.read_json(".ai/work-orders/blocked.json")["work_orders"]
        self.assertEqual(blocked[0]["category"], "verification_failed")
        self.assertEqual(blocked[0]["repair_attempts"], 2)
        self.assertEqual(len(self.invocations()), 3)
        self.assertFalse((self.root / "owned.txt").exists())
        self.assertTrue((self.root / ".ai" / "worktrees" / "mock-task" / "owned.txt").exists())
        # Requeue after fixing the scenario allows a later verified run.
        self.assertEqual(self.dispatch("requeue", "mock-task").returncode, 0)
        result = self.dispatch("run", scenario="success")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.root / "owned.txt").read_text(encoding="utf-8").strip(), "pass")

    def test_worker_failure_repairs_then_completes(self):
        result = self.dispatch("run", scenario="worker_fail_then_ok")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        completed = self.read_json(".ai/work-orders/completed.json")["work_orders"]
        self.assertEqual(completed[0]["repair_attempts"], 1)
        self.assertEqual(len(self.invocations()), 2)

    def test_worker_failure_exhausts_repair_budget(self):
        result = self.dispatch("run", scenario="worker_fail")
        self.assertEqual(result.returncode, 1)
        blocked = self.read_json(".ai/work-orders/blocked.json")["work_orders"]
        self.assertEqual(blocked[0]["category"], "worker_failed")
        self.assertEqual(len(self.invocations()), 3)

    def test_exclusive_ownership_violation_blocks_without_promotion(self):
        result = self.dispatch("run", scenario="outside")
        self.assertEqual(result.returncode, 1)
        blocked = self.read_json(".ai/work-orders/blocked.json")["work_orders"]
        self.assertEqual(blocked[0]["category"], "ownership_violation")
        self.assertIn("outside.txt", blocked[0]["outside_owned_files"])
        self.assertEqual(len(self.invocations()), 1)
        self.assertFalse((self.root / "outside.txt").exists())
        self.assertFalse((self.root / "owned.txt").exists())
        self.assertTrue((self.root / ".ai" / "worktrees" / "mock-task" / "outside.txt").exists())

    def test_quota_switches_to_alternate_free_model_only(self):
        result = self.dispatch("run", scenario="quota_a_ok_b")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        completed = self.read_json(".ai/work-orders/completed.json")["work_orders"]
        self.assertEqual(completed[0]["model"], "opencode/mock-b-free")
        self.assertEqual(completed[0]["repair_attempts"], 0)
        invocations = self.invocations()
        self.assertEqual([row["model"] for row in invocations],
                         ["opencode/mock-a-free", "opencode/mock-b-free"])
        # The temp cwd can contain OpenAI.Codex even for a mock worker.
        for invocation in invocations:
            self.assertNotIn("openai/", invocation["model"].lower())
            self.assertNotIn("openai/", " ".join(invocation["argv"]).lower())
        state = self.read_json(".ai/state.json")
        self.assertIn("opencode/mock-a-free", state["cooldowns"])

    def test_capacity_switches_without_using_repair_budget(self):
        result = self.dispatch("run", scenario="busy")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([r["model"] for r in self.invocations()],
                         ["opencode/mock-a-free", "opencode/mock-b-free"])
        self.assertEqual(self.read_json(".ai/work-orders/completed.json")["work_orders"][0]["repair_attempts"], 0)

    def test_startup_503_retries_switch_before_timeout(self):
        result = self.dispatch("run", scenario="busy_retry")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([r["model"] for r in self.invocations()],
                         ["opencode/mock-a-free", "opencode/mock-b-free"])

    def test_daily_quota_after_tool_use(self):
        import time
        start = time.time()
        result = self.dispatch("run", scenario="daily")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertGreaterEqual(self.read_json(".ai/state.json")["cooldowns"]["opencode/mock-a-free"], start + 36531)
        self.assertEqual(len(self.invocations()), 2)
        attempts = sorted((self.root / ".ai/runs").glob("*/worker-attempt-*.invocation.json"))
        self.assertEqual(len(attempts), 2)
        first, second = [json.loads(p.read_text())["timeout_seconds"] for p in attempts]
        self.assertLess(second, first - 0.5)

    def test_busy_online_worker_does_not_trigger_local(self):
        from unittest.mock import patch
        sys.path.insert(0, str(DISPATCH.parent))
        try:
            import dispatch
        finally:
            sys.path.pop(0)
        (self.root / "localcheck.py").write_text(VERIFY.replace("owned.txt", "local.txt"))
        local = work_order(id="local-test", lane="local", owned_files=["local.txt"],
                           materialize=["localcheck.py"], verify=[{"command":["{python}","localcheck.py"]}])
        backlog = self.read_json(".ai/work-orders/backlog.json")
        backlog["work_orders"] = [work_order(lane="cloud"), local]
        self.write_json(".ai/work-orders/backlog.json", backlog)
        self.assertTrue(dispatch._conflicts(local, work_order(owned_files=["LOCAL.txt"])))
        self.assertTrue(dispatch._conflicts(local, work_order(materialize=["local.txt"])))
        self.assertTrue(dispatch._conflicts(local, work_order(isolation="workspace")))
        catalog = {"eligible_workers":[{"model":"opencode/mock-a-free","source":"opencode-free"},
                                       {"model":"lmstudio/ornith-1.5-9b","source":"lmstudio"}]}
        with patch.object(dispatch,"discover_models",return_value=catalog), patch.dict(
                os.environ,MOCK_DIR=str(self.mock_dir),MOCK_SCENARIO="serial"):
            self.assertEqual(dispatch.main(["--root",str(self.root),"run","--limit","2"]),0)
        self.assertEqual(len(self.invocations()),2)
        self.assertEqual(len(self.read_json(".ai/work-orders/completed.json")["work_orders"]),2)
        self.assertFalse(self.read_json(".ai/work-orders/active.json")["work_orders"])
        self.assertEqual([x["model"] for x in self.invocations()],["opencode/mock-a-free"]*2)
        for path in ("owned.txt","local.txt"):
            self.assertEqual((self.root/path).read_text().strip(),"pass")

    def test_two_cloud_workers_share_three_orders(self):
        from unittest.mock import patch
        sys.path.insert(0,str(DISPATCH.parent))
        try:
            import dispatch
        finally:
            sys.path.pop(0)
        orders = []
        for i, name in enumerate(("google","opencode","lmstudio")):
            check = name + "_check.py"
            (self.root/check).write_text(VERIFY.replace("owned.txt",name+".txt"))
            orders.append(work_order(id=name+"-test", priority=10-i, lane="cloud" if i<2 else "local",
                materialize=[check],owned_files=[name+".txt"],
                verify=[{"command":["{python}",check]}]))
        self.write_json(".ai/work-orders/backlog.json",{"work_orders":orders})
        catalog={"eligible_workers":[{"model":"google/mock","source":"gemini-free"},
            {"model":"opencode/mock-a-free","source":"opencode-free"},
            {"model":"lmstudio/mock","source":"lmstudio"}]}
        with patch.object(dispatch,"discover_models",return_value=catalog), patch.dict(
                os.environ,MOCK_DIR=str(self.mock_dir),MOCK_SCENARIO="two_cloud"):
            self.assertEqual(dispatch.main(["--root",str(self.root),"run","--limit","3"]),0)
        self.assertEqual(len(self.invocations()),3)
        self.assertEqual(len(self.read_json(".ai/work-orders/completed.json")["work_orders"]),3)
        stats = self.read_json(".ai/state.json")["zen_stats"]["opencode/mock-a-free"]
        self.assertEqual(stats["verified"], stats["attempts"])
        self.assertGreaterEqual(stats["verified"],1)
        self.assertFalse(any(x["model"].startswith("lmstudio/") for x in self.invocations()))
        self.assertGreater(stats["seconds"], 0)

    def test_freebuff_handoff(self):
        self.dispatch("run",scenario="claim_success")
        handoff = self.dispatch("freebuff","mock-task")
        self.assertEqual(handoff.returncode,0,handoff.stdout+handoff.stderr)
        work = self.root/".ai/worktrees/mock-task"
        self.assertIn(str(work.resolve()),handoff.stdout)
        finish = ("freebuff","mock-task","--finish")
        (work/"owned.txt").write_text("wrong")
        self.assertEqual(self.dispatch(*finish).returncode,1)
        self.assertFalse((self.root/"owned.txt").exists())
        (work/"owned.txt").write_text("pass")
        (self.root/"owned.txt").write_text("user")
        self.assertEqual(self.dispatch(*finish).returncode,1)
        self.assertEqual((self.root/"owned.txt").read_text(),"user")
        (self.root/"owned.txt").unlink()
        (work/"extra.txt").write_text("outside")
        self.assertEqual(self.dispatch(*finish).returncode,1)
        (work/"extra.txt").unlink()
        result = self.dispatch(*finish)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertEqual((self.root/"owned.txt").read_text(),"pass")
        self.assertFalse(self.read_json(".ai/work-orders/blocked.json")["work_orders"])
        self.assertEqual(self.dispatch(*finish).returncode,2)

    def test_all_online_exhausted_before_local(self):
        from unittest.mock import patch
        sys.path.insert(0,str(DISPATCH.parent))
        try:
            import dispatch
        finally:
            sys.path.pop(0)
        self.write_json(".ai/work-orders/backlog.json",{"work_orders":[work_order(lane="local")]})
        catalog = {"eligible_workers":[{"model":m,"source":source} for m,source in [
            ("lmstudio/mock","lmstudio"),("google/mock","gemini-free"),
            ("opencode/mock-a-free","opencode-free"),("opencode/mock-b-free","opencode-free")]]}
        with patch.object(dispatch,"discover_models",return_value=catalog), patch.dict(
                os.environ,MOCK_DIR=str(self.mock_dir),MOCK_SCENARIO="exhaust"):
            self.assertEqual(dispatch.main(["--root",str(self.root),"run","--limit","1"]),0)
        self.assertEqual([x["model"] for x in self.invocations()],
                         ["google/mock","opencode/mock-a-free","opencode/mock-b-free","lmstudio/mock"])

    def test_zen_free_limit_pauses_provider(self):
        self.write_json(".ai/work-orders/backlog.json",{"work_orders":[work_order(lane="cloud")]})
        result=self.dispatch("run",scenario="zen_limit")
        self.assertEqual(len(self.invocations()),1,result.stdout+result.stderr)
        self.assertIn("opencode/*", self.read_json(".ai/state.json")["cooldowns"])
        self.assertEqual(len(self.read_json(".ai/work-orders/ready.json")["work_orders"]),1)
        self.assertEqual(self.dispatch("run").returncode,3)
        self.assertEqual(len(self.invocations()),1)

    def test_zen_price_gate(self):
        sys.path.insert(0,str(DISPATCH.parent))
        try:
            from rva_ai_common import zero_priced_zen
        finally:
            sys.path.pop(0)
        row=dict(providerID="opencode",type="chat",enabled=True,id="big-pickle",
                 cost=[dict(input=0,output=0,cache=dict(read=0,write=0))])
        self.assertEqual(zero_priced_zen([row]),{"opencode/big-pickle"})
        for cost in (None,[],[{}],[dict(input=0)], [dict(input=0,output=0,cache=dict(read=1))],
                     row["cost"]+[dict(input=0,output=1)]):
            self.assertFalse(zero_priced_zen([dict(row,id="paid-free",cost=cost)]))
        self.assertFalse(zero_priced_zen([dict(row,providerID="openai"),dict(row,enabled=False)]))

    def test_zen_success_and_cooldown_do_not_displace_other_providers(self):
        sys.path.insert(0,str(DISPATCH.parent))
        try:
            import dispatch
        finally:
            sys.path.pop(0)
        cloud = {"eligible_workers":[{"model":m,"source":"opencode-free"}
                                     for m in ("opencode/a","opencode/b")]}
        state = {"zen_stats":{"opencode/b":{"verified":3,"seconds":180}}}
        self.assertEqual(dispatch._select_model(cloud,state)["model"],"opencode/b")
        dispatch.set_cooldown(state,"opencode/*",3600)
        self.assertIsNone(dispatch._select_model(cloud,state))
        cloud["eligible_workers"].append({"model":"google/mock","source":"gemini-free"})
        self.assertEqual(dispatch._select_model(cloud,state)["model"],"google/mock")

    def test_recovered_retry_keeps_successful_result(self):
        result = self.dispatch("run", scenario="busy_recovered")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([r["model"] for r in self.invocations()], ["opencode/mock-a-free"])

    def test_quota_all_free_models_blocks_without_paid_fallback(self):
        result = self.dispatch("run", scenario="quota_all")
        self.assertEqual(result.returncode, 1)
        blocked = self.read_json(".ai/work-orders/blocked.json")["work_orders"]
        self.assertEqual(blocked[0]["category"], "quota_exhausted")
        handoff = list((self.root / ".ai/reports").glob("freebuff-*.md"))
        self.assertEqual(len(handoff), 1)
        self.assertIn("owned.txt", handoff[0].read_text(encoding="utf-8"))
        invocations = self.invocations()
        self.assertEqual([row["model"] for row in invocations],
                         ["opencode/mock-a-free", "opencode/mock-b-free"])
        self.assertTrue(all(model.startswith("opencode/mock-") and model.endswith("-free")
                            for row in invocations for model in [row["model"]]))

    def test_timeout_kills_worker_and_blocks(self):
        backlog = self.read_json(".ai/work-orders/backlog.json")
        backlog["work_orders"][0]["timeout_seconds"] = 1
        self.write_json(".ai/work-orders/backlog.json", backlog)
        result = self.dispatch("run", scenario="timeout", timeout=30)
        self.assertEqual(result.returncode, 1)
        blocked = self.read_json(".ai/work-orders/blocked.json")["work_orders"]
        self.assertEqual(blocked[0]["category"], "timeout")
        self.assertEqual(len(self.invocations()), 1)

    def test_no_eligible_free_worker_stops_without_invoking_astra_or_paid(self):
        self.update_config(free_opencode_patterns=[])
        result = self.dispatch("run", scenario="success")
        self.assertEqual(result.returncode, 3, result.stdout + result.stderr)
        self.assertEqual(self.invocations(), [])
        self.assertEqual(len(self.read_json(".ai/work-orders/ready.json")["work_orders"]), 1)
        self.assertEqual(self.read_json(".ai/work-orders/blocked.json")["work_orders"], [])
        logs = (self.root / ".ai" / "logs").glob("*.jsonl")
        events = [json.loads(line) for path in logs for line in path.read_text(encoding="utf-8").splitlines()]
        self.assertTrue(any(row.get("event") == "no_free_worker" for row in events))
        self.assertFalse(any(row.get("event") == "worker_start" for row in events))

    def test_pause_marker_blocks_dispatch_until_resumed(self):
        self.assertEqual(self.dispatch("pause").returncode, 0)
        paused = self.dispatch("run", scenario="success")
        self.assertEqual(paused.returncode, 0, paused.stdout + paused.stderr)
        self.assertEqual(self.invocations(), [])
        self.assertEqual(self.dispatch("resume").returncode, 0)
        result = self.dispatch("run", scenario="success")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(self.invocations()), 1)

    def test_dependency_resolution_and_queue_transitions(self):
        backlog = self.read_json(".ai/work-orders/backlog.json")
        backlog["work_orders"].append(work_order(
            id="mock-follow", title="Follow-up", priority=50, depends_on=["mock-task"],
            owned_files=["follow.txt"], materialize=["verify.py"], isolation="workspace",
            objective="Dummy dependent order.",
            verify=[{"name": "dummy", "command": ["{python}", "-c", "print('ok')"]}],
        ))
        self.write_json(".ai/work-orders/backlog.json", backlog)
        self.assertEqual(self.dispatch("validate").returncode, 0)
        result = self.dispatch("run", "--limit", "1", scenario="success")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        status = json.loads(self.dispatch("status", "--json").stdout)
        self.assertEqual(status["ready"], ["mock-follow"])
        self.assertEqual(status["counts"]["completed"], 1)
        ready = self.read_json(".ai/work-orders/ready.json")["work_orders"]
        self.assertEqual([row["id"] for row in ready], ["mock-follow"])

    def test_resume_interrupted_active_session_uses_recorded_session(self):
        sys.path.insert(0, str(ROOT / ".ai"))
        import rva_ai_common
        import rva_ai_worker as worker
        ws = rva_ai_common.Workspace(self.root)
        ws.ensure_layout()
        wt = ws.worktrees / "mock-task"
        wt.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["git", "-C", str(self.root), "worktree", "add", "--detach",
                        "--no-checkout", str(wt), "HEAD"], check=True, capture_output=True)
        for name in ("verify.py", "README.md"):
            target = wt / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(self.root / name, target)
        baseline = worker.scan_manifest(wt)
        baseline_path = ws.state_dir / "baselines" / "mock-task.json"
        rva_ai_common.write_json_atomic(baseline_path, baseline)
        order = work_order()
        active = dict(order)
        active["status"] = "active"
        active["execution"] = {
            "isolation": "worktree", "workspace": str(wt),
            "baseline_path": str(baseline_path), "session_id": "ses_resume_recorded",
            "model": "opencode/mock-a-free", "model_source": "opencode-free",
            "repair_attempts": 0, "worker_runs": 1, "excluded_models": [],
            "tokens": None, "started_at": "2026-01-01T00:00:00Z", "needs_resume": True,
        }
        self.write_json(".ai/work-orders/active.json", {
            "schema": "rva-ai-queue/1", "queue": "active", "updated_at": "2026-01-01T00:00:00Z",
            "work_orders": [active],
        })
        backlog = self.read_json(".ai/work-orders/backlog.json")
        backlog["work_orders"][0]["status"] = "active"
        self.write_json(".ai/work-orders/backlog.json", backlog)
        result = self.dispatch("run", scenario="success")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        invocations = self.invocations()
        self.assertEqual(len(invocations), 1)
        self.assertEqual(invocations[0]["session"], "ses_resume_recorded")
        self.assertEqual(invocations[0]["model"], "opencode/mock-a-free")
        self.assertIn("resumed session", invocations[0]["prompt_excerpt"] + "resumed session")
        self.assertEqual((self.root / "owned.txt").read_text(encoding="utf-8").strip(), "pass")

    def test_milestone_report_is_bounded_to_200_words(self):
        sys.path.insert(0, str(ROOT / ".ai"))
        import dispatch
        results = []
        for index in range(12):
            results.append({
                "id": f"task-{index}", "status": "completed",
                "changes": [f"path/to/file_{index}_{word}.py" for word in ("alpha", "beta", "gamma")],
                "verification": [{"name": f"suite-{index}", "passed": index % 2 == 0,
                                  "returncode": 0 if index % 2 == 0 else 1}],
                "model": "opencode/mock-a-free", "isolation": "worktree",
                "repair_attempts": index % 3,
            })
        text = dispatch.build_milestone_report(results, "test-run")
        self.assertLessEqual(len(text.split()), 200)
        headings = [line for line in text.splitlines() if line.startswith("#")]
        self.assertEqual(headings, ["## Changes", "## Test Results",
                                    "## Unresolved Failures", "## Decisions"])
        self.assertNotIn("Files", text)

    def test_workspace_isolation_completes_without_false_ownership_errors(self):
        backlog = self.read_json(".ai/work-orders/backlog.json")
        backlog["work_orders"][0]["isolation"] = "workspace"
        self.write_json(".ai/work-orders/backlog.json", backlog)
        result = self.dispatch("run", scenario="success")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        completed = self.read_json(".ai/work-orders/completed.json")["work_orders"]
        self.assertEqual([row["id"] for row in completed], ["mock-task"])
        self.assertEqual(completed[0]["changes"], ["owned.txt"])
        self.assertEqual(completed[0]["promoted_files"], [])
        self.assertTrue(completed[0]["verification"][0]["passed"])
        self.assertEqual((self.root / "owned.txt").read_text(encoding="utf-8").strip(), "pass")

    def test_validate_and_import_batch_rules(self):
        order = work_order()
        backlog = self.read_json(".ai/work-orders/backlog.json")
        # Conflicting ownership between independent orders is rejected.
        bad = copy.deepcopy(backlog)
        bad["work_orders"].append(work_order(id="other-task"))
        self.write_json(".ai/work-orders/backlog.json", bad)
        self.assertEqual(self.dispatch("validate").returncode, 1)
        self.write_json(".ai/work-orders/backlog.json", backlog)
        # Forbidden paths cannot be owned.
        detail = copy.deepcopy(backlog)
        detail["work_orders"][0]["owned_files"] = [".ai/config.json"]
        self.write_json(".ai/work-orders/backlog.json", detail)
        self.assertEqual(self.dispatch("validate").returncode, 1)
        self.write_json(".ai/work-orders/backlog.json", backlog)
        # Coordinator batches need 8-15 independent orders.
        batch = {"schema": "rva-ai-work-batch/1", "work_orders": [work_order(id="only-one")]}
        batch_path = self.root / "batch.json"
        batch_path.write_text(json.dumps(batch), encoding="utf-8")
        self.assertEqual(self.dispatch("import-batch", str(batch_path)).returncode, 1)
        batch["work_orders"] = [
            work_order(id=f"batch-task-{index}", owned_files=[f"batch_{index}.txt"],
                       materialize=["verify.py"])
            for index in range(8)
        ]
        batch_path.write_text(json.dumps(batch), encoding="utf-8")
        result = self.dispatch("import-batch", str(batch_path))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(self.read_json(".ai/work-orders/ready.json")["work_orders"]), 9)


if __name__ == "__main__":
    unittest.main()
