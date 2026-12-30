# Autonomous AI development orchestration

The `.ai/` directory contains a token-efficient, online-first work-order system
for RVA: Aggressive Altruism. It queues structured JSON work orders, runs bounded
OpenCode CLI worker sessions with an explicit **free** model, isolates edits in
Git worktrees where appropriate, re-runs deterministic verification, allows at
most **two automatic repair attempts**, and writes milestone reports of at most
200 words for manual GPT-6.3 Astra planning/review.

## Local and cloud workers

Run `Start-Street-Pair.cmd` from the checkout to wait up to 40 minutes for
the previous dispatcher to exit, import the nine street orders once, and run
only the North 21st stops and walls orders. The launcher
leaves the road pilot alone. Repeating it skips completed orders.
Check `Development-Status.cmd` for the active model on each order.

The dispatcher assigns independent orders to Gemini and free OpenCode Zen
concurrently. It checks both online pools before LM Studio, including on
resumes and after quota or overload signals. A busy slot causes a wait.
The legacy tags `local`, `cloud` and `auto` all allow online processing.
Do not queue confidential local-only work. If neither online provider is
eligible (including failed discovery), one LM Studio worker may run.
Timeouts and verification failures remain bounded by the order's original
time and repair limits. The run limit counts orders, including resumes.
Only isolated worktrees with disjoint access can run concurrently.

## Interactive Freebuff handoff

Run `python .ai/dispatch.py freebuff street-n26-grade` for a blocked order.
Open the printed worktree in Freebuff and paste the generated prompt.
Leave the task blocked while working. Do not requeue it. When finished,
run `python .ai/dispatch.py freebuff street-n26-grade --finish` in the main
checkout while the dispatcher is idle. This checks for stale inputs and
out-of-scope changes, runs the original verifier, and copies verified owned
files back to the checkout. Failed checks leave the order blocked.
Freebuff chooses its model interactively. No credentials are read by this bridge.

## Direct Ornith worker

With `ornith_direct.enabled` on, the dispatcher sends isolated street report
builders and single Python test assignments to the local Ornith model at
`http://127.0.0.1:1234/api/v1/chat`. It asks for a complete Python file with
reasoning off, no tools and no stored session. Other tasks use OpenCode.
LM Studio must support the native endpoint and the model's off setting.
Disable the flag to return to the previous path. The preference applies only
within the local model list. It does not load, unload or change model presets.

North 21st stops uses a dedicated template in `.ai/n21_report.py.in`.
Ornith supplies the per-stop measurement function. The template handles
the input loop, JSON and SVG. This timing is specific to that task.
Other local builders receive the objective, bounded input samples and a relevant
verification excerpt. Repairs get a short error and a bounded source excerpt.
One initial call and at most two repairs share the work order deadline. A
request timeout or identical failed repair blocks that order. Read `worker-attempt-*.local.json` in
`.ai/runs` for elapsed seconds, prompt size and reported token counts.
The dispatcher runs generated Python with your user permissions. Worktrees
separate edits but do not sandbox code. Use trusted tasks and local inputs.
Reports must survive a second generation and the existing independent checks.

## Model policy

- **GPT-6.3 Astra is never invoked automatically.** Models matching `*astra*`
  are discovered only to report them as reserved and refused as workers. The
  coordinator prompt in `.ai/prompts/astra_coordinator.md` is for a manually
  started Astra session.
- **No paid API models.** Only three explicit sources are eligible:
  1. OpenCode Zen models listed by both `opencode models` and
     `opencode api model.list`. Each enabled chat model must have explicit
     zero input and output prices and no nonzero or unknown cost fields
     in any tier. A name ending in -free is insufficient. Discovery
     retries empty startup snapshots and skips Zen if pricing is missing.
     Set `opencode_free.enabled` to false to opt out. Check availability
     with `python .ai/dispatch.py models` from your normal Windows terminal.
  2. Gemini Flash only when `.ai/config.json` explicitly enables it with a
     free-tier project id, `billing_tier: "free"`, and allowed Flash model ids.
     Billing status is never assumed; all other `google/*` models stay excluded.
  3. Local LM Studio models probed from `http://127.0.0.1:1234/v1/models` as
     optional workers (mapped to `lmstudio/<model-id>`).
- Every other discovered model (OpenAI paid models, unknown-billing ids, Ollama)
  is excluded. If no eligible free model is available, the task stays pending
  and the dispatcher exits with code 3. It never silently falls back.
- A provider.free-limit signal pauses the entire Zen group for one hour
  by default. Unchanged cloud orders return to the queue for Gemini or a
  later run. Model-specific limits only cool down that model. Status shows
  verified completions, attempts, worker seconds and quota events per Zen
  model. Within Zen, ranking uses verified completions per worker second
  with one initial success per 600 seconds to smooth small samples.
- Other quotas/rate limits put that model on cooldown in `.ai/state.json`. The task may
  switch only to another discovered free model, otherwise it is blocked as
  `quota_exhausted`.

### Optional Gemini Flash free-tier setup

Edit `.ai/config.json` only after confirming the Google API project is a
free-tier project (never edit credentials):

```json
"gemini_flash": {
  "enabled": true,
  "project_id": "your-explicit-free-tier-project-id",
  "billing_tier": "free",
  "models": ["google/gemini-3-flash-preview"],
  "require_env_project": true,
  "env_var": "RVA_GEMINI_FREE_PROJECT"
}
```

### Optional LM Studio workers

Start LM Studio's local server with a loaded chat model. Model discovery probes
the configured URL; reachable chat models become `lmstudio/<id>` candidates
(even when OpenCode also lists the local provider model), while embedding and
rerank models matching `lmstudio.exclude_patterns` are excluded. No LM Studio
server is required; unreachable servers are logged as skipped. Because the
models run locally, they have no API billing.

## Layout

| Path | Purpose |
| --- | --- |
| `.ai/work-orders/backlog.json` | Authoritative work orders, priorities, dependencies, exclusive `owned_files`, verification commands |
| `.ai/work-orders/ready.json` | Dependency-satisfied pending work orders |
| `.ai/work-orders/active.json` | In-flight work with session id, model, workspace and repair count (resumable) |
| `.ai/work-orders/completed.json` | Verified completions with changes and deterministic test evidence |
| `.ai/work-orders/blocked.json` | Blocked tasks with category/reason and evidence |
| `.ai/reports/` | Compact <=200-word milestone reports (`latest.md` plus per-run files) |
| `.ai/prompts/astra_coordinator.md` | Manual Astra prompt to generate 8-15 independent work orders and exit |
| `.ai/config.json` | Model/source policy, timeouts, repair cap, executor command |
| `.ai/logs/*.jsonl` | Structured event log per run |
| `.ai/runs/<run-id>/` | Worker stdout/stderr, invocation metadata, verification logs, summary |
| `.ai/worktrees/<task-id>/` | Isolated detached Git worktrees (kept for audit; changes never auto-discarded) |

## Work-order schema

```json
{
  "id": "kebab-case-id",
  "title": "Short title",
  "priority": 100,
  "status": "pending",
  "objective": "Bounded deliverable and acceptance criteria.",
  "depends_on": [],
  "owned_files": ["tests/new_test.py"],
  "forbidden_files": ["tools/**", "godot/**"],
  "context_files": ["AGENTS.md", "docs/relevant.md"],
  "materialize": ["tools/checked.py"],
  "isolation": "worktree",
  "timeout_seconds": 600,
  "verify": [
    {"name": "unit", "command": ["{python}", "-m", "unittest", "tests.test_new", "-v"],
     "timeout_seconds": 180}
  ]
}
```

- `owned_files` is an exclusive edit allow-list (exact paths or globs). Production
  paths, `.ai/**`, `.git/**`, credentials and env files are forbidden by default.
  Independent orders with overlapping ownership fail validation.
- `isolation: "worktree"` creates a detached Git worktree with
  `git worktree add --detach --no-checkout`, copies only `owned_files`,
  `materialize` and `context_files` from the current checkout (preserving
  untracked local work), and promotes only verified owned-file changes back to
  the main checkout. `"workspace"` runs directly in the checkout with manifest
  checks.
- `verify` commands run deterministically in the worker workspace after the
  model exits. Exit code, changed-file ownership and non-empty verified changes
  are all checked independently; worker claims are ignored.
- A work order may set `preferred_model` to a discovered free model id. All
  model ids are passed explicitly with `opencode run --model`.

## Commands

Use the Windows launchers from the repository root:

```bat
Start-Development.cmd              :: dispatch one bounded batch (project limit 3)
Start-Development.cmd --limit 2    :: at most 2 work orders, capped at 50 per run
Development-Status.cmd            :: queues, pause state, free workers, cooldowns
Pause-Development.cmd             :: create .ai/PAUSED (no new work starts)
Pause-Development.cmd resume      :: remove pause marker
```

Direct dispatcher commands (stdlib Python only):

```powershell
python .ai/dispatch.py models --json          # dynamic free-model discovery
python .ai/dispatch.py status --json          # machine-readable status
python .ai/dispatch.py validate               # validate backlog dependencies/ownership
python .ai/dispatch.py run --limit 1          # bounded dispatch
python .ai/dispatch.py requeue <task-id>      # blocked -> pending/ready
python .ai/dispatch.py report                 # refresh milestone summary
python .ai/dispatch.py coordinator-prompt --print
python .ai/dispatch.py import-batch <path>    # validate/import an 8-15 order Astra batch
```

## Reliability behavior

- **Resumable**: active records persist session id, model, workspace, baseline
  manifest and repair count before every worker call. Interrupted active records
  resume the same OpenCode `--session` on the next run. Requeue after a block
  starts a fresh attempt.
- **Timeouts**: worker and verification commands are time-bounded; a timed-out
  worker process tree is killed and the task is blocked as `timeout`.
- **Repairs**: failed worker exit, no changed owned files, or failed verification
  triggers at most 2 automatic repair prompts on the same session (`repair_attempts`
  max 2, 3 worker runs total). Quota switches do not consume repair budget.
- **Ownership**: changes outside `owned_files` block the task (`ownership_violation`
  or `verification_ownership_violation`) without promoting anything. Worktree
  changes are never automatically discarded.
- **Never** merge, push, rebase, reset, discard local work, or modify credentials.
- **Process lock** prevents two dispatchers running at once. `--limit` is always
  finite (project default 3, max 50). There is no unlimited loop.

## Manual Astra workflow

1. Manually start Astra (never via this dispatcher) and give it
   `.ai/prompts/astra_coordinator.md`.
2. Astra writes a batch of 8-15 work orders to `.ai/work-orders/batches/` and
   exits without polling or supervising workers.
3. Validate/import the batch:
   `python .ai/dispatch.py import-batch .ai/work-orders/batches/<file>.json`
4. Run bounded free-model work with `Start-Development.cmd`.
5. Give Astra `.ai/reports/latest.md` (<=200 words: changes, test results,
   unresolved failures, decisions) for final review or the next milestone.

## Testing

`tests/test_ai_dispatch.py` exercises the dispatcher end-to-end with
`tests/mock_opencode.py` (no real model calls): dynamic free discovery, paid and
Astra exclusion, Gemini/LM Studio gating, worktree isolation, independent
verification, repair cap, quota model switching, timeouts, ownership violations,
dependencies, pause/resume, interrupted-session resume, report word limit and
batch import. `tests/mock_opencode.py` records every invocation so tests prove no
paid or Astra model was called.
