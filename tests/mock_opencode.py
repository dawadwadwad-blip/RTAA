"""Deterministic mock OpenCode CLI used to test the AI dispatcher without model calls.

Set MOCK_SCENARIO and MOCK_DIR. Invocations are appended to MOCK_DIR/invocations.jsonl.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import sys
import time

MODELS = [
    "google/gemini-3-flash-preview",
    "openai/gpt-6.3-astra",
    "openai/gpt-6.2-sol",
    "opencode/big-pickle",
    "opencode/mock-a-free",
    "opencode/mock-b-free",
    "ollama/local-unlisted",
    "lmstudio/ornith-1.5-9b",
]


def emit(kind, payload, session="mock-session"):
    print(json.dumps({"type": kind, "sessionID": session, **payload}), flush=True)


def parse_run_args(argv):
    model = agent = session = None
    prompt_parts = []
    index = 0
    while index < len(argv):
        token = argv[index]
        if token in ("--model", "-m"):
            model = argv[index + 1]
            index += 2
        elif token == "--agent":
            agent = argv[index + 1]
            index += 2
        elif token in ("--session", "-s"):
            session = argv[index + 1]
            index += 2
        elif token in ("--format", "--title"):
            index += 2
        elif token in ("--auto", "--standalone", "--thinking", "--archived"):
            index += 1
        else:
            prompt_parts.append(token)
            index += 1
    return model, agent, session, " ".join(prompt_parts)


def main():
    if sys.argv[1:] == ["api", "model.list"]:
        print(json.dumps({"data":[{"providerID":"opencode", "type":"chat", "enabled":True,
              "id":m.split("/")[1], "cost":[{"input":0,"output":0,"cache":{"read":0,"write":0}}]}
              for m in MODELS if m.startswith("opencode/mock-")]}))
        return 0
    if len(sys.argv) >= 2 and sys.argv[1] == "models":
        for model in MODELS:
            print(model)
        return 0
    if len(sys.argv) < 2 or sys.argv[1] != "run":
        print("unsupported mock invocation", file=sys.stderr)
        return 2
    model, agent, session, prompt = parse_run_args(sys.argv[2:])
    state_dir = Path(os.environ.get("MOCK_DIR", "."))
    state_dir.mkdir(parents=True, exist_ok=True)
    with (state_dir / "invocations.jsonl").open("a", encoding="utf-8") as stream:
        stream.write(json.dumps({
            "argv": sys.argv[1:],
            "model": model,
            "agent": agent,
            "session": session,
            "cwd": str(Path.cwd()),
            "prompt_excerpt": prompt[:4000],
        }) + "\n")
    scenario = os.environ.get("MOCK_SCENARIO", "success")
    if scenario == "zen_limit":
        emit("error", {"error":{"type":"provider.free-limit","message":"Free usage limit reached"}}, session)
        return 0
    if scenario == "serial":
        Path("local.txt" if "local-test" in prompt else "owned.txt").write_text("pass\n")
        return 0
    if scenario == "two_cloud":
        provider = model.split("/")[0]
        (state_dir / provider).touch()
        for _ in range(100):
            if all((state_dir / p).exists() for p in ("google", "opencode")):
                for name in ("google", "opencode", "lmstudio"):
                    if name + "-test" in prompt:
                        Path(name+".txt").write_text("pass\n")
                        return 0
            time.sleep(.05)
        return 1
    if scenario == "exhaust" and not model.startswith("lmstudio/"):
        emit("error", {"error":{"status":429,"message":"Quota exceeded"}}, session)
        return 1
    if scenario == "daily" and model == "opencode/mock-a-free":
        emit("tool_use", {"part": {"tool": "read"}}, session)
        emit("retry", {"error": {"status": 429, "message": "20 requests per day. Please retry in 10h8m51s"},
                       "timestamp": 1000, "nextRetryAt": 901000}, session)
        time.sleep(30)
    counter_path = state_dir / "counter.txt"
    counter = int(counter_path.read_text()) if counter_path.is_file() else 0
    counter_path.write_text(str(counter + 1))
    owned = Path(os.environ.get("MOCK_OWNED", "owned.txt"))
    session = session or "mock-session"

    if scenario == "timeout":
        time.sleep(30)
        return 0
    if scenario in ("busy_retry", "busy_recovered") and model == "opencode/mock-a-free":
        emit("retry", {"error": {"status": 503, "message": "experiencing high demand"}}, session)
        if scenario == "busy_retry":
            emit("retry", {"error": {"status": 503}}, session)
            time.sleep(30)
    if scenario == "busy" and model == "opencode/mock-a-free":
        emit("error", {"error": {"message": "model is currently experiencing high demand"}}, session)
        return 0
    if scenario in ("quota_a_ok_b", "quota_all"):
        if scenario == "quota_a_ok_b" and model == "opencode/mock-b-free":
            owned.write_text("pass\n", encoding="utf-8")
            emit("text", {"part": {"text": "Implemented and verified."}}, session)
            emit("step_finish", {"part": {"reason": "stop"}}, session)
            return 0
        emit("error", {"error": {"name": "RateLimitError", "message": "429 too many requests: quota exceeded"}}, session)
        return 1
    if scenario == "worker_fail_then_ok":
        if counter == 0:
            print("temporary worker failure", file=sys.stderr)
            return 1
        owned.write_text("pass\n", encoding="utf-8")
        emit("text", {"part": {"text": "Repaired and verified."}}, session)
        return 0
    if scenario in ("always_fail", "repair_once"):
        if scenario == "repair_once" and counter >= 1:
            owned.write_text("pass\n", encoding="utf-8")
            emit("text", {"part": {"text": "Repair applied; tests pass."}}, session)
            return 0
        owned.write_text("wrong\n", encoding="utf-8")
        emit("text", {"part": {"text": "Implemented; tests pass."}}, session)
        emit("step_finish", {"part": {"reason": "stop"}}, session)
        return 0
    if scenario == "claim_success":
        emit("text", {"part": {"text": "All tests pass. No changes were necessary."}}, session)
        return 0
    if scenario == "outside":
        Path("outside.txt").write_text("tampered\n", encoding="utf-8")
        owned.write_text("pass\n", encoding="utf-8")
        emit("text", {"part": {"text": "Done."}}, session)
        return 0
    if scenario == "worker_fail":
        print("simulated worker failure", file=sys.stderr)
        return 2
    if scenario == "no_session_change":
        emit("text", {"part": {"text": "No edits."}}, session)
        return 0
    # default success
    owned.write_text("pass\n", encoding="utf-8")
    emit("step_start", {"part": {"type": "step-start"}}, session)
    emit("text", {"part": {"text": "Implemented owned file and ran local tests."}}, session)
    emit("step_finish", {"part": {"type": "step-finish", "reason": "stop"}}, session)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
