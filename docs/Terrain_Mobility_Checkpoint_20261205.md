# Terrain & mobility checkpoint — 2026-12-05

Branch: `codex/terrain-road-driving-20261205` (off `2392b97`). $0, offline, no new
dependencies, no quality-gate thresholds changed, no test weakened. Pre-existing
uncommitted work in the tree is preserved; only my two files are committed.

Godot 4.7.2 (`Godot_v4.7.2-stable_win64_console.exe`), `--headless --fixed-fps 60`,
production `res://assets/rva_gis/pilot/richmond_free_drive.tscn`, offline local
assets. Python: `outputs/facades/venv`.

## Latest unfinished work found (claim → baseline)

Reviewed `AGENTS.md`, `DEV_STATE.md`, `docs/Richmond_Open_World_First.md`
(target world map / priorities), `docs/RVA_PILOT_STORY.md` (story bible; The
Pilot, Gladys, Church Hill/Shockoe scope), `docs/Church_Hill_Sol_Next_100.md`,
`docs/Church_Hill_Followups.md`, `docs/Church_Hill_Alignment_Pass.md`,
`docs/HANDOFF_OPENCODE.md`, `docs/Pilot_Data_Contract.md`,
`docs/Pilot_Terrain_Preview.md`, `docs/Quality_Gates.md`,
`data/development_tasks.json`, `data/richmond_gauntlet.json`, recent git log.

Concrete **known-open** item carried forward in `docs/HANDOFF_OPENCODE.md`
("known issue ... not fixed here ... reassess per Gauntlet", two attempts made):

> `godot/station_trial/tools/verify_church_hill_mobility.gd` (S2-661/663)
> deterministically `FAIL: westbound_curb failed post-reentry drive control
> recovery: 1.72297263145447` (requires `driven_m >= 3.0`); NOT claimed.

Separately, full `quality_gate.py` gameplay `check` cannot reach `godot-import`
on this machine (Blender not installed; no network) — environment, not a code
regression; targeted `--suite` suites run cleanly.

## Claim

Fix the confirmed **drive-control-recovery** defect on Gladys after
vehicle exit/re-entry without touching terrain, road, collision, parking,
steering, save, or art systems (smallest reversible change).

## Baseline (reproduced before editing)

- `verify_church_hill_mobility.gd`: `FAIL ... driven 1.72358882427216`
  (baseline value `1.72297263145447` in handoff; both < 3.0), no `hit_wall`,
  no lost `road_supports`, `speed` ramps to ~3.67.
- Diagnosis (temporary `RVA_DEBUG_DRIVE` instrumentation, then reverted):
  speed restores from 0 cleanly at `ACCELERATION=4.0 m/s^2`; per-tick travel is
  fine; **max horizontal distance in 55 ticks (~0.917 s) from rest is ~1.72 m
  < required 3.0 m**. Nothing blocks; acceleration is insufficient.
- `verify_free_drive.gd` baseline **PASS** (3776 road probes, 4-wheel support,
  tile seams incl. `ROAD_SEAM_PROBES`, Franklin bridge both ways, interior
  turns, obstacle stop + reverse, reset, ~1069 m loop).
- `verify_vehicle_interaction.gd` baseline **PASS** (parking, re-entry, reset).
- `verify_north21_mobility.gd` baseline **PASS**; full pytest baseline
  `196 passed, 21 skipped` + pre-existing `test_geographic_assets_are_unchanged`.

## Implement (committed `283b408`)

`godot/station_trial/free_drive.gd` only (no rewrite; no unrelated changes):

- `const ACCELERATION := 8.0` replaces inline `4.0 * gas * delta` →
  `move_toward(speed, TOP_SPEED, ACCELERATION * gas * delta)`. With `a=8`, `t=
  55/60`, `d=½·a·t² ≈ 3.35 m ≥ 3.0`, still `TOP_SPEED=14`. Mission: improve
  Gladys acceleration.
- `const BRAKING := 18.0` replaces inline `10.0 * brake * delta`. Mission:
  improve braking. Found by **challenge**: accel=8 alone broke
  `verify_vehicle_interaction.gd` parking (speed 4.2 after scheduled braking;
  `junction_distance 3.44`, speed not < 0.1). Braking now `≥ acceleration`;
  reverse-spool `0.0 if speed > 0.15 else -5.0` unchanged. Steering, suspension
  (`floor_snap_length`, `floor_max_angle`, gravity), road `road_supports`,
  collision, `hit_wall`, `seat_driver`, door/reset logic **unchanged**.

## Regression test (committed)

`tests/test_vehicle_drive_recovery.py` (4 tests, unittest, no engine needed):
asserts shipped `ACCELERATION`/`BRAKING`/`TOP_SPEED` satisfy `3.0 m / 55-tick`
recovery kinematics from rest, `braking ≥ acceleration`, stop inside parking
window (45+46 ticks at TOP_SPEED), reverse target unchanged, `move_toward(...,
ACCELERATION * gas * delta)`, TOP_SPEED cap, original `4.0` cannot silently
return. **Fails at accel=4.0 baseline.**

Real-engine regressions are existing production verifiers run by the harness:
`verify_church_hill_mobility.gd`, `verify_north21_mobility.gd`,
`verify_vehicle_interaction.gd`, `verify_free_drive.gd`, `verify_pilot_opening`
(+`night-shift`). No existing test/threshold modified.

## Validate (actual Godot + production scripts; retest after repair)

- `verify_church_hill_mobility.gd` **PASS**; westbound `post_reentry_driven_m=
  3.43`, eastbound `3.4`; 4-wheel support; safe parking; obstructed-door
  fallback; slope rise ~0.13 m; `walk_to_porch`/`walk_return` reached.
- `verify_north21_mobility.gd` **PASS** (drive recovery ~3.38 / 3.45 m).
- `verify_vehicle_interaction.gd` **PASS** after braking pairing (parking
  within 3.39 m, re-entry, reset, no duplicate avatar/camera).
- `verify_free_drive.gd` **PASS** unchanged behavior.
- `richmond_development.py playtest --suite drive --suite walk` **PASS**.
- `quality_gate.py --profile local --gate gameplay --suite walk` **PASS**
  (incl. `church-mobility`); `--gate fixtures --gate assets` **PASS**;
  `--gate geo` **PASS** (`test_pilot_building_heights` blocked-skipped GIS).
- `playtest --suite night-shift` **PASS**.
- `python -m pytest tests` **200 passed, 21 skipped**; only pre-existing
  `test_facade_pipeline.py::test_geographic_assets_are_unchanged` fails.
- `python tools/quality_gate.py --gate gameplay` (full `check`, no suite):
  **blocked at `godot-import`: `ERROR: Blender path is invalid or not set`**
  (Blender not installed; no network per Quality_Gates). Not a regression.
  `--check-only` parse still applies; use `--profile local` + `--suite`.

## Challenge / repair notes

1. accel=8 alone → `verify_vehicle_interaction` parking failure; repaired by
   `BRAKING=18`. Re-tested `verify_free_drive` reverse-clear + obstacle.
2. `verify_church_hill_mobility` `westbound_curb.walk_to_porch.stuck=true` /
   `direct_snag=true`: direct porch line snags around parked truck; **existing
   walk-around-cab fallback reaches porch; test passes; recorded**. Not fixed
   (out of scope; not a quality-gate failure). Related-mobility follow-up.
3. `walk_return.off_floor_ticks>0` briefly on curb; `max_tick_dy ~0.05`; no
   stuck; `four_wheel_support` true. Terrain/seam checks unchanged.
4. Pre-existing `test_geographic_assets_are_unchanged`: `area.json` (Nov 26)
   records sha `8aeb25fd…` for `data/richmond_free_drive.json`; current
   untracked file sha `d76f58c1…`; unrelated to this change; not re-baselined.
5. Sprint terrain `S1-01` (DEM+LAZ registration gate) **FAILED**, `S1-10`
   **BLOCKED**, `S0-11` **BLOCKED** in `DEV_STATE.md` history; require
   owner-provided GIS inputs (`inputs/terrain-*`, reference DEM, Blender,
   projection grids). No fabricated local driving evidence; authentic Richmond
   GIS terrain/road data unchanged. No synthetic-terrain replacement.

## Terrain / road / connectivity status (pending work scan)

No new pending terrain/road defect was confirmed beyond the above. Existing
green checks cover the requested terrain/road areas on the real playable area:
terrain elevation & slopes (hill probes, `floor_max_angle=42`, sloped curb
cases, North-21st frontage rise), tile seams (`ROAD_SEAM_PROBES`, `road_height`
seam probes, 3776 road probes, synthetic `test_terrain_first_pair` seam
ordering, shared-edge 505 samples in `Pilot_Data_Contract`), intersections
(network junction tests, interior-turn drives Shockoe↔Church Hill, Franklin/
North-18th/Grace/Main/Cary/23rd/24th/Broad), road grading & no floating/buried
(`road_supports` 4-wheel, `road_height`, boundary hold), bridge/ramp/overpass
connections (Franklin crossing both ways; `bridge`/`layer`/`tunnel` excluded
from drivable network; `verify_main_join` 20th/Main mesh join; `verify_free_drive`
`RVA_VERIFY_MAIN_JOIN`), surface continuity. Connected Shockoe→North 21st→
Church Hill route (Richmond_Open_World_First priority 1) passes grouped drive/
walk. Story-bible geography and playable scope preserved.

S1-01 terrain DEM/LAZ registration and S1-10/S0-11 station smoke remain the
only listed pending terrain items and are **blocked on external GIS assets**,
not on code. Owner-machine verification for those, unchanged:
`python tools/run_task.py S1-01 -- python tools/terrain_first_pair.py
--reference-dem inputs/terrain-reference/USGS_1M_18_x28y416_VA_SouthamptonHenricoWMBG_2019_B19.tif`
(needs `requirements-gis`, `inputs/terrain-first-pair/`, `inputs/projection-grids/`).

## Integration instructions

1. `git checkout codex/terrain-road-driving-20261205`. No merge performed.
2. `outputs/facades/venv/Scripts/python.exe -m pytest tests -q -p no:cacheprovider`
   (expect `200 passed, 21 skipped`, pre-existing `test_geographic_assets_are_unchanged`).
3. `python tools/quality_gate.py --profile local --gate gameplay --suite walk
   --godot <Godot_v4.7.2-stable_win64_console.exe>` (PASS); `--gate fixtures
   --gate geo --gate assets`; full `gameplay` needs Blender on PATH.
4. `python tools/richmond_development.py playtest --godot <godot>
   --suite drive --suite walk --suite night-shift`.
5. Direct engine checks (no thresholds changed):
   `<godot> --headless --path godot/station_trial --fixed-fps 60 --script
   res://tools/verify_church_hill_mobility.gd` (PASS `driven_m>=3.0`).
6. `python -m unittest tests.test_vehicle_drive_recovery -v`.
7. No terrain/road data, GIS caches, scenes, saves, art, or gates touched;
   revert `godot/station_trial/free_drive.gd` accel/brake constants to revert.

## Scope honesty

This is a **driving dynamics** fix, not new terrain. Terrain/road pending work
is either already verified (cited above) or blocked on external GIS/Blender
assets. `direct_snag` fallback, the pre-existing `area.json` hash drift, and
`godot-import`-needs-Blender are recorded, not hidden. No automatic merge; no
weakened gates.
