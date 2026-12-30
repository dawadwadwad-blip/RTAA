#!/usr/bin/env python3
"""Autonomous, token-efficient development dispatcher for RVA: The Pilot.

Queues structured JSON work orders, launches independent OpenCode CLI sessions
with explicit free-model selection, isolates edits in Git worktrees where
appropriate, verifies results with deterministic commands, allows at most two
automatic repair attempts, and writes compact milestone reports.

GPT-6.3 Astra is reserved for manual planning/review and is never invoked here.
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, wait, FIRST_COMPLETED
from functools import partial
from threading import Event
import json
import os
from pathlib import Path
import sys
import time
import uuid

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import ornith_worker
from rva_ai_common import (  # noqa: E402
    BACKLOG_SCHEMA, DEFAULTS, QUEUE_NAMES, RunLogger, Workspace, append_to_queue,
    check_backlog, deep_merge, discover_models, get_backlog_order, is_owned,
    load_backlog, load_config, load_queue, load_state, new_session_id,
    read_json, refresh_queues, remove_from_queue, save_backlog, save_queue,
    save_state, set_backlog_order, set_cooldown, state_cooldown, stamp_compact,
    utc_now, validate_work_order, write_json_atomic, DispatchLock,
)
from rva_ai_worker import (  # noqa: E402
    build_worker_prompt, load_baseline, manifest_diff, prepare_isolated_workspace,
    promote_owned_changes, run_verification, run_worker, scan_manifest, sha256_file,
)

MAX_REPAIR_ATTEMPTS = 2  # hard ceiling: never more than two automatic repairs


def _eligible_models(discovery):
    return list(discovery.get("eligible_workers") or [])


def _zen_score(state, name):
    # One prior success per ten minutes keeps a single fast run from dominating.
    stats = state.get("zen_stats", {}).get(name, {})
    return (1 + stats.get("verified", 0)) / (600 + stats.get("seconds", 0))


def _select_model(discovery, state, record=None, excluded=None):
    excluded = set(excluded or [])
    eligible = _eligible_models(discovery)
    zen = [r for r in eligible if r["source"] == "opencode-free"]
    zen.sort(key=lambda r: -_zen_score(state, r["model"]))
    ranked = iter(zen)
    eligible = [next(ranked) if r["source"] == "opencode-free" else r for r in eligible]
    preferred = None
    if record is not None:
        wanted = record.get("preferred_model") or record.get("model")
        if wanted:
            preferred = wanted
    ordered = []
    if preferred:
        ordered.extend(row for row in eligible if row.get("model") == preferred)
    ordered.extend(row for row in eligible if row.get("model") != preferred)
    for row in ordered:
        model = row["model"]
        if model in excluded:
            continue
        if (state_cooldown(state, model) > 0 or
                (row.get("source") == "opencode-free" and state_cooldown(state, "opencode/*") > 0)):
            continue
        return row
    return None


def _active_record(ws, task_id):
    for row in load_queue(ws, "active"):
        if row.get("id") == task_id:
            return row
    return None


def _save_active(ws, record):
    records = [row for row in load_queue(ws, "active") if row.get("id") != record["id"]]
    records.append(record)
    save_queue(ws, "active", records)


def _block_task(ws, record, category, reason, logger, run_id, extra=None):
    task_id = record["id"]
    execution = record.get("execution") or {}
    blocked_record = {key: value for key, value in record.items() if key != "execution"}
    blocked_record.update({
        "status": "blocked",
        "blocked_at": utc_now(),
        "category": category,
        "reason": reason,
        "model": execution.get("model"),
        "repair_attempts": execution.get("repair_attempts", 0),
        "worker_runs": execution.get("worker_runs", 0),
        "session_id": execution.get("session_id"),
        "workspace": execution.get("workspace"),
        "run_id": run_id,
        "verification": record.get("verification") or execution.get("verification") or [],
    })
    if extra:
        blocked_record.update(extra)
    remove_from_queue(ws, "active", task_id)
    append_to_queue(ws, "blocked", blocked_record)
    set_backlog_order(ws, task_id, {"status": "blocked"})
    # Freebuff runs interactively. Export instructions only, never start another writer.
    if category in {"capacity_unavailable", "quota_exhausted", "timeout", "no_free_worker"}:
        try:
            ws.reports.mkdir(parents=True, exist_ok=True)
            name = "".join(c if c.isalnum() or c in "-_" else "_" for c in task_id)
            handoff = ws.reports / f"freebuff-{name}.md"
            prompt = build_worker_prompt(record, manual=True)
            handoff.write_text(
                "Manual Freebuff handoff. Use a separate workspace. Before starting, confirm "
                "this order is still blocked in .ai/work-orders/blocked.json in the source "
                "checkout. Stop if it was requeued or completed. Do not update the queue.\n\n"
                + prompt + "\n", encoding="utf-8")
        except OSError as error:
            logger.event("handoff_error", str(error), task=task_id)
    logger.event("task_blocked", f"{task_id}: {reason}", task=task_id,
                 category=category, model=execution.get("model"), run_id=run_id)
    return {"id": task_id, "status": "blocked", "category": category,
            "reason": reason, "model": execution.get("model"),
            "repair_attempts": execution.get("repair_attempts", 0),
            "changes": [], "verification": blocked_record["verification"]}


def _complete_task(ws, record, execution, changed_paths, promoted, verification, logger, run_id):
    task_id = record["id"]
    completed = {key: value for key, value in record.items()
                 if key not in ("execution", "verification")}
    completed.update({
        "status": "completed",
        "completed_at": utc_now(),
        "model": execution.get("model"),
        "repair_attempts": execution.get("repair_attempts", 0),
        "worker_runs": execution.get("worker_runs", 0),
        "session_id": execution.get("session_id"),
        "workspace": execution.get("workspace"),
        "isolation": execution.get("isolation"),
        "changes": changed_paths,
        "promoted_files": promoted,
        "verification": [
            {key: row[key] for key in ("name", "command", "returncode", "passed",
                                       "duration_s", "log_path", "timed_out")}
            for row in verification
        ],
        "run_id": run_id,
        "tokens": execution.get("tokens"),
    })
    remove_from_queue(ws, "active", task_id)
    append_to_queue(ws, "completed", completed)
    set_backlog_order(ws, task_id, {"status": "completed"})
    logger.event("task_completed", f"{task_id} verified; changes: {', '.join(changed_paths)}",
                 task=task_id, model=execution.get("model"), changes=changed_paths,
                 promoted=promoted, repair_attempts=execution.get("repair_attempts", 0))
    return {"id": task_id, "status": "completed", "category": None, "reason": None,
            "model": execution.get("model"), "repair_attempts": execution.get("repair_attempts", 0),
            "changes": changed_paths, "promoted": promoted, "verification": completed["verification"]}


def _failure_note(verification):
    parts = []
    for row in verification:
        if row.get("passed"):
            continue
        parts.append(
            f"Check '{row['name']}' exited {row['returncode']}"
            + (" (timed out)" if row.get("timed_out") else "")
            + ".\n" + str(row.get("output_excerpt") or "")[:1200]
        )
    return "\n\n".join(parts) or "Verification failed without output."


def process_record(ws, config, state, discovery, record, logger, run_dir,
                   opencode_override=None, resuming=False, cancel=None):
    """Execute an active work record through worker attempts, repair and verification."""
    task_id = record["id"]
    wo = {key: value for key, value in record.items()
          if key not in ("execution", "status", "verification")}
    execution = dict(record.get("execution") or {})
    execution.setdefault("session_id", new_session_id())
    execution.setdefault("repair_attempts", 0)
    execution.setdefault("worker_runs", 0)
    execution.setdefault("excluded_models", [])
    execution.setdefault("tokens", None)
    execution["isolation"] = execution.get("isolation") or wo.get("isolation", "worktree")
    execution["workspace"] = execution.get("workspace") or str(
        ws.worktrees / task_id if execution["isolation"] == "worktree" else ws.root)
    if "baseline_path" not in execution:
        execution["baseline_path"] = str(ws.state_dir / "baselines" / f"{task_id}.json")
    max_repairs = max(0, min(MAX_REPAIR_ATTEMPTS, int(config.get("max_repair_attempts", 2))))
    quota_cooldown = float(config.get("quota_cooldown_seconds", 3600))
    worker_timeout = float(wo.get("timeout_seconds") or config.get("default_timeout_seconds", 600))
    # All model attempts for this order share a single deadline in this run.
    deadline = time.monotonic() + worker_timeout

    repair_note = execution.pop("repair_note", None) if resuming else None
    resume_flag = bool(resuming or execution.get("needs_resume"))
    # Select or validate worker model: only discovered free eligible models are allowed.
    model_row = None
    current_model = execution.get("model")
    if current_model:
        for row in _eligible_models(discovery):
            if row["model"] == current_model and current_model not in execution["excluded_models"] \
                    and state_cooldown(state, current_model) <= 0:
                model_row = row
                break
    if model_row is None:
        model_row = _select_model(discovery, state, record, execution["excluded_models"])
        if model_row is None:
            return _block_task(ws, {**record, "execution": execution}, "no_free_worker",
                               "No discovered free worker model is available (no paid fallback attempted)",
                               logger, logger.run_id)
        execution["model"] = model_row["model"]
        execution["session_id"] = execution.get("session_id") or new_session_id()
        if execution.get("model") != current_model and current_model:
            execution["session_id"] = new_session_id()
            resume_flag = False
    record["execution"] = execution
    _save_active(ws, record)

    while True:
        if ws.pause_path.exists():
            execution["needs_resume"] = True
            if repair_note:
                execution["repair_note"] = repair_note
            record["execution"] = execution
            _save_active(ws, record)
            logger.event("paused", f"Pause marker present while processing {task_id}")
            return {"id": task_id, "status": "paused", "category": "paused",
                    "reason": "Pause marker present", "model": execution.get("model"),
                    "repair_attempts": execution.get("repair_attempts", 0),
                    "changes": [], "verification": []}
        model = execution["model"]
        execution["model_source"] = model_row["source"]
        logger.event("model_selected", f"Task {task_id} uses {model}",
                     task=task_id, model=model, source=model_row.get("source") if model_row else None,
                     isolation=execution["isolation"])
        attempt_label = f"worker-attempt-{execution['worker_runs'] + 1}"
        prompt = build_worker_prompt(wo, repair_note=repair_note, resume=resume_flag,
                                     max_repairs=max_repairs)
        record["execution"] = execution
        _save_active(ws, record)
        try:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return _block_task(ws, record, "timeout",
                                   f"Shared worker budget of {worker_timeout:g}s exhausted",
                                   logger, logger.run_id)
            target = None if opencode_override else ornith_worker.target_for(wo, model, config)
            if target:
                result = yield partial(ornith_worker.generate, wo, execution["workspace"],
                    target, model, repair_note, remaining, run_dir, attempt_label,
                    logger, cancel, config["ornith_direct"])
            else:
                result = yield partial(run_worker,
                    ws, config, wo, execution["workspace"], prompt, execution["session_id"],
                    model, run_dir, attempt_label, remaining, logger,
                    opencode_override=opencode_override, cancel=cancel,
                )
        except KeyboardInterrupt:
            execution["needs_resume"] = True
            record["execution"] = execution
            _save_active(ws, record)
            raise
        execution["worker_runs"] += 1
        if model_row["source"] == "opencode-free":
            stats = state.setdefault("zen_stats", {}).setdefault(model, {
                "attempts": 0, "verified": 0, "seconds": 0, "limits": 0})
            stats["attempts"] += 1
            stats["seconds"] += float(result.get("duration_s", 0))
            stats["limits"] += int(bool(result.get("quota_pattern")))
            save_state(ws, state)
        execution["session_id"] = result.get("session_id") or execution["session_id"]
        if result.get("tokens"):
            execution["tokens"] = int(execution.get("tokens") or 0) + int(result["tokens"])
        resume_flag = False
        record["execution"] = execution
        _save_active(ws, record)

        if result.get("timed_out"):
            return _block_task(ws, record, "timeout",
                               f"Worker timed out within the shared {worker_timeout:g}s budget",
                               logger, logger.run_id)
        busy = result.get("capacity_error")
        if busy or result.get("quota_pattern"):
            pattern = "temporary overload" if busy else result["quota_pattern"]
            cooldown = float(config.get("capacity_cooldown_seconds", 180)) if busy else quota_cooldown
            cooldown = max(cooldown, result.get("retry_seconds", 0))
            if result.get("provider_limit") and model_row["source"] == "opencode-free":
                shared = config.get("opencode_free", {}).get("shared_cooldown_seconds", 3600)
                set_cooldown(state, "opencode/*", max(shared, result.get("retry_seconds", 0)))
                logger.event("provider_cooldown", "OpenCode free limit reached. Pausing Zen requests.",
                             task=task_id, model=model)
            set_cooldown(state, model, cooldown)
            save_state(ws, state)
            execution["excluded_models"] = sorted(set(execution["excluded_models"] + [model]))
            logger.event("capacity_detected" if busy else "quota_detected",
                         f"{model} reported {pattern}; no paid fallback",
                         task=task_id, model=model, cooldown_s=cooldown)
            # The scheduler owns provider slots. Keep this generator's original
            # deadline, worktree and repair budget across provider changes.
            discovery = yield _RESELECT
            alternative = _select_model(discovery, state, wo, execution["excluded_models"])
            if alternative is None:
                if (result.get("provider_limit") and wo.get("lane") == "cloud"
                        and not manifest_diff(load_baseline(execution), scan_manifest(execution["workspace"]))):
                    remove_from_queue(ws, "active", task_id)
                    set_backlog_order(ws, task_id, {"status":"pending"})
                    logger.event("provider_deferred", "Unchanged order returned to cloud queue", task=task_id)
                    return {"id":task_id, "status":"deferred", "model":model,
                            "reason":"OpenCode free quota reached", "changes":[], "verification":[]}
                return _block_task(ws, record, "capacity_unavailable" if busy else "quota_exhausted",
                                   f"Free worker {model} reported {pattern} and no other free model is available",
                                   logger, logger.run_id, {"quota_pattern": pattern})
            current_model = model
            execution["model"] = alternative["model"]
            execution["session_id"] = new_session_id()
            model_row = alternative
            repair_note = None
            logger.event("model_fallback", f"Switching task {task_id} to alternate free model {alternative['model']}",
                         task=task_id, previous=current_model, model=alternative["model"],
                         source=alternative.get("source"))
            record["execution"] = execution
            _save_active(ws, record)
            continue

        if result.get("returncode") != 0:
            if result.get("repeated_failure"):
                return _block_task(ws, record, "repeated_failure", result["error_excerpt"],
                                   logger, logger.run_id)
            repair_note = (
                f"Worker exited with {result.get('returncode')}.\n"
                + str(result.get("error_excerpt") or result.get("text_tail") or "")[:1400]
            )
            if execution["repair_attempts"] < max_repairs:
                execution["repair_attempts"] += 1
                record["execution"] = execution
                _save_active(ws, record)
                logger.event("repair_attempt", f"{task_id}: automatic repair {execution['repair_attempts']}/{max_repairs}",
                             task=task_id, repair_attempt=execution["repair_attempts"], reason="worker_failed")
                continue
            return _block_task(ws, record, "worker_failed",
                               f"Worker failed after {execution['repair_attempts']} automatic repair attempt(s)",
                               logger, logger.run_id)

        # Worker exited 0. Never trust the claim: inspect files and run deterministic verification.
        workspace = execution["workspace"]
        baseline = load_baseline(execution)
        after_worker = scan_manifest(workspace)
        changed = manifest_diff(baseline, after_worker)
        outside = [path for path in changed if not is_owned(path, wo.get("owned_files") or [])]
        if outside:
            return _block_task(ws, record, "ownership_violation",
                               "Worker changed files outside exclusive ownership: " + ", ".join(outside[:8]),
                               logger, logger.run_id, {"outside_owned_files": outside})
        if not changed:
            repair_note = (
                "Worker reported success but no owned files were changed or created. "
                "Create the required owned file(s) and run verification.\n"
                + str(result.get("text_tail") or "")[:600]
            )
            if execution["repair_attempts"] < max_repairs:
                execution["repair_attempts"] += 1
                record["execution"] = execution
                _save_active(ws, record)
                logger.event("repair_attempt", f"{task_id}: automatic repair {execution['repair_attempts']}/{max_repairs}",
                             task=task_id, repair_attempt=execution["repair_attempts"], reason="no_changes")
                continue
            return _block_task(ws, record, "no_verified_changes",
                               "Worker claimed success but produced no verified owned-file changes",
                               logger, logger.run_id)

        verify_label = f"verify-r{execution['repair_attempts']}-run{execution['worker_runs']}"
        logger.event("verification_start", f"Running deterministic verification for {task_id}",
                     task=task_id, checks=len(wo.get("verify") or []))
        verify_order = wo
        if target and target.startswith("tools/"):
            builder = {"name": "generate-reports", "command": ["{python}", "-B", target],
                       "timeout_seconds": 60}
            verify_order = dict(wo, verify=[builder, *wo["verify"]])
        verification = run_verification(ws, config, verify_order, workspace, run_dir,
                                        verify_label, logger)
        after_verify = scan_manifest(workspace)
        changed_after = manifest_diff(baseline, after_verify)
        outside_after = [path for path in changed_after
                         if not is_owned(path, wo.get("owned_files") or [])]
        if outside_after:
            return _block_task(ws, record, "verification_ownership_violation",
                               "Verification changed files outside exclusive ownership: "
                               + ", ".join(outside_after[:8]),
                               logger, logger.run_id, {"outside_owned_files": outside_after,
                                                       "verification": verification})
        passed = bool(verification) and all(row.get("passed") for row in verification)
        if passed and changed_after:
            promoted = promote_owned_changes(ws, execution, wo, changed_after)
            if model_row["source"] == "opencode-free":
                state["zen_stats"][model]["verified"] += 1
                save_state(ws, state)
            return _complete_task(ws, record, execution, changed_after, promoted,
                                  verification, logger, logger.run_id)
        repair_note = _failure_note(verification)
        execution["verification"] = verification
        record["execution"] = execution
        if execution["repair_attempts"] < max_repairs:
            execution["repair_attempts"] += 1
            record["execution"] = execution
            _save_active(ws, record)
            logger.event("repair_attempt", f"{task_id}: automatic repair {execution['repair_attempts']}/{max_repairs}",
                         task=task_id, repair_attempt=execution["repair_attempts"], reason="verification_failed")
            continue
        return _block_task(ws, record, "verification_failed",
                           f"Deterministic verification failed after {execution['repair_attempts']} automatic repair attempt(s)",
                           logger, logger.run_id, {"verification": verification})


# ---------------------------------------------------------------------------
# Milestone reports (<=200 words, four sections only)
# ---------------------------------------------------------------------------

def _render_report(sections, limit=200):
    items = {key: list(value) for key, value in sections.items()}
    headings = [("changes", "## Changes"), ("tests", "## Test Results"),
                ("unresolved", "## Unresolved Failures"), ("decisions", "## Decisions")]

    def render():
        lines = []
        for key, heading in headings:
            lines.append(heading)
            entries = items[key] or ["None."]
            lines.extend(f"- {entry}" for entry in entries)
        return "\n".join(lines) + "\n"

    text = render()
    while len(text.split()) > limit:
        # Shorten the wordiest section, first dropping trailing bullets, then words.
        stats = []
        for key, _ in headings:
            entries = items[key] or ["None."]
            total = sum(len(entry.split()) for entry in entries)
            stats.append((total, key))
        total, key = max(stats)
        entries = items[key]
        if len(entries) > 1:
            entries.pop()
        elif entries:
            words = entries[0].split()
            if len(words) > 2:
                entries[0] = " ".join(words[:max(1, len(words) // 2)]) + "..."
            elif entries == ["None."]:
                break
            else:
                entries[0] = "..."
        else:
            items[key] = ["..."]
        text = render()
    return text


def build_milestone_report(results, run_id):
    changes, tests, unresolved, decisions = [], [], [], []
    for row in results:
        task_id = row["id"]
        status = row["status"]
        if status == "completed":
            files = ", ".join(row.get("changes") or []) or "no files"
            changes.append(f"{task_id}: {files}.")
            for check in row.get("verification") or []:
                tests.append(f"{task_id} {check.get('name')}: {'passed' if check.get('passed') else 'failed'} (exit {check.get('returncode')}).")
            decisions.append(
                f"{task_id} used free model {row.get('model')} "
                f"in {row.get('isolation', 'worktree')} isolation"
                + (f" with {row['repair_attempts']} repair(s)." if row.get("repair_attempts") else ".")
            )
        elif status == "blocked":
            unresolved.append(f"{task_id}: {row.get('category')} - {row.get('reason')}.")
            decisions.append(f"Blocked {task_id}; no paid fallback or automatic merge.")
        elif status == "paused":
            unresolved.append(f"{task_id}: paused; resumable on next run.")
        elif status == "deferred":
            unresolved.append(f"{task_id} returned to queue. {row.get('reason')}.")
        else:
            decisions.append(f"{task_id}: {status}.")
    if not changes:
        changes = ["No verified code changes in this run."]
    if not tests:
        tests = ["No deterministic checks completed in this run."]
    if not unresolved:
        unresolved = ["None."]
    if not decisions:
        decisions = ["No model calls or merges performed."]
    return _render_report({
        "changes": changes, "tests": tests, "unresolved": unresolved, "decisions": decisions,
    }, 200)


def write_milestone_report(ws, text, run_id=None):
    ws.reports.mkdir(parents=True, exist_ok=True)
    name = f"{stamp_compact()}-{run_id or 'manual'}.md"
    path = ws.reports / name
    path.write_text(text, encoding="utf-8")
    (ws.reports / "latest.md").write_text(text, encoding="utf-8")
    return path


def report_from_queues(ws):
    completed = load_queue(ws, "completed")
    blocked = load_queue(ws, "blocked")
    results = []
    for row in completed:
        results.append({
            "id": row.get("id"), "status": "completed", "changes": row.get("changes") or [],
            "verification": row.get("verification") or [], "model": row.get("model"),
            "isolation": row.get("isolation"), "repair_attempts": row.get("repair_attempts", 0),
        })
    for row in blocked:
        results.append({
            "id": row.get("id"), "status": "blocked", "category": row.get("category"),
            "reason": row.get("reason"),
        })
    if not results:
        results.append({"id": "none", "status": "idle"})
    return build_milestone_report(results, "summary")


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

def cmd_init(ws, config):
    ws.ensure_layout()
    print(f"Initialized AI orchestration layout under {ws.ai}")
    return 0


def cmd_models(ws, config, args):
    ws.ensure_layout()
    discovery = discover_models(ws, config, opencode_override=args.opencode_command)
    write_json_atomic(ws.discovery_path, discovery)
    if args.json:
        print(json.dumps(discovery, indent=2))
        return 0
    print("Eligible free workers:")
    if not discovery["eligible_workers"]:
        print("  (none)")
    for row in discovery["eligible_workers"]:
        print(f"  {row['model']}  [{row['source']}]  {row['reason']}")
    print("Reserved for GPT-6.3 Astra (never invoked automatically):")
    for model in discovery["reserved_astra"]:
        print(f"  {model}")
    print("Sources:")
    for name, info in discovery["sources"].items():
        print(f"  {name}: ok={info.get('ok')} {info.get('reason', '')}".rstrip())
    return 0


def cmd_status(ws, config, args):
    ws.ensure_layout()
    backlog = load_backlog(ws)
    counts = {name: len(load_queue(ws, name)) for name in QUEUE_NAMES}
    pending = [wo for wo in backlog["work_orders"] if wo.get("status") not in ("completed", "blocked")]
    state = load_state(ws)
    discovery = read_json(ws.discovery_path, {}) or {}
    paused = ws.pause_path.exists()
    if args.json:
        print(json.dumps({
            "paused": paused,
            "counts": counts,
            "pending": [wo.get("id") for wo in pending],
            "ready": [row.get("id") for row in load_queue(ws, "ready")],
            "active": [row.get("id") for row in load_queue(ws, "active")],
            "blocked": [row.get("id") for row in load_queue(ws, "blocked")],
            "eligible_workers": [row.get("model") for row in discovery.get("eligible_workers", [])],
            "cooldowns": state.get("cooldowns", {}),
            "latest_report": str(ws.reports / "latest.md") if (ws.reports / "latest.md").is_file() else None,
        }, indent=2))
        return 0
    print("RVA AI Development status")
    print(f"  Paused: {'YES (run resume or delete .ai/PAUSED)' if paused else 'no'}")
    print(f"  Queue: pending/ready={len(pending)} ready={counts['ready']} active={counts['active']} "
          f"completed={counts['completed']} blocked={counts['blocked']}")
    print(f"  Backlog orders: {len(backlog['work_orders'])}")
    for name in ("active", "ready", "blocked"):
        rows = load_queue(ws, name)
        if rows:
            print(f"  {name.capitalize()}:")
            for row in rows:
                extra = f" [{row.get('category')}: {row.get('reason')}]" if name == "blocked" else ""
                if name == "active":
                    extra = " " + row.get("execution", {}).get("model", "unassigned")
                elif name == "ready":
                    extra = " " + row.get("lane", "auto")
                print(f"    - {row.get('id')} (p={row.get('priority', 0)}){extra}")
    models = [row.get("model") for row in discovery.get("eligible_workers", [])]
    print(f"  Free workers (last discovery): {', '.join(models) if models else 'none recorded (run models)'}")
    for name, stats in state.get("zen_stats", {}).items():
        print(f"  {name}: {stats['verified']} verified / {stats['attempts']} calls, "
              f"{stats['seconds']:.1f}s worker time, {stats['limits']} limits")
    if state.get("cooldowns"):
        now = time.time()
        active_cooldowns = {m: int(until - now) for m, until in state["cooldowns"].items() if until > now}
        if active_cooldowns:
            print(f"  Model cooldowns: {active_cooldowns}")
    latest = ws.reports / "latest.md"
    if latest.is_file():
        print(f"  Latest milestone report: {latest}")
    return 0


def cmd_validate(ws, config, args):
    ws.ensure_layout()
    errors = check_backlog(load_backlog(ws))
    if errors:
        print("Backlog validation failed:")
        for error in errors:
            print(f"  - {error}")
        return 1
    print(f"Backlog valid ({len(load_backlog(ws)['work_orders'])} work orders).")
    return 0


def cmd_import_batch(ws, config, args):
    ws.ensure_layout()
    source = read_json(args.path, None)
    if isinstance(source, list):
        incoming = source
    elif isinstance(source, dict):
        incoming = source.get("work_orders")
    else:
        incoming = None
    if not isinstance(incoming, list):
        print("Batch JSON must contain a work_orders list.")
        return 1
    if not (8 <= len(incoming) <= 15):
        print(f"Coordinator batches must contain 8-15 independent work orders (got {len(incoming)}).")
        return 1
    backlog = load_backlog(ws)
    existing_ids = {wo.get("id") for wo in backlog["work_orders"]}
    for wo in incoming:
        wo.setdefault("status", "pending")
        if wo.get("id") in existing_ids:
            print(f"Duplicate work order id: {wo.get('id')}")
            return 1
    combined = {"work_orders": backlog["work_orders"] + incoming}
    errors = check_backlog(combined, config)
    if errors:
        print("Batch validation failed:")
        for error in errors:
            print(f"  - {error}")
        return 1
    backlog["work_orders"].extend(incoming)
    save_backlog(ws, backlog)
    refresh_queues(ws)
    print(f"Imported {len(incoming)} work orders from {args.path}.")
    return 0


def cmd_requeue(ws, config, args):
    ws.ensure_layout()
    blocked = load_queue(ws, "blocked")
    match = next((row for row in blocked if row.get("id") == args.task), None)
    if match is None:
        print(f"Task '{args.task}' is not in the blocked queue.")
        return 1
    remove_from_queue(ws, "blocked", args.task)
    remove_from_queue(ws, "active", args.task)
    set_backlog_order(ws, args.task, {"status": "pending"})
    refresh_queues(ws)
    print(f"Requeued '{args.task}'. Previous category: {match.get('category')}.")
    return 0


def cmd_pause(ws, config, args):
    ws.ensure_layout()
    ws.pause_path.write_text(
        f"Paused at {utc_now()} by dispatcher pause command.\n"
        "Run 'python .ai/dispatch.py resume' or delete .ai/PAUSED to continue.\n",
        encoding="utf-8",
    )
    print(f"Development paused ({ws.pause_path}). Active work orders finish or resume next run.")
    return 0


def cmd_resume(ws, config, args):
    ws.ensure_layout()
    if ws.pause_path.exists():
        ws.pause_path.unlink()
        print("Development resumed (pause marker removed).")
    else:
        print("Development was not paused.")
    return 0


def cmd_freebuff(ws, config, args):
    """Hand off a blocked worktree, or verify and import it under the queue lock."""
    task = args.task
    order = get_backlog_order(ws, task)
    blocked = next((x for x in load_queue(ws, "blocked") if x["id"] == task), None)
    if (not order or order.get("status") != "blocked" or not blocked
            or validate_work_order(order) or order.get("isolation", "worktree") != "worktree"
            or any(order.get(k) != blocked.get(k) for k in
                   ("objective", "owned_files", "verify", "materialize", "context_files"))
            or any(_conflicts(order, x) for x in load_queue(ws, "active"))):
        print("Requires an unchanged, blocked, isolated order with no active conflict.")
        return 2
    work = ws.worktrees / task
    baseline = read_json(ws.state_dir / "baselines" / (task + ".json"), None)
    if (not isinstance(baseline, dict) or not (work / ".git").is_file()
            or work.resolve() != ws.worktrees.resolve() / task
            or Path(blocked.get("workspace") or "").resolve() != work.resolve()):
        print("Original workspace or baseline unavailable.")
        return 2
    if not args.finish:
        prompt = ws.reports / ("freebuff-" + task + ".md")
        prompt.write_text("Work only in " + str(work) + ". Do not change the queue. "
                          "Inspect existing partial changes and run any report builder before verification.\n"
                          + build_worker_prompt(order, manual=True) + "\n", encoding="utf-8")
        print(f"Open in Freebuff: {work}\nPaste the contents of: {prompt}")
        return 0

    def checked_changes():
        changes = manifest_diff(baseline, scan_manifest(work))
        if not changes or any(not is_owned(rel, order["owned_files"]) for rel in changes):
            return []
        # Reject stale inputs, new destination files, deletions and redirected paths.
        for rel in set(baseline) | set(changes):
            src, dst = work / rel, ws.root / rel
            if (not src.is_file() or src.resolve() != work.resolve() / rel
                    or dst.resolve() != ws.root.resolve() / rel
                    or (dst.exists() and not dst.is_file())
                    or (sha256_file(dst) if dst.exists() else None) != baseline.get(rel)):
                return []
        return changes

    if not checked_changes():
        print("Missing changes, ownership violation or stale files. Order remains blocked.")
        return 1
    run_id = stamp_compact() + "-freebuff-" + uuid.uuid4().hex[:8]
    run_dir = ws.runs / run_id
    run_dir.mkdir(parents=True)
    logger = RunLogger(ws, run_id)
    try:
        checks = run_verification(ws, config, order, str(work), run_dir, "manual", logger)
        changed = checked_changes()
        if not changed or not checks or not all(c["passed"] for c in checks):
            print(f"Verification or ownership check failed. Still blocked. Logs in {run_dir}")
            return 1
        execution = {"model":"freebuff/interactive", "workspace":str(work), "isolation":"worktree"}
        promoted = promote_owned_changes(ws, execution, order, changed)
        _complete_task(ws, order, execution, changed, promoted, checks, logger, run_id)
        remove_from_queue(ws, "blocked", task)
        refresh_queues(ws)
        return 0
    finally:
        logger.close()


def cmd_report(ws, config, args):
    ws.ensure_layout()
    text = report_from_queues(ws)
    path = write_milestone_report(ws, text)
    print(text)
    print(f"Saved: {path}")
    return 0


def cmd_coordinator_prompt(ws, config, args):
    path = ws.prompts / "astra_coordinator.md"
    if not path.is_file():
        print(f"Missing coordinator prompt: {path}")
        return 1
    if args.print:
        print(path.read_text(encoding="utf-8"))
    else:
        print(path)
    return 0


def _recover_active(ws, logger):
    """Keep genuinely resumable active records; release broken ones back to pending."""
    active = load_queue(ws, "active")
    kept = []
    changed = False
    for record in active:
        task_id = record.get("id")
        execution = record.get("execution") or {}
        workspace = Path(str(execution.get("workspace") or ""))
        baseline_path = Path(str(execution.get("baseline_path") or ""))
        backlog_order = get_backlog_order(ws, task_id)
        if backlog_order is None or not workspace.exists() or not baseline_path.is_file():
            logger.event("recover_discard", f"Dropping unresumable active record {task_id}",
                         task=task_id, workspace_exists=workspace.exists(),
                         baseline_exists=baseline_path.is_file(), order_exists=backlog_order is not None)
            changed = True
            continue
        execution["needs_resume"] = True
        record["execution"] = execution
        kept.append(record)
        logger.event("recover_resume", f"Active work order {task_id} is resumable",
                     task=task_id, session_id=execution.get("session_id"),
                     model=execution.get("model"))
    if changed or len(kept) != len(active):
        save_queue(ws, "active", kept)
    return kept


def _lane_pool(discovery, lane):
    sources = {"local": "lmstudio", "gemini": "gemini-free", "opencode": "opencode-free"}
    if lane not in ("auto", "cloud", *sources):
        raise ValueError("Invalid lane: " + str(lane))
    workers = [w for w in _eligible_models(discovery)
               if lane == "auto" or w["source"] == sources.get(lane)
               or (lane == "cloud" and w["source"] in ("gemini-free","opencode-free"))]
    return {**discovery, "eligible_workers": workers}


_RESELECT = object()


def _routes(discovery, state, order):
    """Busy providers remain eligible. Only exhaustion permits local fallback."""
    execution = order.get("execution", {})
    excluded = execution.get("excluded_models", [])
    slots = ["gemini", "opencode"]
    if str(execution.get("model") or "").startswith("opencode/"):
        slots.reverse()
    for group in (slots, ["local"]):
        routes = []
        for slot in group:
            pool = _lane_pool(discovery, slot)
            if _select_model(pool, state, order, excluded):
                routes.append((slot, pool))
        if routes:
            return routes
    return []


def _conflicts(a, b):
    # Parallel work requires isolated checkouts and explicit, disjoint file paths.
    def paths(row, fields):
        return {str(Path(p)).replace(chr(92), "/").casefold() for f in fields for p in row.get(f, [])}
    for left, right in ((a,b),(b,a)):
        if left.get("isolation", "worktree") != "worktree":
            return True
        writes = paths(left, ["owned_files"])
        reads = paths(right, ["owned_files", "context_files", "materialize"])
        if any(c in path for path in writes | reads for c in "*?["):
            return True
        if any(x == y or x.startswith(y+"/") or y.startswith(x+"/") for x in writes for y in reads):
            return True
    return a["id"].casefold() == b["id"].casefold()


def cmd_run(ws, config, args):
    ws.ensure_layout()
    pause = ws.pause_path
    if pause.exists():
        print(f"Development is paused ({pause}). Use Development-Status.cmd or resume first.")
        return 0
    lock = DispatchLock(ws)
    acquired, pid = lock.acquire()
    if not acquired:
        print(f"Another dispatcher process is already running (pid {pid}).")
        return 2
    run_id = f"{stamp_compact()}-{uuid.uuid4().hex[:8]}"
    logger = RunLogger(ws, run_id)
    run_dir = ws.runs / run_id
    run_dir.mkdir(parents=True, exist_ok=True)
    results = []
    exit_code = 0
    try:
        config = load_config(ws)
        ws.ensure_layout()
        if getattr(args, "street_pair", False):
            batch = ws.work_orders / "batches" / "20261227-street-review.json"
            orders = read_json(batch, {})["work_orders"]
            existing = {w["id"]: w for w in load_backlog(ws)["work_orders"]}
            if not any(w["id"] in existing for w in orders):
                if cmd_import_batch(ws, config, argparse.Namespace(path=batch)):
                    return 1
            elif any(w["id"] not in existing or existing[w["id"]].get("lane") != w["lane"]
                     for w in orders):
                print("Street batch is partially imported or has different lanes. Queue unchanged.")
                return 2
            args.limit = 2
            args.task = ["street-n21-stops", "street-n21-walls"]
        limit = args.limit if args.limit is not None else int(config.get("max_tasks_per_run", 1))
        if limit < 1:
            print("--limit must be at least 1; unlimited loops are not supported.")
            return 2
        if limit > 50:
            print("--limit is capped at 50 per invocation.")
            return 2
        logger.event("run_start", f"Dispatcher run {run_id} (limit {limit})",
                     limit=limit, task_filter=args.task or [], opencode_override=args.opencode_command)
        state = load_state(ws)
        refresh_queues(ws)
        discovery = discover_models(ws, config, logger=logger,
                                    opencode_override=args.opencode_command)
        write_json_atomic(ws.discovery_path, discovery)
        active = _recover_active(ws, logger)
        refresh_queues(ws)
        processed = 0
        # Only the scheduler advances records, writes queues and promotes files.
        # Threads execute the isolated OpenCode calls, never the state transitions.
        cancel = Event()
        pending = {}
        waiting = []
        executor = ThreadPoolExecutor(max_workers=3)
        def advance(flow, record, lane, value=None):
            nonlocal exit_code
            try:
                job = flow.send(value)
            except StopIteration as done:
                results.append(done.value)
                if done.value["status"] == "blocked":
                    exit_code = 1
                refresh_queues(ws)
            else:
                if job is _RESELECT:
                    waiting.append((flow, record))
                else:
                    pending[executor.submit(job)] = (flow, record, lane)
        try:
            while True:
                occupied = {lane for _, _, lane in pending.values()}
                for flow, record in waiting.copy():
                    routes = _routes(discovery, state, record)
                    available = [route for route in routes if route[0] not in occupied]
                    if routes and not available:
                        continue
                    waiting.remove((flow, record))
                    slot, pool = available[0] if available else (None, {"eligible_workers": []})
                    advance(flow, record, slot, pool)
                    occupied = {lane for _, _, lane in pending.values()}
                choice = None
                if processed < limit and not pause.exists():
                    ready = load_queue(ws, "ready")
                    occupied = {lane for _, _, lane in pending.values()}
                    owners = load_queue(ws, "active")
                    for wo in active + ready:
                        if args.task and wo["id"] not in args.task:
                            continue
                        resuming = wo in active
                        if any(_conflicts(wo, owner) for owner in owners if owner["id"] != wo["id"]):
                            continue
                        for slot, pool in _routes(discovery, state, wo):
                            if slot not in occupied:
                                choice = (wo, resuming, slot, pool)
                                break
                        if choice:
                            break
                if choice is None:
                    if not pending:
                        if not processed and not pause.exists() and any(
                                not args.task or w["id"] in args.task for w in active + ready):
                            logger.event("no_free_worker", "No compatible free lane available. Orders preserved.")
                            exit_code = 3
                        break
                    finished, _ = wait(pending, timeout=1, return_when=FIRST_COMPLETED)
                    for future in finished:
                        flow, record, lane = pending.pop(future)
                        advance(flow, record, lane, future.result())
                    continue
                wo, resuming, lane, pool = choice
                processed += 1
                if resuming:
                    active.remove(wo)
                    record = wo
                else:
                    try:
                        info = prepare_isolated_workspace(ws, config, wo)
                    except Exception as error:
                        logger.event("setup_error", f"{wo['id']}: {error}", task=wo.get("id"))
                        record = dict(wo)
                        record["execution"] = {"isolation": wo.get("isolation", "worktree"),
                                               "workspace": str(ws.worktrees / wo["id"]),
                                               "repair_attempts": 0, "worker_runs": 0}
                        result = _block_task(ws, record, "setup_error", str(error), logger, run_id)
                        results.append(result)
                        exit_code = 1
                        continue
                    model_row = _select_model(pool, state, wo)
                    record = dict(wo)
                    record["execution"] = {
                        "isolation": info["kind"],
                        "workspace": info["workspace"],
                        "baseline_path": info["baseline_path"],
                        "session_id": new_session_id(),
                        "model": model_row["model"],
                        "model_source": model_row.get("source"),
                        "repair_attempts": 0,
                        "worker_runs": 0,
                        "excluded_models": [],
                        "tokens": None,
                        "started_at": utc_now(),
                    }
                    record["status"] = "active"
                    _save_active(ws, record)
                    set_backlog_order(ws, wo["id"], {"status": "active"})
                    remove_from_queue(ws, "ready", wo["id"])
                    logger.event("task_activated", f"Activated {wo['id']} in {info['kind']} workspace",
                                 task=wo["id"], model=model_row["model"], isolation=info["kind"],
                                 workspace=info["workspace"])
                directory = run_dir / wo["id"] if limit > 1 else run_dir
                flow = process_record(ws, config, state, pool, record, logger, directory,
                                      opencode_override=args.opencode_command, resuming=resuming, cancel=cancel)
                advance(flow, record, lane)
        finally:
            cancel.set()
            executor.shutdown(wait=True)
        # Persist a fresh active snapshot and write the compact milestone report.
        report_text = build_milestone_report(results, run_id) if results else report_from_queues(ws)
        report_path = write_milestone_report(ws, report_text, run_id)
        summary = {
            "run_id": run_id,
            "started_at": None,
            "finished_at": utc_now(),
            "results": results,
            "log": str(logger.path),
            "report": str(report_path),
            "eligible_workers": [row.get("model") for row in discovery.get("eligible_workers", [])],
        }
        write_json_atomic(run_dir / "summary.json", summary)
        logger.event("run_end", f"Run {run_id} finished with {len(results)} task result(s)",
                     results=len(results), report=str(report_path))
        print(f"Milestone report: {report_path}")
        return exit_code
    except KeyboardInterrupt:
        logger.event("interrupted", "Dispatcher interrupted; active work order is resumable")
        return 130
    except Exception as error:
        logger.event("error", f"Dispatcher error: {type(error).__name__}: {error}")
        return 1
    finally:
        logger.close()
        lock.release()


def build_parser():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=None,
                        help="Repository root (default: parent of .ai directory)")
    sub = parser.add_subparsers(dest="command", required=True)

    handoff = sub.add_parser("freebuff", help="Interactive handoff for a blocked worktree")
    handoff.add_argument("task")
    handoff.add_argument("--finish", action="store_true", help="Verify and promote owned edits")
    sub.add_parser("init", help="Create .ai queue/report layout if missing")

    models = sub.add_parser("models", help="Discover available free worker models")
    models.add_argument("--json", action="store_true")
    models.add_argument("--opencode-command", default=None)

    status = sub.add_parser("status", help="Show queues, pause state and model discovery")
    status.add_argument("--json", action="store_true")

    sub.add_parser("validate", help="Validate the work-order backlog")

    import_batch = sub.add_parser("import-batch", help="Validate and import 8-15 Astra work orders")
    import_batch.add_argument("path", type=Path)

    run = sub.add_parser("run", help="Dispatch ready work orders (bounded)")
    run.add_argument("--street-pair", action="store_true",
                     help="Stage street review once and run only the two N 21st assignments")
    run.add_argument("--limit", type=int, default=None,
                     help="Maximum work orders this invocation (default: config max_tasks_per_run=1)")
    run.add_argument("--task", action="append", default=None, help="Only dispatch this ready work-order id")
    run.add_argument("--opencode-command", default=None,
                     help="Override OpenCode command, e.g. a mock worker for tests")

    requeue = sub.add_parser("requeue", help="Move a blocked work order back to pending/ready")
    requeue.add_argument("task")

    sub.add_parser("pause", help="Create the pause marker")
    sub.add_parser("resume", help="Remove the pause marker")
    sub.add_parser("report", help="Write a compact milestone report from current queues")

    prompt_parser = sub.add_parser("coordinator-prompt", help="Locate/print the manual Astra coordinator prompt")
    prompt_parser.add_argument("--print", action="store_true")
    return parser


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)
    script_dir = Path(__file__).resolve().parent
    root = Path(args.root).resolve() if args.root else script_dir.parent
    ws = Workspace(root)
    ws.ensure_layout()
    config = load_config(ws)
    if args.command == "init":
        return cmd_init(ws, config)
    if args.command == "models":
        return cmd_models(ws, config, args)
    if args.command == "status":
        return cmd_status(ws, config, args)
    if args.command == "validate":
        return cmd_validate(ws, config, args)
    if args.command in ("import-batch", "requeue", "freebuff"):
        lock = DispatchLock(ws)
        acquired, pid = lock.acquire()
        if not acquired:
            print(f"Dispatcher busy (pid {pid}). Queue unchanged.")
            return 2
        try:
            if args.command == "freebuff":
                return cmd_freebuff(ws, config, args)
            return (cmd_import_batch if args.command == "import-batch" else cmd_requeue)(ws, config, args)
        finally:
            lock.release()
    if args.command == "pause":
        return cmd_pause(ws, config, args)
    if args.command == "resume":
        return cmd_resume(ws, config, args)
    if args.command == "report":
        return cmd_report(ws, config, args)
    if args.command == "coordinator-prompt":
        return cmd_coordinator_prompt(ws, config, args)
    if args.command == "run":
        return cmd_run(ws, config, args)
    parser.error("unknown command")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
