# Freebuff handoff

**Agent:** Freebuff (Buffo / Codebuff agent harness), cloud worktree without laptop access.
**Godot available remotely:** 4.7.2 stable, downloaded to `/tmp` (not committed). Set `GODOT=/path/to/godot` to enable engine tests.

## Checkpoints

| Item | Value |
| --- | --- |
| GitHub starting checkpoint | `codex/godot-station-trial` @ `f6829d9` (most advanced branch; `main` is `1c2e448`) |
| Branch for iteration 1 | `codex/godot-remote-gauntlet` @ `edf755e` — work-order core |
| Branch for iteration 2 (this work) | `freebuff/gauntlet-gameplay-systems` — branched from `edf755e` |
| No coordination files existed | No `AGENTS.md`, no `ai_coordination/`, no task queue on any branch; this file establishes the convention |

`freebuff/gauntlet-gameplay-systems` contains iteration 1 as its first commit, so it is the superset branch. `codex/godot-remote-gauntlet` is superseded but was left in place (no branch deletions).

## Completed this iteration

### 1. Mission sequencing — `godot/gameplay_core/core/rva_slice_director.gd`
Job order, prerequisites, current-job gating, filing-driven advancement, in-session retry that never re-earns a reward, save/restore that rejects a filing missing from the ledger. Production slice `missions/slice_church_hill.json`; two synthetic fixture jobs prove multi-job sequencing.

### 2. Authored road states — `godot/gameplay_core/core/rva_road_state.gd`
Line-Striper segment states `normal`/`bike_lane`/`closed`/`reversed`, one segment per stroke, deferred application at the downstream junction, access by mode, audit history, validating save/restore.

### 3. Static project verification — `tools/godot_project_check.py`
Resolves `project.godot`, `.tscn`/`.tres` `ext_resource` paths and every `res://` literal in `.gd` files. Separates a real broken reference (fails) from a gitignored local export (warning). Report at `reports/godot_project_check.json`.

### 4. Façade bay fitting — `tools/facade_layout.py` + `data/facades/district_rules.json`
Integer bay counts, interior bays at district target width, remainder only in end bays, party-wall window suppression, corner chamfer per district, deterministic seed from district + building ID + rule version, provenance record.

### 5. Content pack + validator — `data/content/wrva_unhinged.json` + `tools/content_check.py`
Six fictional radio segments and eight barks tied to existing factions and districts, status `proposal_for_review`, validated against the campaign catalog.

Plus: `RVACampaignState` outcome fields now default to zero like `FCivicWorkOrderOutcome`; `RVAWorkOrder.abandon()` no longer refuses a filed order so a director can reuse the instance (the ledger keeps the filing).

## Files changed

```
godot/gameplay_core/core/rva_slice_director.gd        new
godot/gameplay_core/core/rva_road_state.gd            new
godot/gameplay_core/core/rva_campaign_state.gd        outcome defaults to zero
godot/gameplay_core/core/rva_work_order.gd            abandon() allows a filed order
godot/gameplay_core/missions/slice_church_hill.json   new
godot/gameplay_core/tests/run_systems.gd              new
godot/gameplay_core/tests/fixtures/*.json             new (synthetic, never shipped)
tools/godot_project_check.py                          new
tools/facade_layout.py                                new
tools/content_check.py                                new
data/facades/district_rules.json                      new (provisional numbers)
data/content/wrva_unhinged.json                        new (proposal)
tests/test_godot_project_check.py                     new
tests/test_facade_layout.py                           new
tests/test_content_check.py                           new
tests/test_godot_work_order.py                        now runs both engine suites
docs/Remote_Gauntlet_Modules.md                       new
reports/godot_project_check.json, reports/content_check.json, reports/facade_layout.json  generated evidence
```

## Verification — actual results

**VERIFIED REMOTELY**

| Check | Result |
| --- | --- |
| `godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd` | exit 0 — **109 checks, 0 failures** |
| `godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd` | exit 0 — **57 checks, 0 failures** |
| `python tools/mission_contract.py` | PASS — 1 mission, corridor agreement, 10 cases |
| `python tools/godot_project_check.py` | PASS — 2 projects, 17 references; only the two expected local assets absent |
| `python tools/content_check.py` | PASS — 6 radio segments, 8 barks |
| `python tools/facade_layout.py --width 11.2 --building-id 127-0192-0042` | PASS — 4 bays, 11.2 m, 0 warnings |
| `python -m unittest tests.test_mission_contract` | 17 tests OK |
| `python -m unittest tests.test_facade_layout` | 14 tests OK |
| `python -m unittest tests.test_content_check` | 13 tests OK |
| `python -m unittest tests.test_godot_project_check` | 9 tests OK |
| `python -m unittest discover -s tests` (with `GODOT` set) | 110 tests, **1 pre-existing error**, 25 skipped |

The pre-existing error is `tests/test_pilot_station.py`: `tools/plan_pilot_station.py` imports `scale` and `shape` from `build_pilot_mesh_preview.py`, which defines neither. Unchanged by this work; left alone deliberately.

Negative controls were run: a deliberately wrong case expectation makes `run_cases.gd` exit 1 with a FAIL line, and mutation tests prove each validator rule rejects bad data.

**REQUIRES LOCAL VERIFICATION**

- Wiring `RVASliceDirector` + `RVAWorkOrder` into the actual trial scene (`godot/station_trial/`). Needs the exported `shockoe.glb` and `route.json`.
- Feeding the real pilot street graph into `RVARoadState` and having traffic AI read `state()`.
- Consuming façade plans in Blender and checking the result against reference imagery — the district rule numbers are provisional.
- Any performance claim, driving feel, or frame pacing. None exists here.
- Godot 4.7.2 was used; 4.6 or earlier may differ (no version-gated API is used, but unproven).

**BLOCKED BY MISSING LOCAL RESOURCES**

- No LiDAR/DEM, OSM capture, façade textures, Blender project or Godot import cache. Every GIS-facing test therefore uses synthetic fixtures.
- No `.uproject`/Unreal editor, so the C++ plugin remains unbuilt (historical, out of scope now).
- No playable Richmond environment: nothing here was rendered or driven.

## Assumptions about unavailable files

- `godot/station_trial/assets/*` are expected to be generated locally and are gitignored; the checker treats them as warnings.
- Campaign districts differ from the modelled block for M01 (campaign says Church Hill, the block is East Main/Shockoe Bottom). Recorded in the mission file; Strain keys to the simulated district.
- Per-mission outcome values are unauthored, so all missions keep `outcomes: null` and the case file supplies clearly labelled illustrative numbers.

## Potential conflicts with newer local development

- Another agent may already have a director, road-state or facade implementation in an unmerged branch (`codex/church-hill-slice-jobs` has Unreal-side equivalents). Prefer these modules only where the Godot side has none.
- `ai_coordination/` is new; if a local agent already uses another path, move this file rather than duplicating conventions.
- `data/facades/district_rules.json` numbers may be superseded by local survey tuning — treat as defaults, not truth.

## Integration instructions

1. `git fetch origin freebuff/gauntlet-gameplay-systems` and review the diff; nothing in `godot/station_trial/` or `Plugins/` changed.
2. Copy `godot/gameplay_core/core/*.gd` into the local Godot project (or add the folder as an autoload source). No addons or plugins required.
3. Load `missions/slice_church_hill.json` and `missions/M01_night_shift.json`, `configure()` the director with `RVAMissionCatalog.load_missions()`, and route objective events through `director.begin_current()` / `order.advance()` / `order.file()` / `director.note_filed()`.
4. Add the second and third slice jobs once their verb drivers exist; the director needs no code change for that.
5. Run the four shell commands at the top of `docs/Remote_Gauntlet_Modules.md` after integrating.

## Remaining deficiencies

- `deliver` and `swap` verb drivers do not exist; `RVAWorkOrder.SUPPORTED_VERBS` still only lists `stripe`.
- No session-save envelope combining ledger + order + director + road state; each has its own validated `to_dict()`/`restore()`.
- Road-state changes are not yet published to any traffic or navigation consumer.
- Façade plans do not generate geometry, materials or LODs.
- Content pack is a proposal; nothing is wired to an audio system.

## Exact recommended next action

On a machine with the exported trial assets, wire `RVASliceDirector` and `RVAWorkOrder` into `godot/station_trial/station_trial.gd` for M01 only, replacing the hard-coded `ROAD_START`/`ROAD_FINISH`/`STRIPE_LANE` constants with the mission definition, then run the trial's own `verify_trial.gd` plus both headless suites to confirm the shipped behaviour is unchanged.
