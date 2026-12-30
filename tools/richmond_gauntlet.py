"""Resume Richmond's verified local tasks and report the Codex allowance."""

import argparse
import json
import os
from pathlib import Path
from queue import Empty, Queue
import shutil
import subprocess
import sys
from threading import Thread
import time

from atomic_output import write_json

ROOT = Path(__file__).resolve().parents[1]
STATE = ROOT / "data/richmond_gauntlet.json"
OUT = ROOT / "outputs/automation/gauntlet.json"


def budget(windows, policy, now):
    """Calculate the strictest allowance and the weekly pace in percentage points."""
    active = [window for window in windows if 0 <= window["remaining"] <= 100
              and (window["reset"] is None or window["reset"] > now)]
    if not active:
        return {"mode": "offline", "remaining": None, "reason": "No current allowance observation"}
    remaining = 100
    weekly_daily = None
    for window in active:
        value = window["remaining"]
        if window["minutes"] >= 10080:
            value = max(0, value - policy["weekly_reserve"])
            if window["reset"] is not None:
                days = max(1, (window["reset"] - now) / 86400)
                weekly_daily = round(value / days, 2)
        remaining = min(remaining, value)
    mode = next(name for threshold, name in policy["bands"] if remaining >= threshold)
    return {"mode": mode, "remaining": round(remaining, 2), "weekly_daily_headroom": weekly_daily}


def permit_ai(observation, policy, task_kind, now):
    age = now - observation.get("sampled_at", 0)
    if not 0 <= age <= policy["observation_max_age_seconds"]:
        return False
    windows = observation.get("windows", [])
    # Require both observations before starting additional subscription work.
    if not any(row["minutes"] >= 10080 for row in windows) or not any(row["minutes"] < 10080 for row in windows):
        return False
    if any(row["reset"] is not None and row["reset"] <= now for row in windows):
        return False
    mode = budget(windows, policy, now)["mode"]
    return mode in {"complex", "standard"} or (mode == "small" and task_kind == "ai-review")


def codex_windows(root):
    executable = shutil.which("codex")
    if executable is None:
        return [], "Codex CLI unavailable"
    env = {key: value for key, value in os.environ.items()
           if key.upper() not in {"OPENAI_API_KEY", "CODEX_API_KEY", "OPENAI_BASE_URL"}}
    try:
        with subprocess.Popen([executable, "app-server", "--listen", "stdio://"], cwd=root, env=env,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              text=True, encoding="utf-8", errors="replace") as process:
            incoming = Queue()

            def receive():
                for line in process.stdout:
                    try:
                        incoming.put(json.loads(line))
                    except ValueError:
                        continue
                incoming.put(None)

            Thread(target=receive, daemon=True).start()

            def send(message):
                process.stdin.write(json.dumps(message) + "\n")
                process.stdin.flush()

            def request(number, method, params=None):
                message = {"id": number, "method": method}
                if params is not None:
                    message["params"] = params
                send(message)
                deadline = time.monotonic() + 8.0
                while time.monotonic() < deadline:
                    event = incoming.get(timeout=max(.001, deadline - time.monotonic()))
                    if event is None:
                        raise ValueError("App Server exited")
                    if event.get("id") == number:
                        if "error" in event:
                            raise ValueError(f"{method} returned an error")
                        return event["result"]
                raise Empty

            try:
                request(1, "initialize", {"clientInfo": {"name": "rva_gauntlet", "version": "1.0"}})
                send({"method": "initialized"})
                account = request(2, "account/read", {"refreshToken": False}).get("account") or {}
                if account.get("type") != "chatgpt":
                    return [], "No ChatGPT CLI account available for the quota probe"
                response = request(3, "account/rateLimits/read")
                bucket = (response.get("rateLimitsByLimitId") or {}).get("codex") or response["rateLimits"]
                windows = [{"remaining": 100 - row["usedPercent"], "minutes": row.get("windowDurationMins") or 0,
                            "reset": row.get("resetsAt")}
                           for key in ("primary", "secondary") if (row := bucket.get(key))]
                return windows, "Codex App Server"
            finally:
                process.terminate()
    except ValueError as error:
        return [], f"Quota probe unavailable ({error})"
    except (OSError, KeyError, Empty) as error:
        return [], f"Quota probe unavailable ({type(error).__name__})"


def run_local(tasks, limit):
    arguments = [sys.executable, ROOT / "tools/richmond_controller.py", "run", "--limit", str(limit)]
    for task in tasks:
        arguments.extend(["--target", task])
    return subprocess.run(arguments, cwd=ROOT, check=False).returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("status", "resume"))
    parser.add_argument("--read-quota", action="store_true", help="Read current allowance via Codex App Server")
    parser.add_argument("--short-term", type=float, help="Observed short-term percent remaining")
    parser.add_argument("--weekly", type=float, help="Observed weekly percent remaining")
    parser.add_argument("--weekly-reset", type=int, help="Observed Unix reset timestamp, seconds")
    args = parser.parse_args()
    config = json.loads(STATE.read_bytes())
    windows, source = codex_windows(ROOT) if args.read_quota else ([], "Unknown")
    for value, mins, reset in ((args.short_term, 300, None), (args.weekly, 10080, args.weekly_reset)):
        if value is not None:
            if not 0 <= value <= 100:
                parser.error("Percentages must be between 0 and 100")
            windows.append({"remaining": value, "minutes": mins, "reset": reset})
            source = "Manual observation" if source != "Codex App Server" else "App Server and manual observation"
    now = int(time.time())
    previous = json.loads(OUT.read_bytes()) if OUT.is_file() else {}
    if not (args.read_quota or args.short_term is not None or args.weekly is not None):
        windows = previous.get("windows", [])
        source = previous.get("source", source)
        sampled = previous.get("sampled_at", 0)
    else:
        sampled = now
    # Preserve unknown/extra keys already present in the shared snapshot (e.g.
    # provider-added fields like "offline_verification"). Without this, a bare
    # `status` call silently drops another agent's additions from
    # outputs/automation/gauntlet.json. Managed keys below are always refreshed.
    record = dict(previous)
    record.update({"sampled_at": sampled, "source": source, "windows": windows,
                   "policy": budget(windows, config["policy"], now), "active": config["active"]})
    status = None
    if args.action == "resume":
        status = run_local(config["offline"]["targets"], config["offline"]["limit"])
        record["offline_exit"] = status
    elif "offline_exit" in previous:
        record["offline_exit"] = previous["offline_exit"]
    write_json(OUT, record)
    print(json.dumps(record, indent=2))
    return status or 0


if __name__ == "__main__":
    raise SystemExit(main())
