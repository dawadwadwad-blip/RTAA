# Freebuff handoff

**Agent:** Freebuff (Codebuff agent harness). This checkpoint ran in the local Windows worktrees with Godot available; earlier iterations were remote-only.
**Godot:** 4.7.2 stable is available locally. Set `GODOT=/path/to/godot` if auto-discovery fails.

## Checkpoints

| Item | Value |
| --- | --- |
| GitHub starting checkpoint | `codex/godot-station-trial` @ `f6829d9` (most advanced branch at the time; `main` is `1c2e448`) |
| Iteration 1 | `codex/godot-remote-gauntlet` @ `edf755e` — work-order core |
| Iteration 2 | `freebuff/gauntlet-gameplay-systems` @ `c2458f7` — systems |
| Iteration 3 | `freebuff/gauntlet-gameplay-systems` — review cuts + `deliver` driver |
| Iteration 8 | `freebuff/gauntlet-gameplay-systems` — `tail` driver (Ghost Project); every v2 verb has one |
| Iteration 9 | `freebuff/gauntlet-gameplay-systems` — `tail` gate/arrival grading and a bounded lost-sight window |
| Iteration 10 | `freebuff/gauntlet-gameplay-systems` — the Ghost Project work zone is a corridor |
| Iteration 11 (R-QG-01/R-GD-01/R-GD-02/R-GD-03/R-GD-04) | `codex/provider-neutral-quality-gates` — provider-neutral harness repair, Pilot ledger mapping, alternate route and façade-row fixtures, classified project dependencies |
| No coordination files existed | No `AGENTS.md`, no `ai_coordination/`, no task queue on any branch; this file establishes the convention |

`freebuff/gauntlet-gameplay-systems` contains iteration 1 as its first commit, so it is the superset branch. `codex/godot-remote-gauntlet` is superseded but was left in place (no branch deletions).

## 1 December 2026 · R-QG-01 and R-GD-01 to R-GD-04 checkpoint

**Branch:** `codex/provider-neutral-quality-gates`, code checkpoint `df84e46` on top of `880280d` (local; not pushed or merged); the R-GD-04 code is `1d984da`, the R-GD-03 hardening is `9698170`, the refreshed project-check report is `e4ba2c3`, and this documentation follows it. **EastMain:** SD-01 base `b372419` on `codex/rva-gis-east-main-dressing` on top of `f67a765`; the retry follow-up `2eacd92`, the porch UI test `7c565b4`, the old-save retry refinement `fbcc76e` and the stage-predicate check `2392b97` are on `freebuff/rva-art-style-20261201`, which descends from `b372419` and also carries independent art-style commits `7c40252` and `8885456`. Neither EastMain branch was merged or pushed.

### R-QG-01 · harness validation and repair

- `python -m unittest discover -s tests -p test_quality_gate.py -v` — 12 tests, `OK`.
- First real `python tools/quality_gate.py` — exit 1: assets and fixtures passed, geo failed because `test_richmond_free_drive` imported the ambient Python without `numpy`.
- Defect and repair: geo now uses the existing GIS Python (`--gis-python` / `RVA_GIS_PYTHON`, auto-discovered from `.tools/rva-gis-python` or `outputs/facades/venv`). A missing GIS interpreter or dependency reports `blocked`; a skipped GIS module is never a pass. Failure still outranks blocked.
- R-QG-01 validation run at `880280d` (before the R-GD-03 fixture work): `python tools/quality_gate.py` — exit 2: fixtures passed (109 + 321 checks), assets passed for committed references only, geo blocked. The assets gate listed 17 expected absences (7 GIS cook outputs, 6 bake outputs and 4 other local-generated files); none of them was verified. The report is `outputs/quality-gates/run-w21g9xey/summary.json` (local; not committed). The same three-gate result was reproduced at `1d984da`; report `outputs/quality-gates/run-68j7ul75/summary.json` (local). The GIS Python has numpy 2.2.6, shapely 2.1.2 and pyproj 3.7.1; rasterio, laspy and scipy are absent, so the three building-height tests skip. No gate failed. Owner-machine GIS and performance evidence remain pending.

### R-GD-01 · Pilot ledger mapping

- Added `docs/Portable_Work_Order_Mapping.md` and `godot/gameplay_core/tests/fixtures/pilot_ledger_mapping.json`.
- `tests/run_systems.gd` now exercises saved choice, repeat interaction and relaunch with the real `RVAWorkOrder` and `RVACampaignState`. The Pilot v4 ConfigFile remains authoritative; the portable order is a projection. No playable adapter yet (R-GD-05).
- `run_cases.gd`: 109 checks, 0 failures. `run_systems.gd`: 291 checks, 0 failures. Both passed after the mapping checks were added.

### R-GD-02 · Alternate route fixture

- Added `tests/fixtures/route_alt.json`: a synthetic four-segment/two-junction route and a tail mission M92. It is authored test geometry, not an owner-machine Richmond GIS route.
- `run_systems.gd` `route_fixture_tests()` covers both junction commit windows, closed/reversed/bike-lane states, restore rejection, escort acquisition, both gates, arrival, repeat filing, restore, overspeed drop, lost-escort wait, missed gates and no-arrival parking.
- `run_cases.gd`: 109/0; `run_systems.gd`: 321/0. Owner-machine GIS integration remains pending.

### R-GD-03 · Façade row fixtures

- Added `tests/fixtures/facade_layout_row.json`: a synthetic three-frontage Church Hill row (9.0 + 12.4 + 7.2 m; grades 12.0 / 12.4 / 11.7 m) with one reviewed bay, one unknown bay and procedural bays. It is authored test geometry, not surveyed imagery or a Godot capture.
- `tools/facade_layout.py` now has `layout_row` / `validate_row` (shared party walls, cumulative offsets, explicit grade steps and row relief) and `opening_summary` (reviewed / inferred / unknown per bay, writing the evidence count back to each bay so one count is authoritative; unknown evidence cannot assert a count). `validate_layout` re-checks the claims, including bay-count agreement.
- `python -m unittest discover -s tests -p test_facade_layout.py -v`: 18 tests, 0 failures. Real-world street imagery and Godot screenshots remain local validation.

### R-GD-04 · Declared dependency classes

- `tools/godot_project_check.py` now classifies a missing reference as a GIS cook output, a bake output, another declared local output, or a missing checked-in asset. Only the last adds a problem; the CLI and report list each class separately.
- `tools/quality_gate.py` surfaces all four lists in the assets gate; the report note says expected absences are not defects.
- `python -m unittest discover -s tests -p test_godot_project_check.py -v`: 10 tests, 0 failures. The real tree reports 7 GIS, 6 bake and 4 other local absences, with no missing checked-in asset. The checked-in report refresh is a full regeneration, not only a schema change: station_trial moved from 3 to 57 files and 4 to 120 references as the branch advanced.

### SD-01 · Day One Pledge (EastMain)

- `day_one_pledge` is set atomically with `opening_start`, displayed once on camera, and listed in Ren's journal. It is distinct from `tour.pledge`. Existing v4 saves default the additive field to false without changing progress; a progressed v4 save is checked field-for-field, and Birdie's porch offers a retry for pre-Pledge saves.
- `verify_pilot_opening.gd` passed: 536.52 m ascent/approach, 42.89 m curb, 339.1 m return; `day_one_pledge=true`, `day_one_pledge_distinct=true`; journal, progressed-v4 preservation, the real porch retry UI (debrief first, retry shown, pledge recorded once, option removed afterwards), repeat refusal and save failure retry. `RVA_OPENING_RELOAD=1` passed with `restored_on_launch=true`.
- Checkpoint scope: `b372419` (codex branch) and `2eacd92` / `7c565b4` / `fbcc76e` / `2392b97` (art-style branch) are partial source deltas. The live EastMain tree still has 367 untracked paths, including `pilot_tour_rules.gd`, `pilot_session.gd`, `pilot_start.tscn` and `tools/verify_free_drive.gd`; the commits do not stand alone. The verifier ran against the full working tree. Generated `.uid` files remain untracked (60 untracked at this checkpoint; 7 are already tracked elsewhere).
- The weekly budget, alliances, tattoos, vehicles, day/night, Chesterico, Waiver Audit and fifth ending remain unimplemented and uncarded.

### Next

1. Review this branch and the separate EastMain SD-01 diff; do not auto-merge. The retry follow-up `2eacd92`, the porch UI test `7c565b4`, the old-save retry refinement `fbcc76e` and the stage-predicate check `2392b97` are on `freebuff/rva-art-style-20261201`; cherry-pick only after review.
2. Owner machine: install the existing GIS requirements if building-height evidence is required, then run `--profile local --record-baseline` on the unchanged verified build. Review the candidate before promoting it. The GIS Python is 3.10.16; the pinned scipy may require 3.11+, so prepare a matching GIS environment before installing.
3. R-GD-05: wire one reviewed portable work-order adapter into the playable scene; the owner-machine replay must verify migration, both first-porch choices, restore and movement. R-GD-06 and R-GD-07 remain owner-machine.

## Iteration 3

### Review cuts — removed rather than grown

| Removed | Why |
| --- | --- |
| `data/content/wrva_unhinged.json`, `tools/content_check.py`, `tests/test_content_check.py`, `reports/content_check.json` | Invented broadcast copy with no consumer, behind a validator almost as large as the pack. Nothing in the slice reads it. |
| `RVAWorkOrder.objective_completed` signal, `_met_objectives`, `objective_ids()`, order-level `work_order_filed` | Duplicated the ledger's filing event and cached state the objective check can derive. |
| `RVASliceDirector.job_filed` signal | Redundant with `current_mission_id()` changing; nothing consumed it. |
| Duplicate `depends_on` loop in `can_begin` and `_ready` | `RVAWorkOrder.begin` is the single authority; the director checked the same thing twice. |
| `RVARoadState.segment_state_changed` signal | No consumer; `state()` and `history()` cover it. |
| Road-state `history` in `snapshot()`/`restore()` | Session diagnostics were being persisted as save data. |
| `facade_layout.make_report()` + its test + `reports/facade_layout.json` | Demo sampler; the CLI already prints/writes one plan. |
| Two auto-correct `while` loops in `fit_bays` | They reshaped plans to satisfy a band the bay rule cannot violate for real widths. End bays outside the band are now reported (`end_bay_out_of_band`), never faked. |
| `notes` array in `tools/godot_project_check.py` | Existed only to excuse this repository's own headless project; a scene-less logic project is now simply valid. |

### Added — `deliver` verb driver (Hill Climb, M13)

`core/rva_work_order.gd` now carries a second driver ported from `ChurchHillJobProgress.h` and `tests/church_hill_jobs_test.cpp`:

- `load_cargo()` (`OFFERED → LOADED`), `select_method()` at the signed route gate (`LOADED → WORKING`, fixes the route grade), `advance_delivery(along, lateral, speed, dt)` for slip/warning, `secure_load()` at the pull-off, `deliver_cargo()` at the drop-off.
- Slip: `(max(|grade| − 0.065, 0)) · min(speed, 26) · 0.72 · min(dt, 0.25)`, clamped `[0, 1]`; reaching 1 forces a stop. The final warning forces a stop too.
- Kind route = 5.7% (below the threshold, never slips), Hard route = 16.5% (slips unless driven slowly), matching the playtest document.
- `missions/M13_hill_climb.json`: landmarks from the local graybox zones (0 / 24.5 / 31.4 / 39.9 m), `depends_on: ["M01"]`, `outcomes: null`. Zone radii are provisional.
- `missions/slice_church_hill.json` is now `["M01", "M13"]`, so the director has two real jobs with different verbs.

### Added — `swap` verb driver (Survey Stakes, M04)

`core/rva_work_order.gd` carries a third driver, ported from `SurveyStakesProgress` and `tests/church_hill_jobs_test.cpp`:

- `select_method()` is the briefing: `OFFERED → WORKING` at the Review Board (Kind) or Mortar Circle (Hard) sign. Hard arms `hard_time_limit_s` (40 s, the graybox default); Kind has no countdown.
- `mark_site(site_id, along, lateral, speed)` marks an authored stoop on foot. A moving vehicle (above `interact_speed_mps`, 1.0 m/s) is refused, as is an unknown, repeated or out-of-range stoop. Both stoops complete the order, in either order.
- `tick_swap(delta_s)` expires at zero and resets the attempt to its briefing, clearing the marks, the method and the countdown — the C++ `*this = SurveyStakesProgress()`.
- `delivery_diverted()` is the authored Hard consequence: only a completed Hard attempt shuts the loading approach.
- `missions/M04_survey_stakes.json`: two stoops at the graybox distances (10.5 m, 19.8 m), `depends_on: ["M01", "M13"]`, `outcomes: null`. The block work zone and stoop radii are provisional.
- `missions/slice_church_hill.json` is now the playtest order `M01 → M13 → M04`, which ends the slice.

Contract: `swap` objectives are `mark_site` with the authored `site` id, exactly one per configured site. The Python contract checks unique positive-radius sites, a walking interaction speed, and `hard_time_limit_s` inside the graybox clamp of 5–300 s; `RVAMissionCatalog` carries the same essentials at runtime.

### Added — `patch` verb driver (Cold Patch, M02)

There is no engine-side patch implementation, so this driver is authored from the M02 beat rather than ported, using the vocabulary the other three already define:

- `select_method()` accepts the order (`OFFERED → WORKING`). Cold Patch offers only Kind — the honest-work baseline — so no invented alternates ship.
- `fill_pothole(hole_id, along, lateral, speed)` fills one authored pothole from a stopped truck, reusing the shared 0.8 m/s stop threshold (`ChurchHillJobProgress::IsStopped`). Unknown, repeated or out-of-range fills are refused.
- `reopen_approach(along, lateral, speed)` is the beat's second stage: it requires every pothole filled and a stop inside the approach zone, and it is what completes the order.
- `missions/M02_cold_patch.json`: two potholes and the approach on the East Main corridor Night Shift already uses, `depends_on: ["M01"]`, `outcomes: null`. Distances are authored — there is no local patch graybox to match.
- `missions/slice_church_hill.json` is now `M01 → M13 → M04 → M02`. Cold Patch needs only Night Shift, so it follows the practiced three without falsifying its prerequisites.

Contract: `patch` objectives are one `fill_pothole` per configured hole plus exactly one `reopen_approach`; site/hole ids must be unique with positive radii, and `stop_speed_mps` must be a small positive speed. The runtime guard checks the same essentials.

Obvious integration consequence: **the practice rig has no patch graybox**, so a scene built from it stops after Survey Stakes until one is placed. The slice data is ready; the set piece is not.

### Added — `tow` verb driver (Overtime, M06)

No engine-side tow implementation exists, so this driver is authored from the M06 beat ("Tow the truck through the narrow gate and get a signed return receipt"):

- `select_method()` accepts the order (`OFFERED → WORKING`). Overtime offers only Kind, matching the single route the beat describes.
- `attach_tow(target_id, along, lateral, speed)` hooks the authored stranded truck from a stop inside its hitch zone, refusing a moving vehicle, an unknown target, an out-of-range pose or a second hitch on the same run.
- `advance_tow(along, lateral, speed)` passes the narrow gate when the pair reaches it inside the opening; meeting a gatepost outside `gate.half_width_m`, or exceeding `max_tow_speed_mps`, pops the hitch and increments `tow_failures`.
- `sign_receipt(along, lateral, speed)` is the beat's last stage: gate already passed, tow still attached, stopped inside the yard office zone. It completes the order.
- `missions/M06_overtime.json`: truck at 9 m, a 2.4 m gate at 20 m, receipt zone at 30 m, `depends_on: ["M02"]` (the unauthored M05 is skipped), `outcomes: null`. Distances are authored — there is no local tow graybox to match.
- `missions/slice_church_hill.json` is now `M01 → M13 → M04 → M02 → M06`.

Contract: `tow` objectives are exactly one `hitch` naming the configured target, one `tow_through_gate` and one `sign_receipt`; landmarks must ascend spawn < target < gate < receipt, hitch/gate/receipt geometry must be positive, and the tow cap must exceed the stop speed. Restore rejects a gate or receipt flag without the stage before it.

Obvious integration consequence: **the practice rig also has no yard-gate graybox**, so a scene built from it still stops after Survey Stakes.

### Added — `block` verb driver (Bridge Count, M17)

M17 is the one beat whose road-state rules are the verb: the design lists `line_striper` and `bridge_closure`, and the story entry says the crossing is closed and rerouted "through Line-Striper segment states". So this driver composes the existing `RVARoadState` instead of writing a second set of rules:

- `set_block(road, segment_id, along, lateral, speed)` arms the chosen method's authored state from a stop at that approach; the road graph keeps its one-stroke rule.
- `commit_block(road, junction_id, along, lateral, speed)` applies at the authored decision junction and records which authored segments became authoritative. A junction that applies none of them is refused.
- Kind closes the east approach and reverses the west one (the span still carries cars); Hard closes both (both groups take the thin alternate). Both methods share one objective set because only `set_block` reads the per-method `states` table.
- `missions/M17_bridge_count.json`: approaches at 10 m and 16 m, split at 22 m, `depends_on: ["M06"]` (M07–M16 are unauthored), `outcomes: null`.
- `missions/slice_bridge_count.json` is a separate one-job production slice (`["M17"]`) because the river crossing is not on the Church Hill block; the five-job Church Hill slice is unchanged.

Contract: `block` objectives are one `block_segment` per configured segment plus exactly one `commit_junction` naming the configured junction. Segment ids must be unique with positive radii, each segment's `states` must name exactly the offered methods with values from the four road states, and every approach must sit before its junction.

Obvious integration consequence: **no bridge graybox exists**, and the scene must put both segments downstream of `j_bridge_split` in its road graph or the commit is refused.

### Added — `tail` verb driver (Ghost Project, M15)

M15 has no authored verb definition beyond the seven-verb list, so the beat supplies the rules: Mara escorts a load of site materials to a Manchester trailer, and the funded alignment changes as she reaches each gate. That is a follow-at-distance job with observation checkpoints, which none of the other six verbs covers:

- `select_method()` accepts the order (`OFFERED → WORKING`). Ghost Project offers only Kind; the beat gives one escort route.
- `acquire_tail(target_id, along, lateral, speed)` picks the load up from a stop inside the authored following band (`min_gap_m`–`max_gap_m`) and lane, refusing a moving truck, an unknown load, a crowded pose or a doubled pickup.
- `advance_tail(along, lateral, speed, dt)` moves the load on its own beat (`convoy_speed_mps`), clears each observation gate it passes, and drops the escort when the truck crowds the load, falls out of sight or exceeds `max_tail_speed_mps`. A dropped load waits where it was lost, so the truck catches back up and reacquires from the band — the same reattach shape as the tow hook.
- Arrival at `destination.along_m` sets the destination objective and completes the order.
- `missions/M15_ghost_project.json`: load at 12 m, gates at 42 m and 78 m, trailer at 96 m, `depends_on: ["M13"]` (M07–M12 and M14 are unauthored), `outcomes: null`.
- `missions/slice_ghost_project.json` is a separate one-job production slice (`["M15"]`), like Bridge Count, because the escort leaves the Church Hill block; the five-job Church Hill slice is unchanged.

Contract: objectives are exactly one `acquire_tail` naming the configured load, one `tail_gate` per configured gate, and exactly one `tail_destination`. The audit and runtime guard reject a missing or stray stage, gates that do not ascend after the load, a destination before the last gate, a gap band or lane that is not positive, and a speed cap at or below the escort speed. Restore rejects a held tail, an observed gate or an arrival without the pickup, and an arrival short of a gate.

Obvious integration consequence: **no escort route or Manchester graybox exists**, so the band, gates and trailer distances are authored against the practice rig, not played.

### Fixed — `tail` escort grading and the waiting load (iteration 9)

- **Gates are graded on the crossing.** `advance_tail` moves the load, then tests the gap and speed cap on that same sample; a gate clears only if the escort was in the band as the load passed it. A crossing out of band records the gate in `gates_missed`, and a missed gate never clears.
- **Arrival needs the escort.** `destination_reached` sets only on an in-band sample. A load that reaches the trailer alone parks there without completing; catching back up at the trailer counts as arrival, but missed gates keep the order open.
- **The wait is bounded.** `lost_wait_s` (M15: 6 s) replaces the old unbounded wait. The load holds through the window, then resumes at `convoy_speed_mps` unescorted, so losing sight can cost gates and leave the order unfinishable until it is abandoned or restarted.
- **Saves.** `to_dict`/`restore` carry `gates_missed` and `tail_wait_left_s`; restore rejects an unknown or duplicate missed gate, a missed gate ahead of the load and a wait beyond the authored window, and accepts an arrival save whose gates are each observed or missed.
- **Guards.** Both `_tail_problems` and `tools/mission_contract.py` reject a missing or non-positive `lost_wait_s`.
- **Tests.** 259 systems checks and 64 mission-contract tests pass; the new headless checks cover a gate crossed out of band, the bounded wait and unescorted resume, an unescorted load parking at the trailer, a missed gate keeping the order open, and arrival out of band not completing.

### Changed — the Ghost Project work zone is a corridor (iteration 10)

- `zone` accepts `shape: "corridor"` with `from_along_m`, `to_along_m`, `center_lateral_m`, `half_width_m` and `degraded_half_width_m`; a missing `shape` stays `circle`, so every other mission keeps its centre/radius fields.
- M15's 50 m circle, which covered the whole 96 m escort without bounding it, becomes a 0–96 m corridor with a 5 m half width, 2.5 m at Strain 3.
- `zone_check` branches on shape and `effective_half_width` interpolates the corridor width with Strain. `effective_radius` now reads circle fields with `get`, so a corridor mission returns 0 instead of throwing.
- The runtime catalog and `tools/mission_contract.py` both validate corridor bounds and widths and reject an unknown shape; systems and contract tests cover the boundaries and Strain narrowing.

### Contract and guards generalised per verb

- `tools/mission_contract.py`: per-verb objective kinds and configuration checks. Stripe keeps the span/stroke/trial-drift audit; delivery checks ascending landmarks, positive radii, stop/max speeds, `route_grades` covering exactly the offered methods, and that the threshold sits between the gentlest and steepest route so Kind cannot slip while Hard can. Trial-drift comparison runs only for stripe missions.
- `core/rva_mission_catalog.gd`: the runtime guard was stripe-only; it now validates objectives and configuration per verb, so an invalid delivery mission fails loudly instead of loading.

## Files changed across iterations 3–10

```
godot/gameplay_core/core/rva_work_order.gd             deliver, swap, patch, tow and block drivers; review cuts
godot/gameplay_core/core/rva_slice_director.gd         dropped job_filed and the duplicated dependency check
godot/gameplay_core/core/rva_road_state.gd             dropped signal and persisted history
godot/gameplay_core/core/rva_mission_catalog.gd        per-verb runtime validation
godot/gameplay_core/missions/M13_hill_climb.json       new — deliver mission
godot/gameplay_core/missions/M02_cold_patch.json      new — patch mission
godot/gameplay_core/missions/M04_survey_stakes.json    new — swap mission
godot/gameplay_core/missions/M06_overtime.json         new — tow mission
godot/gameplay_core/missions/M17_bridge_count.json     new — block mission
godot/gameplay_core/missions/M15_ghost_project.json     new — tail mission
godot/gameplay_core/missions/slice_bridge_count.json   new — one-job Bridge Count slice
godot/gameplay_core/missions/slice_ghost_project.json   new — one-job Ghost Project slice
godot/gameplay_core/missions/slice_church_hill.json    five jobs (M01 → M13 → M04 → M02 → M06)
godot/gameplay_core/tests/run_systems.gd               delivery, tow, block, tail, slices, trimmed road save
godot/gameplay_core/tests/run_cases.gd                 advance() → advance_stripe()
tools/mission_contract.py                              per-verb contract and guards
tools/godot_project_check.py                           dropped the notes field
tools/plan_pilot_station.py                             guards its optional GIS import so discovery loads
tools/facade_layout.py                                 warnings instead of auto-correction; make_report removed
tests/test_mission_contract.py                         per-verb contract tests
tests/test_facade_layout.py                            out-of-band warning test
data/content/wrva_unhinged.json, tools/content_check.py, tests/test_content_check.py,
reports/content_check.json, reports/facade_layout.json  deleted
docs/Remote_Gauntlet_Modules.md, README.md, DEV_STATE.md, this file  updated
```

`tests/test_godot_work_order.py` is unchanged and still runs both engine suites.

## Verification — actual results

**VERIFIED REMOTELY**

| Check | Result |
| --- | --- |
| `godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd` | exit 0 — **109 checks, 0 failures** |
| `godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd` | exit 0 — **321 checks, 0 failures** (57 → 87 → 112 → 134 → 142 → 174 → 209 → 247 → 291 → 321) |
| `python tools/mission_contract.py` | PASS — 7 missions, corridor agreement, 10 cases |
| `python tools/godot_project_check.py` | PASS — 2 projects, 64 files, 138 references; 7 GIS, 6 bake and 4 other local absences, 0 missing checked-in assets |
| `python tools/facade_layout.py --width 9.0` | PASS — 3 bays, 9.0 m, 0 warnings |
| `python -m unittest test_mission_contract` | 62 tests OK (17 → 24 → 31 → 38 → 44 → 52 → 62) |
| `python -m unittest discover -s tests -p test_facade_layout.py -v` | 18 tests OK (14 before R-GD-03) |
| `python -m unittest discover -s tests -p test_godot_project_check.py -v` | 10 tests OK (9 before R-GD-04) |
| `python -m unittest discover -s tests -p 'test_*.py'` (with `GODOT` set) | Blocked in this checkout — ambient Python 3.14: 187 tests, 15 errors (no numpy), 31 skipped, exit 1; GIS Python 3.10: 227 tests, 6 errors (no scipy), 24 skipped, exit 1. The specific suites above are green. |

**Full-suite correction (1 December 2026):** the earlier 142-test/25-skipped row came from a different environment and is not reproducible here. The measured results in the row above replace it; the full discovery is blocked by the missing optional dependencies, not claimed as a pass.

The long-standing `tests/test_pilot_station.py` import error is fixed. `tools/plan_pilot_station.py` imported `scale`, `shape` and `shapely` from `build_pilot_mesh_preview.py`, where they exist only inside that module's optional-GIS `try` block — so importing the planner failed on any machine without shapely, and test discovery reported an error before any test ran. The planner now guards its own GIS import like `pilot_contract` and `pilot_building_heights`, blocks with exit 3 and `BLOCKED: Install requirements-gis.txt` at run time, and its test (which only needs `affine_around`) runs everywhere. The optional GIS extras are still not installed in this worktree; nothing GIS-derived was run.

**REQUIRES LOCAL VERIFICATION**

- Wiring `RVASliceDirector` + `RVAWorkOrder` into the actual trial scene (`godot/station_trial/`). Needs the exported `shockoe.glb` and `route.json`.
- Hill Climb geometry: the 24.5 / 31.4 / 39.9 m landmarks come from the local graybox, not the authored climb; zone radii are provisional. The authored block replaces all of it.
- Feeding the real pilot street graph into `RVARoadState` and having traffic AI read `state()`.
- Consuming façade plans in Blender and checking the result against reference imagery — the district rule numbers are provisional.
- Any performance claim, driving feel, slip feel or frame pacing. None exists here.
- Godot 4.7.2 was used; 4.6 or earlier may differ (no version-gated API is used, but unproven).

**BLOCKED BY MISSING LOCAL RESOURCES**

- No LiDAR/DEM, OSM capture, façade textures, Blender project or Godot import cache. Every GIS-facing test therefore uses synthetic fixtures.
- No `.uproject`/Unreal editor, so the C++ plugin remains unbuilt (historical, out of scope now).
- No playable Richmond environment: nothing here was rendered or driven.

## Assumptions about unavailable files

- `godot/station_trial/assets/*` are expected to be generated locally and are gitignored; the checker classifies the missing references as GIS, bake or other local-only absences, and only a missing checked-in asset is a defect.
- Campaign districts differ from the modelled block for M01 (campaign says Church Hill, the block is East Main/Shockoe Bottom). Recorded in the mission file; Strain keys to the simulated district. M13 keys to Church Hill, as its campaign leg ends there.
- Per-mission outcome values are unauthored, so all missions keep `outcomes: null` and the case file supplies clearly labelled illustrative numbers.

## Potential conflicts with newer local development

- Another agent may already have a director, road-state or facade implementation in an unmerged branch (`codex/church-hill-slice-jobs` has Unreal-side equivalents). Prefer these modules only where the Godot side has none.
- The C++ `HillClimbProgress` remains the authority for delivery tuning. If it changes locally, update `verb_config` in `M13_hill_climb.json` and the expected values in `run_systems.gd`.
- `ai_coordination/` is new; if a local agent already uses another path, move this file rather than duplicating conventions.
- `data/facades/district_rules.json` numbers may be superseded by local survey tuning — treat as defaults, not truth.

## Integration instructions

1. `git fetch origin freebuff/gauntlet-gameplay-systems` and review the diff; nothing in `godot/station_trial/` or `Plugins/` changed.
2. Copy `godot/gameplay_core/core/*.gd` into the local Godot project (or add the folder as an autoload source). No addons or plugins required.
3. Load `missions/slice_church_hill.json` with `RVAMissionCatalog.load_missions()`, `configure()` the director, then route input through `director.begin_current()` and the verb for the current job: `order.advance_stripe()` for stripe, `order.load_cargo()` + `order.select_method()` + `order.advance_delivery()` + `order.secure_load()` + `order.deliver_cargo()` for delivery, `order.select_method()` + `order.mark_site()` + `order.tick_swap()` for swap, `order.select_method()` + `order.fill_pothole()` + `order.reopen_approach()` for patch, and `order.select_method()` + `order.acquire_tail()` + `order.advance_tail()` for tail. Finish with `order.file()` / `director.note_filed()`.
4. Add further slice jobs once their verb drivers exist; the director needs no code change for that.
5. Run the shell commands at the top of `docs/Remote_Gauntlet_Modules.md` after integrating.

## Remaining deficiencies

- Every v2 verb has a driver, but none has been played: `stripe` is the only verb whose numbers came from the shipped trial, and `tail`'s escort band has no local set piece at all.
- Cold Patch is data and logic only: no graybox, no authored pothole geometry, no local playtest.
- No session-save envelope combining ledger + order + director + road state; each has its own validated `to_dict()`/`restore()`.
- Delivery slip is ported but unplayed: the numbers are right, the feel is not tested.
- Road-state changes are not yet published to any traffic or navigation consumer.
- Façade plans do not generate geometry, materials or LODs.

## Exact recommended next action

On a machine with the exported trial assets, wire `RVASliceDirector` and `RVAWorkOrder` into `godot/station_trial/station_trial.gd` for M01 only, replacing the hard-coded `ROAD_START`/`ROAD_FINISH`/`STRIPE_LANE` constants with the mission definition, then run the trial's own `verify_trial.gd` plus both headless suites to confirm the shipped behaviour is unchanged. Then drive the five-job slice end to end on the authored Church Hill block — that is the first real test of the delivery, survey, patch and tow parameters. Cold Patch and Overtime need grayboxes placed on that block first. The Bridge Count slice needs a bridge block with its own road graph before it can run, and the Ghost Project slice needs an authored escort route to the Manchester trailer.
