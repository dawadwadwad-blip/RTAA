"""Shared config, queue, discovery and locking helpers for the RVA AI dispatcher."""

from __future__ import annotations

from datetime import datetime, timezone
from fnmatch import fnmatchcase
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

BACKLOG_SCHEMA = "rva-ai-work-orders/1"
QUEUE_SCHEMA = "rva-ai-queue/1"
CONFIG_SCHEMA = "rva-ai-config/1"
STATE_SCHEMA = "rva-ai-state/1"
DISCOVERY_SCHEMA = "rva-ai-model-discovery/1"
QUEUE_NAMES = ("ready", "active", "completed", "blocked")
DEFAULT_FORBIDDEN_OWNERS = (
    ".ai/**", ".git/**", ".env*", "**/.env*", "**/credentials*",
)

DEFAULTS = {
    "schema": CONFIG_SCHEMA,
    "opencode_command": ["opencode"],
    "opencode_run_flags": ["--standalone"],
    "agent": "rva-worker",
    "default_timeout_seconds": 600,
    "verification_timeout_seconds": 300,
    "max_tasks_per_run": 1,
    "max_repair_attempts": 2,
    "quota_cooldown_seconds": 3600,
    "discovery_timeout_seconds": 30,
    "log_excerpt_chars": 1800,
    "worker_precedence": ["opencode-free", "gemini-free", "lmstudio"],
    "preferred_models": [],
    "reserved_model_patterns": ["*astra*"],
    "free_opencode_patterns": ["opencode/*"],
    "gemini_flash": {
        "enabled": False,
        "project_id": "",
        "billing_tier": "",
        "models": ["google/gemini-3-flash-preview", "google/gemini-flash-latest"],
        "require_env_project": False,
        "env_var": "RVA_GEMINI_FREE_PROJECT",
    },
    "lmstudio": {
        "enabled": True,
        "url": "http://127.0.0.1:1234/v1/models",
        "timeout_seconds": 1.5,
        "provider_prefix": "lmstudio/",
        "exclude_patterns": ["*embed*", "*rerank*"],
    },
    "fallback_models": [],
}


def utc_now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def stamp_compact():
    return datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def new_session_id():
    return "ses_" + uuid.uuid4().hex[:24]


def deep_merge(base, override):
    result = dict(base)
    for key, value in (override or {}).items():
        if isinstance(value, dict) and isinstance(result.get(key), dict):
            result[key] = deep_merge(result[key], value)
        else:
            result[key] = value
    return result


def read_json(path, default=None):
    path = Path(path)
    if not path.is_file():
        return default
    return json.loads(path.read_text(encoding="utf-8"))


def write_json_atomic(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(path.name + f".tmp-{os.getpid()}-{uuid.uuid4().hex[:6]}")
    temp.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    os.replace(temp, path)


class Workspace:
    """Resolved .ai paths for a repository root."""

    def __init__(self, root):
        self.root = Path(root).resolve()
        self.ai = self.root / ".ai"
        self.work_orders = self.ai / "work-orders"
        self.backlog_path = self.work_orders / "backlog.json"
        self.reports = self.ai / "reports"
        self.prompts = self.ai / "prompts"
        self.logs = self.ai / "logs"
        self.runs = self.ai / "runs"
        self.state_dir = self.ai / "state"
        self.worktrees = self.ai / "worktrees"
        self.locks = self.ai / "locks"
        self.config_path = self.ai / "config.json"
        self.state_path = self.ai / "state.json"
        self.pause_path = self.ai / "PAUSED"
        self.dispatch_lock = self.ai / "runtime" / "dispatch.lock"
        self.discovery_path = self.state_dir / "discovery.json"

    def queue_path(self, name):
        return self.work_orders / f"{name}.json"

    def ensure_layout(self):
        for folder in (self.work_orders, self.reports, self.prompts, self.logs,
                       self.runs, self.state_dir, self.locks, self.ai / "runtime"):
            folder.mkdir(parents=True, exist_ok=True)
        if not self.backlog_path.exists():
            write_json_atomic(self.backlog_path, {
                "schema": BACKLOG_SCHEMA, "updated_at": utc_now(), "work_orders": [],
            })
        for name in QUEUE_NAMES:
            path = self.queue_path(name)
            if not path.exists():
                write_json_atomic(path, {
                    "schema": QUEUE_SCHEMA, "queue": name, "updated_at": utc_now(), "work_orders": [],
                })
        if not self.state_path.exists():
            write_json_atomic(self.state_path, {
                "schema": STATE_SCHEMA, "cooldowns": {}, "updated_at": utc_now(),
            })


def load_config(ws):
    data = read_json(ws.config_path, {}) or {}
    return deep_merge(DEFAULTS, data)


def load_state(ws):
    state = read_json(ws.state_path, None)
    if not isinstance(state, dict):
        state = {}
    state.setdefault("schema", STATE_SCHEMA)
    state.setdefault("cooldowns", {})
    return state


def save_state(ws, state):
    state["schema"] = STATE_SCHEMA
    state["updated_at"] = utc_now()
    write_json_atomic(ws.state_path, state)


class RunLogger:
    """Structured JSON-lines logging with concise console output."""

    def __init__(self, ws, run_id):
        self.ws = ws
        self.run_id = run_id
        self.path = ws.logs / f"{run_id}.jsonl"
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._handle = self.path.open("a", encoding="utf-8")

    def event(self, name, message=None, **fields):
        record = {"ts": utc_now(), "run_id": self.run_id, "event": name}
        if message:
            record["message"] = message
        record.update(fields)
        self._handle.write(json.dumps(record, ensure_ascii=False) + "\n")
        self._handle.flush()
        if message:
            print(f"[{name}] {message}", flush=True)
        elif name in ("worker_start", "worker_end", "verification", "task_completed", "task_blocked"):
            compact = " ".join(f"{k}={v}" for k, v in fields.items()
                               if k in ("task", "model", "status", "returncode", "passed", "category"))
            print(f"[{name}] {compact}", flush=True)
        return record

    def close(self):
        try:
            self._handle.close()
        except Exception:
            pass


# ---------------------------------------------------------------------------
# Command and process helpers
# ---------------------------------------------------------------------------

def split_command(value):
    if isinstance(value, (list, tuple)):
        return [str(item) for item in value]
    if isinstance(value, str):
        if not value.strip():
            return []
        return [part.strip('"') for part in shlex.split(value, posix=False)]
    return []


def resolve_opencode_prefix(ws, config, override=None):
    raw = split_command(override) if override else split_command(config.get("opencode_command"))
    if not raw:
        raw = ["opencode"]
    program = raw[0]
    rest = raw[1:]
    if os.path.sep in program or "/" in program or (len(program) > 1 and program[1] == ":"):
        resolved = program
    else:
        resolved = shutil.which(program) or program
    if os.name == "nt" and str(resolved).lower().endswith((".cmd", ".bat")):
        return ["cmd.exe", "/c", resolved, *rest]
    return [resolved, *rest]


def expand_command(tokens, ws, config):
    expanded = []
    python_override = config.get("python_command")
    for token in tokens:
        if token == "{python}":
            expanded.append(str(python_override or sys.executable))
        elif token == "{root}":
            expanded.append(str(ws.root))
        else:
            expanded.append(str(token))
    return expanded


def pid_alive(pid):
    if not isinstance(pid, int) or pid <= 0:
        return False
    if os.name == "nt":
        try:
            output = subprocess.run(
                ["tasklist", "/FI", f"PID eq {pid}", "/NH"],
                capture_output=True, text=True, timeout=10,
            ).stdout
            return str(pid) in output
        except Exception:
            return False
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


class DispatchLock:
    def __init__(self, ws):
        self.path = ws.dispatch_lock

    def acquire(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        if self.path.exists():
            try:
                data = read_json(self.path, {}) or {}
                pid = int(data.get("pid", 0))
            except Exception:
                pid = 0
            # An empty or unreadable lock may be another process between create and write.
            if not pid or pid_alive(pid):
                return False, pid
            self.path.unlink(missing_ok=True)
        try:
            handle = os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        except FileExistsError:
            return False, 0
        with os.fdopen(handle, "w", encoding="utf-8") as stream:
            json.dump({"pid": os.getpid(), "created_at": utc_now()}, stream)
        return True, os.getpid()

    def release(self):
        try:
            data = read_json(self.path, {}) or {}
            if int(data.get("pid", 0)) == os.getpid():
                self.path.unlink(missing_ok=True)
        except Exception:
            pass


# ---------------------------------------------------------------------------
# Model discovery: only explicitly free models are selectable.
# ---------------------------------------------------------------------------

def _gemini_status(config, env=None):
    env = os.environ if env is None else env
    gemini = config.get("gemini_flash") or {}
    if not gemini.get("enabled"):
        return False, "disabled: configure an explicit free-tier Gemini API project to enable", []
    project = str(gemini.get("project_id") or "").strip()
    env_var = str(gemini.get("env_var") or "RVA_GEMINI_FREE_PROJECT")
    if not project and env.get(env_var):
        project = env[env_var].strip()
    if not project or "replace" in project.lower():
        return False, f"missing explicit free-tier project_id (or {env_var})", []
    if gemini.get("require_env_project") and env.get(env_var) != project:
        return False, f"{env_var} does not match configured free-tier project_id", []
    tier = str(gemini.get("billing_tier") or "").strip().lower()
    if tier != "free":
        return False, "billing_tier must be explicitly set to 'free'; billing status is never assumed", []
    models = [str(item) for item in (gemini.get("models") or []) if str(item).strip()]
    if not models:
        return False, "no Gemini Flash models configured", []
    return True, f"explicit free-tier project {project}", models


def zero_priced_zen(rows):
    """Accept only explicit all-zero chat pricing, including every cache and cost tier."""
    def zero(value):
        if isinstance(value, dict):
            return bool(value) and all(zero(v) for v in value.values())
        return type(value) in (int, float) and value == 0

    prices = {}
    for row in rows:
        if not isinstance(row, dict) or row.get("providerID") != "opencode":
            continue
        name = row.get("id")
        if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z0-9._-]+", name):
            continue
        model = "opencode/" + name
        tiers = row.get("cost")
        ok = (row.get("type") == "chat" and row.get("enabled") is True
              and isinstance(tiers, list) and bool(tiers) and all(
                  isinstance(t, dict) and "input" in t and "output" in t and zero(t)
                  for t in tiers))
        prices[model] = ok and prices.get(model, True)
    return {m for m, ok in prices.items() if ok}


def zen_prices(prefix, root, env, timeout):
    # The first API snapshot can be empty while OpenCode initializes plugins.
    deadline = time.monotonic() + min(timeout, 25)
    for attempt in range(5):
        try:
            result = subprocess.run([*prefix, "api", "model.list"], cwd=root, env=env,
                                    capture_output=True, timeout=max(.1,deadline-time.monotonic()))
            if result.returncode:
                return set(), "OpenCode model.list failed"
            rows = json.loads(result.stdout).get("data")
            if isinstance(rows, list) and any(isinstance(r, dict) and r.get("providerID") == "opencode" for r in rows):
                free = zero_priced_zen(rows)
                return free, f"{len(free)} models with verified zero prices"
        except (ValueError, AttributeError, OSError, subprocess.TimeoutExpired):
            return set(), "OpenCode pricing unavailable"
        if attempt == 4 or time.monotonic()+1 >= deadline:
            break
        time.sleep(1)
    return set(), "No Zen pricing in model.list"


def discover_models(ws, config, logger=None, opencode_override=None, env=None):
    env = os.environ if env is None else env
    prefix = resolve_opencode_prefix(ws, config, opencode_override)
    timeout = float(config.get("discovery_timeout_seconds", 30))
    opencode_models = []
    opencode_status = {"ok": False, "command": " ".join(prefix + ["models"]), "reason": ""}
    try:
        result = subprocess.run(
            [*prefix, "models"], cwd=ws.root, capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=timeout, env=env,
        )
        if result.returncode == 0:
            for raw in (result.stdout or "").splitlines():
                line = re.sub(r"\x1b\[[0-9;]*m", "", raw).strip()
                if not line or " " in line or "/" not in line:
                    continue
                if re.match(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.:/@-]+$", line):
                    if line not in opencode_models:
                        opencode_models.append(line)
            opencode_status["ok"] = bool(opencode_models)
            if not opencode_models:
                opencode_status["reason"] = "opencode models returned no model ids"
        else:
            opencode_status["reason"] = _excerpt(result.stderr or result.stdout, 300) or f"exit {result.returncode}"
    except Exception as error:
        opencode_status["reason"] = f"{type(error).__name__}: {error}"

    reserved_patterns = [str(p).lower() for p in (config.get("reserved_model_patterns") or [])]
    free_patterns = [str(p).lower() for p in (config.get("free_opencode_patterns") or [])]
    zen = set()
    if (config.get("opencode_free", {}).get("enabled", True) and free_patterns
            and any(m.startswith("opencode/") for m in opencode_models)):
        zen, reason = zen_prices(prefix, ws.root, env, timeout)
        opencode_status["reason"] = reason
        opencode_status["zero_priced"] = sorted(zen)
    gemini_ok, gemini_reason, gemini_models = _gemini_status(config, env)
    gemini_models = set(gemini_models) if gemini_ok else set()

    def is_reserved(model):
        lower = model.lower()
        return any(fnmatchcase(lower, pattern) for pattern in reserved_patterns)

    candidates = []
    excluded = []
    seen = set()
    reserved = []
    for model in opencode_models:
        if is_reserved(model):
            reserved.append(model)
            excluded.append({"model": model, "reason": "reserved exclusively for GPT-6.3 Astra manual use"})
            continue
        lower = model.lower()
        if model in zen and any(fnmatchcase(lower, pattern) for pattern in free_patterns):
            candidates.append({"model": model, "source": "opencode-free",
                               "reason": "OpenCode model.list reports zero prices"})
        elif model in gemini_models:
            candidates.append({"model": model, "source": "gemini-free",
                               "reason": "configured free-tier Gemini Gemini Flash project"})
        else:
            if model.startswith("google/"):
                reason = "Google model not enabled; " + gemini_reason
            else:
                reason = "not explicitly free; excluded to prevent paid API use"
            excluded.append({"model": model, "reason": reason})
        seen.add(model)

    lmstudio_cfg = config.get("lmstudio") or {}
    lmstudio_status = {"ok": False, "reason": "disabled", "models": []}
    if lmstudio_cfg.get("enabled"):
        url = str(lmstudio_cfg.get("url") or "http://127.0.0.1:1234/v1/models")
        prefix_name = str(lmstudio_cfg.get("provider_prefix") or "lmstudio/")
        try:
            request = urllib.request.Request(url, headers={"Accept": "application/json"})
            with urllib.request.urlopen(request, timeout=float(lmstudio_cfg.get("timeout_seconds", 1.5))) as response:
                payload = json.loads(response.read().decode("utf-8", errors="replace"))
            ids = []
            for row in payload.get("data", []):
                if isinstance(row, dict) and row.get("id"):
                    ids.append(str(row["id"]))
            lmstudio_excludes = [str(p).lower() for p in (lmstudio_cfg.get("exclude_patterns") or [])]
            for local_id in ids:
                model = local_id if local_id.startswith(prefix_name) else prefix_name + local_id
                if is_reserved(model):
                    reserved.append(model)
                    excluded.append({"model": model, "reason": "reserved exclusively for GPT-6.3 Astra manual use"})
                    continue
                if any(fnmatchcase(model.lower(), pattern) for pattern in lmstudio_excludes):
                    excluded.append({"model": model, "reason": "excluded local model pattern (for example embeddings)"})
                    continue
                if model not in seen:
                    candidates.append({"model": model, "source": "lmstudio",
                                       "reason": "local LM Studio chat model (no API billing)"})
                    seen.add(model)
                elif not any(row["model"] == model for row in candidates):
                    # The provider-listed id was classified as non-free before the local probe
                    # confirmed it is served by LM Studio. Promote it to a local candidate.
                    excluded[:] = [row for row in excluded if row["model"] != model]
                    candidates.append({"model": model, "source": "lmstudio",
                                       "reason": "local LM Studio chat model (no API billing)"})
            usable = [row for row in candidates if row["source"] == "lmstudio"]
            lmstudio_status = {
                "ok": bool(usable),
                "reason": ("reachable" if usable else
                           ("reachable; no usable chat models (embedding/rerank models excluded)"
                            if ids else "reachable; no models served")),
                "models": ids,
            }
        except Exception as error:
            lmstudio_status = {"ok": False, "reason": f"{type(error).__name__}: {error}", "models": []}

    precedence = [str(item) for item in (config.get("worker_precedence") or [])]
    order = [(item, index) for index, item in enumerate(precedence)]
    order_map = {name: index for name, index in order}
    preferred = [str(item) for item in (config.get("preferred_models") or [])]

    original_order = {row["model"]: index for index, row in enumerate(candidates)}

    def sort_key(item):
        model = item["model"]
        try:
            pref = preferred.index(model)
        except ValueError:
            pref = len(preferred)
        source_rank = order_map.get(item["source"], len(precedence))
        return (pref, source_rank, original_order.get(model, 0))

    candidates.sort(key=sort_key)
    preferred_local = lmstudio_cfg.get("preferred_model")
    if preferred_local:
        slots = [i for i, row in enumerate(candidates) if row["source"] == "lmstudio"]
        for i in slots:
            if candidates[i]["model"] == prefix_name + preferred_local:
                candidates[slots[0]], candidates[i] = candidates[i], candidates[slots[0]]
                break
    discovery = {
        "schema": DISCOVERY_SCHEMA,
        "discovered_at": utc_now(),
        "opencode_models": opencode_models,
        "sources": {
            "opencode": opencode_status,
            "gemini_flash": {"enabled": bool((config.get("gemini_flash") or {}).get("enabled")),
                             "ok": gemini_ok, "reason": gemini_reason,
                             "models": sorted(gemini_models)},
            "lmstudio": lmstudio_status,
        },
        "reserved_astra": sorted(set(reserved)),
        "eligible_workers": candidates,
        "excluded": excluded,
    }
    if logger is not None:
        logger.event(
            "model_discovery",
            f"{len(candidates)} free worker model(s), {len(reserved)} Astra-reserved model(s) excluded",
            eligible=[row["model"] for row in candidates],
            reserved=discovery["reserved_astra"],
            opencode_ok=opencode_status["ok"],
            lmstudio_ok=lmstudio_status["ok"],
            gemini_ok=gemini_ok,
        )
    return discovery


def _excerpt(text, limit=1200):
    text = (text or "").strip()
    if len(text) <= limit:
        return text
    return text[:limit // 2] + "\n...[truncated]...\n" + text[-limit // 2:]


# ---------------------------------------------------------------------------
# Work-order validation and queue management
# ---------------------------------------------------------------------------

def patterns_overlap(left, right):
    a, b = str(left), str(right)
    if a == b:
        return True
    return fnmatchcase(a, b) or fnmatchcase(b, a)


def is_owned(rel_path, owned_patterns):
    rel = str(rel_path).replace("\\", "/")
    return any(fnmatchcase(rel, str(pattern).replace("\\", "/")) for pattern in owned_patterns)


def validate_work_order(wo, known_ids=None, strict_verify=True):
    errors = []
    if not isinstance(wo, dict):
        return ["work order must be an object"]
    required = ("id", "title", "objective", "owned_files", "verify")
    for key in required:
        if not wo.get(key):
            errors.append(f"missing required field '{key}'")
    wid = str(wo.get("id", ""))
    if wo.get("lane", "auto") not in ("auto", "local", "cloud"):
        errors.append("lane must be auto, local or cloud")
    if wid and not re.match(r"^[a-z0-9][a-z0-9-]{1,63}$", wid):
        errors.append("id must match ^[a-z0-9][a-z0-9-]{1,63}$")
    if "priority" in wo and not isinstance(wo.get("priority"), (int, float)):
        errors.append("priority must be numeric")
    depends = wo.get("depends_on", [])
    if not isinstance(depends, list):
        errors.append("depends_on must be a list")
        depends = []
    if wid in depends:
        errors.append("work order cannot depend on itself")
    if known_ids is not None:
        for dep in depends:
            if dep not in known_ids:
                errors.append(f"unknown dependency '{dep}'")
    owned = wo.get("owned_files")
    if not isinstance(owned, list) or not owned:
        errors.append("owned_files must be a non-empty list")
        owned = []
    for pattern in owned:
        if not isinstance(pattern, str) or not pattern.strip():
            errors.append("owned_files entries must be non-empty strings")
            continue
        normalized = pattern.replace("\\", "/")
        if normalized in ("*", "**", "**/*", "/*", ".", "./**"):
            errors.append(f"owned pattern too broad: '{pattern}'")
        for forbidden in list(DEFAULT_FORBIDDEN_OWNERS) + list(wo.get("forbidden_files") or []):
            if fnmatchcase(normalized, str(forbidden).replace("\\", "/")) or patterns_overlap(normalized, forbidden):
                errors.append(f"owned pattern '{pattern}' conflicts with forbidden pattern '{forbidden}'")
    forbidden = wo.get("forbidden_files", [])
    if not isinstance(forbidden, list):
        errors.append("forbidden_files must be a list")
    isolation = wo.get("isolation", "worktree")
    if isolation not in ("worktree", "workspace"):
        errors.append("isolation must be 'worktree' or 'workspace'")
    timeout = wo.get("timeout_seconds")
    if timeout is not None and (not isinstance(timeout, (int, float)) or timeout <= 0):
        errors.append("timeout_seconds must be positive")
    verify = wo.get("verify")
    if not isinstance(verify, list) or not verify:
        errors.append("verify must be a non-empty list of deterministic commands")
    else:
        for index, check in enumerate(verify):
            if not isinstance(check, dict) or not check.get("command"):
                errors.append(f"verify[{index}] needs a command")
                continue
            command = check["command"]
            if isinstance(command, str):
                if not command.strip():
                    errors.append(f"verify[{index}] command is empty")
            elif not isinstance(command, list) or not all(isinstance(t, str) for t in command):
                errors.append(f"verify[{index}] command must be a list of strings or a string")
            if check.get("timeout_seconds") is not None and float(check["timeout_seconds"]) <= 0:
                errors.append(f"verify[{index}] timeout must be positive")
            expected = check.get("expected_exit_codes", [0])
            if not isinstance(expected, list) or not expected:
                errors.append(f"verify[{index}] expected_exit_codes must be a non-empty list")
    for key in ("materialize", "context_files", "depends_on"):
        if key in wo and not isinstance(wo[key], list):
            errors.append(f"{key} must be a list")
    return errors


def check_backlog(backlog, config=None):
    errors = []
    orders = backlog.get("work_orders", [])
    ids = []
    for wo in orders:
        wid = wo.get("id")
        if wid in ids:
            errors.append(f"duplicate work order id '{wid}'")
        ids.append(wid)
    id_set = set(ids)
    for wo in orders:
        for error in validate_work_order(wo, known_ids=id_set):
            errors.append(f"{wo.get('id', '?')}: {error}")
    # Dependency cycles.
    graph = {wo.get("id"): list(wo.get("depends_on") or []) for wo in orders}
    visiting, visited = set(), set()

    def visit(node, trail):
        if node in visited:
            return
        if node in visiting:
            errors.append("dependency cycle: " + " -> ".join([*trail, node]))
            return
        visiting.add(node)
        for dep in graph.get(node, []):
            if dep in graph:
                visit(dep, [*trail, node])
        visiting.discard(node)
        visited.add(node)

    for node in graph:
        visit(node, [])
    # Overlapping ownership among independent (readiness-level) pending orders is advisory
    # here; dispatch enforces exclusivity at execution time. Reject exact duplicate patterns
    # between orders that do not depend on each other via transitive dependencies.
    for i, left in enumerate(orders):
        for right in orders[i + 1:]:
            if left.get("id") in right.get("depends_on", []) or right.get("id") in left.get("depends_on", []):
                continue
            overlaps = sorted({
                (a, b) for a in left.get("owned_files", [])
                for b in right.get("owned_files", []) if patterns_overlap(a, b)
            })
            if overlaps:
                errors.append(
                    f"owned_files overlap between independent orders '{left.get('id')}' and "
                    f"'{right.get('id')}': {overlaps[0][0]} / {overlaps[0][1]}"
                )
    return errors


def load_backlog(ws):
    data = read_json(ws.backlog_path, None)
    if not isinstance(data, dict):
        data = {"schema": BACKLOG_SCHEMA, "updated_at": utc_now(), "work_orders": []}
    data.setdefault("schema", BACKLOG_SCHEMA)
    data.setdefault("work_orders", [])
    return data


def save_backlog(ws, backlog):
    backlog["schema"] = BACKLOG_SCHEMA
    backlog["updated_at"] = utc_now()
    write_json_atomic(ws.backlog_path, backlog)


def load_queue(ws, name):
    data = read_json(ws.queue_path(name), None)
    if isinstance(data, dict) and isinstance(data.get("work_orders"), list):
        return data["work_orders"]
    if isinstance(data, list):
        return data
    return []


def save_queue(ws, name, records, extra=None):
    payload = {
        "schema": QUEUE_SCHEMA,
        "queue": name,
        "updated_at": utc_now(),
        "work_orders": records,
    }
    if extra:
        payload.update(extra)
    write_json_atomic(ws.queue_path(name), payload)


def _public_order(wo):
    return {key: value for key, value in wo.items() if not key.startswith("_")}


def refresh_queues(ws):
    """Recompute ready/active/completed/blocked queues from the backlog source."""
    backlog = load_backlog(ws)
    active = load_queue(ws, "active")
    completed = load_queue(ws, "completed")
    blocked = load_queue(ws, "blocked")
    completed_ids = {row.get("id") for row in completed}
    active_ids = {row.get("id") for row in active}
    blocked_ids = {row.get("id") for row in blocked}

    ready = []
    for wo in backlog["work_orders"]:
        wid = wo.get("id")
        if wid in completed_ids:
            wo["status"] = "completed"
        elif wid in active_ids:
            wo["status"] = "active"
        elif wid in blocked_ids:
            wo["status"] = "blocked"
        else:
            wo["status"] = "pending"
            deps = list(wo.get("depends_on") or [])
            if all(dep in completed_ids for dep in deps):
                ready.append(_public_order(wo))
    ready.sort(key=lambda row: (-float(row.get("priority", 0)), str(row.get("id"))))
    save_backlog(ws, backlog)
    save_queue(ws, "ready", ready)
    save_queue(ws, "active", active)
    save_queue(ws, "completed", completed)
    save_queue(ws, "blocked", blocked)
    return {"backlog": backlog, "ready": ready, "active": active,
            "completed": completed, "blocked": blocked}


def active_owned_overlap(ws, owned_patterns, exclude_id=None):
    conflicts = []
    for record in load_queue(ws, "active"):
        if record.get("id") == exclude_id:
            continue
        for pattern in owned_patterns:
            for other in record.get("owned_files", []):
                if patterns_overlap(pattern, other):
                    conflicts.append((record.get("id"), pattern, other))
    return conflicts


def append_to_queue(ws, name, record):
    records = load_queue(ws, name)
    records = [row for row in records if row.get("id") != record.get("id")]
    records.append(record)
    save_queue(ws, name, records)


def remove_from_queue(ws, name, task_id):
    records = [row for row in load_queue(ws, name) if row.get("id") != task_id]
    save_queue(ws, name, records)
    return records


def set_backlog_order(ws, task_id, updates):
    backlog = load_backlog(ws)
    found = None
    for wo in backlog["work_orders"]:
        if wo.get("id") == task_id:
            wo.update(updates)
            found = wo
            break
    save_backlog(ws, backlog)
    return found


def get_backlog_order(ws, task_id):
    for wo in load_backlog(ws)["work_orders"]:
        if wo.get("id") == task_id:
            return wo
    return None


def state_cooldown(state, model, now=None):
    now = time.time() if now is None else now
    until = float((state.get("cooldowns") or {}).get(model, 0))
    return max(0.0, until - now)


def set_cooldown(state, model, seconds):
    state.setdefault("cooldowns", {})[model] = time.time() + float(seconds)
    return state["cooldowns"][model]
