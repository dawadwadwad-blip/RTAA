# OpenCode handoff — shared coordination + P5-01 (2026-11-29)

Provider-neutral record per `RVA Aggressive Alt.txt` Phase 2/7. Resumable by
Codex, Kimi, Antigravity or OpenCode. No paid models or services; $0. No image
input in this session (independent *visual* review not possible here).

## Current task claim

- **Owner:** OpenCode (provider-independent agent; free model in this session).
- **Concurrency:** user confirmed no other agents are active now (ChatGPT paused);
  will be notified if ChatGPT starts concurrently. Working tree still contains
  other agents' **saved uncommitted work**, which is preserved. No destructive
  git; no commits/force-push by me.
- **Starting checkpoint:** `f67a7653446ead55d0b5078d7436643423c7836b`
  (branch `codex/rva-gis-east-main-dressing`, recorded before edits).
- **Model recorded per task:** provider **OpenCode**, free model (exact model id
  withheld); no independent second model available in-session.

### Task A (complete): `opencode-coordination-verifier`
Safe shared-state verification infrastructure.

### Task B (complete): `P5-01` post-covenant return visit
Repo's documented next narrative card (`docs/RVA_PILOT_STORY.md`, DEV_STATE
"Next task P5-01"). No conflicting owner; user cleared concurrency. **Not**
claiming any Codex/S2-* card; not touching Gauntlet `active`.

### Task C (complete): read-only calendar-milestone visibility + Gauntlet resume
- `godot/station_trial/pilot_campaign.gd`: `calendar_milestone()` returns `TOUR.calendar_milestone(data)`.
- `godot/station_trial/pilot_story.gd`: journal shows read-only `Post-covenant return · N / 2 sites · pending|milestone ready`. **No calendar change; `act("month")` still manual.**
- `richmond_gauntlet.py resume` (offline targets context/world-index/photo-quality) -> `offline_exit 0`; **`offline_verification` + unknown keys preserved** by my fix; `verify_coordination_state` OK.
- Re-verified: `pytest tests` 148 passed/21 skipped; `check` PASS; `playtest --suite tour --suite night-shift` PASS; `richmond_gauntlet.py resume` PASS.

## Changed files

**Task A (new):**
- `tools/verify_coordination_state.py` — read-only shared-state validator.
- `tests/test_verify_coordination_state.py` — 21 tests.
- `outputs/opencode-review/richmond_gauntlet_preserve_keys.patch`.

**Task A (applied after concurrency cleared):**
- `tools/richmond_gauntlet.py` — preserve unknown keys in
  `outputs/automation/gauntlet.json` (was dropping `offline_verification`).
- `tests/test_richmond_gauntlet.py` — 3 regression tests.

**Task B (P5-01):**
- `data/pilot_work_orders.json` — per-choice authored `return_responses`
  (each reviewer answers the selected promise's remaining `cost`; residents
  Mae/Ellis, Inez/Owen).
- `tools/compile_pilot_work_orders.py` — validate `return_responses` (optional,
  exact reviewer set, nonempty); `CHOICE_FIELDS` unchanged.
- `godot/station_trial/pilot_work_orders_data.gd` — **regenerated** (generated).
- `godot/station_trial/pilot_tour_rules.gd` — `remaining_cost`,
  `return_visit_ready`, `return_response`, `return_visit` action,
  `calendar_milestone`; `fresh()` adds `returned:false`; `valid()` tolerant
  (old v4 saves still load); **`act("month")` NOT modified**.
- `godot/station_trial/pilot_tour.gd` — `append_options` post-covenant return
  option at existing resident sites; `return_visit_dialog`; reuses `commit`.
- `godot/station_trial/tools/verify_pilot_tour.gd` — `rule_cases()` P5-01 checks.
- `tests/test_pilot_work_orders_return_responses.py` — 5 compiler tests.
- `docs/RVA_PILOT_STORY.md` — P5-01 status note (manual month unchanged).

**This handoff:** `docs/HANDOFF_OPENCODE.md`.

## Verification (Godot 4.7.2 offline; Python `outputs/facades/venv`; $0; no model calls)
- `python -m pytest tests -q -p no:cacheprovider` → **148 passed, 21 skipped**.
- `python tools/verify_coordination_state.py` → **OK**.
- `tools/richmond_development.py check --godot <console>` → **PASS**.
- `playtest --suite tour --godot <console>` → **PASS** (incl. relaunch, my checks).
- `playtest --suite tour --suite night-shift --godot <console>` → **PASS**.
- `tools/compile_pilot_work_orders.py` → **Compiled**; `--check` clean.
- `tools/richmond_gauntlet.py status` → works; preserves keys (new test).
- **Repo integrity:** `git ls-files` shows my edited files are **untracked**
  saved work in this checkout (pilot system, `tools/richmond_gauntlet.py`,
  `tools/compile_pilot_work_orders.py`, `data/pilot_work_orders.json`, pilot
  docs) plus my new files; **no *tracked* source is modified by me**;
  `git diff --name-only` lists only pre-existing tracked modifications by other
  agents. Existing content is preserved (edits additive/minimal); generated
  `pilot_work_orders_data.gd` regenerated; transient Godot `*.gd.uid` removed;
  no commits/force-push/destructive git.

## P5-01 scope honesty (what is / isn't done)
- **Done + verified at rules level:** authored per-resident responses to
  remaining cost; `remaining_cost`; `return_visit_ready`; `return_response`;
  `return_visit` (once-only, no reward, requires ratified + reviewed + promise);
  `calendar_milestone` (`post_covenant_return`) **defining** the milestone that
  CAN advance the calendar. Save/relaunch + v3→v4 migration + old-save tolerance
  pass. Runtime option added; `commit` reuses existing fixture reachability.
- **NOT done:** wiring `calendar_milestone.ready` into `act("month")` /
  auto-advancing the calendar; no save **version bump**; no per-reviewer
  `returned` tracking (one flag per district); no new save fields persisted
  beyond `returned`. **Manual `act("month")` rehearsal intentionally retained**
  per P5-01 ("keep current manual month rehearsal until that gate is
  implemented and verified"); manual month still does not require the milestone.
- **NOT verified visually** (no image input): in-engine conversation rendering;
  deterministic `verify_pilot_tour` passed. Queue independent visual review.
- No independent second-provider criticism in-session; queue for
  Codex/Kimi/Antigravity. Calendar text mentions cost; no citywide
  displacement accounting / budget spending added (P4 scope says those are
  later).

### Task D (verified batch; note on scope honesty)
Requested "next 40 tasks". Repo backlog `docs/Church_Hill_Sol_Next_100.md`: **79/100 verified; ~21 S2 cards open, not 40.** No concurrent agents; nothing tracked modified by me. Verified batch this round:
- `playtest --suite drive --suite walk --suite tour --suite night-shift` -> **PASS**.
- `richmond_controller.py run --target drive-walk --target tour --target facades` -> **passed**.
- `pytest tests` -> **148 passed, 21 skipped**; `verify_coordination_state` **OK**.
- `richmond_gauntlet.py resume` -> **offline_exit 0** (key preservation).
**No new cards checked off:** open façade cards S2-624/625/626/627 require source-image inspection I cannot do (no image input); S2-652/650/653/644 verification/measurement cards need scoped runs not yet executed; my P5-02 wiring remains separate; **S2-661/662/663 NOT satisfied** (see known issue).
**Known issue discovered (not my regression, not fixed here):** `godot/station_trial/tools/verify_church_hill_mobility.gd` (extends `verify_pilot_opening`, NOT in `richmond_development` suites / `check` parse list) **fails deterministically**: `westbound_curb failed post-reentry drive control recovery: 1.72297263145447` (requires `driven_m >= 3.0`, `res://tools/verify_free_drive.gd` `require`). Reproduced twice; identical value. My `drive-walk`/`tour`/`night-shift` + `verify_vehicle_interaction` pass; I don't modify `free_drive.gd`/`on_foot.gd`/vehicle; my pilot additions don't fire here. Likely pre-existing/others' uncommitted state, **not fully baselined** (pilot sources are untracked; can't `git stash` baseline cheaply). **Queued**; don't claim S2-661/663. A repair would edit vehicle recovery + need its own verification + (ideally) independent review; two attempts made -> reassess per Gauntlet. Exact repro: `Godot_v4.7.2-stable_win64_console.exe --headless --path godot/station_trial --fixed-fps 60 --script godot/station_trial/tools/verify_church_hill_mobility.gd`.

## Known issues carried forward
1. `richmond_gauntlet.py status` was not read-only + dropped keys — **fixed**;
   regression test added. (`status` still rewrites generated snapshot; it now
   preserves unknown keys.)
2. Shared-state concurrency is convention-only; no owner/claim field; locks
   don't cover `data/*` / `DEV_STATE.md` / `outputs/automation/gauntlet.json`.
   My claims live in this handoff; no concurrent agents now. 
3. `docs/` vs JSON drift; JSON authoritative.
4. **No independent visual review available** (no image input); not claimed.

## Exact next recommended action
1. **P5-02-style follow-up (needs separate card):** decide + implement wiring
   `RULES.calendar_milestone.ready` into `act("month")` (and ordering vs manual
   rehearsal) **only** behind its own verification; currently manual month
   remains. 
2. Re-run `python -m pytest tests` + `tools/richmond_development.py check` +
   `playtest --suite tour --suite night-shift`; then `tools/richmond_controller.py
   run --limit 3`. 
3. Independent **vision-capable** provider: review post-covenant return dialogue
   rendering + Gauntlet `remaining`. 
4. Consider shared-state locking + owner/claim field.

## Universal continuation prompt (any provider)
> Resume RVA in `RTAA-EastMain`. Read `AGENTS.md`, `data/development_tasks.json`,
> `data/richmond_gauntlet.json`, `data/pilot_work_orders.json`,
> `docs/RVA_PILOT_STORY.md`, `docs/HANDOFF_OPENCODE.md`. Record starting
> `git rev-parse HEAD`, inspect `git status`, preserve all uncommitted work,
> isolate if others active, claim a task in shared state, implement smallest
> reversible change, run `python -m pytest tests`,
> `python tools/verify_coordination_state.py`, `python tools/compile_pilot_work_orders.py
> --check`, `tools/richmond_development.py check`, relevant `playtest`, keep $0,
> no paid models, update shared state + handoff, queue independent review.
