# First in Dright prototype

Status: **fixtures, gameplay review captures and the provisional PR content pack pass on the owner machine** (Godot 4.7.2, GL Compatibility). The prototype stays in its own generic test environment. This branch adds no Richmond city content, no campaign save changes and no change to the playable scene or its start scene. It is ready for gameplay review and is **not** integrated into Richmond.

- Branch: `feat/first-in-dright-prototype`
- History: `47cc962` + `art/dright-solar-car` at `9775529` (vehicle art) + merge of `feat/first-in-dright-pr-assets` at `3796696` (provisional PR content pack) + gameplay review work
- Prototype folder: `godot/station_trial/first_in_dright/`
- Fixture test: `godot/station_trial/tools/test_first_in_dright.gd`
- Capture videos: `godot/station_trial/first_in_dright/capture/`
- PR content pack: `data/pr_assets.json`, `tools/validate_pr_assets.py`, `tests/test_pr_assets.py` (repo root); review copy at `godot/station_trial/first_in_dright/data/pr_assets.json`

## Run

```sh
# Play the standalone prototype (does not start the city or the campaign)
godot --path godot/station_trial res://first_in_dright/first_in_dright.tscn

# Deterministic fixtures (350 checks, about 45 s; the real-input test uses live frames)
godot --headless --path godot/station_trial --script res://tools/test_first_in_dright.gd

# PR content pack validator and tests
python tools/validate_pr_assets.py
python -m unittest tests/test_pr_assets.py
```

The mission writes no save file and never touches `pilot_campaign`, `pilot_profiles`, `pilot_checkpoints` or `pilot_start.tscn`; the fixture test asserts this.

## Controls (keyboard and gamepad)

| Action | Keyboard | Gamepad (device 0) |
| --- | --- | --- |
| Throttle / brake | `W` / `S` | Right / left trigger, or right / left shoulder |
| Steer | `D` / `A` | Left stick X, or D-pad right / left |
| Climb / dive (pitch) | `Up` / `Down` | Left stick Y (up = climb), or D-pad up / down |
| Start mission, retry after an attempt | `Enter`, `Space`, `R` | `A` or `Start`; `B` or `Back` retries |
| Shortcuts | | |

Raw keyboard and gamepad values are combined in `first_in_dright.gd` (the larger source wins per axis) and shaped by `first_in_dright_input.gd`:

- stick deadzone of 0.16 (throttle 0.06) removes drift;
- analog sticks pass through an expo curve (steer 1.35, pitch 1.25), so small stick moves stay gentle; full keyboard presses still reach exactly 1.0;
- every axis ramps in at a bounded rate (steer 3.2/s, pitch 3.0/s, throttle 4.0/s) and returns to centre faster (5.5 / 5.0 / 6.0 per second), so key taps feel deliberate instead of twitchy;
- the shaper resets whenever the mission leaves flight or restarts, so no stale input carries into a retry.

The rules physics are unchanged from the previous prototype revision, so the existing 232 checks keep their original meaning.

## Camera stability

The chase camera no longer snaps directly behind the car every step. It keeps its own smoothed yaw (3.6/s), horizontal focus (7/s), height (9/s) and follow distance (2.5/s, 15 m plus 1 m while the wings are deployed). While parked it holds its framing. On retry or a teleport it snaps back to the chase start `(0, 6.2, -15)` in one step. A short damped vertical shake (0.32 s on touchdown, 0.45 s on crash) gives weight without moving the horizon; the horizon stays level. The fixture test checks per-step camera movement (`< 1.2 m`), per-step yaw change (`< 0.08 rad`), minimum height, follow distance range and level horizon under oscillating flight inputs, and the retry snap.

## Launch countdown

The countdown shows 3 → 2 → 1 with a per-second pop (1.22 → 0.90 scale), colour steps from yellow to orange, and a subtitle line: `GET READY · PROPS SPOOLING · WINGS STOWED`, then `RAMP RUN · LAUNCH IS AUTOMATIC · HOLD ON` when launch starts. Propellers spool up and wings stay stowed as before. The fixture test checks the digit sequence, pulse settle/repop, colour change and launch banner.

## Compact flight HUD

A small panel at the top right (304 × 178 px, shown in launch and flight, hidden otherwise) shows:

- `SPEED` in km/h (red when outside landing speed limits);
- `ALT` in metres;
- `WINGS` status: `STOWED`, `DEPLOYING n%`, `DEPLOYED`, `RETRACTING n%`;
- `GUIDE` landing hint and a second line with `RUNWAY IN n m · OFFSET ±x.x m` or `OVER RUNWAY · OFFSET ±x.x m` (launch shows `HOLD ON` and `RAMP RUN · LAUNCH IS AUTOMATIC`).

Guidance comes from `first_in_dright_rules.gd:landing_guidance()`: alignment first (`TURN RIGHT` / `TURN LEFT`), then course offset (`EASE RIGHT` / `EASE LEFT`), glide path (`DESCEND`, `CLIMB – TOO LOW`, `FLARE – EASE UP`), sink-rate warning (`PULL UP – SINK RATE`), speed (`SLOW DOWN` / `SPEED UP`), overshoot (`OVERSHOOT – TURN BACK`) and `LAND NOW`. The top-left status panel and bottom dialogue panel stay as before.

## Landing feedback

- `evaluate_touchdown()` now adds `runway_offset` and a `grade` to the landing report: `BUTTER` (sink ≤ 2 m/s, offset ≤ 4 m, alignment ≤ 0.08), `SMOOTH` (sink ≤ 3.5 m/s, offset ≤ 8 m) or `FIRM`. Failed touchdowns keep an empty grade.
- On touchdown the scene spawns a short effect word (`BUTTER!` / `SMOOTH!` / `FIRM!`) with four light dust puffs at the wheels (cleared after 1.6 s or on retry) and a brief camera dip.
- The success PR screen repeats the grade with sink rate, speed and runway offset.

## PR screens after each attempt

Every attempt ends on a front-page PR card that uses the provisional PR content pack. The card is hidden in every other state, sits above the dialogue panel, and the big terminal banner steps aside so they do not overlap.

| Outcome | Card mode | Colour | Headline source | Extra content |
| --- | --- | --- | --- | --- |
| Successful landing | `success` | green card, green border, `SPECIAL EDITION · SUCCESS · CLEAN LANDING · ATTEMPT n` | `headlines.success`, alternating by attempt | landing grade, sink, speed, runway offset, `slogans` rotation |
| Crash (off runway, obstacle, bounds, bad landing) | `failure` | red card, red border, `ABORT EDITION · FAILURE · NO FLIGHT RECORDED · ATTEMPT n` | `headlines.failure` | `OUTCOME CRASH · Reason: <reason>`, `slogans` rotation |
| Bad PR (crash in the press zone) | `bad_pr` | dark red-brown card, red border, `SPECIAL EDITION · FAILURE · BAD PR · BUILDING DAMAGE · ATTEMPT n` | `headlines.building_damage` | `OUTCOME BAD PR · Reason: <reason>`, `slogans` rotation |

All cards use the masthead `THE DRIGHT DAILY · FRONT PAGE` and the prompt `SUCCESS — Enter / Space / R: fly again` or `FAILURE — Enter / Space / R: fly again`. `Enter`, `Space`, `R`, gamepad `A`/`Start` or `B`/`Back` retries from any of them.

## PR content pack and spelling

The provisional pack from `feat/first-in-dright-pr-assets` is merged unchanged in structure: slogans, event signage, press releases, countdown announcements and headline groups (`success`, `failure`, `building_damage`). It is copied byte-identically to `first_in_dright/data/pr_assets.json` so the standalone prototype can load it from `res://`; the fixture test compares the two files.

Spelling fix: `headline-success-002` had `INTact`; it is now `INTACT`, so every headline is in capitals. A regression test in `tests/test_pr_assets.py` (`test_spelling_regressions`) checks that the pack never misspells `Dright` and that every `First in ...` phrase is `First in Dright`; the Godot fixture repeats those checks on the prototype copy. The USDZ countdown announcements, signage and press releases are integrated into the pack and validated, but the prototype currently displays only the headlines and slogans on the PR screens.

## Imported Dright Sunchaser asset

| Item | Value |
| --- | --- |
| Source | `art/dright-solar-car` at `9775529f1aa44f61e67d0a86e167800f9d924557`, path `godot/gameplay_core/art/dright/dright_solar_car.tscn` |
| Imported copy | `godot/station_trial/first_in_dright/assets/dright_sunchaser/dright_solar_car.tscn` |
| Integrity | Byte-identical copy, SHA-256 `5b24f73f8d0461b7b61c29d4dd9d4834ba5021cb77438dd7bd16eab3a48819b6`; fixture test compares the two files |
| Provenance note | `assets/dright_sunchaser/PROVENANCE.md` |
| Pivots kept | All 15: 4 wheels, 2 wings, 2 ailerons, 4 propellers, 2 elevators, 1 rudder |
| LODs kept | Every pivot keeps `LOD0` (visible to 36 m) and `LOD1` (visible from 36 m) |

The asset root is instanced as `DrightSunchaser` in `first_in_dright.gd`. It keeps its neutral transform (origin at ground centre, `+Z` forward) and is moved by the rules pose.

## Animation wiring

`first_in_dright_rules.gd` stays a pure deterministic controller. `first_in_dright.gd` copies its animation values to the 15 separate pivots every physics step.

| Controller state | Rules value | Asset pivots | Mapping |
| --- | --- | --- | --- |
| Wheel rolling | `wheel_angle` (rad) | `Wheels/Wheel_FL/FR/RL/RR` | `rotation.x = wheel_angle`. Advances from `speed / 0.30 m` during launch and flight (35 % free-spin). Stops in landed, crash and bad PR. |
| Wing deployment | `wing_deploy` (0..1) | `Wings/Wing_L`, `Wings/Wing_R` | `rotation.z = fold_angle_deg × (1 − wing_deploy)`; `-80°` on the left, `+80°` on the right. Stowed on the pad and ramp, deploys at 2.5/s in flight, retracts at 1.6/s after landing or crash. |
| Propeller spin | `prop_angle` (rad), `prop_spin` (0..1) | `Wings/Wing_L/Prop_Wing_L`, `Wings/Wing_R/Prop_Wing_R`, `Propellers/Prop_Rear_L`, `Propellers/Prop_Rear_R` | `rotation.z = prop_angle`. Spin target 0.2 countdown, 0.55 launch, 0.7–1.0 flight, 0 landed or crashed. |
| Ailerons | `aileron` (−1..1) | `Wings/Wing_L/Aileron_L`, `Wings/Wing_R/Aileron_R` | `rotation.x = ±18° × aileron` (differential). |
| Elevators | `elevator` (−1..1) | `TailControls/Elevator_L`, `Elevator_R` | `rotation.x = 16° × elevator`. |
| Rudder | `rudder` (−1..1) | `TailControls/Rudder` | `rotation.y = 20° × rudder`, with `rudder = 0.6 × steer`. |

## Gameplay collision

- **Driving (ground/ramp, `STATE_LAUNCH`):** `drive_hit_test()` tests a grounded footprint box (half extents 1.0 × 0.95 × 2.25 m) against course bounds and the four generic obstacles.
- **Flight (`STATE_FLIGHT`):** `flight_hit_test()` tests 8 sphere probes: centre (r 0.85), nose (0.45), tail (0.45), tail fin (0.30), two mid-wing probes (0.40) and two wing-tip probes (0.35). Probes rotate with pitch and yaw; wing probes interpolate from the roof hinge (x = 0.64) to the deployed tip (x = 2.95) with `wing_deploy`.
- A hit or bound leaving ends the run through `_fail()` / touchdown logic, choosing bad PR inside the press zone and a plain crash elsewhere.

## Reset behaviour

`retry()` resets every mission and animation value (position, velocity, yaw, pitch, speed, grounded, failure reason, landing report, countdown, `wheel_angle`, `wing_deploy`, `prop_angle`, `prop_spin`, `aileron`, `elevator`, `rudder`). The scene then mirrors that to the pivots, clears the transient effects, hides the PR screen, snaps the camera back to the chase start and returns to countdown after the retry delay. The input shaper resets whenever the mission is not in flight. `attempts` is kept across retries as the attempt counter, by design.

## Verification

```sh
godot --headless --path godot/station_trial --script res://tools/test_first_in_dright.gd
# PASS: First in Dright fixtures - 350 checks passed, 0 failed
python -m unittest tests/test_pr_assets.py
# Ran 15 tests ... OK
python tools/validate_pr_assets.py
# Validation passed
```

The suite contains **350 checks: the original 232 checks are all preserved and pass, plus 118 new checks**:

- original: dialogue data, countdown and ramp launch, landing conditions, collisions, bad PR, ceiling clamp, repeatable retries, scene integration, asset import (byte identity, 15 pivots, LOD ranges, labels), animation rules, mode collision, the deterministic animation and reset cycles (`flight, landed, flight, crash, flight, landed, flight, crash` with identical reset snapshots), and no campaign save or main-scene references;
- PR pack: parses, required sections, three headline groups, prototype copy equals repo `data/pr_assets.json`, no `Dight` typo, every `First in ...` is `First in Dright`, headlines all capitals, fixed `INTACT` headline;
- input shaping: deadzone, keyboard ramp in, faster release, return to centre, stick expo finer near centre, full deflection exactly 1, negative pitch/throttle, control keys, reset;
- landing guidance and feedback: every hint branch (descend, turn left/right, ease left/right, climb, land now, pull up, slow down, speed up, overshoot), BUTTER/SMOOTH/FIRM grades, offset field, failed touchdown has no grade, autopilot grading, scene landing effects, grade word, camera dip, effect clear;
- countdown, HUD and PR screens: digits 3-2-1 and pulse/colour, launch banner, launch and flight HUD fields (speed, altitude, wing status, guide, range), runway-distance and over-runway guidance, HUD hidden after landing, success PR content/style, hidden on retry, failure PR content/style, bad PR building-damage headline, distinct success and failure screens;
- camera: smooth position and yaw steps, height, follow distance, level horizon, retry snap to chase start, settled framing during countdown, shake decay;
- **real player-controlled input:** a live scene without `input_override` is driven only by injected `InputEventKey` and `InputEventJoypadButton` / `InputEventJoypadMotion` events through `Input.parse_input_event`: `Enter` starts the mission through `_unhandled_input`, arrow keys fly an autopilot approach and land on the runway, the HUD is live, the success PR screen shows; gamepad `A` retries after the attempt, then the left stick dives the second attempt to a crash and the failure PR screen shows. The test asserts the shaping ramps the held keys (`steer` point, min pitch < -0.9).

The earlier scripted scene cycles still use `input_override` as a deterministic white-box path; the real-input test is the separate end-to-end input-path check. No check failed. Not covered: a human sitting at the keyboard (the input is injected into the real input layer, not typed by a person), controller hardware variance, comfort of the camera feel, audio (none exists), and collisions beyond the four generic obstacles and course bounds.

## Captured evidence

Both clips are re-recorded from the current build with Godot's Movie Maker in the GL Compatibility renderer using `capture/capture_demo.tscn`. The capture driver sends **real keyboard events** (`Enter` to start, arrow keys to fly) through `Input.parse_input_event`; the mission runs its own physics with no input override. Converted from AVI to H.264 MP4 with ffmpeg; extracted frames were inspected to confirm the countdown, flight HUD, guidance and both PR screens.

| File | Duration | Outcome |
| --- | --- | --- |
| `godot/station_trial/first_in_dright/capture/first_flight_success.mp4` | 14.2 s, 1280 × 720, 30 fps | Key-driven briefing → countdown → launch → flight → runway landing at `(0.0, 0.0, 184.6)`, `Attempts: 0`. Shows countdown subtitle, `LAUNCH!`, compact flight HUD (`WINGS STOWED` → `DEPLOYED`, `GUIDE LAND NOW`), landing grade `BUTTER` (sink 1.8 m/s, speed 72 km/h, offset +0.0 m) and the green success PR front page. |
| `godot/station_trial/first_in_dright/capture/first_flight_failure.mp4` | 10.0 s, 1280 × 720, 30 fps | Key-driven briefing → countdown → launch → flight, `Down` key held to dive → crash at `(0.0, 0.0, 83.8)` with `Reason: off_runway`. Shows the flight HUD during launch, the red failure PR front page (`ABORT EDITION · FAILURE`, headline from `headlines.failure`, slogan from the pack). |

Re-record with:

```sh
godot --path godot/station_trial --rendering-method gl_compatibility \
  --write-movie /tmp/first_in_dright_success.avi --fixed-fps 30 \
  res://first_in_dright/capture/capture_demo.tscn -- --mode=success
godot --path godot/station_trial --rendering-method gl_compatibility \
  --write-movie /tmp/first_in_dright_failure.avi --fixed-fps 30 \
  res://first_in_dright/capture/capture_demo.tscn -- --mode=failure
```

## Files

| Path | Role |
| --- | --- |
| `godot/station_trial/first_in_dright/first_in_dright.gd` | Mission scene: generic course, imported vehicle, input layer, animation mapping, camera, HUD, landing feedback, PR screens, effects |
| `godot/station_trial/first_in_dright/first_in_dright_rules.gd` | Deterministic arcade controller, mission states, animation values, collision, landing guidance and landing grade |
| `godot/station_trial/first_in_dright/first_in_dright_input.gd` | Keyboard/gamepad input shaping (deadzone, expo, ramps, reset) |
| `godot/station_trial/first_in_dright/first_in_dright.tscn` | Standalone mission scene (unchanged entry point) |
| `godot/station_trial/first_in_dright/data/first_in_dright_dialogue.json` | Mission dialogue and headings |
| `godot/station_trial/first_in_dright/data/pr_assets.json` | Review copy of the provisional PR content pack |
| `godot/station_trial/first_in_dright/assets/dright_sunchaser/` | Imported standalone asset and provenance note |
| `godot/station_trial/first_in_dright/capture/` | Real-keyboard capture driver scene and the two MP4 clips |
| `godot/station_trial/tools/test_first_in_dright.gd` | Headless fixture test (350 checks) |
| `data/pr_assets.json`, `tools/validate_pr_assets.py`, `tests/test_pr_assets.py` | Provisional PR content pack, validator and Python tests (merged from `feat/first-in-dright-pr-assets`) |
| `godot/gameplay_core/art/dright/` | Original art source, builder, audit and screenshots (from `9775529`) |

## Known limits

- The prototype is not linked from the city, the campaign or `project.godot`'s main scene; nothing is integrated into Richmond yet.
- The real-input test and the capture driver inject keyboard/gamepad events through Godot's input system; a human playtest on physical hardware is still a gameplay-review step.
- The flight probes are simple spheres and the driving collider is one box; there are no per-triangle or wheel-level colliders.
- The vehicle sits at the rules ground point; on the ramp the wheels slightly intersect the lip at the transition. Visual only.
- The PR screens use the pack's headlines and slogans; event signage, press-release bodies and long countdown announcements stay in the pack for later UI work.
- Capture clips are silent (the prototype has no audio) and run with a scripted autopilot driving real key presses.
