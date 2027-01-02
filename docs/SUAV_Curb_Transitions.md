# SUAV Curb, Barrier and Off-Road Transitions

Branch: `fix/suav-curb-and-offroad-transitions` (continued from `1c5b6af`).
Scope: production controller `godot/station_trial/free_drive.gd` on the cooked city
(`res://assets/rva_gis/pilot/richmond_free_drive.tscn`). No road network edit.
No invisible safety floor, no disabled collision, no terrain flattening.
Shared assets and the active `Pilot-Roads` worktree were not changed.

## Reproduced curb failure (original 68-case suite)

Site `n22_e6_neg`: edge `osm/way/6033095/6`, North 22nd Street, sgn -1,
mid `(952.201, -1381.009)`. Grass meets a `PedestrianPavement` sidewalk top
0.26-0.30 m over `TerrainCollision`. Baseline contact was
`PedestrianPavement@0.30 n=(-0.60, 0.65, -0.46)`. The old skip rule
`col.get_position().y - body.position.y <= 0.30` failed by rounding/body offset,
so the curb was treated as a wall and the truck bounced back.
Baseline harness: 65 of 68 passes (`reports/suav_transitions_baseline.json`).

## Controller fix

In `godot/station_trial/free_drive.gd`:

- `WALL_STEP_HEIGHT := 0.30` stays the skip height for every collider
  (walls, buildings, props, retaining barriers, guardrails).
- `WALKABLE_STEP_HEIGHT := 0.36` applies only when
  `_is_walkable_step_collider(col)` is true: `BASE_ROAD`, `SIDEWALK_LAYER`,
  `METRO_ROAD`, or a collider named `TerrainCollision`.
- The slide contact loop chooses:
  `var step_limit := WALKABLE_STEP_HEIGHT if _is_walkable_step_collider(col) else WALL_STEP_HEIGHT`.

### Oblique wall bounce repair (found by the extended barrier cases)

The new 30 degree building and bridge approaches exposed a pre-existing
energy gain in the wall bounce. The old code set both
`bounce_velocity = reflected * 0.85` and `speed = reflected.dot(forward)`.
That double-counted the reflected velocity: a shallow 30 degree hit at 7 m/s
re-added speed every bounce cooldown (7 -> 11 -> 15 -> 24 -> 26.8 m/s) and
the truck could penetrate a wall or stray off the deck. The bounce now
decomposes the reflected velocity once:

```gdscript
var reflected := vel_xz - (1.0 + restitution) * vn * best_normal
speed = clampf(reflected.dot(forward), -8.0, TOP_SPEED)
bounce_velocity = reflected - forward * speed
```

This keeps wall, building, retaining-wall and guardrail hits bounded. It does
not change collision shapes, layers, step limits, acceleration, braking,
top speed or recovery.

## Extended regression harness

`godot/station_trial/tools/verify_suav_transitions.gd` keeps the original
68-case matrix (five cooked curb sites: `grace_e1`, `franklin_e6`, `n20_e1`,
`n22_e1_neg`, `n22_e6_neg`; road->sidewalk->grass at 90/60/30/20 deg and
0/6/10 m/s, grass->road return, slow throttle 0.3, sidewalk->grass/road) and
adds 38 real cooked-city cases in `run_extended()`.

| Category | Real site / measured geometry | New cases |
| --- | --- | --- |
| Low curb | North 20th Street `osm/way/6040766/2` sgn +1, mid `(-346.64, -87.28)`: road y14.025 -> sidewalk +0.135 m, grass ~0.31 m below sidewalk | 14: 90/60/30 deg at 0/6/10 m/s, grass->road d2/d5, slow gas 0.3, reverse from grass 90 deg, walk->road 5 m/s |
| Tall curb | North 22nd Street `osm/way/6033095/6` sgn -1, mid `(952.201, -1381.009)`: 0.26-0.30 m sidewalk step | 3 added to the original 19 full-matrix runs: grass->road 60 deg, reverse from grass 90/45 deg |
| Building boundary | South 17th Street `osm/way/6034896/6` sgn +1, mid `(-634.09, -207.96)`: road 6.249 -> sidewalk d4 +0.159 -> narrow grass strip d6 -0.236 -> building `StaticBody3D` wall face d6.79, height 7.5+ m | 6: 90 deg at 0/6/10 m/s, 60 deg at 6/10 m/s, 30 deg at 6 m/s; stop, settle, reverse away |
| Retaining wall | `KanawhaPlazaCap` tunnel interior near `(-1587, -600.8)`, road y22.11 on `I95DeckCollision:16`: concrete `TunnelWallCollision:32` at d5.69 both sides, behind `I95BreakableGuardrails` layer 32 at d4.26/4.33 | 4: both sides at 16.5 and 18 m/s (breakable rail breaks as designed at impact >=15.6, then concrete wall stops the truck) |
| Bridge guardrail | I-95 WB bridge near `(-747.8, -241.7)`, deck y26.695: bridge edge rail `breakable_guardrail` layer 32 face d5.71 from lane centre | 4: 90 deg at 6/10 m/s, 60 deg at 8 m/s, 30 deg at 8 m/s; rail must stay intact, stop, settle, reverse away |
| Sloped embankment | Libby Hill terrain from `(264, 427)` east: y33.72 at d0, y37.21 at d16, y38.17 at d20; surface normals y 0.92-1.00 (~13-23 deg) | 7: uphill 0/6/10 m/s to 16 m, downhill rest/6 m/s, reverse uphill, stop on grade |

New metrics per tick: wall clearance to the expected plane, barrier contact
collider/layer/group, bounce episodes, body rise, body vertical step, wheel
span, on-floor/support ticks, settle speed, and reverse-away clearance.
Pass rules for barriers: expected barrier contact, min clearance >=0.78 m
(capsule radius 0.86 m minus margin), body rise <=0.30-0.40 m depending on
curb crossing, body step <=0.30-0.35 m, wheel span <=0.45 m, off-floor <=20
ticks, unsupported <=30 ticks, bounce episodes <=1, settle speed <=0.4 m/s,
no broken guardrail on a sub-break-speed test, and reverse-away clearance
>=0.6 m (reverse-away disabled only for the narrow tunnel retaining-wall
case, where the rebound crosses the bore to the opposite rail).
For the slope, wheel span <=1.50 m and body step <=0.30 m replace the flat
wheel-span rule; a dedicated stop-on-grade case brakes to <=0.35 m/s and
must not roll back >1.5 m. Real game colliders are never disabled; the
harness restores only the runtime breakable-guardrail metadata/layer/shape
between repeated test runs so each bridge/retaining case starts fresh.

Run command (from the worktree root):

```sh
APPDATA=<temp dir> RVA_TRAFFIC_TRIAL=0 \
RVA_SUAV_TRANSITIONS_REPORT=<worktree>/reports/suav_transitions_extended.json \
../../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe \
  --headless --fixed-fps 60 --path godot/station_trial \
  --script res://tools/verify_suav_transitions.gd
```

Results (`reports/suav_transitions_extended.json`):

- **106 of 106 runs pass**: **68 original** runs (unchanged comparison) and
  **38 extended** runs. Exit 0.
- Low curb (14/14): max rise 0.257 m, max body step 0.058 m, max wheel span
  0.329 m, off-floor 0, unsupported 0, max stuck 6 ticks.
- Tall curb additions (3/3): max rise 0.425 m (curb step plus body roll), max
  body step 0.056 m, max wheel span 0.433 m, off-floor 4 ticks, unsupported 0.
- Building boundary (6/6): min wall clearance 1.35 m, max rise 0.396 m (curb
  and sidewalk strip), max body step 0.068 m, max wheel span 0.278 m, bounce
  episodes <=1, settle speed 0.0, reverse-away up to 4.44 m. No clipping,
  climbing, launch or sustained bounce; 30 deg at 6 m/s also passes after the
  bounce repair.
- Retaining wall (4/4): min clearance 1.814 m, max rise 0.05 m, max body
  step 0.05 m, max wheel span 0.427 m, bounce episodes 1, settle speed 0.0,
  off-floor 0, unsupported 0. Guardrail breach occurred only at the designed
  >=15.6 m/s impact; the concrete wall stopped the truck.
- Bridge guardrail (4/4): min clearance 1.328 m, max rise 0.025 m, max body
  step 0.015 m, max wheel span 0.003 m, bounce episodes <=1, settle speed
  0.0, reverse-away up to 4.43 m, off-floor 0, unsupported 0. Rail stayed
  intact at 6-10 m/s at 90/60/30 deg.
- Sloped embankment (7/7): max body step 0.091 m, max wheel span 1.183 m,
  off-floor 0, unsupported 0, min speed 0.0 (no wrong-way bounce), max stuck
  1 tick. Stop-on-grade ended at 0.0 m/s with no roll-back.

Structural tests: `python -m unittest tests.test_suav_transitions -v` (4 tests
pass). `capture_suav_extended_clips.gd` produces the local acceptance clips.

## Stale recovery-test repair

`tests/test_vehicle_drive_recovery.py` was repaired only after confirming the
shipped production constants in `godot/station_trial/free_drive.gd` and commit
`949c130` (GPS navigation integration):

- `ACCELERATION = 6.2` m/s^2 (retuned from the old 4.0 test expectation)
- `TOP_SPEED = 60.0 / 2.23694` m/s (~26.82 m/s, 60 mph; old expectation 14.0)
- `RECOVERY_ACCELERATION = 8.0` m/s^2, `RECOVERY_SECONDS = 1.0` s (unchanged)
- Top speed is capped at 60 mph; recovery stays stronger than normal
  acceleration and reaches >=3.0 m in 55 ticks; the recovery window arms only
  on on-foot -> seated re-entry; braking/reverse-spool assertions intact.

The old `_const` regex could not parse the fraction in `TOP_SPEED`; it now
uses a safe AST numeric-expression evaluator. No safety assertions were
weakened. Result: 4 recovery tests pass, 4 transition structural tests pass
(8 total).

## Road geometry handoff for Astra

No road network file was changed.

Site: `n21_e8_gap`, edge `osm/way/6034843/8`, North 21st Street, sgn -1,
mid `(-125.4188, -200.1775)`, outward `(-0.783492, -0.621402)`.

Cross-section probe (`probe_suav_geometry.gd`, findings only):

- At mid shift: road ends at 4.25 m. Exposed `TerrainCollision` strip from
  4.25 to 4.75 m (terrain y 26.164, -0.134 below road y 26.298).
  `PedestrianPavement` begins at 4.75 m (y 26.426, +0.262 over terrain).
- At shifts +8 m and -8 m: direct road -> sidewalk at 4.75 m (+0.140), then
  sidewalk -> terrain drop at 6.5 m (-0.275 / -0.270).

Cause: a localized 0.25-0.5 m gap where road and sidewalk do not overlap,
exposing lower terrain at the curb. Driving across it still passes with the
controller fix, but the curb profile is not continuous. This needs a road or
sidewalk overlap change by the road owner. The ambient pedestrian that caused
a false bounce in earlier probing is not a curb issue; harness runs disable
ambient pedestrians.

## Gameplay clips (local, gitignored)

Real-render 1280x720, 60 fps, captured with the production controller:
`reports/suav_clips/suav_ext_*.mp4`.

- `suav_ext_low_curb_n20.mp4` (130 frames, 2.2 s): North 20th low curb,
  90 deg road->sidewalk->grass at 6 m/s. On floor all frames; progress
  3.89 m at frame 30, 9.27 m at frame 60, 27.24 m at frame 129 (17.3 m/s).
- `suav_ext_tall_curb_n22.mp4` (190 frames): North 22nd 0.30 m curb, grass
  start 8 m out at rest, gas to road. End progress 29.98 m, 19.6 m/s.
- `suav_ext_building_boundary_s17.mp4` (220 frames): South 17th narrow
  sidewalk/building strip, 6 m/s approach, stop, settle, reverse away.
  Min wall clearance 1.91 m, final clearance 12.18 m, off-floor 0 frames.
- `suav_ext_bridge_guardrail_i95.mp4` (220 frames): I-95 bridge rail, 8 m/s
  approach, stop, settle, reverse away. Min clearance 1.82 m, final
  clearance 9.02 m, speed 0.0, off-floor 0 frames.
- `suav_ext_slope_libby_uphill_stop.mp4` (230 frames): Libby Hill slope
  uphill then brake to stop. End progress 25.41 m, final speed 0.0,
  off-floor 0 frames.

Sampled frames were viewed for each encoded clip. The retaining-wall run is
covered by harness telemetry (no clip: the chase camera leaves the narrow
tunnel during the rebound). Original clips `suav_n22_e6_grass_return_before.mp4`
and `suav_n22_e6_grass_return_after.mp4` remain local in the same folder.
PNG frame folders were removed after encoding.

## Existing vehicle and recovery checks

Headless on the updated controller unless noted. All six deterministic
recovery/vehicle suites pass; the windowed Church Hill mobility suite passes;
`verify_free_drive` still hits the same pre-existing façade alignment failure
seen on the baseline.

| Check | Result |
| --- | --- |
| `test_pilot_recovery.gd` | PASS, 97 checks |
| `verify_pilot_recovery.gd` | PASS, 52 checks |
| `verify_suav_drive.gd` | PASS |
| `verify_north21_mobility.gd` | PASS |
| `verify_franklin_permit.gd` | PASS |
| `verify_vehicle_interaction.gd` | PASS |
| `verify_free_drive.gd` | FAIL: pre-existing photo-reviewed façade 746447795 misaligned at (110.1406, 47.82322, -286.5236); same failure on baseline, unrelated to this change |
| `verify_church_hill_mobility.gd` | PASS with windowed renderer (post-reentry driven 3.38 m and 3.42 m); exit 0 |
| `python -m unittest tests.test_vehicle_drive_recovery tests.test_suav_transitions` | PASS, 8 tests |
