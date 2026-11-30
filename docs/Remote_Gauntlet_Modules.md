# Remote Gauntlet modules — interfaces and limits

Modules built from the GitHub repository alone, without the developer's laptop, local datasets or generated assets. Everything here is additive: no existing production scene, asset or Unreal C++ file was modified.

**Engine:** Godot 4.7.2 (GDScript tests pass on 4.7.2; the project declares `4.7`). Python 3.11+ for tools; standard library only.

```sh
# Engine-free gameplay logic, headless (~1 s, no GPU)
godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd
godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd

# Data, reference and content audits
python tools/mission_contract.py
python tools/godot_project_check.py
python tools/content_check.py
python tools/facade_layout.py --width 11.2 --building-id 127-0192-0042
```

## 1 · `RVASliceDirector` — mission sequencing

`godot/gameplay_core/core/rva_slice_director.gd`

| Public API | Behaviour |
| --- | --- |
| `configure(definition, missions)` | Loads a slice (`{"schema_version":1,"slice_id","jobs":[...]}`). Rejects unknown jobs, an empty list or a wrong schema version. |
| `current_mission_id()`, `current_mission()` | The job that may accept objectives now; `""` once complete. |
| `can_begin(mission_id, campaign)` | True only for the current, unresolved job whose `depends_on` are all in the ledger. |
| `begin_current(order, campaign)` | Begins the configured order for the current job. |
| `note_filed(mission_id, campaign)` | Advances **only** when the ledger already recorded that exact current job. Emits `job_filed`, then `job_unlocked` or `slice_completed`. |
| `restart_current(order, campaign)` | In-session retry: abandons the attempt and reoffers the same job without advancing or re-earning rewards. |
| `skip_resolved(campaign)` | Steps over jobs a loaded save already contains. |
| `snapshot()` / `restore(data, campaign)` | Session save. A filed entry must be resolved in the campaign it claims; a foreign slice, out-of-range index or unresolved filing is rejected without mutation. |

Configuration: the slice file is data. Production uses `missions/slice_church_hill.json`; tests use `tests/fixtures/slice_fixture.json`.

Integration: the caller owns the `RVAWorkOrder` and `RVACampaignState`; the director never touches objectives or totals. Do not let objects call `order.begin()` directly outside `begin_current()`, or the gating is bypassed.

## 2 · `RVARoadState` — authored Line-Striper states

`godot/gameplay_core/core/rva_road_state.gd`

| Public API | Behaviour |
| --- | --- |
| `configure(graph)` | Graph `{"segments":[{"id","junction","state"?}]}`. Unknown or duplicate IDs and unknown states are rejected. |
| `set_state(segment_id, state)` | Arms exactly one segment. A second stroke on a segment is refused until the junction applies the first. Refuses no-op changes. |
| `commit(junction_id)` | Applies pending changes for that downstream junction; returns how many landed. |
| `state()` / `pending_state()` | Authoritative vs armed value. |
| `allows(segment_id, mode)` | `closed` refuses every mode; `bike_lane` refuses cars; `normal`/`reversed` allow all modes. |
| `traversable(segment_id, forward)` | `closed` blocks both directions; `reversed` allows only the reverse. |
| `history()` / `snapshot()` / `restore()` | Audit trail and session save; a save naming an unknown segment or state is rejected whole. |

States are the four from the v2 gameplay contract: `normal`, `bike_lane`, `closed`, `reversed`.

Integration: feed the graph from the pilot street export (`tools/pilot_street_graph.py` output on the developer's machine) instead of the fixture. Traffic AI should read `state()` only, never `pending_state()`.

## 3 · `tools/godot_project_check.py` — static reference validation

Parses `project.godot`, every committed `.tscn`/`.tres` `ext_resource path=` and every `res://` literal in `.gd` files, then resolves each path.

- **Defect** → exit 1: a committed file references something that is not in the repository.
- **Expected absence** → warning: paths under `godot/station_trial/assets/` (exports, `.glb`, `route.json`) plus `assets/`, which are produced locally and gitignored.
- Library projects with no scenes and no `run/main_scene` are noted, not failed.

Report: `reports/godot_project_check.json`. Options: `--project DIR` (repeatable), `--local-prefix PREFIX`.

## 4 · `tools/facade_layout.py` — deterministic façade bay fitting

Implements the architecture document's façade rule: choose an integer number of bays for a street-facing edge, keep interior bays at the district target width, and let only the end bays absorb the remainder; party walls suppress side windows; a corner frontage may take a chamfered entry.

| Input | Meaning |
| --- | --- |
| `--width` | Street-facing edge length in metres (required). |
| `--district` | Key in `data/facades/district_rules.json`. |
| `--building-id` | Stable source ID (e.g. the OSM/pilot feature ID). Seeds variation. |
| `--shared-left` / `--shared-right` | Party walls; side windows are suppressed on that end. |
| `--corner` | Allows a second frontage and a chamfered entry where the district allows it. |

Output (`reports/facade_layout.json`, or `--report`): bays with width, role and window counts, floor count, roof form, cornice offset, entrance bay, warnings, and a provenance record carrying the seed and rule version.

Determinism: the seed is `sha256(district | building_id | rule_version)`. Same inputs give byte-identical output; different buildings vary roof/floors/cornice but **not** bay geometry, so neighbouring row houses keep a shared rhythm.

Warnings: `narrow_frontage` (below the district minimum — reported, never faked), `single_bay_frontage`, `end_bay_out_of_band`.

`data/facades/district_rules.json` is **provisional tuning**, not surveyed measurements. Replace per district when reference imagery is available.

## 5 · `data/content/wrva_unhinged.json` + `tools/content_check.py`

Fictional radio segments and street barks in the established tone. Status is `proposal_for_review`: nothing here creates a character, faction or plot beat, and creator approval is required before it is canon.

`tools/content_check.py` enforces: schema version, proposal/approved status, a fictional station, faction codes that exist in `design/v2_campaign.json`, known districts, unique IDs and localisation keys, advertisement sponsorship, 5–90 s slots, line-length limits, and no placeholder prose.

Report: `reports/content_check.json`.

## Fixtures versus production

| Fixture (never shipped content) | Production |
| --- | --- |
| `godot/gameplay_core/tests/fixtures/M90_*.json`, `M91_*.json` — synthetic jobs, `"fixture": true` | `godot/gameplay_core/missions/M01_night_shift.json` — the shipped East Main block |
| `tests/fixtures/slice_fixture.json` — two synthetic jobs in sequence | `missions/slice_church_hill.json` — the shipped one-job slice |
| `tests/fixtures/road_segments.json` — three synthetic segments | *none yet*; wire to the pilot street graph locally |
| `data/facades/district_rules.json` numbers — provisional | real façade rules await local reference data |
| `data/content/wrva_unhinged.json` — proposal | approved broadcast script |

## Not verified here

- **No playable Richmond environment was run.** The only engine runs are headless logic suites; no scene, no assets, no rendering.
- **The station trial is untouched.** Rewiring `godot/station_trial/` to `RVASliceDirector` needs `shockoe.glb` and `route.json`, which are not in the repository.
- **Road states are not connected to traffic.** No AI reads them yet; `reports/pilot_street_graph.json` holds the real graph locally.
- **Façade output is not geometry.** No Blender mesh generator consumes the plan yet; the numbers are placement input, not art.
- **Outcome tuning is unapproved**, so missions keep `outcomes: null`.
