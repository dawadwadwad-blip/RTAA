# First in Dright — campaign session adapter handoff for Astra

Branch: `feat/dright-mission-session-adapter` (from `df117f4`, the canonical
First in Dright prototype with the Sunchaser asset and animation wiring).

The adapter lets the campaign enter and leave the standalone First in Dright
mission without editing the mission scene, city geometry, project main scene
or any player save. The active flight-polish worktree was not modified.

## Files

- `godot/station_trial/first_in_dright/dright_mission_session.gd` — reusable
  session adapter node (`DrightMissionSession`).
- `godot/station_trial/first_in_dright/tests/mock_campaign.gd` — mock campaign
  host with recorded state changes and no save.
- `godot/station_trial/first_in_dright/tests/dright_adapter_test_scene.gd` /
  `.tscn` — standalone test and demo scene.
- `godot/station_trial/tools/test_dright_mission_adapter.gd` — deterministic
  headless regression tests.

## Campaign host contract

Pass the campaign (or a small wrapper around it) to `configure(host)` and then
call `enter()`. The host must implement:

| Method | Purpose |
| --- | --- |
| `get_active_vehicle() -> Variant` | Returns the current vehicle selection. |
| `set_active_vehicle(vehicle) -> void` | Selects a vehicle. |
| `is_input_enabled() -> bool` | Returns the campaign gameplay-input flag. |
| `set_input_enabled(enabled) -> void` | Enables or disables campaign input. |
| `get_active_camera() -> Variant` | Returns the current `Camera3D` (or null). |
| `set_active_camera(camera) -> void` | Stores the current camera reference. |
| `report_pr_outcome(report: Dictionary) -> void` | Receives the final result. |

`mock_campaign.gd` is a complete reference implementation. For the real
campaign, implement these methods or wrap the existing campaign object so the
same calls map to its vehicle, input and camera state.

## Lifecycle

```gdscript
const ADAPTER := preload("res://first_in_dright/dright_mission_session.gd")

var adapter := ADAPTER.new()
add_child(adapter)
adapter.configure(campaign)
adapter.enter()          # briefing is shown; temporary campaign state is active
# The adapter routes Enter/Space/R, P and Escape while active.
# Or use the API: begin(), retry(), pause(), resume(), cancel(), finish().
```

### Enter

1. Saves the campaign vehicle selection, input flag, active camera and camera
   `current` value.
2. Calls `set_active_vehicle("dright_sunchaser")` and `set_input_enabled(false)`.
3. Instances `first_in_dright.tscn` under its own `DrightMissionHost` node.
4. Makes the mission camera current and calls `set_active_camera(mission_camera)`.
5. Disables the mission scene's own unhandled input. The adapter now routes
   mission keys so every retry path is counted.

`enter()` returns false and sets `last_error` when already active, when the
host is missing a contract method, or when the scene is unavailable.

### Pause and resume

- `pause()` freezes the mission scene by setting its `process_mode` to
  `PROCESS_MODE_DISABLED`. It shows a small `PAUSED` overlay. The campaign stays
  suspended. While paused, `retry()` and `finish()` are rejected.
- `resume()` restores the saved mission `process_mode`, hides the overlay and
  continues exactly where the mission stopped.
- `cancel()` works while paused.
- Pause does not use `get_tree().paused`; only the mission scene is frozen.

### Retry

- `retry()` is accepted only in `landed`, `crash` or `bad_pr` and not while
  paused. It delegates to the mission scene, keeps the session open and does
  not report an outcome.
- Input keys `Enter`, `Space` and `R` route through the same path, so
  `retries` always matches `rules.attempts`. Repeated retries are supported.

### Finish and cancellation

- `finish()` exits only from `landed`, `crash` or `bad_pr`.
- `cancel()` exits from any active state, including paused.
- On every exit the adapter restores the campaign vehicle, input flag and
  camera, frees the mission scene, sets `active = false` and calls
  `report_pr_outcome` **exactly once per session**. A second `finish()` or
  `cancel()` returns false and does not report again. Starting a new session
  after exit is supported and reports once for the new session.
- `cancel()` from a terminal result screen keeps the determined outcome
  (`success`, `crash` or `bad_pr`). `cancel()` before a result reports
  `cancelled`.

### Outcome mapping

| Mission state | `outcome` | `cancelled` |
| --- | --- | --- |
| `landed` | `success` | false |
| `crash` | `crash` | false |
| `bad_pr` | `bad_pr` | false |
| any active state at cancel | `cancelled` | true |

Report dictionary passed to `report_pr_outcome`:

```gdscript
{
  "mission": "first_in_dright",
  "sponsor": "Earl's Mustard",
  "vehicle": "dright_sunchaser",
  "outcome": "success",          # success | crash | bad_pr | cancelled
  "cancelled": false,
  "state": "landed",             # final rules state
  "failure_reason": "",          # e.g. "off_runway", "collision:radio_mast"
  "attempts": 0,                 # rules attempt counter
  "retries": 0,                  # equals attempts
  "landing_report": { ... },     # rules touchdown report; empty before touchdown
}
```

## Input while a session is active

| Key | Effect |
| --- | --- |
| `Enter`, `Space` | Start briefing, or retry after `landed` / `crash` / `bad_pr`. |
| `R` | Retry after `landed` / `crash` / `bad_pr`. |
| `P` | Pause or resume. |
| `Escape` | Cancel and return to the campaign. |

The action keys and handled state are configurable with `configure` options:
`handle_input`, `pause_enabled`, `cancel_enabled` booleans, and `scene`
(PackedScene or path) for tests. The mission scene still handles its own keys
when it is run directly without the adapter.

## Run and test

```sh
# Standalone mock campaign + adapter demo
godot --path godot/station_trial res://first_in_dright/tests/dright_adapter_test_scene.tscn

# Headless regression tests
godot --headless --path godot/station_trial --script res://tools/test_dright_mission_adapter.gd
```

Verified with Godot 4.7.2: **170 checks passed, 0 failed** (and the canonical
`test_first_in_dright.gd` still passes 232 checks).

Covered by the adapter fixtures:

- entry validation, missing host method rejection, double-enter rejection;
- temporary Sunchaser selection, campaign input suspension, mission camera
  hand-off and exact restoration of vehicle, input flag and camera;
- pause freezing the mission on real physics frames and resume continuing it;
- success landing and one `success` report on finish;
- plain crash failure and bad PR outcomes, each reported once;
- three repeated retries followed by a landing: one report with `attempts = 3`,
  `retries = 3`, no report before exit;
- cancellation during briefing, during flight after a retry, while paused and
  from a crash screen, each with one report and clean restoration;
- re-entering after cancellation and reporting once for the new session;
- key routing for Enter, R, P and Escape, input suppression and restoration of
  the mock campaign, signal order, and no write to `user://franklin_permit.cfg`;
- source checks: no save, city or `InputMap` calls; project main scene remains
  `res://pilot_start.tscn`.

## Notes and limits

- The adapter assumes one active session per adapter instance.
- The mission scene is freed on exit; a new instance is created on the next
  `enter()`.
- The adapter does not save campaign progress. If the campaign wants to persist
  the PR outcome, do that inside its `report_pr_outcome` handler after
  validation.
- The pause overlay is a simple `CanvasLayer` label owned by the adapter.
- `retries` in the report is copied from `rules.attempts`; it counts retries,
  not the first attempt.
