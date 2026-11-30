# Godot 4 Work Order core

**Engine target: Godot 4 (GDScript).** The Unreal material in this repository is historical; nothing here adds or extends Unreal C++, Blueprints or Unreal assets.

> **Direction note (November 25, 2026).** The core is retained as the errand and movement layer for [The Pilot](RVA_V2_STORY.md). The seven mission files are prototypes from the previous plot until the Pilot mission catalog is authored; the contract and tests describe that prototype.

`godot/gameplay_core/` is a standalone, asset-free Godot 4 project. It holds the campaign rules that previously existed only inside the Unreal `RVACivic` plugin, rewritten as engine-free GDScript plus mission data. It loads headless, so gameplay logic can be verified on any machine without an editor, GPU or target PC.

## What moved, and why

| Earlier location | Now | Reason |
| --- | --- | --- |
| `CivicCampaignRules.h` (C++, needs a compiler) | `godot/gameplay_core/core/rva_campaign_state.gd` | Godot target cannot consume C++ without a GDExtension build. Same arithmetic, same once-only rule. |
| `UCivicWorkOrderSubsystem` lifecycle | `godot/gameplay_core/core/rva_work_order.gd` | Begin → select method → file once, with the Hi-Vis work-zone predicate, now in the engine that runs the game. |
| Constants inside `godot/station_trial/station_trial.gd` | `godot/gameplay_core/missions/M01_night_shift.json` | The shipped trial stays untouched and verified; the same corridor is now data so later missions do not copy magic numbers. |
| Tuning scattered in C++ defaults and docs | Mission JSON, with `tuning_status` | Unapproved numbers stay `null` instead of becoming invented defaults. |

The C++ plugin is preserved as historical reference. Do not extend it.

## Run the checks

```sh
# Mission data contract, design/source links and the trial drift guard (always runs)
python tools/mission_contract.py
python -m unittest tests.test_mission_contract -v

# Engine cases (needs a Godot 4 binary; skipped when none is configured)
GODOT=/path/to/godot python -m unittest tests.test_godot_work_order -v
GODOT=/path/to/godot godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd
```

The engine runner reads every expectation from `missions/cases/session_cases.json`, so new cases need no GDScript. A run covers: the armed 22 m pass and its 44 segments, filing once and refusing replay, refusing to paint before the start cone or against the required heading, the stall-and-reset rule, retrying after reversing past the cone, the vest/cones/radius work-zone predicate with Strain-degraded radius, locked ending thresholds, and rejecting corrupt save data without half-applying it.

## Mission data contract (version 1)

| Field | Contract |
| --- | --- |
| `mission_id` | `M01`-`M99`; the file name starts with it. |
| `verb` | One of the seven v2 Work Order verbs. `stripe`, `deliver`, `swap`, `patch`, `tow`, `block` and `tail` each have an objective driver. |
| `offered_methods` | Non-empty subset of `Kind`, `Pointed`, `Hard`. |
| `depends_on` | Mission IDs that must already be resolved. |
| `zone` | Work-zone shape: a circle (centre in corridor metres, full radius, Strain-3 radius) or a corridor (from/to along, lateral centre, full half width, Strain-3 half width), plus vest and cone requirements. `shape` defaults to `circle`. |
| `objectives` | `paint_span` objectives, each with a positive `length_m` inside the span. |
| `verb_config` | Spawn, start, finish, lane offset and tolerance, heading dot, stroke length and width. The span must be a whole number of strokes. |
| `campaign_ref` | Links to `design/v2_campaign.json`; the district and title there must match. |
| `tuning_status` | `authored`, `illustrative_fixture` or `outcome_values_unauthored`. Anything but `authored` requires `outcomes: null`. |
| `sources` | Every preserved design artefact, as a checked-in file or an https URL. |

`tools/mission_contract.py` enforces all of it, and separately cross-checks the mission against the shipped trial: the four corridor constants parsed from `station_trial.gd` and the 44-segment / 22 m assertions in `verify_trial.gd`. If the trial changes without the mission data, the audit fails instead of drifting silently.

## Rules worth knowing

- **One resolution per mission.** The ledger refuses a second filing of the same ID, so replaying a completed job cannot farm Net Good.
- **Counts are whole and non-negative.** Helped households, harmed households and Collateral are separate integers; Collateral is not a household count.
- **Once, atomically.** A rejected outcome changes nothing: every field is validated before any field is written.
- **Clamps.** Compliance stays 0–4. District Strain stays 0–3. The city-county handoff is a geographic rule, not a fifth tier.
- **Unconfigured thresholds stay locked.** A `-1` Collateral threshold keeps *Third Alignment* and *The Fixer* ineligible until the creator approves real numbers.
- **Hi-Vis is not stealth.** Permission needs an active order, a chosen method, the vest, the cones and a point inside the zone. The radius interpolates from the full radius at Strain 0 to the degraded radius at Strain 3.

## Honest limits

- **Not integrated into the trial scene.** `godot/station_trial/` still drives its own constants; rewiring it to this core needs the exported `shockoe.glb` and `route.json`, which are not in the repository, so the change could not be verified here. The drift guard keeps the two in step meanwhile.
- **Seven verbs are authored.** `M01` Night Shift (`stripe`), `M02` Cold Patch (`patch`), `M06` Overtime (`tow`), `M17` Bridge Count (`block`), `M15` Ghost Project (`tail`), `M13` Hill Climb (`deliver`) and `M04` Survey Stakes (`swap`) have mission files with verb parameters. `tail` had no authored definition beyond the seven-verb list, so its driver and mission take the rules from the Ghost Project escort beat; no local escort route exists to match. A dropped escort holds the load for `lost_wait_s` and then lets it continue alone, and only a gate crossed while the escort is in the band is observed. Every mission still keeps `outcomes: null` pending creator-approved values.
- **Outcome tuning is unapproved.** The playtest documents a 4 helped / 0 harmed / 0 Collateral Kind total across three jobs. Per-mission splits are not authored, so the mission keeps `outcomes: null` and the case file supplies illustrative values that only exercise the arithmetic.
- **Needs local verification.** Driving feel, vehicle physics, work-zone sensing against real collision, frame pacing, and the late-PS2 / early-PS3 art target are engine and hardware questions. None of them are claimed here.
- **Two districts for one block.** `design/v2_campaign.json` places M01 in Church Hill; the only modelled block is East Main Street in Shockoe Bottom. The mission records both and keys Strain to the simulated district, so resolve the stand-in when the Church Hill street is authored.
