"""Workspace isolation, OpenCode worker execution and deterministic verification."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

from rva_ai_common import (
    _excerpt, expand_command, is_owned, read_json, resolve_opencode_prefix,
    split_command, write_json_atomic,
)

SKIP_DIRS = {".git", "__pycache__", ".pytest_cache", ".mypy_cache", "node_modules"}
SKIP_SUFFIXES = (".pyc", ".pyo")

QUOTA_PATTERNS = (
    "insufficient_quota", "exceeded your current quota", "quota exceeded",
    "rate limit", "rate_limit", "too many requests", "429",
    "usage limit", "credit balance", "billing hard limit", "out of credits",
    "free tier limit", "free usage limit", "limit reached",
)


def sha256_file(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def scan_manifest(workspace):
    workspace = Path(workspace)
    manifest = {}
    if not workspace.exists():
        return manifest
    for dirpath, dirnames, filenames in os.walk(workspace):
        dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
        for filename in sorted(filenames):
            if filename == ".git" or filename.endswith(SKIP_SUFFIXES):
                continue
            path = Path(dirpath) / filename
            rel = path.relative_to(workspace).as_posix()
            if rel.startswith(".ai/") or rel == ".ai":
                continue
            try:
                manifest[rel] = sha256_file(path)
            except OSError:
                continue
    return manifest


def repository_manifest(root):
    root = Path(root)
    try:
        result = subprocess.run(
            ["git", "-C", str(root), "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
            capture_output=True, timeout=120,
        )
        if result.returncode != 0:
            raise RuntimeError(result.stderr.decode("utf-8", errors="replace"))
        names = [name for name in result.stdout.decode("utf-8", errors="surrogateescape").split("\0") if name]
    except Exception:
        return scan_manifest(root)
    manifest = {}
    for rel in sorted(set(names)):
        rel = rel.replace("\\", "/")
        if rel.startswith(".ai/") or rel == ".ai":
            continue
        path = root / rel
        if not path.is_file():
            continue
        if any(part in SKIP_DIRS for part in Path(rel).parts):
            continue
        if rel.endswith(SKIP_SUFFIXES):
            continue
        try:
            manifest[rel] = sha256_file(path)
        except OSError:
            continue
    return manifest


def manifest_diff(before, after):
    changed = set()
    for path, digest in after.items():
        if before.get(path) != digest:
            changed.add(path)
    for path in before:
        if path not in after:
            changed.add(path)
    return sorted(changed)


def _expand_paths(root, patterns):
    root = Path(root)
    found = []
    seen = set()
    for pattern in patterns or []:
        normalized = str(pattern).replace("\\", "/")
        matches = sorted(root.glob(normalized))
        if not matches:
            continue
        for match in matches:
            if match.is_dir():
                for child in sorted(match.rglob("*")):
                    if child.is_file() and not any(part in SKIP_DIRS for part in child.parts):
                        rel = child.relative_to(root).as_posix()
                        if rel not in seen:
                            seen.add(rel)
                            found.append(rel)
            elif match.is_file():
                rel = match.relative_to(root).as_posix()
                if rel not in seen:
                    seen.add(rel)
                    found.append(rel)
    return found


def copy_relative(source_root, target_root, rel_path):
    source = Path(source_root) / rel_path
    target = Path(target_root) / rel_path
    target.parent.mkdir(parents=True, exist_ok=True)
    if source.is_file():
        shutil.copy2(source, target)


def git_worktree_add(root, path):
    return subprocess.run(
        ["git", "-C", str(root), "worktree", "add", "--detach", "--no-checkout", str(path), "HEAD"],
        capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=120,
    )


def prepare_isolated_workspace(ws, config, wo):
    """Create or reuse a worktree and materialize only task-relevant files."""
    task_id = wo["id"]
    isolation = wo.get("isolation", "worktree")
    if isolation == "workspace":
        baseline = repository_manifest(ws.root)
        baseline_path = ws.state_dir / "baselines" / f"{task_id}.json"
        write_json_atomic(baseline_path, baseline)
        return {
            "kind": "workspace",
            "workspace": str(ws.root),
            "baseline": baseline,
            "baseline_path": str(baseline_path),
            "created": False,
        }
    worktree = ws.worktrees / task_id
    ws.worktrees.mkdir(parents=True, exist_ok=True)
    created = False
    if not (worktree / ".git").exists():
        if worktree.exists():
            shutil.rmtree(worktree)
        result = git_worktree_add(ws.root, worktree)
        if result.returncode != 0:
            raise RuntimeError(f"git worktree add failed: {_excerpt(result.stderr or result.stdout, 400)}")
        created = True
    if created or not worktree.exists():
        materialize = list(wo.get("materialize") or [])
        if (ws.root / ".opencode/agents/rva-worker.md").is_file():
            materialize.append(".opencode/agents/rva-worker.md")
        for pattern in materialize:
            matches = _expand_paths(ws.root, [pattern])
            if not matches:
                raise RuntimeError(f"materialize pattern matched nothing: {pattern}")
        copy_paths = []
        for pattern in list(wo.get("owned_files") or []) + list(wo.get("materialize") or []):
            copy_paths.extend(_expand_paths(ws.root, [pattern]))
        for pattern in wo.get("context_files") or []:
            copy_paths.extend(_expand_paths(ws.root, [pattern]))
        for rel in sorted(set(copy_paths)):
            if rel.startswith(".ai/"):
                continue
            try:
                copy_relative(ws.root, worktree, rel)
            except OSError:
                continue
    baseline = scan_manifest(worktree)
    baseline_path = ws.state_dir / "baselines" / f"{task_id}.json"
    write_json_atomic(baseline_path, baseline)
    return {
        "kind": "worktree",
        "workspace": str(worktree),
        "baseline": baseline,
        "baseline_path": str(baseline_path),
        "created": created,
    }


def load_baseline(info):
    if isinstance(info.get("baseline"), dict):
        return info["baseline"]
    data = read_json(info.get("baseline_path"), {})
    return data if isinstance(data, dict) else {}


def promote_owned_changes(ws, info, wo, changed_paths):
    """Copy verified owned-file edits from an isolated worktree back to the checkout."""
    if (info.get("kind") or info.get("isolation")) != "worktree":
        return []
    workspace = Path(info["workspace"])
    promoted = []
    for rel in changed_paths:
        if not is_owned(rel, wo.get("owned_files") or []):
            continue
        source = workspace / rel
        target = ws.root / rel
        if source.is_file():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
            promoted.append(rel)
        elif target.exists():
            target.unlink()
            promoted.append(rel)
    return promoted


# ---------------------------------------------------------------------------
# Prompts
# ---------------------------------------------------------------------------

def build_worker_prompt(wo, repair_note=None, resume=False, max_repairs=2, manual=False):
    lines = [
        "You are an RVA autonomous development worker. Work only inside the current workspace.",
        f"Work order: {wo['id']} - {wo['title']}",
        "",
        "Objective:",
        str(wo.get("objective", "")).strip(),
        "",
        "Editable files (exclusive ownership; do not edit anything else):",
    ]
    for path in wo.get("owned_files", []):
        lines.append(f"- {path}")
    others = list(wo.get("materialize") or []) + list(wo.get("context_files") or [])
    if others:
        lines.append("")
        lines.append("Read-only context / materialized files:")
        for path in sorted(set(others)):
            lines.append(f"- {path}")
    if wo.get("forbidden_files"):
        lines.append("")
        lines.append("Forbidden files/patterns:")
        for path in wo.get("forbidden_files", []):
            lines.append(f"- {path}")
    lines.extend([
        "",
        "Rules:",
        "- Edit only files allowed by the editable file patterns above. Never create files outside them.",
        "- Preserve existing local changes, existing tests and existing test expectations.",
        "- Do not change production gameplay, road geometry, cooked assets or credentials.",
        "- Never run git merge, git push, git rebase, git reset or git checkout; never modify credentials.",
        "- Do not invent unsupported geographic or architectural details.",
        "- Run the verification commands below yourself and fix routine failures:",
    ])
    for check in wo.get("verify", []):
        command = check.get("command", [])
        if isinstance(command, list):
            command_text = " ".join(str(token) for token in command)
        else:
            command_text = str(command)
        if manual:
            command_text = command_text.replace("{python}", "python")
        lines.append(f"  * {check.get('name', 'verify')}: {command_text}")
    if manual:
        return "\n".join(lines + ["Report the diff and verification results for manual review. Do not merge."])
    lines.extend([
        "",
        "Finish with a concise report of changed files and test results. The dispatcher will",
        "independently re-run verification; success claims are not accepted without it.",
    ])
    if resume:
        lines.extend(["", "This is a resumed session after an interruption. Inspect the workspace state,",
                      "finish the work order, and run the verification commands."])
    if repair_note:
        lines.extend(["", "AUTOMATIC REPAIR REQUEST (verification or worker check failed):", repair_note.strip(),
                      "", "Fix the cause within the owned files and rerun verification."])
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Worker process execution
# ---------------------------------------------------------------------------

def _text(path):
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def _parse_events(stdout_text):
    session_ids = []
    errors = []
    tokens = 0
    texts = []
    for line in stdout_text.splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if not isinstance(event, dict):
            continue
        for key in ("sessionID", "session_id", "sessionId"):
            value = event.get(key)
            if isinstance(value, str) and value and value not in session_ids:
                session_ids.append(value)
        props = event.get("properties") if isinstance(event.get("properties"), dict) else {}
        for key in ("sessionID", "session_id", "sessionId", "session"):
            value = props.get(key)
            if isinstance(value, str) and value and value not in session_ids:
                session_ids.append(value)
        if event.get("type") == "error" or ("error" in event and event.get("type") != "retry"):
            errors.append(json.dumps(event, ensure_ascii=False))
        if event.get("type") == "text":
            part = event.get("part") if isinstance(event.get("part"), dict) else {}
            text = part.get("text") or event.get("text")
            if isinstance(text, str):
                texts.append(text)
        info = event.get("info") if isinstance(event.get("info"), dict) else {}
        usage = event.get("usage") or info.get("usage") or (event.get("part") or {}).get("tokens")
        if isinstance(usage, dict):
            for key in ("input_tokens", "output_tokens", "input", "output", "total"):
                value = usage.get(key)
                if isinstance(value, int) and value >= 0:
                    tokens += value
        elif isinstance(usage, int):
            tokens += usage
    return {"session_ids": session_ids, "errors": errors, "tokens": tokens or None, "texts": texts}


def detect_quota(error_text, stderr_text, stdout_text, returncode):
    candidates = [error_text or "", stderr_text or ""]
    if returncode != 0:
        candidates.append(stdout_text or "")
    haystack = "\n".join(candidates).lower()
    for pattern in QUOTA_PATTERNS:
        if pattern in haystack:
            return pattern
    return None


def kill_process_tree(pid):
    if os.name == "nt":
        try:
            subprocess.run(["taskkill", "/F", "/T", "/PID", str(pid)],
                           capture_output=True, timeout=20)
        except Exception:
            pass
    else:
        try:
            os.kill(pid, 9)
        except OSError:
            pass


def _wait_for_worker(process, path, timeout, cancel=None):
    """Watch structured retry events. Never infer a failure from normal tool text."""
    deadline = time.monotonic() + timeout
    retries = 0
    offset = 0
    while True:
        if cancel and cancel.is_set():
            raise subprocess.TimeoutExpired(process.args, timeout)
        try:
            return process.wait(timeout=min(1, max(0, deadline-time.monotonic()))), None, 0
        except subprocess.TimeoutExpired:
            if time.monotonic() >= deadline:
                raise
        reason = None
        delay = 0
        with path.open("rb") as stream:
            stream.seek(offset)
            for line in stream:
                if not line.endswith(b"\n"):
                    break
                offset += len(line)
                try:
                    event = json.loads(line)
                except ValueError:
                    event = None
                kind = event.get("type") if isinstance(event, dict) else None
                error = event.get("error") if kind == "retry" else None
                if isinstance(error, dict) and error.get("type") == "provider.free-limit":
                    reason = "provider.free-limit"
                    delay = 0
                    break
                status = str(error.get("status")) if isinstance(error, dict) else ""
                if status not in ("429", "503"):
                    retries = 0
                    reason = None
                    continue
                retries += 1
                try:
                    delay = max(0, (int(event["nextRetryAt"]) - int(event["timestamp"])) / 1000)
                except (TypeError, ValueError, KeyError):
                    delay = 0
                daily = status == "429" and "per day" in str(error.get("message", "")).lower()
                if daily:
                    match = re.search(r"retry in (?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?", error["message"], re.I)
                    if match:
                        delay = max(delay, sum(int(x or 0)*u for x,u in zip(match.groups(), (3600,60,1))))
                if retries >= 2 or delay >= 60 or daily:
                    reason = status
        if reason and process.poll() is None:
            kill_process_tree(process.pid)
            if process.poll() is None:
                process.kill()
            return process.wait(timeout=10), reason, delay


def run_worker(ws, config, wo, workspace, prompt, session_id, model,
               run_dir, attempt_label, timeout, logger, opencode_override=None, env=None, cancel=None):
    prefix = resolve_opencode_prefix(ws, config, opencode_override)
    flags = split_command(config.get("opencode_run_flags")) if config.get("opencode_run_flags") else []
    agent = str(config.get("agent") or "rva-worker")
    command = [
        *prefix, "run",
        "--model", model,
        "--agent", agent,
        "--format", "json",
        "--auto",
        *flags,
        "--session", session_id,
        prompt,
    ]
    run_dir = Path(run_dir)
    run_dir.mkdir(parents=True, exist_ok=True)
    stdout_path = run_dir / f"{attempt_label}.stdout.jsonl"
    stderr_path = run_dir / f"{attempt_label}.stderr.log"
    invocation_path = run_dir / f"{attempt_label}.invocation.json"
    write_json_atomic(invocation_path, {
        "model": model, "agent": agent, "session_id": session_id,
        "workspace": str(workspace), "timeout_seconds": timeout,
        "command_prefix": command[:command.index(prompt)],
        "prompt": prompt,
    })
    logger.event("worker_start", task=wo["id"], model=model, session_id=session_id,
                 workspace=str(workspace), attempt=attempt_label, timeout_seconds=timeout)
    env = dict(os.environ if env is None else env)
    env.pop("OPENCODE_SESSION_ID", None)
    started = time.monotonic()
    timed_out = False
    returncode = None
    with stdout_path.open("w", encoding="utf-8", errors="replace") as out_stream, \
            stderr_path.open("w", encoding="utf-8", errors="replace") as err_stream:
        try:
            process = subprocess.Popen(
                command, cwd=str(workspace), env=env, stdin=subprocess.DEVNULL,
                stdout=out_stream, stderr=err_stream, text=True,
                encoding="utf-8", errors="replace",
            )
        except Exception as error:
            duration = round(time.monotonic() - started, 3)
            logger.event("worker_end", task=wo["id"], model=model, status="spawn_error",
                         returncode=-1, duration_s=duration, error=str(error))
            return {
                "returncode": -1, "timed_out": False, "duration_s": duration,
                "stdout_path": str(stdout_path), "stderr_path": str(stderr_path),
                "session_id": session_id, "quota_pattern": None,
                "error": f"failed to launch worker: {error}", "tokens": None,
            }
        stop_reason, retry_seconds = None, 0
        try:
            returncode, stop_reason, retry_seconds = _wait_for_worker(process, stdout_path, timeout, cancel)
        except subprocess.TimeoutExpired:
            timed_out = True
            kill_process_tree(process.pid)
            try:
                process.kill()
            except Exception:
                pass
            try:
                process.wait(timeout=10)
            except Exception:
                pass
            returncode = 124
        except KeyboardInterrupt:
            kill_process_tree(process.pid)
            try:
                process.wait(timeout=10)
            except Exception:
                pass
            raise
    duration = round(time.monotonic() - started, 3)
    stdout_text = _text(stdout_path)
    stderr_text = _text(stderr_path)
    parsed = _parse_events(stdout_text)
    error_text = "\n".join(parsed["errors"])
    # Ignore ordinary text/tool outputs and successful retries.
    failure = (error_text + "\n" + (stderr_text if returncode else "")).lower()
    busy = stop_reason == "503" or any(signal in failure for signal in (
        "experiencing high demand", "model is overloaded", "503 service unavailable",
        '"statuscode": 503', '"code": 503', '"status": 503', '"status": "unavailable"'))
    quota_pattern = None if timed_out else detect_quota(
        error_text, stderr_text, stdout_text, returncode)
    provider_limit = (stop_reason == "provider.free-limit" or
                      '"provider.free-limit"' in failure or "free usage limit reached" in failure)
    if provider_limit:
        quota_pattern = "provider.free-limit"
        busy = False
    elif stop_reason == "429":
        quota_pattern = "429"
        busy = False
    status = "capacity" if busy else "timeout" if timed_out else ("quota" if quota_pattern else
                                          ("ok" if returncode == 0 else "failed"))
    logger.event("worker_end", task=wo["id"], model=model, status=status,
                 returncode=returncode, duration_s=duration, quota_pattern=quota_pattern,
                 tokens=parsed["tokens"], session_id=session_id,
                 stdout_path=str(stdout_path), stderr_path=str(stderr_path))
    return {
        "returncode": returncode, "timed_out": timed_out, "duration_s": duration,
        "stdout_path": str(stdout_path), "stderr_path": str(stderr_path),
        "session_id": parsed["session_ids"][0] if parsed["session_ids"] else session_id,
        "quota_pattern": quota_pattern, "capacity_error": busy, "retry_seconds": retry_seconds,
        "provider_limit": provider_limit,
        "error_excerpt": _excerpt(error_text or stderr_text, 1200),
        "tokens": parsed["tokens"],
        "text_tail": _excerpt("\n".join(parsed["texts"]), 800),
    }


# ---------------------------------------------------------------------------
# Deterministic verification
# ---------------------------------------------------------------------------

def run_verification(ws, config, wo, workspace, run_dir, attempt_label, logger):
    results = []
    default_timeout = float(wo.get("timeout_seconds") or
                            config.get("verification_timeout_seconds", 300))
    for index, check in enumerate(wo.get("verify") or []):
        name = str(check.get("name") or f"verify-{index + 1}")
        raw_command = check.get("command")
        if isinstance(raw_command, str):
            tokens = split_command(raw_command)
        else:
            tokens = list(raw_command or [])
        command = expand_command(tokens, ws, config)
        timeout = float(check.get("timeout_seconds") or default_timeout)
        expected = list(check.get("expected_exit_codes", [0]))
        log_path = Path(run_dir) / f"{attempt_label}-verify-{index + 1}-{name}.log"
        env = dict(os.environ)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        started = time.monotonic()
        timed_out = False
        try:
            completed = subprocess.run(
                command, cwd=str(workspace), env=env, stdin=subprocess.DEVNULL,
                capture_output=True, text=True, encoding="utf-8", errors="replace",
                timeout=timeout,
            )
            returncode = completed.returncode
            output = (completed.stdout or "") + (("\n[stderr]\n" + completed.stderr) if completed.stderr else "")
        except subprocess.TimeoutExpired as error:
            timed_out = True
            returncode = 124
            stdout = error.stdout.decode("utf-8", errors="replace") if isinstance(error.stdout, bytes) else (error.stdout or "")
            stderr = error.stderr.decode("utf-8", errors="replace") if isinstance(error.stderr, bytes) else (error.stderr or "")
            output = stdout + ("\n[stderr]\n" + stderr if stderr else "")
        except Exception as error:
            returncode = -1
            output = f"failed to run verification: {error}"
        duration = round(time.monotonic() - started, 3)
        passed = (not timed_out) and returncode in expected
        log_path.write_text(
            f"$ {' '.join(command)}\n# cwd: {workspace}\n# exit: {returncode} duration: {duration}s\n\n{output}",
            encoding="utf-8",
        )
        record = {
            "name": name,
            "command": command,
            "returncode": returncode,
            "expected_exit_codes": expected,
            "timed_out": timed_out,
            "passed": passed,
            "duration_s": duration,
            "log_path": str(log_path),
            "output_excerpt": _excerpt(output, int(config.get("log_excerpt_chars", 1800))),
        }
        results.append(record)
        logger.event("verification", task=wo["id"], check=name, passed=passed,
                     returncode=returncode, duration_s=duration, log_path=str(log_path))
        if not passed:
            break
    return results
