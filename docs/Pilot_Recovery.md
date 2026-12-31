# The Pilot — Player and Vehicle Recovery

The recovery system restores the last genuinely safe pose after a vehicle is
overturned, a player is stuck, a player or vehicle falls through terrain, or a
pose becomes inaccessible. It only moves the pose, camera and HUD message.
Campaign, mission, inventory, permit and GPS state are not changed.

## Player control

- Press `T` (input action `recover`) on foot or in SUAV to recover to the last
  safe position for the current mode.
- Automatic recovery runs for an overturned vehicle and for the existing
  falling-through-terrain checks (vehicle below the world or non-finite pose,
  and the on-foot fall safeguard).
- On the river the key shows a message and does nothing; `R` still returns to
  the launch.
- If no safe pose is currently valid, the pose does not change and the HUD
  shows `Recovery failed - no clear safe position.`

## How positions are validated and recorded

`godot/station_trial/pilot_recovery.gd` holds the rules. Free Drive calls it
from `free_drive.gd`; it is not a second movement controller.

- Vehicle: four wheel probes must hit road, sidewalk or named terrain
  collision with a walkable normal and consistent heights. Layer 1 building
  bodies (`Dock`, roofs, landmark colliders) are never accepted as wheel
  support; the clearance box must not overlap buildings, guardrails, parked
  vehicles or other obstacles. Traffic is checked against real visible traffic
  footprints: an oriented separating-axis test with a `0.35 m` margin and a
  `2.6 m` height band. Adjacent-lane traffic and traffic on a bridge above or
  below the pose do not block a clear spot; traffic within the footprint does.
- Player: a walkable ground probe must match the feet height; the standing
  capsule must be clear of buildings, obstacles and traffic (circle against
  the same oriented traffic footprints and height band).
- Poses with no collision below are rejected as `unavailable_collision`; a
  pose floating above real collision is `invalid_position`.
- Safe poses are recorded every `0.15 s` (vehicle and player histories are
  separate, capped at 24 entries, spaced by at least `1.5 m`). Invalid poses
  are never recorded. On-foot history is also seeded immediately after
  `walker.step_out()` at session start and on truck exit, so an immediate `T`
  press has a valid safe pose without waiting for the next poll.
- Before a restore candidate is validated, the controller calls
  `load_now_critical(at)` on the streamer when available (`load_now(at)`
  otherwise) and waits two physics frames. Unloaded chunks therefore fail
  validation and older candidates are tried. If every candidate fails, the
  recovery fails without moving.
- `R` (reset to checkpoint) clears both histories and seeds the new vehicle
  position as safe.
- Exiting or re-entering SUAV does not clear either history.

## Logging: recovery events versus geometry defects

Events go to `user://pilot_recovery.jsonl` (one JSON object per line) and to
the console with the prefix `[pilot_recovery]`. Every entry has `event`,
`reason`, `mode`, `location` (`[x, y, z]`), `frame` and `time_ms`.

- `event: "recovery"` — an actual recovery action, with `outcome`
  (`restored` or `failed`), `restored_to`, `attempts` and, on failure,
  `failed_reason`. Reasons: `manual`, `stuck`, `overturned`, `inaccessible`,
  `fell_through_terrain`.
- `event: "geometry_defect"` — missing or broken collision or clearance at a
  location, with `context` set to `current_position` (for example a fall) or
  `restore_candidate` (an older safe pose that no longer validates, such as an
  unloaded or broken road). Reasons include `fell_through_terrain`,
  `invalid_position`, `unavailable_collision`, `wheel_unsupported`,
  `unsupported_slope` and `obstructed`. Transient traffic blocks are not
  defects.

Use `geometry_defect` locations to inspect and repair broken road or terrain
collision. Use `recovery` entries to audit where players needed help.

## Integration points

- `godot/station_trial/pilot_recovery.gd` — validation, history, restore,
  classification and logging.
- `godot/station_trial/free_drive.gd` — creates the system, records safe poses,
  registers the `recover` action, routes `T`, overturn, void and fall signals
  into `recover_to_safe()`, and applies restored poses through existing
  `walker.step_out()`, `update_street()`, `update_walk_camera()`,
  `update_drive_camera()` and `survey_stream.set_focus()`.
- `godot/station_trial/on_foot.gd` — keeps the local fall safeguard and emits
  `fell_through(from, to)` so Free Drive can log the defect and run validated
  recovery.
- `godot/station_trial/pilot_session.gd` — releases the `recover` action on
  session resume.

No changes are made to GPS, traffic behaviour, HUD styling, RC launchers or map
geometry.

## Verification

Headless fixture suite (no cooked assets required, deterministic synthetic
collision world with real `pilot_campaign.gd` save records):

```shell
godot --headless --path godot/station_trial --script res://tools/test_pilot_recovery.gd
```

On this machine the Godot 4.7.2 console binary is
`.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe` in the workspace
root.

Real-scene verification (requires cooked `res://assets/rva_gis/pilot/richmond_free_drive.tscn`
and assets; these stay Git-ignored):

```shell
godot --headless --path godot/station_trial --script res://tools/verify_pilot_recovery.gd
```

The real-scene check covers the seeded spawn history, collision-first streaming
during restore, the `T` action, automatic overturn and player fall recovery,
vehicle exit/re-entry history separation, immediate on-foot seeding, log
classification and preservation of campaign, permit, GPS and parcel state. It
uses ambient traffic off for the deterministic part, then loads a second world
with ambient traffic on: a real traffic node checks the production oriented,
height-aware traffic query, and a full recovery runs with real traffic loaded
and frozen for determinism plus a validated clear safe candidate.
