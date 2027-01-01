# SUAV Curb and Off-Road Transitions

Branch: `fix/suav-curb-and-offroad-transitions` (from `ec8401c`).
Scope: production controller `godot/station_trial/free_drive.gd` on the cooked city
(`res://assets/rva_gis/pilot/richmond_free_drive.tscn`). No road network edit.
No invisible safety floor, no disabled collision, no terrain flattening.

## Reproduced failure

Site `n22_e6_neg`: edge `osm/way/6033095/6`, street North 22nd Street,
sgn -1, mid `(952.201, -1381.009)`, outward `(-0.780469, -0.625194)`.
Grass starts 6.0 m out from the centerline and meets a `PedestrianPavement`
sidewalk top 0.26-0.30 m over `TerrainCollision`.

Baseline controller contact reported by `verify_suav_transitions.gd`:

- `PedestrianPavement@0.30 n=(-0.60, 0.65, -0.46)`: the curb edge contact
  sits at ~0.30 m and its normal.y is ~0.65, so it is not skipped by the
  `n.y >= 0.7` floor rule.
- Old curb skip: `col.get_position().y - body.position.y <= 0.30`.
  Body offset and rounding push the curb contact just over 0.30, so the
  curb is treated as a wall. The truck reflects off it.

Baseline harness failures (65 of 68 passes, `reports/suav_transitions_baseline.json`):

| Run | Result | Min speed | Progress | Off-floor ticks |
| --- | --- | --- | --- | --- |
| `grass->walk->road d2.0` | bounce, off-floor | -1.83 m/s | 8.10 m (pass) | 31 |
| `grass->walk->road d5.0` | bounce | -3.12 m/s | 11.14 m (pass) | 6 |
| `grass->walk slow gas0.3` | not reached, bounce, stuck 15 | -1.71 m/s | 3.35 m of 5.5 m | 12 |

Earlier diagnostic probe at the same site also recorded the curb contact at
0.30 m and speed reversal of -1.14 m/s for `d2.0` and -1.71 m/s for slow gas.
This is a controller defect, not a terrain defect: the step height and normal
are normal curb values.

## Controller fix

In `godot/station_trial/free_drive.gd`:

- `WALL_STEP_HEIGHT := 0.30` stays the skip height for every collider,
  including walls, buildings, props and test barriers.
- `WALKABLE_STEP_HEIGHT := 0.36` applies only when
  `_is_walkable_step_collider(col)` is true: `BASE_ROAD`, `SIDEWALK_LAYER`,
  `METRO_ROAD`, or a collider named `TerrainCollision`.
- The slide contact loop chooses the limit per collider:
  `var step_limit := WALKABLE_STEP_HEIGHT if _is_walkable_step_collider(col) else WALL_STEP_HEIGHT`.

Nothing else changed: acceleration, braking, steering, top speed, collisions,
recovery, capsule shapes and road support are untouched.

## Regression harness

`godot/station_trial/tools/verify_suav_transitions.gd` (SceneTree script) drives
the production controller across five cooked curb sites:
`grace_e1`, `franklin_e6`, `n20_e1`, `n22_e1_neg`, `n22_e6_neg`.

Cases per site:

- road -> sidewalk -> grass at angles 90/60/30/20 deg (full sites) or 90/45 deg,
  from rest and at 6 and 10 m/s (full) or 8 m/s.
- grass -> sidewalk -> road from 2 m and 5 m behind the curb, and slow grass
  approach with gas 0.3.
- sidewalk -> grass and sidewalk -> road from rest and at 5 m/s.

Per tick it records slide contacts (collider name and layer, normal, height),
wheel and body support, wheel height span, center height step, body vertical
step, speed and reverse speed. It disables ambient pedestrians for determinism.
Pass rules: target reached, no speed < -0.5 m/s, stuck <= 45 ticks, unsupported
<= 30 ticks, off-floor <= 20 ticks, wheel span <= 0.45 m, no contact with a
non-walkable collider. It writes JSON to `RVA_SUAV_TRANSITIONS_REPORT` and
exits non-zero on a failure.

Run command (from the worktree root):

```sh
APPDATA=<temp dir> RVA_TRAFFIC_TRIAL=0 \
RVA_SUAV_TRANSITIONS_REPORT=<worktree>/reports/suav_transitions.json \
../../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe \
  --headless --fixed-fps 60 --path godot/station_trial \
  --script res://tools/verify_suav_transitions.gd
```

Results:

- Fixed controller: 68 of 68 runs pass (`reports/suav_transitions.json`).
  Max stuck 2 ticks, unsupported 0, off-floor 14, wheel span 0.434 m,
  body step 0.17 m. No bounce at any site.
- Baseline controller (temporarily reverted): 65 of 68 pass. The three
  `n22_e6_neg` grass-return runs fail as shown above.

Structural test: `python -m unittest tests.test_suav_transitions -v` (4 tests pass).

## Road geometry handoff for Astra

No road network file was changed.

Site: `n21_e8_gap`, edge `osm/way/6034843/8`, street North 21st Street,
sgn -1, mid `(-125.4188, -200.1775)`, outward `(-0.783492, -0.621402)`.

Cross-section probe (`probe_suav_geometry.gd`, findings only):

- At mid shift: road ends at 4.25 m. Exposed `TerrainCollision` strip from
  4.25 to 4.75 m (terrain y 26.164, -0.134 below road y 26.298).
  `PedestrianPavement` begins at 4.75 m (y 26.426, +0.262 over terrain).
- At shifts +8 m and -8 m: direct road -> sidewalk at 4.75 m (+0.140), then
  sidewalk -> terrain drop at 6.5 m (-0.275 / -0.270).

Cause: a localized 0.25-0.5 m gap where road and sidewalk do not overlap,
exposing lower terrain at the curb. Driving across it still passes with the
controller fix, but the curb profile is not continuous. This needs a road or
sidewalk overlap change by the road owner.

The ambient pedestrian that caused a false bounce at this site in probing was
not a curb issue. Harness runs disable ambient pedestrians.

## Clips

Real-render 1280x720, 60 fps, 200 frames, same site `n22_e6_neg`, grass start
2 m behind curb, gas 1.0 for 140 frames:

- `reports/suav_clips/suav_n22_e6_grass_return_before.mp4`:
  baseline. Telemetry: progress at frame 60 = 0.41 m, frame 100 = 0.29 m,
  end = 0.30 m, min speed -1.14 m/s, end speed 0.0. Truck bounces and stops at
  the curb.
- `reports/suav_clips/suav_n22_e6_grass_return_after.mp4`:
  fixed. Telemetry: progress at frame 60 = 2.10 m, frame 140 = 15.98 m,
  end speed 11.62 m/s. Truck crosses the sidewalk onto the road.

The PNG frame folders (`after`, `before`) and their telemetry JSON files were
removed after encoding; the telemetry values are quoted above.

## Existing vehicle and recovery checks

Run headless on the fixed controller unless noted:

| Check | Result |
| --- | --- |
| `test_pilot_recovery.gd` | PASS, 97 checks |
| `verify_pilot_recovery.gd` | PASS, 52 checks |
| `verify_suav_drive.gd` | PASS |
| `verify_north21_mobility.gd` | PASS (drive_recovery 3.38 m and 3.45 m) |
| `verify_vehicle_interaction.gd` | PASS |
| `verify_franklin_permit.gd` | PASS |
| `verify_church_hill_mobility.gd` | PASS with windowed renderer (post-reentry 3.42 m and 3.38 m); headless timed out after 500 s |
| `verify_free_drive.gd` | FAIL: photo-reviewed facade 746447795 misaligned at (110.1406, 47.82322, -286.5236). Same failure on baseline controller, so pre-existing and unrelated to this change. |
| `python -m unittest tests.test_vehicle_drive_recovery` | ERROR in setUpClass: `_const` regex cannot parse `const TOP_SPEED := 60.0 / 2.23694`. Pre-existing. The test also expects `ACCELERATION == 4.0` while production is 6.2. |
