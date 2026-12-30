# Signature set pieces

**Status:** three portable, independently playable Godot 4 prototypes in `godot/gameplay_core`, verified headlessly in the cloud sandbox on branch `freebuff/signature-setpieces`. Each has a deterministic rules object, a playable scene, and a recorded input playthrough under the `setpieces` quality gate. No rendered frame exists yet, no Richmond geometry is used, and none of this is merged.

## Set pieces

| Set piece | Scene | Rules |
| --- | --- | --- |
| The Donor Retreat — James River raft, pursuing flood, rescues, floodgate | [`setpieces/retreat/retreat.tscn`](../godot/gameplay_core/setpieces/retreat/retreat.tscn) | [`rva_setpiece_retreat.gd`](../godot/gameplay_core/setpieces/rva_setpiece_retreat.gd), [`rva_raft_route.gd`](../godot/gameplay_core/setpieces/rva_raft_route.gd) |
| Miss Birdie's House — review-gated decision, lawsuit boss, house relocation | [`setpieces/birdie/birdie.tscn`](../godot/gameplay_core/setpieces/birdie/birdie.tscn) | [`rva_setpiece_birdie.gd`](../godot/gameplay_core/setpieces/rva_setpiece_birdie.gd) |
| The Craving — vending network, curse meter, aroma hazards, seated failure | [`setpieces/craving/craving.tscn`](../godot/gameplay_core/setpieces/craving/craving.tscn) | [`rva_setpiece_craving.gd`](../godot/gameplay_core/setpieces/rva_setpiece_craving.gd) |

Shared layer: [`rva_setpiece_core.gd`](../godot/gameplay_core/setpieces/rva_setpiece_core.gd) (objectives, difficulty, checkpoints, receipts), [`rva_setpiece_ledger.gd`](../godot/gameplay_core/setpieces/rva_setpiece_ledger.gd) (one receipt per set piece, accumulated campaign effects), [`rva_setpiece_scene_base.gd`](../godot/gameplay_core/setpieces/rva_setpiece_scene_base.gd) (fixed 1/30 step, camera, HUD, palette primitives).

## Controls

All three scenes share the harness: `Space` pause, `R` restart, `Esc` quit.

- **Donor Retreat:** `A`/`D` or arrows steer, `W` paddle, `E` rescue or throw the lever. A capsize can recover at the last section anchor with `E`.
- **Miss Birdie:** `1`-`5` examine the alignment, statistics, Birdie's account, her objections and the alternatives; `C`/`F`/`M` condemn, refuse or move the house. In the lawsuit `E` sustains an objection against the named attack and `P` files one injunction per phase. In the haul `A`/`D` steer, `W` drive, `S` brake, `E` deliver when parked.
- **The Craving:** `W` drive, `A`/`D` steer against the aroma pull, `E` treat at a machine, then `1`/`2`/`3` restock, protect or negotiate.

## Rules worth knowing

- **Flood, not a timer.** `flood_s` advances along the same authored route at a configurable speed (15.0 m/s by default) and catching the raft fails the run. Time spent on a rescue is time the flood gains.
- **Rescues are interactive.** Pressing interact inside the reach window starts a 2.4 s rescue during which the raft slows; a coworker cannot be rescued twice and each rescue is worth 14 Synergy.
- **The floodgate result is binary and consequential.** A lever thrown with at least `timely_margin` metres of lead records `gate_held` and leaves Shockoe Bottom dry; otherwise `gate_late` floods it and records displacement.
- **The decision is gated.** Miss Birdie's three outcomes open only after all five evidence topics are examined. The outcomes are mutually exclusive in the ledger.
- **The lawsuit is procedural, not a shooter.** Four telegraphed attacks cycle; sustaining an objection against the named attack is the damage, and one injunction per phase blocks an attack.
- **The house must actually arrive.** Delivery requires every waypoint, the destination and a parked flatbed; the flatbed must also clear three overhead constraints.
- **The Craving is fiction.** The meter, aroma ribbons and seated failure are cartoon rules, not medical information. The hospital machine stays available; the organization's removals are tracked per machine.

## Integration contract

The production campaign needs no set-piece internals. Per set piece:

- **Required scene nodes:** a `Node3D` root with the scene script. All presentation is built in code; no authored meshes, materials or imported assets are required.
- **Route or location data:** the synthetic routes are authored inside the rules objects (`RVARaftRoute.default_points()`, `haul_checkpoints`, hazard and machine tables). Replace them with production data by passing the same shapes into `configure()`.
- **Input actions:** the scenes read raw key codes to stay independent of project input maps. A production controller can call the rules methods directly instead.
- **Entry prerequisites:** `RVASetPiece.configure()` must be called before play; boss play requires all evidence reviewed, and the Craving decision requires a completed treatment.
- **Completion signals:** `core.status` becomes `completed` or `failed`, and `core.receipt_data`/`save_state()` carries the outcome.
- **Campaign state effects:** `RVASetPieceLedger.record(receipt, mutually_exclusive_ids)` accumulates Trust by neighborhood, Scandal, displacement, flood state, project flags and calendar cost. Effects are provisional, documented values pending balance approval.
- **Save and restore:** `save_state()`/`restore_state()` cover the shared core *and* every mission field; `checkpoint()` is the same payload. A foreign schema is rejected.
- **Required assets:** none. The scenes use unshaded primitives and a limited palette from the screen-print direction.
- **Local acceptance tests:** the set-piece suite plus the three scene smoke runs below.

## Verification

```
python -m unittest discover -s tests -p test_quality_gate.py -v      # 13 harness tests
python3 tools/quality_gate.py --gate setpieces                        # gate: passed
godot --headless --path godot/gameplay_core --script res://tests/run_setpieces.gd
godot --headless --path godot/gameplay_core res://setpieces/retreat/retreat.tscn --quit-after 120
godot --headless --path godot/gameplay_core res://setpieces/birdie/birdie.tscn --quit-after 120
godot --headless --path godot/gameplay_core res://setpieces/craving/craving.tscn --quit-after 120
```

The suite drives six recorded positive playthroughs (`retreat_timely`, `retreat_late`, `birdie_refuse`, `birdie_condemn`, `birdie_relocate`, `craving_restock`) and four negative scenarios (flood catch, seated failure, premature decision, premature delivery). Report: `outputs/setpieces/report.json`.

Coverage includes: the shared lifecycle, receipt shape and difficulty table; route geometry and sections; flood pursuit, rescue timing and duplicate rescue prevention; timely and late floodgate outcomes and their flood/displacement consequences; capsize and anchor recovery; the evidence gate and all three mutually exclusive outcomes; boss telegraph, wrong evidence, one injunction per phase and phase escalation; haul clearance, waypoint enforcement and refused premature delivery; machine targeting, removal, hospital fallback, meter failure, seated screen and restart; duplicate treatment; ledger payout-once and exclusivity; checkpoint, save and reload; and replay determinism for all three.

## Production slice — Miss Birdie's House (SP-03)

`godot/station_trial/pilot_birdie.gd` is the Birdie-only adapter for the production Pilot campaign. `pilot_campaign.record_birdie(receipt)` validates the authored receipt, records it through the same ledger receipt/effect buckets exactly once, updates campaign Trust/Scandal/calendar, and persists the receipt in the authoritative version-4 Pilot save under the optional `setpieces` field.

**Save version decision (deliberate, documented):** the Pilot save version stays at 4. The new `setpieces` field is optional and additive, so no version bump or migration is needed: `reload()` fills an empty ledger default when an older version-4 save lacks the field, and `valid()` keeps accepting version 4. Existing version-4 saves without that field load unchanged, keep their legacy bay outcome, and still accept a Birdie outcome. Duplicate, conflicting, premature, incomplete, failed and foreign-set-piece receipts are rejected without changing state or save bytes.

```
godot --headless --path godot/station_trial --script res://tools/verify_pilot_birdie.gd
python tools/quality_gate.py --gate setpieces --gate campaign
```

Standalone source-run entry/exit flow: `godot --path godot/station_trial res://pilot_birdie_entry.tscn` loads a review Pilot profile, enters the existing Birdie scene with Enter, records the completed outcome once through `pilot_campaign.record_birdie`, and exits back to the profile summary with Enter. Headless entry/exit check: `godot --headless --path godot/station_trial --script res://tools/verify_birdie_entry_exit.gd` (14 checks / 0 failures; parsed key input, not physical keys). Report: `outputs/sp03_birdie/entry_exit_report.json`.

Production map entry: open the Compromise Map with `M`, select the Church Hill page and choose **Enter Miss Birdie's House**. `pilot_birdie_bridge.gd` pauses the world and opens the Birdie scene with the live Pilot campaign. Completing it records the outcome once through `pilot_campaign.record_birdie`; returning reopens the map with updated Trust, Scandal and month. The map title shows month and Scandal, and the Church Hill page shows Trust and the recorded outcome. `free_drive.gd` uses this bridge. Portable packaging stages the Birdie bridge, entry overlay, scene and scripts under `res://setpieces/...`; the entry overlay prefers that packaged path. Headless map check: `godot --headless --path godot/station_trial --script res://tools/verify_birdie_map_entry.gd` (14 checks / 0 failures). Package staging/runtime check: `python tools/verify_birdie_package.py` (PASS; runs both Birdie tests from the packaged `res://setpieces` layout). Reports: `outputs/sp03_birdie/map_entry_report.json`.

Real packaged map check: `godot/station_trial/tools/verify_birdie_packaged_map.gd` runs all three Birdie branches in one process, each on a fresh Pilot profile: starts a New Game, opens the Compromise Map with `M`, selects **Enter Miss Birdie's House**, reviews the five evidence keys, takes the decision with key input (`F` refuse, `C` condemn, `M` relocate), plays the lawsuit or haul, checks the saved result and a fresh save reload, then returns to the map. For each branch it checks that the expected Birdie scene script runs, the host HUD, map and session menu hint are hidden while Birdie is on screen and visible again on return, the result is saved once through `pilot_campaign` with the authored ledger effects, the reopened map shows the outcome, Trust, Scandal and month, and the HUD summary and save notice match. Lawsuit: `E` sustains objections until the boss is defeated (`condemned`: Trust 38, Scandal 2, October, displacement 1, `approved`). Haul: held `W`/`A`/`D` keys steer through all three clearance gates and waypoints, then `E` delivers when parked (`relocated`: Trust 54, Scandal 0, November, displacement 0, `approved_with_relocation`). Refuse: Trust 60, Scandal 0, October, displacement 0, `refused`. Source run with cooked GIS assets: 71 checks / 0 failures. The real portable ZIP built by `tools/package_richmond_free_drive.py` (242 layers, 205,066,575 bytes, SHA-256 `1cd4a4ebfd6a3febba0cbe46ddb653f46a0cb8fde541c9237eadc8be15ba3cb8`) passed the same 71 checks headless and rendered from `Richmond-Free-Drive.pck` with `layout: packaged` and `res://setpieces/birdie/birdie_scene.gd`; the standalone entry test (14 checks) and map fixture test (14 checks) also passed from the PCK. The build used gitignored cooked GIS assets from the sibling `RTAA-R-TR-02` snapshot and saved GIS GeoJSON files from `RTAA-EastMain`.

Rendered capture pass: run the same check without `--headless` and set `RVA_BIRDIE_CAPTURE` to a folder. It saves 12 rendered frames at 1280x720: `00_map_before`, then `<branch>_decision`, `<branch>_result`, `<branch>_map_after` for `refuse`, `condemn` and `relocate`, plus `condemn_action` (lawsuit) and `relocate_action` (haul). The first rendered frames showed the paused world HUD and the `F10 Menu` hint on top of Birdie, and a dark Birdie HUD on the dark background. `pilot_birdie_bridge.gd` hides all visible `CanvasLayer` nodes (world HUD, map, session hint) for the encounter and restores them on return. The shared set-piece HUD in `rva_setpiece_scene_base.gd` uses paper text on a dark panel. Later branch frames showed the wide HUD panel covering the lawsuit boss and the haul clearance bars; the Birdie HUD header in `birdie_scene.gd` is now three shorter lines, so the panel ends before the action. The final packaged rendered run passed all 71 checks, and every branch frame shows readable Birdie text, no host HUD and the Birdie scene in the viewport. Evidence frames: `outputs/sp03_birdie/frames/` (not committed); reports: `outputs/sp03_birdie/packaged_map_report.json` and `outputs/sp03_birdie/packaged_map_rendered_report.json`. These are scripted key-input paths on fresh profiles, not a manual owner playthrough; tone, balance and feel still need owner review.

Targeted check: 89 checks / 0 failures. Setpieces gate: 87 checks / 0 failures. Campaign gate: passed. Entry/exit check: 14 checks / 0 failures. Map fixture check: 14 checks / 0 failures. Rendered frames were inspected for the scripted branches, but visual, feel and tone acceptance remains owner review.
 The targeted check includes the pre-change version-4 save case and save-failure retry for a failed temp write, an unreadable target, and a forced failed final rename: each leaves state, bytes and receipts unchanged, and a retry applies the reward once and rejects replay. It also verifies every authored effect reaches campaign state and survives a fresh reload for all three outcomes: Trust/Scandal/month in top-level fields, displacement and rail_alignment project flags in the saved `setpieces.effects` ledger bucket.

## Mission 12 entry/exit flow

`pilot_birdie_bridge.gd` captures the free-drive player, vehicle and camera state before pausing the host and restores it exactly after the mission. `free_drive.gd` exposes `enter_birdie_house()` (free-drive return when called directly), `birdie_mission_active()` and `cancel_birdie_mission()`; the Compromise Map entry keeps its existing return-to-map behavior. `pilot_birdie_entry.gd` cancels safely with Esc while playing and exits safely with Esc from the result screen, without recording a receipt for an unfinished run. Completed outcomes still pay only through `pilot_campaign.record_birdie(receipt)` and the version-4 `setpieces` ledger field.

Headless end-to-end check: `godot --headless --path godot/station_trial --script res://tools/verify_birdie_mission_flow.gd` (44 checks / 0 failures). It covers refuse, condemn (lawsuit input) and relocate (haul input), driving and on-foot state restoration, cancellation during evidence, mid-lawsuit and mid-haul, Esc on the result screen, fresh save reloads and same/conflicting replay attempts after reload that leave state and save bytes unchanged. Report: `outputs/sp03_birdie/mission_flow_report.json`. `verify_birdie_packaged_map.gd` (77 checks / 0 failures on the real cooked GIS world) also checks direct free-drive entry, mid-mission cancel, duplicate replay rejection and result Esc with state restoration. The portable ZIP/PCK was not rebuilt for this branch.

Remaining real-map and visual blockers: direct free-drive entry is a production API with no placed street trigger, marker or porch interaction yet; the Compromise Map entry remains the player-facing path. No new rendered frame was captured for this slice, so the exit, cancellation, HUD restore and player/vehicle pose still need a rendered owner review on the cooked Church Hill map. The set-piece route, lawsuit and haul geometry remain synthetic, and tone, balance and feel remain owner review.

## Limitations

- **No full owner visual review exists.** Birdie branch frames were rendered and inspected for the scripted map paths; Retreat and The Craving have only been built and smoke-run headless, and lighting, layering, readability and the woodcut wave effect remain unverified there.
- **Input is intent, not OS events.** The suite calls the same public methods the scene calls on a key press; it is not synthetic `InputEvent` playback.
- **Geometry is synthetic.** The James River route, rail alignment and Broad Street corridor are authored shapes, not surveyed Richmond.
- **Balance is provisional.** Flood speed, rescue cost, meter rate, boss damage and effect values need playtest tuning; the numbers here are chosen so a competent run succeeds and a careless one fails.
- **No player collision or physics.** The raft, flatbed and truck are kinematic.
- **Comedy and fun are unverified.** Automated checks prove reachability and consequence, not tone.

## Owner-machine steps

1. Open each scene, confirm it renders and is legible at the intended camera, and record frame cost.
2. Play each set piece once with the documented controls and note handling, pacing and comedy.
3. Replace the authored routes with production geometry and confirm the rules still pass with the same shapes.
4. Wire the ledger into the campaign save and verify a receipt cannot be paid twice across a real relaunch.
