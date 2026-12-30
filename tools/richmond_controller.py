"""Run ready Richmond tasks and keep local verification evidence."""
import argparse
from datetime import datetime, timezone
from hashlib import sha256
from html import escape
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import time
from uuid import uuid4

from atomic_output import write_json, write_text
from run_task import run_lock
from world_pipeline_core import digest

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "outputs/automation"
QUEUE = ROOT / "data/development_tasks.json"
DEFAULT_AI_MODEL = "gpt-6-luna"

COMMANDS = {
    "work-orders": ("tools/compile_pilot_work_orders.py",),
    "world-prep": ("tools/richmond_development.py", "prepare"),
    "world-index": ("tools/index_richmond_assets.py",),
    "context": ("tools/index_richmond_repo.py",),
    "drive-walk": ("tools/richmond_development.py","playtest","--suite","drive","--suite","walk"),
    "facades": ("tools/richmond_development.py","playtest","--suite","facades"),
    "tour": ("tools/richmond_development.py","playtest","--suite","tour"),
    "visual-audit": ("tools/richmond_visual_regression.py",),
    "photo-quality": ("tools/richmond_photo_quality.py",),
    "package": ("tools/richmond_development.py","build"),
}
IDENTIFIER = re.compile(r"[a-z][a-z0-9-]{0,63}")


def load_queue(path):
    document = json.loads(path.read_text(encoding="utf-8"))
    if document.get("schema") != "rva-development-tasks/1":
        raise ValueError("Unexpected task queue schema")
    rows = document["tasks"]
    tasks = {row["id"]: row for row in rows}
    if len(tasks) != len(rows):
        raise ValueError("Duplicate task ID")
    for key, task in tasks.items():
        if not IDENTIFIER.fullmatch(key) or task["kind"] not in {"local","ai-review","ai-edit","decision"}:
            raise ValueError(f"Invalid task {key}")
        if not set(task["after"]) <= tasks.keys() or not isinstance(task["priority"], int):
            raise ValueError(f"Invalid dependencies or priority for {key}")
        if task["kind"]!="decision" and not isinstance(task.get("timeout"),int):
            raise ValueError(f"Task timeout is missing for {key}")
        if task["kind"]!="decision" and not 1<=task["timeout"]<=3600:
            raise ValueError(f"Invalid task timeout for {key}")
        for pattern in task.get("inputs",[])+task.get("artifacts",[])+task.get("context",[]):
            if Path(pattern).is_absolute() or ".." in Path(pattern).parts:
                raise ValueError(f"Input must stay within the repository for {key}")
        if task["kind"] == "local" and task["command"] not in COMMANDS:
            raise ValueError(f"Unknown command for {key}")
        if task.get("refresh", False) and task["kind"] != "local":
            raise ValueError(f"Only local commands can refresh on every invocation: {key}")
        if task["kind"] == "ai-edit":
            if task["verify"] not in COMMANDS or not task["allowed_paths"]:
                raise ValueError(f"AI edits need an allowlist and verification command for {key}")
            for name in task["allowed_paths"]:
                path = Path(name)
                if path.is_absolute() or ".." in path.parts or name.startswith("."):
                    raise ValueError(f"Unsafe checkpoint path for {key}")
    pending = dict(tasks)
    resolved = set()
    while pending:
        ready = [name for name, task in pending.items() if set(task["after"]) <= resolved]
        if not ready:
            raise ValueError("Task dependencies contain a cycle")
        for name in ready:
            resolved.add(name)
            pending.pop(name)
    return tasks


def task_scope(tasks, targets):
    if not targets:
        return set(tasks)
    selected = set()
    pending = list(targets)
    while pending:
        name = pending.pop()
        if name not in selected:
            selected.add(name)
            pending.extend(tasks[name]["after"])
    return selected


def input_stamp(root, task, prerequisites):
    signature = sha256(json.dumps({"task":task,"after":prerequisites},sort_keys=True).encode())
    for pattern in task.get("inputs",[]):
        files = sorted(path for path in root.glob(pattern) if path.is_file())
        signature.update(pattern.encode())
        for path in files:
            signature.update(path.relative_to(root).as_posix().encode())
            with path.open("rb") as stream:
                for block in iter(lambda:stream.read(1024*1024),b""):
                    signature.update(block)
    return signature.hexdigest()


def artifact_digests(root, task):
    return {name: digest(root / name) for name in task.get("artifacts", []) if (root / name).is_file()}


def execute(command, cwd, log, timeout, *, env=None, prompt=None):
    log.parent.mkdir(parents=True,exist_ok=True)
    start = time.monotonic()
    with log.open("wb") as out:
        process = subprocess.Popen(command,cwd=cwd,env=env,stdout=out,stderr=subprocess.STDOUT,
                                   stdin=subprocess.PIPE if prompt is not None else subprocess.DEVNULL,
                                   creationflags=subprocess.CREATE_NEW_PROCESS_GROUP if os.name=="nt" else 0,
                                   start_new_session=os.name!="nt")
        try:
            process.communicate(input=prompt.encode("utf-8") if prompt is not None else None,timeout=timeout)
            return process.returncode,round(time.monotonic()-start,2)
        except (subprocess.TimeoutExpired, KeyboardInterrupt) as error:
            if process.poll() is None:
                if os.name=="nt":
                    subprocess.run(["taskkill","/pid",str(process.pid),"/t","/f"],
                                   stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
                else:
                    os.killpg(process.pid,signal.SIGKILL)
                if process.poll() is None:
                    process.kill()
                process.wait()
            if isinstance(error,KeyboardInterrupt):
                raise
            return 124,round(time.monotonic()-start,2)


def log_excerpt(log, limit=1600):
    if not log.is_file():
        return ""
    with log.open("rb") as stream:
        stream.seek(max(0, log.stat().st_size-limit))
        return stream.read(limit).decode("utf-8",errors="replace").strip()



def verification(log):
    with log.open(encoding="utf-8",errors="replace") as stream:
        for line in stream:
            if line.startswith("Run folder: "):
                summary = Path(line.removeprefix("Run folder: ").strip())/"summary.json"
                if not summary.is_file():
                    return None
                result = json.loads(summary.read_bytes())
                data = {"summary":str(summary),"checks":len(result["steps"]),
                        "failed":sum(item["status"]=="failed" for item in result["steps"])}
                archive = result.get("package",{}).get("zip")
                if archive and result["passed"]:
                    data["archive"] = str(summary.parent/archive)
                return data
    return None


def codex_events(log):
    completed = False
    totals = None
    limited = False
    with log.open(encoding="utf-8",errors="replace") as stream:
        for line in stream:
            try:
                event = json.loads(line)
            except ValueError:
                continue
            if not isinstance(event,dict):
                continue
            kind = event.get("type")
            if kind=="turn.completed":
                completed = True
                usage = event.get("usage",{})
                if all(isinstance(usage.get(key),int) for key in ("input_tokens","output_tokens")):
                    totals = (totals or 0)+usage["input_tokens"]+usage["output_tokens"]
            elif kind in {"error","turn.failed"}:
                message = json.dumps(event).lower()
                limited |= any(word in message for word in ("rate limit","usage limit","usage_limit","quota","rate_limit"))
    return completed,totals,limited


def git(root, *args):
    result = subprocess.run(["git","-C",str(root),*args],check=True,capture_output=True,encoding="utf-8",
                            errors="surrogateescape")
    return result.stdout


def changed_paths(root):
    paths = set()
    for args in (("diff","--name-only","-z","--no-renames","HEAD"),
                 ("ls-files","--others","--exclude-standard","-z")):
        paths.update(path for path in git(root,*args).split("\0") if path)
    return paths


class Controller:
    def __init__(self,root,output,tasks,options):
        self.root = root
        self.output = output
        self.tasks = tasks
        self.options = options
        state_path = output/"state.json"
        self.state = json.loads(state_path.read_text(encoding="utf-8")) if state_path.is_file() else {"tasks":{}}
        self.codex = shutil.which("codex")
        self.calls = 0
        self.tokens = 0
        self.usage_unknown = False
        self.ai_pause = ""
        for row in self.state["tasks"].values():
            if row["status"]=="running":
                row.update(status="interrupted",reason="Previous controller stopped during execution")

    def save(self):
        write_json(self.output/"state.json",self.state)
        self.dashboard()

    def dashboard(self):
        def link(path, label):
            href = Path(os.path.relpath(path, self.output)).as_posix()
            return f'<a href="{escape(href, quote=True)}">{escape(label)}</a>'

        rows = []
        for name, task in self.tasks.items():
            record = self.state["tasks"].get(name, {})
            status = record.get("status", "queued")
            waiting_for = [dep for dep in task["after"]
                           if self.state["tasks"].get(dep, {}).get("status") not in {"passed", "skipped"}]
            reason = record.get("reason", "") or ("After " + ", ".join(waiting_for) if waiting_for else "")
            details = escape(reason)
            summary = record.get("verification", {}).get("summary")
            if summary:
                details += "<br>" + link(summary, "Verification report")
            elif record.get("evidence") and status != "running":
                result = Path(record["evidence"]) / "result.json"
                if result.is_file():
                    details += "<br>" + link(result, "Task result")
            tokens = record.get("tokens")
            elapsed = record.get("elapsed_s")
            cells = [escape(name), escape(task["title"]), escape(status), details,
                     f"{elapsed:.1f} s" if elapsed is not None else "—",
                     f"{tokens:,}" if tokens is not None else "—"]
            rows.append("<tr>" + "".join(f"<td>{value}</td>" for value in cells) + "</tr>")
        records = {name:self.state["tasks"][name] for name in self.tasks if name in self.state["tasks"]}
        passed=sum(r["status"]=="passed" for r in records.values())
        local=sum(row["status"]=="passed" and self.tasks[name]["kind"]=="local" for name,row in records.items())
        measured=sum(row.get("tokens") or 0 for row in records.values())
        wait=sum(row["status"]=="waiting" for row in records.values())
        steps=[row["verification"] for row in records.values() if row.get("verification")]
        tested=sum(item["checks"] for item in steps)
        failed=sum(item["failed"] for item in steps)
        release=records.get("package",{}).get("verification",{}).get("archive")
        release_link = f'<p>{link(release, "Latest verified Windows ZIP")}</p>' if release else ""
        write_text(self.output/"index.html","""<!doctype html><html lang="en"><meta charset="utf-8">
<title>Richmond development</title><style>
body{font:16px system-ui;background:#f2f1eb;color:#1c2826;margin:4vw}
main{max-width:1040px;margin:auto}table{width:100%;border-collapse:collapse;background:#fff}
th,td{padding:.8rem;text-align:left;border-bottom:1px solid #e0e3de;vertical-align:top}th{background:#16443b;color:#fff}
td:first-child{font-family:monospace}p{line-height:1.5}</style><main>
<h1>Richmond development</h1>"""+f"<p>{local} local of {passed} completed tasks · {tested-failed}/{tested} recorded checks passed · {wait} owner decisions</p>"
          +f"<p>{measured:,} reported AI tokens in current task records. Human review time is unmeasured.</p>"+release_link
          +"<table><thead><tr><th scope='col'>Task</th><th scope='col'>Work</th><th scope='col'>Status</th>"
          +"<th scope='col'>Result</th><th scope='col'>Duration</th><th scope='col'>Tokens</th></tr></thead><tbody>"+"".join(rows)
          +"</tbody></table></main></html>")

    def codex_auth(self):
        if not self.codex:
            return None
        env = {key:value for key,value in os.environ.items()
               if key.upper() not in {"OPENAI_API_KEY","CODEX_API_KEY","OPENAI_BASE_URL"}}
        status = subprocess.run([self.codex,"login","status"],cwd=self.root,env=env,capture_output=True,text=True,
                                errors="replace",timeout=20)
        return env if status.returncode==0 and "chatgpt" in (status.stdout+status.stderr).lower() else None

    def ai(self, name, task, folder, timeout):
        if task.get("when")=="visual-flags":
            visual = json.loads((self.output/"visual-regression.json").read_bytes())
            if not visual["counts"].get("review",0):
                return {"status":"skipped","reason":"No visual exceptions require review","tokens":0}
        if not self.options.allow_ai:
            return {"status":"deferred","reason":"AI disabled for this run"}
        if self.ai_pause or self.calls>=self.options.ai_calls or self.tokens>=self.options.token_budget or self.usage_unknown:
            return {"status":"deferred","reason":self.ai_pause or "AI usage limit reached"}
        if getattr(self.options, "gauntlet_budget", False):
            from richmond_gauntlet import OUT, STATE, permit_ai
            observation = json.loads(OUT.read_bytes()) if OUT.exists() else {}
            policy = json.loads(STATE.read_bytes())["policy"]
            if not permit_ai(observation, policy, task["kind"], int(time.time())):
                return {"status": "deferred", "reason": "Gauntlet allowance is low, incomplete, or stale"}
        env = self.codex_auth()
        if env is None:
            self.ai_pause = "A local ChatGPT CLI login is required"
            return {"status":"deferred","reason":self.ai_pause}
        edit = task["kind"]=="ai-edit"
        workspace = self.root
        if edit:
            if changed_paths(self.root):
                return {"status":"deferred","reason":"AI checkpoints need a clean source commit"}
            workspace = folder/"worktree"
            git(self.root,"worktree","add","--detach",str(workspace),"HEAD")
        base = git(workspace,"rev-parse","HEAD").strip()
        prompt = task["prompt"] + "\nRead these files first: "+", ".join(task.get("context",[]))+". Keep verification local."
        if edit:
            prompt += "\nEdit only these files: "+", ".join(task["allowed_paths"])+". The controller owns Git checkpoints."
        usage = 0
        started = time.monotonic()
        for attempt in range(2 if edit else 1):
            if self.calls>=self.options.ai_calls or self.tokens>=self.options.token_budget:
                break
            remaining = timeout - (time.monotonic()-started)
            if remaining<=0:
                break
            log = folder/f"codex-{attempt+1}.jsonl"
            self.calls += 1
            selected_model = getattr(self.options, "ai_model", None) or DEFAULT_AI_MODEL
            code,_ = execute([self.codex,"-a","never","exec","--ignore-user-config","--ephemeral","--json",
                              "--sandbox","workspace-write" if edit else "read-only",
                              "--model",selected_model,"-"],
                             workspace,log,remaining,env=env,prompt=prompt)
            completed,spent,limited = codex_events(log)
            if spent is None:
                self.usage_unknown = True
            else:
                usage += spent
                self.tokens += spent
            if limited:
                self.ai_pause = "Codex reported a usage limit"
                return {"status":"deferred","reason":self.ai_pause,"tokens":usage or None}
            if not completed or code:
                return {"status":"failed","reason":f"Codex exited with {code} without a successful turn","tokens":usage or None}
            if not edit:
                return {"status":"passed","reason":"Read-only Codex review","tokens":usage or None,"checkpoint":base}
            changes = changed_paths(workspace)
            if git(workspace,"rev-parse","HEAD").strip()!=base or not changes<=set(task["allowed_paths"]):
                return {"status":"failed","reason":"Unexpected Git state or edits outside the task allowlist","tokens":usage or None}
            if not changes:
                return {"status":"failed","reason":"Codex produced no source edits to verify","tokens":usage or None}
            remaining = timeout - (time.monotonic()-started)
            if remaining<=0:
                break
            verify = folder/f"verify-{attempt+1}.log"
            code,_ = execute([sys.executable,*COMMANDS[task["verify"]]],workspace,verify,remaining)
            changes = changed_paths(workspace)
            if git(workspace,"rev-parse","HEAD").strip()!=base or not changes<=set(task["allowed_paths"]):
                return {"status":"failed","reason":"Verification touched files outside the task allowlist","tokens":usage or None}
            if code==0 and changes:
                git(workspace,"add","--",*sorted(changes))
                git(workspace,"commit","-m",f"RVA {name}: {task['title']}")
                return {"status":"passed","reason":"Verified isolated Git checkpoint","tokens":usage or None,
                        "checkpoint":git(workspace,"rev-parse","HEAD").strip()}
            if self.usage_unknown:
                break
            prompt += "\nThe local verifier returned a failure. Repair only this failure:\n"+log_excerpt(verify)
        return {"status":"failed","reason":"Verification or repair budget exhausted","tokens":usage or None}

    def run(self):
        done = set()
        tried = set()
        actions = 0
        records = self.state["tasks"]
        scope = task_scope(self.tasks, getattr(self.options, "target", []))
        ordered = sorted(scope, key=lambda name: (-self.tasks[name]["priority"], name))
        while actions < self.options.limit:
            progressed = False
            for name in ordered:
                task = self.tasks[name]
                if name in tried or name in done or not set(task["after"])<=done:
                    continue
                prerequisites = {dep:records[dep]["stamp"] for dep in task["after"]}
                stamp = input_stamp(self.root,task,prerequisites)
                old = records.get(name,{})
                reusable = name not in self.options.retry and not task.get("refresh", False)
                if reusable and old.get("stamp") == stamp and old.get("status") in {"passed", "skipped"}:
                    verified = old.get("verification", {})
                    evidence_exists = all(Path(verified[key]).is_file() for key in ("summary", "archive") if key in verified)
                    artifacts = artifact_digests(self.root, task)
                    artifacts_match = (artifacts == old.get("artifact_digests", {})
                                       and artifacts.keys() == set(task.get("artifacts", [])))
                    if evidence_exists and artifacts_match:
                        done.add(name)
                        progressed = True
                        continue
                if task["kind"]=="decision":
                    records[name]={"status":"waiting","reason":task["title"],"stamp":stamp}
                    tried.add(name)
                    continue
                if reusable and old.get("stamp")==stamp and old.get("status") in {"failed","interrupted"}:
                    tried.add(name)
                    continue
                folder = self.output/"runs"/f"{datetime.now(timezone.utc):%Y%m%dT%H%M%S}-{name}-{uuid4().hex[:6]}"
                folder.mkdir(parents=True)
                row = {"status":"running","stamp":stamp,"evidence":str(folder),
                       "started_at":datetime.now(timezone.utc).isoformat()}
                records[name]=row
                self.save()
                print(f"{name}: {task['title']}",flush=True)
                start=time.monotonic()
                try:
                    if task["kind"]=="local":
                        command = [sys.executable,*COMMANDS[task["command"]]]
                        if task["command"]=="visual-audit" and getattr(self.options,"render",False):
                            command.append("--render")
                        code,_=execute(command,self.root,folder/"run.log",task["timeout"])
                        status = "passed" if code==0 else "deferred" if code==75 and task["command"]=="visual-audit" else "failed"
                        row.update(status=status,
                                   reason="Local verification passed" if code==0 else log_excerpt(folder/"run.log",500),
                                   tokens=0,checkpoint=git(self.root,"rev-parse","HEAD").strip())
                        verify = verification(folder/"run.log")
                        if verify:
                            row["verification"] = verify
                        if code==0:
                            row["stamp"] = input_stamp(self.root,task,prerequisites)
                    else:
                        row.update(self.ai(name,task,folder,task["timeout"]))
                    if row["status"] == "passed" and task.get("artifacts"):
                        artifacts = artifact_digests(self.root, task)
                        missing = sorted(set(task["artifacts"]) - artifacts.keys())
                        if missing:
                            raise ValueError("Task produced no artifact at " + ", ".join(missing))
                        row["artifact_digests"] = artifacts
                except (OSError,ValueError,subprocess.SubprocessError) as error:
                    row.update(status="failed",reason=str(error))
                row["elapsed_s"]=round(time.monotonic()-start,2)
                row["finished_at"]=datetime.now(timezone.utc).isoformat()
                write_json(folder/"result.json",row)
                self.save()
                tried.add(name)
                if row["status"] in {"passed","skipped"}:
                    done.add(name)
                refreshed = (task.get("refresh", False) and row["status"] == old.get("status") == "passed"
                             and row["stamp"] == old.get("stamp"))
                if row["status"] not in {"deferred", "skipped"} and not refreshed:
                    actions += 1
                progressed=True
                print(f"  {row['status']}  {row.get('reason','')}",flush=True)
                if actions>=self.options.limit:
                    break
            if not progressed:
                break
        self.save()
        return int(any(records[name]["status"]=="failed" for name in tried if name in records))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action",choices=("run","status"))
    parser.add_argument("--limit",type=int,default=3)
    parser.add_argument("--retry",action="append",default=[])
    parser.add_argument("--target", action="append", default=[], help="Run this task and its prerequisites. Repeat to select multiple tasks.")
    parser.add_argument("--allow-ai",action="store_true")
    parser.add_argument("--gauntlet-budget", action="store_true", help="Gate model calls on recorded subscription allowance")
    parser.add_argument("--render",action="store_true",help="Render the visual audit when its queued inputs change")
    parser.add_argument("--ai-model", default=DEFAULT_AI_MODEL,
                        help="Model available in the locally signed-in Codex CLI (default: %(default)s)")
    parser.add_argument("--ai-calls",type=int,default=1)
    parser.add_argument("--token-budget",type=int,default=20000,
                        help="Stop additional Codex calls after reported usage reaches this threshold")
    options=parser.parse_args()
    if min(options.limit,options.ai_calls,options.token_budget)<1:
        parser.error("Limits must be positive")
    tasks=load_queue(QUEUE)
    if not set(options.retry)<=tasks.keys():
        parser.error("Unknown task in --retry")
    if not set(options.target) <= tasks.keys():
        parser.error("Unknown task in --target")
    if options.target and options.action != "run":
        parser.error("--target requires run")
    if not set(options.retry) <= task_scope(tasks, options.target):
        parser.error("--retry task is outside the selected targets and their prerequisites")
    OUTPUT.mkdir(parents=True,exist_ok=True)
    with run_lock(OUTPUT/".lock"):
        instance=Controller(ROOT,OUTPUT,tasks,options)
        if options.action=="run":
            status=instance.run()
        else:
            instance.save()
            print(json.dumps(instance.state,indent=2))
            status=0
    print(f"Dashboard {OUTPUT/'index.html'}")
    return status


if __name__=="__main__":
    raise SystemExit(main())
