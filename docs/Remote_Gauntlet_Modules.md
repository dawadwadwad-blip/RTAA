# Remote Gauntlet modules — interfaces and limits

> **Campaign status.** [The Pilot](RVA_PILOT_STORY.md) is the active campaign. Mara and v2 mission IDs are historical design or technical fixtures. Use the Pilot story and work-order catalog for new playable content.

Modules built from the GitHub repository alone, without the developer's laptop, local datasets or generated assets. Everything here is additive: no existing production scene, asset or Unreal C++ file was modified.

**Engine:** Godot 4.7.2 (GDScript tests pass on 4.7.2; the project declares `4.7`). Python 3.11+ for tools; standard library only.

```sh
# Engine-free gameplay logic, headless (~1 s, no GPU)
godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd
godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd

# Data and reference audits
python tools/mission_contract.py
python tools/godot_project_check.py
python tools/facade_layout.py --width 11.2 --building-id 127-0192-0042
```

## 1 · `RVASliceDirector` — mission sequencing

`godot/gameplay_core/core/rva_slice_director.gd`

| Public API | Behaviour |
| --- | --- |
| `configure(definition, missions)` | Loads a slice (`{"schema_version":1,"slice_id","jobs":[...]}`). Rejects unknown jobs, an empty list or a wrong schema version. |
| `current_mission_id()`, `current_mission()` | The job that may accept objectives now; `""` once complete. |
| `can_begin(mission_id, campaign)` | True only for the current, unresolved job. `depends_on` is enforced by `RVAWorkOrder.begin`, not duplicated here. |
| `begin_current(order, campaign)` | Begins the configured order for the current job. |
| `note_filed(mission_id, campaign)` | Advances **only** when the ledger already recorded that exact current job; emits `job_unlocked` or `slice_completed`. |
| `restart_current(order, campaign)` | In-session retry: abandons the attempt and reoffers the same job without advancing or re-earning rewards. |
| `skip_resolved(campaign)` | Steps over jobs a loaded save already contains. |
| `snapshot()` / `restore(data, campaign)` | Session save. A filed entry must be resolved in the campaign it claims; a foreign slice, out-of-range index or unresolved filing is rejected without mutation. |

Configuration: the slice file is data. Production is `missions/slice_church_hill.json` — Night Shift, Hill Climb, Survey Stakes, Cold Patch, Overtime — plus the separate one-job `missions/slice_bridge_count.json` and `missions/slice_ghost_project.json` set pieces. Tests use `tests/fixtures/slice_fixture.json`.

Integration: the caller owns the `RVAWorkOrder` and `RVACampaignState`; the director never touches objectives or totals. Do not let objects call `order.begin()` directly outside `begin_current()`, or the gating is bypassed.

## 2 · `RVAWorkOrder` — one order, seven verb drivers

`godot/gameplay_core/core/rva_work_order.gd`

Phases: `IDLE → OFFERED → (LOADED) → ARMED/WORKING → (STOP_TO_SECURE) → COMPLETE → FILED`. `LOADED` and `STOP_TO_SECURE` belong to delivery only.

| Public API | Behaviour |
| --- | --- |
| `begin(definition, campaign)` | Activates a mission. Refuses an already-resolved mission, an unsupported verb, an unknown method or an unmet `depends_on`. |
| `select_method(method)` | The Method Dial. Stripe: `OFFERED → ARMED`. Delivery: the signed route gate, `LOADED → WORKING`, and it fixes the route grade. |
| `load_cargo()` | Delivery only: `OFFERED → LOADED`. |
| `advance_stripe(along_m, lateral_m, west_dot)` | Line-striper sampling. Leaves the lane or jumps → the pass resets and stalls in `ARMED`. |
| `advance_delivery(along_m, lateral_m, speed_mps, delta_s)` | Hill Climb sampling: slip, the final warning and the forced stop, below. |
| `secure_load(along_m, lateral_m, speed_mps)` | Re-secures the load, stopped inside the pull-off; clears slip and resumes the haul. |
| `deliver_cargo(along_m, lateral_m, speed_mps)` | Delivers, stopped inside the drop-off, after the warning; completes the order. |
| `mark_site(site_id, along_m, lateral_m, speed_mps)` | Survey Stakes: marks one authored stoop on foot; both stoops complete the order. |
| `tick_swap(delta_s)` | Ticks the Hard countdown; returns true at expiry and resets the attempt to its briefing. |
| `delivery_diverted()` | True only for a completed Hard survey — the authored loading-access consequence. |
| `fill_pothole(hole_id, along_m, lateral_m, speed_mps)` | Cold Patch: fills one authored pothole from a stopped truck. |
| `reopen_approach(along_m, lateral_m, speed_mps)` | Cold Patch: reopens the loading approach once every pothole is filled. |
| `attach_tow(target_id, along_m, lateral_m, speed_mps)` | Overtime: hooks the authored stranded vehicle from a stop inside its hitch zone. |
| `advance_tow(along_m, lateral_m, speed_mps)` | Overtime: samples the towed pair; overspeed or a gatepost outside the opening pops the hitch. |
| `sign_receipt(along_m, lateral_m, speed_mps)` | Overtime: signs the return receipt stopped in the yard zone after the gate, completing the order. |
| `set_block(road, segment_id, along_m, lateral_m, speed_mps)` | Bridge Count: arms the method's authored road-segment state from a stop at that approach; `RVARoadState` owns the one-stroke rule. |
| `commit_block(road, junction_id, along_m, lateral_m, speed_mps)` | Bridge Count: applies the armed states at the decision junction, records them and completes the order. |
| `acquire_tail(target_id, along_m, lateral_m, speed_mps)` | Ghost Project: picks up the escorted load from a stop inside the authored following band and lane. |
| `advance_tail(along_m, lateral_m, speed_mps, delta_s)` | Ghost Project: moves the load on its own beat, observes a gate only on the sample the load crosses it in the band, drops the escort when crowded, out of sight or over the cap, and lets a dropped load resume unescorted after `lost_wait_s`. |
| `file(campaign, outcome)` | Files the outcome exactly once; the ledger owns the totals. |
| `abandon()` | Dismisses the order object; a filed outcome stays in the ledger, so a director can reuse the instance. |
| `zone_check(...)` / `effective_radius(strain)` / `effective_half_width(strain)` | Hi-Vis authorization: active order, vest, cones, inside the work zone. A circle zone shrinks its radius with district Strain; an escort corridor shrinks its half width. |
| `snapshot()` / `to_dict()` / `restore(data)` | Progress plus haul diagnostics; restore rejects a foreign mission, unknown phase, out-of-span progress or slip outside `[0, 1]`. |

Stripe mission fields: `spawn_along_m`, `start_along_m`, `finish_along_m`, `lane_offset_m`, `lane_tolerance_m`, `heading_alignment_min`, `stroke_length_m`, `stripe_width_m`, `reset_on_stall`, `direction: descending_along`. Objectives use `paint_span` with `length_m`.

Delivery mission fields (`direction: ascending_along`): `spawn_along_m`, `warning_along_m`, `pull_off_along_m/lateral_m/radius_m`, `delivery_along_m/lateral_m/radius_m`, `stop_speed_mps`, `max_speed_mps`, `grade_threshold`, `slip_gain`, `slip_step_s`, `route_grades` keyed by the offered methods. Objectives use `reach_warning` and `deliver`.

### The Hill Climb model, ported

`Plugins/RVACivic/Source/RVACivic/Public/ChurchHillJobProgress.h` is the authority; the defaults in `missions/M13_hill_climb.json` are its numbers.

- **Slip** grows only on grade above `grade_threshold` (0.065): `slip += (|grade| − threshold) · min(speed, 26) · 0.72 · min(delta_s, 0.25)`, clamped to `[0, 1]`. The gentle route (5.7%) sits below the threshold and never slips; the direct route (16.5%) sheds the load unless driven slowly.
- **The warning** at `warning_along_m` forces a stop (`STOP_TO_SECURE`) whatever the slip.
- **Re-securing** requires a stop (≤ 0.8 m/s) inside the pull-off and clears slip. Skip it and the cargo stays unsafe.
- **Delivery** requires the warning seen and a stop inside the drop-off; both authored objectives must be met.
- The truck keeps its speed: nothing here applies physics. The scene samples the pose and speed; the driver judges it.

Integration: read `snapshot()` for HUD state (`slip`, `warning_seen`, `needs_resecure`) rather than inventing a parallel state machine.

### The Survey Stakes model, ported

`SurveyStakesProgress` in the same header is the authority; `missions/M04_survey_stakes.json` carries its numbers (40 s default limit, 1.0 m/s interaction speed, the two graybox stoops at 10.5 m and 19.8 m).

- **A briefing starts the attempt.** `select_method("Kind" | "Hard")` is taken at the Review Board or Mortar Circle brief: `OFFERED → WORKING`. Hard arms the countdown; Kind has none.
- **Stoops are marked on foot.** `mark_site` refuses a moving vehicle (above `interact_speed_mps`), an unknown or already-marked stoop, and a pose outside that stoop's radius. Either order works.
- **Both stoops complete the order**, one `mark_site` objective per configured site.
- **Expiry resets the attempt.** `tick_swap` returns true at zero and clears the marked stoops, the method and the countdown — the moved stakes return and loading access stays open.
- **Hard diverts loading access.** `delivery_diverted()` is true only for a completed Hard attempt; the scene applies that to its loading barrier.

The order does not tick itself: call `tick_swap(frame_delta)` from `_process` or `_physics_process`. Swap mission fields: `interact_speed_mps`, `hard_time_limit_s`, `sites` (`id`, `along_m`, `lateral_m`, `radius_m`). Objectives use `mark_site` with the authored `site` id.

### The Cold Patch model, authored

No engine-side patch implementation exists to port, so this verb is authored from the M02 beat ("patch the approach and reopen it to the delivery truck") using vocabulary the other drivers already define. `missions/M02_cold_patch.json` carries provisional numbers.

- **One lawful method.** Cold Patch offers only Kind — the honest-work baseline. Its alternates are not authored, so no invented trade-off ships.
- **A stopped truck fills each pothole.** `fill_pothole` reuses the shared stop threshold (0.8 m/s, `ChurchHillJobProgress::IsStopped`), refuses an unknown or already-filled pothole, and needs the truck inside that pothole's radius.
- **The approach reopens last.** `reopen_approach` requires every authored pothole filled and a stop inside the approach zone — the beat's second stage, not a duplicate of the first.
- **Objectives are the record.** One `fill_pothole` per configured hole plus exactly one `reopen_approach`; the contract rejects a mission where the two disagree.

Patch mission fields: `stop_speed_mps`, `holes` (`id`, `along_m`, `lateral_m`, `radius_m`), `approach` (`along_m`, `lateral_m`, `radius_m`).

### The Overtime model, authored

No engine-side tow implementation exists either, so this verb is authored from the M06 beat ("Tow the truck through the narrow gate and get a signed return receipt") with the same vocabulary. `missions/M06_overtime.json` carries provisional numbers.

- **One lawful method.** Overtime offers only Kind; the beat gives one route, so no invented method trade-off ships.
- **The hook needs a stop.** `attach_tow` refuses a moving truck, an unknown target and a pose outside `hitch_radius_m` of the authored target, and a second hitch on the same run.
- **The gate is narrow.** `advance_tow` passes the pair through when the truck reaches `gate.along_m` inside `gate.half_width_m` of the opening. Meeting a gatepost outside it pops the hitch.
- **Towing has a cap.** Above `max_tow_speed_mps` the hitch pops as well; either failure increments `tow_failures` and the tow must be reattached.
- **The receipt ends the job.** `sign_receipt` needs the gate already passed, the tow still attached and a stop inside the receipt zone.
- **Objectives are the record.** Exactly one `hitch` (naming the target), one `tow_through_gate` and one `sign_receipt`; the contract rejects a mission missing any stage.

Tow mission fields: `direction: ascending_along`, `spawn_along_m`, `stop_speed_mps`, `max_tow_speed_mps`, `hitch_radius_m`, `target` (`id`, `along_m`, `lateral_m`), `gate` (`along_m`, `lateral_m`, `half_width_m`), `receipt` (`along_m`, `lateral_m`, `radius_m`).

### The Bridge Count model, composed

M17's design mechanics are `line_striper` and `bridge_closure`, and its beat reroutes traffic through segment states. So `block` does not reimplement those rules: it drives `RVARoadState` and keeps only the Work Order's own record. `missions/M17_bridge_count.json` carries provisional numbers.

- **The method picks the closure.** Each approach segment authors one state per offered method. Kind closes the east approach and reverses the west one, so the span still carries cars; Hard closes both, sending both groups to the thin alternate. Only `set_block` reads that table, so both methods share one objective set.
- **Setting needs a stop.** `set_block` refuses a moving truck, an unknown segment, a pose outside that approach's radius, and a segment already armed or applied.
- **Nothing changes mid-block.** The state stays pending until `commit_block` at the authored decision junction — the existing road-state contract, not a new one.
- **A junction that applies none of the authored segments is refused**, so a scene whose graph places them elsewhere fails loudly instead of completing.
- **Objectives are the record.** One `block_segment` per configured segment plus exactly one `commit_junction`; the contract rejects a mission where the two disagree.

Block mission fields: `stop_speed_mps`, `junction` (`id`, `along_m`, `lateral_m`, `radius_m`), `segments` (`id`, `along_m`, `lateral_m`, `radius_m`, `states` keyed by the offered methods, with values from `normal`, `bike_lane`, `closed`, `reversed`).

### The Ghost Project model, authored from the beat

`tail` is in the seven-verb list but had no authored definition, so M15's beat supplies it: escort a load to a Manchester trailer and watch it through each gate. `missions/M15_ghost_project.json` carries provisional numbers.

- **The load keeps its own beat.** `advance_tail` moves it `convoy_speed_mps · delta_s` up to `destination.along_m`; the truck only samples its own pose and speed.
- **Sight is a gap band.** The escort holds while the gap stays inside `min_gap_m`–`max_gap_m`. Crowding the load, falling out of sight or exceeding `max_tail_speed_mps` drops it. A dropped load holds for `lost_wait_s`, then resumes at `convoy_speed_mps` unescorted; it is reacquired from a stop inside the band and lane, but the stretch it drove alone is not replayed.
- **Gates are the observations.** A gate clears only on the sample where the load crosses it with the escort in the band — the beat's "as she reaches each gate". A gate crossed while the escort is dropped lands in `gates_missed` and never clears later, so the order stays unfinished until it is abandoned or restarted.
- **Arrival ends the job**, once every gate is cleared and the pickup was made. Arrival itself only counts on an in-band sample; a load that reaches the trailer alone parks there without completing the order. Catching back up at the trailer still counts as arrival, but missed gates keep the order open.
- **The work zone is a corridor.** `zone_check` bounds the escort from 0 m to the 96 m trailer with a 5 m half width (2.5 m at Strain 3), so hi-vis permission follows the route instead of a 50 m circle that covered it without bounding anything.
- **Objectives are the record.** Exactly one `acquire_tail` naming the load, one `tail_gate` per configured gate and one `tail_destination`; the contract rejects a mission where any disagree.

Tail mission fields: `direction: ascending_along`, `spawn_along_m`, `stop_speed_mps`, `convoy_speed_mps`, `max_tail_speed_mps`, `lost_wait_s`, `min_gap_m`, `max_gap_m`, `acquire_lateral_m`, `target` (`id`, `along_m`, `lateral_m`), `gates` (`id`, `along_m`), `destination` (`along_m`). Objectives use `acquire_tail` (with `target`), `tail_gate` (with `gate`) and `tail_destination`.

## 3 · `RVARoadState` — authored Line-Striper states

`godot/gameplay_core/core/rva_road_state.gd`

| Public API | Behaviour |
| --- | --- |
| `configure(graph)` | Graph `{"segments":[{"id","junction","state"?}]}`. Unknown or duplicate IDs and unknown states are rejected. |
| `set_state(segment_id, state)` | Arms exactly one segment. A second stroke on a segment is refused until the junction applies the first. Refuses no-op changes. |
| `commit(junction_id)` | Applies pending changes for that downstream junction; returns how many landed. |
| `state()` / `pending_state()` | Authoritative vs armed value. |
| `allows(segment_id, mode)` | `closed` refuses every mode; `bike_lane` refuses cars; `normal`/`reversed` allow all modes. |
| `traversable(segment_id, forward)` | `closed` blocks both directions; `reversed` allows only the reverse. |
| `history()` / `snapshot()` / `restore()` | Session audit trail; saves carry authored state only. A save naming an unknown segment or state is rejected whole. |

States are the four from the v2 gameplay contract: `normal`, `bike_lane`, `closed`, `reversed`.

Integration: feed the graph from the pilot street export (`tools/pilot_street_graph.py` output on the developer's machine) instead of the fixture. Traffic AI should read `state()` only, never `pending_state()`.

## 4 · `tools/godot_project_check.py` — static reference validation

Parses `project.godot`, every committed `.tscn`/`.tres` `ext_resource path=` and every `res://` literal in `.gd` files, then resolves each path.

- **Defect** → exit 1: a committed file references something that is not in the repository. These are listed in `missing_checked_in_assets` with their owning file.
- **Declared local dependency** → warning, grouped by kind in `local_dependencies`: `gis` (`rva_gis/`, `route.json`), `bake` (`church_hill_facades/`), `generated` (`pilot_work_orders_data.gd`), `export` (`richmond_free_drive/`, `shockoe.glb`, audit renders), `reports` (declared local report outputs) and `local` for caller-supplied prefixes. These are expected absences, not defects.
- A logic project with no scenes legitimately has no `run/main_scene`; that is not a defect.

Report: `reports/godot_project_check.json`. Options: `--project DIR` (repeatable), `--local-prefix PREFIX`.

## 5 · `tools/facade_layout.py` — deterministic façade bay fitting

Implements the architecture document's façade rule: choose an integer number of bays for a street-facing edge, keep interior bays at the district target width, and let only the end bays absorb the remainder; party walls suppress side windows; a corner frontage may take a chamfered entry.

| Input | Meaning |
| --- | --- |
| `--width` | Street-facing edge length in metres (required). |
| `--district` | Key in `data/facades/district_rules.json`. |
| `--building-id` | Stable source ID (e.g. the OSM/pilot feature ID). Seeds variation. |
| `--shared-left` / `--shared-right` | Party walls; side windows are suppressed on that end. |
| `--corner` | Allows a second frontage and a chamfered entry where the district allows it. |

Output (to `--report`): bays with width, role and window counts, floor count, roof form, cornice offset, entrance bay, warnings, and a provenance record carrying the seed and rule version.

Determinism: the seed is `sha256(district | building_id | rule_version)`. Same inputs give byte-identical output; different buildings vary roof/floors/cornice but **not** bay geometry, so neighbouring row houses keep a shared rhythm.

Warnings: `narrow_frontage` (below the district minimum — reported, never faked), `single_bay_frontage`, `end_bay_out_of_band`. Warnings are reported, never silently "corrected" by reshaping the plan.

`data/facades/district_rules.json` is **provisional tuning**, not surveyed measurements. Replace per district when reference imagery is available.

## Fixtures versus production

| Fixture (never shipped content) | Production |
| --- | --- |
| `godot/gameplay_core/tests/fixtures/M90_*.json`, `M91_*.json` — synthetic stripe jobs, `"fixture": true` | `missions/M01_night_shift.json` (stripe), `missions/M02_cold_patch.json` (patch), `missions/M06_overtime.json` (tow), `missions/M17_bridge_count.json` (block), `missions/M15_ghost_project.json` (tail), `missions/M13_hill_climb.json` (deliver) and `missions/M04_survey_stakes.json` (swap) |
| `tests/fixtures/slice_fixture.json` — two synthetic jobs in sequence | `missions/slice_church_hill.json` — the shipped five-job Church Hill slice; `missions/slice_bridge_count.json` and `missions/slice_ghost_project.json` — the one-job Bridge Count and Ghost Project slices |
| `tests/fixtures/road_segments.json` — three synthetic segments | *none yet*; wire to the pilot street graph locally |
| `data/facades/district_rules.json` numbers — provisional | real façade rules await local reference data |

## Not verified here

- **No playable Richmond environment was run.** The only engine runs are headless logic suites; no scene, no assets, no rendering.
- **The station trial is untouched.** Rewiring `godot/station_trial/` to `RVASliceDirector` needs `shockoe.glb` and `route.json`, which are not in the repository.
- **Road states are not connected to traffic.** No AI reads them yet; `reports/pilot_street_graph.json` holds the real graph locally.
- **Façade output is not geometry.** No Blender mesh generator consumes the plan yet; the numbers are placement input, not art.
- **Outcome tuning is unapproved**, so missions keep `outcomes: null`.
