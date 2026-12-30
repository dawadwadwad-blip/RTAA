# Freebuff handoff

**Agent:** Freebuff (Codebuff agent harness), cloud worktree without laptop access.
**Godot available remotely:** 4.7.2 stable, downloaded to `/tmp` (not committed). Set `GODOT=/path/to/godot` to enable engine tests.

## Iteration 15 — Mission 12 Miss Birdie's House entry/exit flow

Branch `freebuff/sp03-birdie-mission-12`, cut from `freebuff/sp03-birdie-house`, not merged. Adds the Mission 12 production entry/exit path without touching HUD, traffic or map geometry.

- `pilot_birdie_bridge.gd` now captures the full free-drive player, vehicle and camera state before pausing the host: truck transform/velocity/speed/yaw, walker transform/velocity/on-foot state/walk yaw, camera transform/current flag and world HUD layers. On exit it restores the snapshot exactly, releases held actions, restores the previous process mode and session lock, resumes input after two physics frames and emits `returned`. `free_drive.gd` exposes `enter_birdie_house()` (returns to free drive when called directly), `birdie_mission_active()` and `cancel_birdie_mission()`. The Compromise Map entry keeps its existing return-to-map behavior.
- `pilot_birdie_entry.gd` handles cancellation safely in every phase: Esc while playing cancels without a receipt, Esc on the result screen exits to free drive instead of quitting the host, and a public `cancel()` supports controller or test calls. Standalone Esc during play cancels to the profile summary. Completed outcomes still go only through `pilot_campaign.record_birdie(receipt)` and `pilot_birdie.gd`, so the existing version-4 save and one-payout ledger are reused unchanged.
- Added `godot/station_trial/tools/verify_birdie_mission_flow.gd` (44 checks / 0 failures, exit 0): runs the real production bridge, entry overlay, Birdie scene, campaign save and adapter on a free-drive state fixture. It covers refuse, condemn (lawsuit input) and relocate (held-key haul input), driving and on-foot state restoration, cancellation during evidence, mid-lawsuit and mid-haul, Esc cancellation on the result screen, fresh save reloads and same/conflicting replay attempts after reload that leave campaign state and save bytes unchanged. Report: `outputs/sp03_birdie/mission_flow_report.json`.
- Existing checks still pass: `verify_birdie_entry_exit.gd` 14/0, `verify_birdie_map_entry.gd` 14/0, `verify_pilot_birdie.gd` 89/0, `verify_birdie_package.py` PASS, `verify_birdie_packaged_map.gd` 77/0 on the real cooked GIS world (now also checks direct free-drive entry, mid-mission cancel, duplicate replay rejection and result Esc with state restoration), and `python tools/quality_gate.py --gate setpieces --gate campaign` exit 0.
- Remaining real-map and visual blockers: the direct free-drive entry is a production API and has no placed street trigger, marker or porch interaction in the real map yet; the existing map entry remains the player-facing path. No new rendered frames were captured for this slice, so a rendered check of the exit, cancellation, HUD restore and player/vehicle pose on the cooked Church Hill map is still owner work; the portable ZIP/PCK was not rebuilt for this branch. The Birdie route, lawsuit and haul geometry remain synthetic authored shapes, and tone, balance and feel remain owner review.

## Iteration 14 — SP-03 Birdie production slice

Branch `freebuff/sp03-birdie-house`, cut fresh from `main` (`47cc962`), pushed to origin for review (not merged). Implements Miss Birdie's House only; no traffic, façade, map or other set-piece changes.

- Traced the Pilot outcome path: `pilot_campaign.gd` writes one version-4 `"pilot"` state into the ConfigFile save, validates the full candidate in `persist()`, and marks one-time effects in `events` (for example `commit_outcome` uses `franklin_bay`). `RVASetPieceLedger.record(receipt, mutually_exclusive_ids)` is the existing one-payout receipt/effect path.
- Added `godot/station_trial/pilot_birdie.gd`, a Birdie-only adapter. It accepts only a complete `rva-setpiece-receipt/1` receipt for `setpiece_birdie` with an authored decision/outcome and completed required objectives. It applies the receipt's authored effects through the same ledger buckets once (ledger payload matches `RVASetPieceLedger.save()`), updates campaign Trust/Scandal/calendar, and rejects duplicate or conflicting outcomes without changing state or bytes.
- **Save format and version decision (deliberate, documented, not silent): the Pilot save version stays 4.** The receipt/ledger is stored as an optional `setpieces` field inside the existing version-4 `pilot` state. Because the field is optional and additive, no version bump or migration is needed: `reload()` fills an empty ledger default in memory when the field is absent, `valid()` keeps accepting version 4, and the next save writes the field. Old version-4 saves load unchanged, and version 1-3 saves keep their existing migration path. No version bump, no parallel campaign save. `pilot_birdie.gd` is included in the Windows package script list.
- Made `rva_setpiece_birdie.gd` and `rva_setpiece_ledger.gd` loadable from the production project for the production test (relative core preload, no class-name dependency in the ledger) with no behavior change.
- Added `godot/station_trial/tools/verify_pilot_birdie.gd`: deterministic end-to-end interaction through Birdie's public methods and the real `pilot_profiles.gd`/`pilot_campaign.gd` save path. Covers all three outcomes in separate temporary profiles, premature/incomplete/failed/foreign receipts, duplicate and conflicting outcomes on fresh reloaded instances, byte-identical rejection, and an existing version-4 save without the new field still loading and accepting a Birdie outcome while preserving its legacy bay outcome.
- Added save-failure retry coverage for all three persist failure points: a failed temp write (missing directory), an unreadable target (directory at the save path), and a failed final rename forced through a test-only `rename_file` hook on `pilot_campaign.gd` (no effect in production). Each case proves the failed write leaves campaign state, save bytes and in-memory receipts unchanged, that retrying the same receipt saves once, reloads once, and rejects replay. The forced-rename case also asserts the temp file was written before the failed rename. The first hook version called the real rename before the forced result; the test caught that and the hook now replaces the rename.

Verification:

- `godot --headless --path godot/station_trial --script res://tools/verify_pilot_birdie.gd` — 89 checks, 0 failures; exit 0. Report: `outputs/sp03_birdie/report.json`. Pre-change save proof is the `_existing_save_case()` group: it writes a version-4 save with no `setpieces` field and the legacy `franklin_loading_bay` outcome, then checks `existing save: an existing Pilot save still loads with the new adapter`, `existing save: the loaded save receives an empty ledger default`, `existing save: profiles list the retained save as compatible`, `existing save: Birdie records on the existing save without losing progress`, `existing save: saving keeps version 4 and preserves the legacy bay outcome`, and `existing save: a fresh instance reloads the updated legacy save`. Per-outcome evidence confirms every authored effect reaches campaign state and survives a fresh reload: condemn (Trust -12 → 38, Scandal 2, month 1, displacement 1, rail_alignment approved), refuse (Trust +10 → 60, Scandal 0, month 1, displacement 0, rail_alignment refused), relocate (Trust +4 → 54, Scandal 0, month 2, displacement 0, rail_alignment approved_with_relocation). Trust/Scandal/month are top-level campaign fields; displacement/project are accumulated in the saved `setpieces.effects` ledger bucket.
- `python tools/quality_gate.py --gate setpieces --gate campaign` — exit 0; setpieces passed (87 checks, 6 playthroughs, all three prototypes), campaign passed. Note: a fresh worktree needs `godot --headless --path godot/gameplay_core --import` once before the setpieces gate, as the class cache is local and untracked.
- `godot --headless --path godot/station_trial --script res://tools/verify_birdie_entry_exit.gd` — 14 checks, 0 failures; exit 0. Report: `outputs/sp03_birdie/entry_exit_report.json`.
- `godot --headless --path godot/station_trial --script res://tools/verify_birdie_map_entry.gd` — 14 checks, 0 failures; exit 0. Report: `outputs/sp03_birdie/map_entry_report.json`.
- `python tools/verify_birdie_package.py` — PASS; staged Birdie files checked and both Birdie tests pass from the packaged `res://setpieces` layout.
- `godot --headless --path godot/station_trial --script res://tools/verify_birdie_packaged_map.gd` — 16 checks, 0 failures; exit 0 (source with cooked GIS assets).
- Packaged PCK (`Godot.exe --headless --main-pack Richmond-Free-Drive.pck --script res://tools/verify_birdie_packaged_map.gd`) — 16 checks, 0 failures; exit 0, `layout: packaged`.
- Packaged PCK standalone entry (`--script res://tools/verify_birdie_entry_exit.gd`) — 14 checks, 0 failures; exit 0.
- `python -m unittest discover -s tests -p test_quality_gate.py -v` — 25 tests OK.
- `python tools/compile_pilot_work_orders.py` generated the gitignored `godot/station_trial/pilot_work_orders_data.gd` needed to load `pilot_campaign.gd` locally.

- Added the standalone source-run entry/exit flow `godot/station_trial/pilot_birdie_entry.tscn` + `pilot_birdie_entry.gd` (run with `godot --path godot/station_trial res://pilot_birdie_entry.tscn`). It loads a Pilot profile (a separate review profile under `user://pilot_birdie_review` when launched directly), shows the profile summary, enters the existing Birdie scene on Enter, records a completed outcome once through `pilot_campaign.record_birdie`, shows the saved Trust/Scandal/month/displacement/rail-alignment summary, and exits back to the profile summary on Enter. No map placement or route wiring. Added `tools/verify_birdie_entry_exit.gd` (14 checks, 0 failures) using parsed key input for entry, all five evidence keys, the refuse decision, the result screen, and the exit back to the summary; it also reloads the version-4 save in a fresh campaign instance. Scene scripts now use relative preloads so the existing Birdie scene can be loaded by the production wrapper from the gameplay-core project. This is a source-run review slice only; the standalone wrapper is not yet in the portable package script.

- Added the production map entry and return path: the Compromise Map (`pilot_map.gd`) now has an **Enter Miss Birdie's House** action on its Church Hill page and shows the current month and Scandal in its title. `pilot_birdie_bridge.gd` pauses the world, opens `pilot_birdie_entry.gd` with the live `pilot_campaign` object, records the outcome once on completion, restores the world, and reopens the map with updated Trust/Scandal/month and the recorded outcome text. `free_drive.gd` delegates map entry to this bridge. The existing standalone entry screen remains unchanged.
- Portable packaging (`tools/package_richmond_free_drive.py`) now stages `pilot_birdie_bridge.gd`, `pilot_birdie_entry.gd/.tscn`, the Birdie scripts/scene under `res://setpieces/...`, and the Birdie test scripts. `pilot_birdie_entry.gd` prefers the packaged `res://setpieces/birdie/birdie_scene.gd` path and falls back to the source-tree relative path.
- Added `godot/station_trial/tools/verify_birdie_map_entry.gd` — 14 checks, 0 failures, exit 0. It uses parsed key input on the real map UI, bridge, overlay and campaign, with a minimal host fixture because external GIS world assets are absent from this worktree. Report: `outputs/sp03_birdie/map_entry_report.json`.
- Added `tools/verify_birdie_package.py` — PASS, exit 0. It runs the production `stage_project` on a minimal world fixture, verifies every Birdie file is staged, then runs both Birdie tests headless from a staged project that has only the packaged `res://setpieces` path. This is a staged check, not a full portable ZIP build; the full build still needs the external GIS world assets.

- Added `godot/station_trial/tools/verify_birdie_packaged_map.gd`, which runs the real production session (`pilot_start.tscn` → New Game → cooked `richmond_free_drive.tscn` → `M` Compromise Map → **Enter Miss Birdie's House** → keys 1–5 → `F` refuse → `Enter` return to map). From source with cooked GIS assets: 16 checks, 0 failures, exit 0. Report: `outputs/sp03_birdie/packaged_map_report.json`.
- Built the real portable ZIP with the production packager: `tools/package_richmond_free_drive.py --output outputs/sp03_birdie/portable/RVA-Richmond-Free-Drive-Birdie-Windows.zip`. Result: passed, 242 layers, 205,059,191 bytes, SHA-256 `38436a9860af12d6fd7a5c53f1d1fec892247c17d224a9e567ee523a12442936`. The cooked GIS world/façade assets were taken from the matching sibling `RTAA-R-TR-02` snapshot and the saved GIS source GeoJSON files from `RTAA-EastMain`; they are gitignored and not committed.
- Ran the packaged PCK with the portable `Godot.exe` (`--headless --main-pack Richmond-Free-Drive.pck --script res://tools/verify_birdie_packaged_map.gd`): 16 checks, 0 failures, exit 0, `layout: packaged`, scene `res://setpieces/birdie/birdie_scene.gd`. Church Hill Trust 50 → 60, Scandal 0 → 0, month 0 → 1; the reopened map title reads `Compromise Map · 0 / 2 signatures · October · Scandal 0`, map text shows `Trust · 60 / 60 required` and `Outcome recorded · refused`, and the HUD/save notice shows the updated campaign summary. Report: `outputs/sp03_birdie/packaged_map_report.json` (the PCK run rewrote this report with `layout: packaged`).
- Ran the standalone entry test from the packaged PCK too: 14 checks, 0 failures, exit 0.

- Rendered capture pass on the production map flow (source and packaged pack, 1280x720, `RVA_BIRDIE_CAPTURE` folder): the first frames showed the paused world HUD and the `F10 Menu` hint still drawn over Birdie, and the Birdie HUD in dark text on the dark background. Fixed `pilot_birdie_bridge.gd` to hide all visible `CanvasLayer` nodes before the encounter and restore them on return, and gave the shared set-piece HUD a dark panel with paper text in `rva_setpiece_scene_base.gd`. `verify_birdie_packaged_map.gd` now has 18 checks (adds host HUD hidden during Birdie and restored on return) and can save four rendered frames (`01_map_before.png`, `02_birdie_decision.png`, `03_birdie_result.png`, `04_map_after.png`, not committed). After the fix, the Birdie decision screen shows only Birdie's HUD and scene; the map returns with the updated title and recorded outcome. Rebuilt package: `outputs/sp03_birdie/portable/RVA-Richmond-Free-Drive-Birdie-Windows-r3.zip`, 205,060,415 bytes, 242 layers, SHA-256 `48ebcb6098b8ccb8e64e721abd081fa67dcb1dc3cdb2de67dcd3428df721c42a`; packaged PCK map flow 18 checks, standalone entry 14 checks, map fixture 14 checks, all 0 failures. Source checks and both gates pass.

- All-branch packaged proof: `verify_birdie_packaged_map.gd` now runs refuse, condemn (lawsuit) and relocate (haul) in one process, each on its own fresh Pilot profile through the real menu → world → `M` map → **Enter Miss Birdie's House** flow. Each branch checks the expected Birdie scene script, the five evidence keys, the decision key (`F`/`C`/`M`), host HUD/map/hint hidden during Birdie and visible on return, the result saved once with authored ledger effects, a fresh save reload, and the reopened map title, Trust, Scandal, month, HUD summary and save notice. Lawsuit is played with parsed `E` key input until the boss is defeated (5 key presses in the source run; `condemned`: Trust 38, Scandal 2, October, displacement 1, `approved`). Haul is played with held `W`/`A`/`D` key state steering through all three clearance gates and waypoints, then `E` delivers when parked (about 48.5 s; `relocated`: Trust 54, Scandal 0, November, displacement 0, `approved_with_relocation`). Refuse: Trust 60, Scandal 0, October, displacement 0, `refused`. Source: 71 checks / 0 failures. The first haul attempt stopped 0.11 m before the route end at 8.8 m/s, so `E` was rejected; the harness now holds drive to the route end and lets the stop happen before delivering.
- Rendered branch frames from the final package (`RVA_BIRDIE_CAPTURE`, 1280x720): `00_map_before`, `<branch>_decision`, `<branch>_result`, `<branch>_map_after` for `refuse`, `condemn`, `relocate`, plus `condemn_action` and `relocate_action` (12 frames in `outputs/sp03_birdie/frames/`, not committed). The first branch frames showed the wide Birdie HUD panel covering the lawsuit boss/attack quads and the haul clearance bars. `birdie_scene.gd` now spells its header on three shorter lines so the panel ends before the action. After this fix every branch frame shows readable Birdie HUD text, no host HUD or `F10 Menu` hint, and the Birdie scene taking over the 3D view; result panels are clean. The packaged rendered run passed 71 checks with `layout: packaged` and `res://setpieces/birdie/birdie_scene.gd`. Reports: `outputs/sp03_birdie/packaged_map_report.json` (headless) and `outputs/sp03_birdie/packaged_map_rendered_report.json` (rendered).
- Final package: `outputs/sp03_birdie/portable/RVA-Richmond-Free-Drive-Birdie-Windows-r4.zip`, 205,066,575 bytes, 242 layers, SHA-256 `1cd4a4ebfd6a3febba0cbe46ddb653f46a0cb8fde541c9237eadc8be15ba3cb8`. Packaged PCK on `free-drive-export-tldjsj7r`: map flow 71 checks headless and 71 rendered, standalone entry 14 checks, map fixture 14 checks, all 0 failures. Source checks: `verify_birdie_packaged_map.gd` 71 checks, `verify_pilot_birdie.gd` 89 checks, `verify_birdie_entry_exit.gd` 14 checks, `verify_birdie_map_entry.gd` 14 checks, `verify_birdie_package.py` PASS; `quality_gate.py --gate setpieces --gate campaign` exit 0 (setpieces 87 checks / 6 playthroughs, campaign passed).

Not verified: no manual owner playthrough of the three outcomes, lawsuit or haul; tone, balance and feel still need owner review. The rendered pass is scripted key input on fresh profiles. The cooked assets used for the package came from a sibling worktree snapshot because they are absent from this branch's clean checkout; the package build is reproducible only while those gitignored assets (or the saved GIS snapshot needed to cook them) are present. Balance values were reused unchanged, not rebalanced.

## Iteration 12 — traffic and pedestrians

Branch `freebuff/rva-traffic-pedestrians`, checkpoint `83d7ebd`.

- Added `godot/gameplay_core/traffic/`: lane-aware road/intersection graph and routing with turn penalties, blocked turns, U-turn exclusion and an adapter for the documented pilot export; two-axis fixed-time signals and FIFO stop-all junctions; lane-following vehicle agents with car-following, stop-line braking and downstream clearance; sidewalk pedestrians with signal/gap crossings; seeded spawning against neighborhood and time-of-day demand; distance LOD; a deterministic `RVATrafficSimulation` tick loop and state hash.
- Added `traffic/traffic_debug.tscn` and `traffic/traffic_debug_scene.gd`: a rendered debug view of the synthetic grid (district-coloured roads, centre lines, sidewalks, junction markers by control, cars and pedestrians, isometric camera and HUD; Space pause, R reseed). It only reads simulation state.
- Added `tests/run_traffic_scene.gd` (31 checks) to place-check the scene headlessly: road width/length/heading/midpoint, sidewalk offsets, junction markers, camera aim and framing, every agent transform, roadway/sidewalk separation, spawn/despawn tracking and a 60-tick hash comparison against a plain `RVATrafficSimulation`. Report at `outputs/traffic_sim/scene_report.json`. The `traffic` gate and traffic suite are unchanged.
- Added `tests/run_traffic.gd` (132 checks: graph, pilot adapter on three fixtures, signals, vehicles, pedestrians, density, LOD, replay, benchmark), `tests/fixtures/pilot_graph_synthetic.json`, `tests/fixtures/pilot_graph_synthetic_ragged.json` and `tests/fixtures/pilot_graph_synthetic_signals.json`. The signal fixture pins passthrough phase mapping (green/amber/all_red/offset), retention of a defined node reference and clearing of undefined or unusable ones. Extended `tools/quality_gate.py` with a `traffic` gate in the remote default set.
- Hardened `RVATrafficGraph.from_pilot_export` against the ragged fixture: a present but empty `forward`/`backward` mode list now means no access, an explicit `oneway` flag is honoured, lane counts accept `lanes` or `forward_lanes`/`backward_lanes` as numbers or strings and fall back when non-positive, speed comes from `speed`, a signal table is passed through with undefined node references cleared instead of failing the load, and dropped edges and dropped blocked turns are counted in the converted dictionary rather than discarded silently. Alias fields that no fixture exercises were removed.
- The test world is the explicit synthetic four-neighborhood grid. No GIS data or playable integration was used; the pilot adapter is tested only on three synthetic fixtures (clean shape, ragged export and signal table). The debug scene was built and smoke-run headlessly for 120 frames, but nothing was presented, so lighting, materials and frame cost are unverified.

Verification: `run_traffic.gd` 132 checks / 0 failures (31 of them adapter checks across three fixtures); `run_traffic_scene.gd` 31 checks / 0 failures (60-tick scene hash matches a plain simulation); debug scene main-loop smoke 120 frames exit 0; `python tools/quality_gate.py --gate traffic` exit 0; benchmark 105 vehicles + 245 pedestrians, 240 ticks, 3,334 ms (13.89 ms/tick, 39.7 µs per agent update) against a 15 s budget; 600-tick seeded replay hashes match. Integration steps, measured limits and owner-machine work are in [Traffic_Simulation.md](../docs/Traffic_Simulation.md); rendered/real-map validation is R-TR-02.

## Iteration 11 — portable Autumn campaign

Branch `freebuff/pilot-autumn-gauntlet`, checkpoint `971b812` (built on `542a33e`, the R-GD-01 mapping work).

- Added `godot/gameplay_core/autumn/`: authored A1–A5 campaign data, `RVAAutumnCampaign` (availability, interactions, once-only choices, effects, journal, calendar, versioned save/migration), an interactive synthetic trial scene, a seeded `RVAPublicComment` hearing, and configurable screen-print presentation tokens.
- Added `tests/run_autumn.gd` (three genuine routes plus boundary/save/recovery checks) and `tests/run_autumn_trial.gd` (real Input movement, interaction range, choice handler, receipt/next, save/continue, and A2–A4 played through all three public-comment rounds, answered by pressing their buttons, the Point of Order included).
- Review pass: the hearing panel now opens only after `RVAAutumnCampaign` accepts the interaction (mission, prerequisites, once-only), so it cannot bypass the ordinance or replay an answered round. Hearing buttons carry their authored response metadata, which the scene test uses to assert the recorded campaign choice, Trust/Scandal effect, transcript and saved state. The Point of Order is pressed in the record round and checked for the `point_used` flag, its transcript entry, the refusal of a second point and persistence across a save.
- Extended `tools/quality_gate.py` with a `campaign` gate in the remote default set. Remote gates assets, fixtures, campaign and geo all pass.
- Production `pilot_campaign.gd`, its version-4 save and the Richmond scene are untouched. Carytown, Hanover/The Fan and the Festival Grounds are synthetic fixtures. No visual review was possible here.

Verification: `run_autumn.gd` 250 checks / 0 failures; `run_autumn_trial.gd` 93 checks / 0 failures at that checkpoint (101 after the art wiring in ART-01); `python tools/quality_gate.py --gate campaign` exit 0; harness unit tests OK. The full remote profile's assets, fixtures and campaign gates pass; `geo` needs the existing `requirements-gis.txt` environment (`numpy`). Integration steps and provisional decisions are in [Autumn_Campaign.md](../docs/Autumn_Campaign.md); owner-machine integration is R-AU-02.

The final documentation pass on the Freebuff branch is recorded at `ff83066`. Its Mara-era prototypes remain fixture references. Use [The Pilot](../docs/RVA_PILOT_STORY.md) and the [remote queue](../docs/Remote_Development_Queue.md) for active work.

## Iteration 13 — signature set pieces

Branch `freebuff/signature-setpieces`, cut from `main` at `b717033` so the traffic, Autumn and Winter branches are untouched.

- Added `godot/gameplay_core/setpieces/`: a shared `RVASetPiece` core (objectives, difficulty table, checkpoints, receipts, telemetry), `RVASetPieceLedger` (one receipt per set piece, accumulated Trust/Scandal/displacement/flood/project/calendar effects), an authored raft route, and three rules objects — The Donor Retreat, Miss Birdie's House and The Craving.
- Added three playable scenes with a shared presentation base (fixed 1/30 step, camera, HUD, unshaded palette primitives): `setpieces/retreat/retreat.tscn`, `setpieces/birdie/birdie.tscn`, `setpieces/craving/craving.tscn`.
- Added `tests/run_setpieces.gd`, a deterministic input-driven playtester: six recorded positive playthroughs and four negative scenarios, plus replay hashes, checkpoint restore, save/reload, payout-once and exclusivity checks.
- Extended `tools/quality_gate.py` with a `setpieces` gate (report, non-zero checks, all three prototypes, no failures) and added it to the remote profile without weakening existing gates. Four harness tests cover missing report, missing prototype, zero checks and the passing path.
- Fixed three defects found by the suite: a failed `configure()` poisoning later calls, an injunction that cleared a boss attack without re-arming it, and checkpoints that saved only the shared core rather than the mission state. Raft pacing was retuned from 19.2 to 15.0 m/s after the flood outran a clean run.

Verification (Godot 4.7.2, headless): `python3 -m unittest discover -s tests -p test_quality_gate.py -v` 13 tests OK; `python3 tools/quality_gate.py --gate setpieces` exit 0, gate passed; `run_setpieces.gd` 87 checks / 0 failures; all three scenes `--quit-after 120` exit 0 with no script errors. Report at `outputs/setpieces/report.json`. Nothing was rendered, so visual quality and feel are unverified; every route is synthetic. Integration contract and limitations are in [Signature_SetPieces.md](../docs/Signature_SetPieces.md).

## Checkpoints

| Item | Value |
| --- | --- |
| Iteration 14 (this work) | `freebuff/sp03-birdie-house` — Birdie-only production adapter, version-4 Pilot save receipt/ledger field, 89-check end-to-end test, forced save-failure retry proof and per-outcome effect/relaunch evidence |
| Iteration 13 | `freebuff/signature-setpieces` — three playable set-piece prototypes, shared core, ledger and `setpieces` gate |
| GitHub starting checkpoint | `codex/godot-station-trial` @ `f6829d9` (most advanced branch at the time; `main` is `1c2e448`) |
| Iteration 1 | `codex/godot-remote-gauntlet` @ `edf755e` — work-order core |
| Iteration 2 | `freebuff/gauntlet-gameplay-systems` @ `c2458f7` — systems |
| Iteration 3 | `freebuff/gauntlet-gameplay-systems` — review cuts + `deliver` driver |
| Iteration 8 | `freebuff/gauntlet-gameplay-systems` — `tail` driver (Ghost Project); every v2 verb has one |
| Iteration 9 | `freebuff/gauntlet-gameplay-systems` — `tail` gate/arrival grading and a bounded lost-sight window |
| Iteration 10 | `freebuff/gauntlet-gameplay-systems` — the Ghost Project work zone is a corridor |
| Iteration 11 | `freebuff/pilot-autumn-gauntlet` @ `971b812` — portable five-mission Autumn campaign, trial scene, hearing and gate |
| Iteration 12 (this work) | `freebuff/rva-traffic-pedestrians` @ `83d7ebd` (+ `97ec345` docs) — portable traffic and pedestrian simulation, deterministic suite, benchmark and rendered debug scene with headless placement checks |
| No coordination files existed | No `AGENTS.md`, no `ai_coordination/`, no task queue on any branch; this file establishes the convention |

`freebuff/gauntlet-gameplay-systems` contains iteration 1 as its first commit, so it is the superset branch. `codex/godot-remote-gauntlet` is superseded but was left in place (no branch deletions).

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
| `godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd` | exit 0 — **109 checks, 0 failures** at that checkpoint (156 now) |
| `godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd` | exit 0 — **247 checks, 0 failures** at that checkpoint (57 → 87 → 112 → 134 → 142 → 174 → 209 → 247; 267 now) |
| `python tools/mission_contract.py` | PASS — 7 missions, corridor agreement, 10 cases |
| `python tools/godot_project_check.py` | PASS — 2 projects, 15 references; only the two expected local assets absent |
| `python tools/facade_layout.py --width 9.0` | PASS — 3 bays, 9.0 m, 0 warnings |
| `python -m unittest test_mission_contract` | 62 tests OK (17 → 24 → 31 → 38 → 44 → 52 → 62) |
| `python -m unittest test_facade_layout` | 14 tests OK |
| `python -m unittest test_godot_project_check` | 9 tests OK |
| `python -m unittest discover -s tests -p 'test_*.py'` (with `GODOT` set) | exit 0 — **142 tests OK, 25 skipped**, no errors |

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

- `godot/station_trial/assets/*` are expected to be generated locally and are gitignored; the checker treats them as warnings.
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

## Procedural art assets (ART-01)

Branch `freebuff/art-asset-factory`, based on the `main` checkpoint `b717033` rather than the set-piece branch, so the art library can merge independently.

- `godot/gameplay_core/art/rva_asset_factory.gd` holds the palette (31 flat colours) and all asset data plus builders: 14 vehicles (Gladys, three campaign vehicles, ten ambient/bike), eight cast members, 24 street-furniture props, 22 civic props, four skeleton poses, eight vegetation assets, nine pedestrian presets and a material chart. `catalog()` is the only metadata source; it carries identifier, family, dimensions, provisional budget, collision requirement, licence and regeneration command.
- Node contracts are stable and documented: `Wheel_FL/FR/RL/RR` grounded at `y = wheel_radius` with X-axis pivots, `DriverMarker`, `DoorMarker`, `CargoPointA/B`, `Collision`; characters share `LegL/LegR/Torso/ArmL/ArmR/Head/Hair/ShoeL/ShoeR` and named accessories.
- `rva_animation_library.gd` adds 17 clips over those node names; `tools/build_art.gd` exports `outputs/art/catalog.json` + `index.md`; `tests/run_art_assets.gd` runs 77 headless checks; `tools/quality_gate.py --gate art-assets` validates the report.
- Verification actually run: art suite 77/0, `--gate art-assets` passed, `--gate assets` passed, `--gate setpieces` still 87/0, harness unit tests 19/0. Measured 14 340 triangles for 90 assets and 200 pedestrians built in 36–56 ms.
- Not done: no frame rendered; outlines/halftone are unimplemented reserved parameters; animations are placeholder transform tracks; no LOD/atlas/MultiMesh work; no printed-UI/theme system; assets are wired into the portable Autumn trial only, and the traffic/driving consumers are unchanged; budgets are provisional.

Exact next action for this branch: on the owner machine open `godot/gameplay_core/art/showcase/vehicles.tscn` (then the other seven showcases), capture fixed-camera images, and record which silhouettes fail at gameplay distance before promoting any budget or art-direction claim. After that, wire the factory into the existing driving and pedestrian consumers per ART-04 in the [remote queue](../docs/Remote_Development_Queue.md).

## Procedural art assets (ART-01)

Branch `freebuff/art-asset-factory`.

- `godot/gameplay_core/art/rva_asset_factory.gd` holds the palette (31 flat colours) and all asset data plus builders: 14 vehicles (Gladys, three campaign vehicles, ten ambient/bike), eight cast members, 24 street-furniture props, 22 civic props, four skeleton poses, eight vegetation assets, nine pedestrian presets and a material chart. `catalog()` is the only metadata source; it carries identifier, family, dimensions, provisional budget, collision requirement, licence and regeneration command.
- Node contracts are stable and documented: `Wheel_FL/FR/RL/RR` grounded at `y = wheel_radius` with X-axis pivots, `DriverMarker`, `DoorMarker`, `CargoPointA/B`, `Collision`; characters share `LegL/LegR/Torso/ArmL/ArmR/Head/Hair/ShoeL/ShoeR` and named accessories.
- `rva_animation_library.gd` adds 17 clips over those node names; `tools/build_art.gd` exports `outputs/art/catalog.json` + `index.md`; `tests/run_art_assets.gd` runs 77 headless checks; `tools/quality_gate.py --gate art-assets` validates the report.
- Verification actually run: art suite 77/0, `--gate art-assets` passed, `--gate assets` passed, harness unit tests 25/0 on the final stacked tree (20/0 on the art+set-piece stack). Measured 14 340 triangles for 90 assets and 200 pedestrians built in 36–56 ms. The portable Autumn trial suite is now 101 checks / 0 failures after the art wiring and the pedestal-art coverage guard, and `--gate campaign` passed on merged `main` at `ff2da73`.
- `godot/gameplay_core/project.godot`: the art-only branch declares `run/main_scene="res://art/showcase/gallery.tscn"`; main had no main scene, so the existing `assets` gate failed on the untouched base. On the stacked branch that also carries the Autumn trial, traffic and set pieces, `autumn/autumn_trial.tscn` is the default main scene, with the Retreat set piece and the gallery directly runnable. Every configuration passes `--gate assets` and `--gate art-assets`; the main-scene line is the one intentional conflict between the PRs.
- Not done: no frame rendered; outlines/halftone are unimplemented reserved parameters; animations are placeholder transform tracks; no LOD/atlas/MultiMesh work; no printed-UI/theme system; assets are wired into the portable Autumn trial only, and the traffic/driving consumers are unchanged; budgets are provisional.

Exact next action for this branch: on the owner machine open `godot/gameplay_core/art/showcase/vehicles.tscn` (then the other seven showcases), capture fixed-camera images, and record which silhouettes fail at gameplay distance before promoting any budget or art-direction claim. Then wire the factory into the existing driving and pedestrian consumers per ART-04 in the [remote queue](../docs/Remote_Development_Queue.md).

## Remaining deficiencies

- Every v2 verb has a driver, but none has been played: `stripe` is the only verb whose numbers came from the shipped trial, and `tail`'s escort band has no local set piece at all.
- Cold Patch is data and logic only: no graybox, no authored pothole geometry, no local playtest.
- No session-save envelope combining ledger + order + director + road state; each has its own validated `to_dict()`/`restore()`.
- Delivery slip is ported but unplayed: the numbers are right, the feel is not tested.
- Road-state changes are not yet published to any traffic or navigation consumer.
- Façade plans do not generate geometry, materials or LODs.

## Exact recommended next action

On a machine with the exported trial assets, wire `RVASliceDirector` and `RVAWorkOrder` into `godot/station_trial/station_trial.gd` for M01 only, replacing the hard-coded `ROAD_START`/`ROAD_FINISH`/`STRIPE_LANE` constants with the mission definition, then run the trial's own `verify_trial.gd` plus both headless suites to confirm the shipped behaviour is unchanged. Then drive the five-job slice end to end on the authored Church Hill block — that is the first real test of the delivery, survey, patch and tow parameters. Cold Patch and Overtime need grayboxes placed on that block first. The Bridge Count slice needs a bridge block with its own road graph before it can run, and the Ghost Project slice needs an authored escort route to the Manchester trailer.
