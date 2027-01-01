# First in Dright prototype

Status: **fixtures and captures pass on the owner machine** (Godot 4.7.2, GL Compatibility). The prototype stays in its own generic test environment. This branch adds no city content, no campaign save changes and no change to the playable scene or its start scene.

- Branch: `feat/first-in-dright-prototype`
- Base: `47cc962` plus `art/dright-solar-car` at `9775529` (imported vehicle asset)
- Prototype folder: `godot/station_trial/first_in_dright/`
- Fixture test: `godot/station_trial/tools/test_first_in_dright.gd`
- Capture videos: `godot/station_trial/first_in_dright/capture/`

## Run

```sh
# Play the standalone prototype (does not start the city or the campaign)
godot --path godot/station_trial res://first_in_dright/first_in_dright.tscn

# Deterministic headless fixtures (232 checks)
godot --headless --path godot/station_trial --script res://tools/test_first_in_dright.gd
```

Controls in flight: `W` / `S` throttle, `A` / `D` turn, `Up` / `Down` climb or dive. `Enter`, `Space` or `R` advance briefing and retry after landing, crash or bad PR. The mission writes no save file and never touches `pilot_campaign`, `pilot_profiles`, `pilot_checkpoints` or `pilot_start.tscn`; the fixture test asserts this.

## Imported Dright Sunchaser asset

| Item | Value |
| --- | --- |
| Source | `art/dright-solar-car` at `9775529f1aa44f61e67d0a86e167800f9d924557`, path `godot/gameplay_core/art/dright/dright_solar_car.tscn` |
| Imported copy | `godot/station_trial/first_in_dright/assets/dright_sunchaser/dright_solar_car.tscn` |
| Integrity | Byte-identical copy, SHA-256 `5b24f73f8d0461b7b61c29d4dd9d4834ba5021cb77438dd7bd16eab3a48819b6`; fixture test compares the two files |
| Provenance note | `assets/dright_sunchaser/PROVENANCE.md` |
| Pivots kept | All 15: 4 wheels, 2 wings, 2 ailerons, 4 propellers, 2 elevators, 1 rudder |
| LODs kept | Every pivot keeps `LOD0` (visible to 36 m) and `LOD1` (visible from 36 m) |

The asset root is instanced as `DrightSunchaser` in `first_in_dright.gd`. It keeps its neutral transform (origin at ground centre, `+Z` forward) and is moved by the rules pose, so the model sits on the ground plane and the ramp directly. The old box placeholder vehicle was removed.

## Animation wiring

`first_in_dright_rules.gd` stays a pure deterministic controller and now exposes animation values. `first_in_dright.gd` copies those values to the 15 separate pivots every physics step; it adds no flight logic of its own.

| Controller state | Rules value | Asset pivots | Mapping |
| --- | --- | --- | --- |
| Wheel rolling | `wheel_angle` (rad) | `Wheels/Wheel_FL/FR/RL/RR` | `rotation.x = wheel_angle`. Advances from `speed / 0.30 m` during launch (full) and flight (35 % free-spin). Stops in landed, crash and bad PR. |
| Wing deployment | `wing_deploy` (0..1) | `Wings/Wing_L`, `Wings/Wing_R` | `rotation.z = fold_angle_deg × (1 − wing_deploy)`; stores `-80°` on the left and `+80°` on the right. Stowed on the pad and ramp, deploys at 2.5/s in flight (about 0.4 s), retracts at 1.6/s after landing or crash. |
| Propeller spin | `prop_angle` (rad), `prop_spin` (0..1) | `Wings/Wing_L/Prop_Wing_L`, `Wings/Wing_R/Prop_Wing_R`, `Propellers/Prop_Rear_L`, `Propellers/Prop_Rear_R` | `rotation.z = prop_angle`. Spin target: 0.2 in countdown, 0.55 in launch, 0.7–1.0 in flight (higher with throttle), 0 when landed or crashed. |
| Ailerons | `aileron` (−1..1) | `Wings/Wing_L/Aileron_L`, `Wings/Wing_R/Aileron_R` | `rotation.x = ±18° × aileron` (differential). Follows steer in flight, centres otherwise. |
| Elevators | `elevator` (−1..1) | `TailControls/Elevator_L`, `Elevator_R` | `rotation.x = 16° × elevator`. Follows pitch input in flight, centres otherwise. |
| Rudder | `rudder` (−1..1) | `TailControls/Rudder` | `rotation.y = 20° × rudder`, with `rudder = 0.6 × steer`. Centres otherwise. |

Wing-mounted propellers hang under their wing pivots, so they fold with the wings. All pivots keep their neutral transforms in the saved asset scene; the prototype poses them at run time. The HUD stats line now shows `Wings %` and `Props %` so the state is visible in play and in the captures.

## Gameplay collision

Collision is simple and deterministic, and differs by mode:

- **Driving (ground/ramp, `STATE_LAUNCH`):** `drive_hit_test()` tests a grounded footprint box (half extents 1.0 × 0.95 × 2.25 m around the car) against the course bounds and the four generic obstacles. A hit or out-of-bounds ends the run through the existing `_fail()` path, which picks bad PR inside the press zone and a plain crash elsewhere. The scripted ramp path is clear, so normal launches are unchanged.
- **Flight (`STATE_FLIGHT`):** `flight_hit_test()` tests 8 sphere probes: body centre (r 0.85), nose (0.45), tail (0.45), tail fin (0.30), two mid-wing probes (0.40) and two wing-tip probes (0.35). Probes rotate with pitch and yaw, and the wing probes interpolate from the roof hinge (x = 0.64) to the deployed tip (x = 2.95) with `wing_deploy`. A wing tip can therefore hit an obstacle or leave the course bounds while the body clears it.
- Ground contact keeps the existing touchdown rules (runway bounds, yaw, pitch, sink rate, speed). The ceiling clamp is unchanged.

The fixture test checks a driving-box obstacle hit and footprint bounds; a flight hit where only the wing tip touches the press stand while the body clears it; the same spot clearing with wings folded; probe rotation with yaw; and a wing-tip out-of-bounds failure.

## Reset behaviour and verification

`retry()` resets the mission and every animation value: position, velocity, yaw, pitch, speed, grounded, failure reason, landing report, countdown, `wheel_angle`, `wing_deploy`, `prop_angle`, `prop_spin`, `aileron`, `elevator`, `rudder`. The scene then mirrors that to the pivots, clears the transient crash effects and returns to countdown after the retry delay. While parked in the landed state the wings retract, propellers stop and control surfaces centre without a retry; while crashed the propellers stop, wings retract and surfaces centre. `attempts` is kept across retries as the attempt counter, by design.

Verification command and result:

```sh
godot --headless --path godot/station_trial --script res://tools/test_first_in_dright.gd
# PASS: First in Dright fixtures - 232 checks passed, 0 failed
```

The 232 checks cover:

- the original prototype fixtures: dialogue data, countdown and launch transitions, landing conditions, collisions, bad PR, ceiling clamp, repeatable retries and the real-time scene integration test;
- asset import: byte-identical to the art branch, all 15 pivots present, each keeps LOD0/LOD1 with the 36 m ranges, pivot metadata and branding labels intact;
- animation rules: props spool up in countdown, wheels turn on the ramp, wings stay stowed until flight then deploy within 0.5 s, wheels and props advance in flight, control surfaces follow steering/pitch and recentre, landing retracts wings and stops props and wheels, retry zeroes every animation value;
- collision by mode as listed above;
- scene-level animation and repeated cycles: the scene is stepped deterministically (physics processing off) through a scripted drill (steer, throttle and pitch input for 30 frames, checking the actual aileron, elevator, rudder, wing, wheel and propeller node rotations), a dive crash, then four full cycles: success, crash, success, crash. Each cycle launches, reaches flight with wings deployed, lands on the yellow runway or dives into a crash, is retried, and resets. Every retry returns an identical reset snapshot (rules, vehicle transform, all 15 pivot transforms, zero effects). The state sequence is `flight, landed, flight, crash, flight, landed, flight, crash`; attempts count from 1 to 5; environment nodes, project `run/main_scene` and the campaign save fingerprint stay unchanged.

Not covered by the fixtures: real keyboard input feel, audio (there is none), camera comfort, and collision against anything other than the four generic obstacles and the course bounds.

## Captured evidence

Both clips were recorded with Godot's Movie Maker from the real GL Compatibility renderer on the owner machine using `capture/capture_demo.tscn` (scripted input, no keyboard). They were converted from the raw AVI to H.264 MP4 with ffmpeg; frames were inspected to confirm the vehicle, HUD and animation states.

| File | Duration | Outcome |
| --- | --- | --- |
| `godot/station_trial/first_in_dright/capture/first_flight_success.mp4` | 15.1 s, 1280 × 720, 30 fps | One uninterrupted briefing → countdown → launch → flight → landing at `(0.0, 0.0, 204.9)` on the runway, `Attempts: 0`, `TOUCHDOWN!`. HUD shows Wings 0 % → 100 % → 0 % and Props 55 % → 70 % → 0 %. |
| `godot/station_trial/first_in_dright/capture/first_flight_failure.mp4` | 9.9 s, 1280 × 720, 30 fps | Briefing → countdown → launch → flight → full dive, crash at `(0.0, 0.0, 83.8)` with `Reason: off_runway`. HUD shows Wings 12 % retracting and Props 0 % during the `SPLAT!` state. |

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
| `godot/station_trial/first_in_dright/first_in_dright.gd` | Mission scene: generic test course, imported vehicle, animation mapping, HUD, effects |
| `godot/station_trial/first_in_dright/first_in_dright_rules.gd` | Deterministic arcade controller, mission states, animation values, mode collision |
| `godot/station_trial/first_in_dright/first_in_dright.tscn` | Standalone mission scene (unchanged entry point) |
| `godot/station_trial/first_in_dright/data/first_in_dright_dialogue.json` | Mission dialogue and headings |
| `godot/station_trial/first_in_dright/assets/dright_sunchaser/` | Imported standalone asset and provenance note |
| `godot/station_trial/first_in_dright/capture/` | Capture driver scene and the two MP4 clips |
| `godot/station_trial/tools/test_first_in_dright.gd` | Headless fixture test |
| `godot/gameplay_core/art/dright/` | Original art source, builder, audit and screenshots (from `9775529`) |

## Known limits

- The prototype is not linked from the city, the campaign or `project.godot`'s main scene.
- The flight probes are simple spheres and the driving collider is one box; there are no per-triangle or wheel-level colliders.
- The vehicle sits at the rules ground point; the ramp pitch rotates about ground centre, so wheels slightly intersect the ramp lip at the transition. This is visual only.
- Capture clips are silent (no audio exists in the prototype) and use scripted inputs, not a human playthrough.
