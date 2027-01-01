# First in Dright — campaign session adapter integration handoff for Astra

Integration branch: `integration/dright-session-prototype`  
Base commit: `385810e` (`feat/first-in-dright-prototype`, canonical playable prototype with keyboard/gamepad input shaping, countdown, smoothed chase camera, PR front-page screens and PR asset pack)  
Ported adapter commit: `e4a3cf0` (`feat/dright-mission-session-adapter`)

Only the session adapter, mock host, tests, standalone session demo, and this handoff doc were added/updated. No campaign saves, cooked city geometry, canonical branches, or Gemini's separate visual optimization worktree (`art/dright-prototype-polish`) were modified.

## Files added / integrated

- `godot/station_trial/first_in_dright/dright_mission_session.gd` — reusable session adapter node (`DrightMissionSession`).
- `godot/station_trial/first_in_dright/tests/mock_campaign.gd` — mock campaign host with recorded state history and no save.
- `godot/station_trial/first_in_dright/tests/dright_adapter_test_scene.gd` / `.tscn` — standalone mock campaign + adapter demo/test scene.
- `godot/station_trial/first_in_dright/tests/capture_session_demo.gd` / `.tscn` — standalone Movie Maker demo driver (mock campaign -> enter -> land -> PR screen -> return to mock campaign).
- `godot/station_trial/first_in_dright/capture/session_integration_demo.mp4` — rendered 18.7 s standalone demonstration (1280×720, 30 fps, H.264).
- `godot/station_trial/tools/test_dright_mission_adapter.gd` — 170 deterministic adapter checks.
- `godot/station_trial/tools/test_dright_session_integration.gd` — 47 targeted integration regressions covering keyboard/gamepad retry, `input_shaper` reset, pause/resume, cancellation with initial `input_enabled = false`, camera teardown, PR result screens, and exactly-once outcome reporting.

## Compatibility fixes applied for `385810e`

1. **Keyboard + gamepad input routing (no double-processing)**:
   - `enter()` disables `mission_scene.set_process_unhandled_input(false)` so the mission scene never double-processes `Enter`/`Space`/`R` or gamepad `A`/`Start`/`B`/`Back` alongside the adapter.
   - `_unhandled_input()` now routes both `InputEventKey` (`Enter`, `KP_Enter`, `Space`, `R`, `P`, `Escape`) and `InputEventJoypadButton` (`JOY_BUTTON_A`/`JOY_BUTTON_START` to begin briefing or retry on terminal state; `JOY_BUTTON_B`/`JOY_BUTTON_BACK` to retry on terminal state).
   - Gamepad advance/retry buttons are gated by `not paused` so paused sessions ignore them cleanly.
2. **Input shaper reset across lifecycle boundaries**:
   - `_reset_mission_input()` calls `mission_scene.input_shaper.reset()` on `enter()`, `pause()`, `resume()`, `retry()`, and `_exit_session()`, preventing stale stick/throttle deflections from bleeding across pause/resume or retry.
3. **Camera hand-off & restoration hygiene**:
   - `_restore_campaign()` explicitly clears `mission_camera.current = false` before restoring `_saved_camera.current = _saved_camera_current` and calling `set_active_camera(_saved_camera)`.
   - On retry, `first_in_dright.gd`'s `_on_state_changed()` snaps the chase camera cleanly back to `START_POSITION` and clears crash/landing effects.
4. **Input settings & process mode restoration on every exit path**:
   - Exiting while paused restores `mission_scene.process_mode = _saved_scene_process_mode` before freeing, hides the pause overlay, and restores the exact snapshotted `_saved_input_enabled` (including when it was initially `false`), `_saved_vehicle`, and `_saved_camera`.
5. **PR result screen metadata**:
   - The report dictionary now includes `"pr_mode"` (`"success"`, `"failure"`, `"bad_pr"`, or `""`) read from `mission_scene.pr_mode`, matching the visible PR front-page screen shown before exit.

## Campaign host contract

Pass the campaign (or a small wrapper around it) to `configure(host)` and call `enter()`. Required methods:

| Method | Purpose |
| --- | --- |
| `get_active_vehicle() -> Variant` | Returns the current vehicle selection. |
| `set_active_vehicle(vehicle) -> void` | Selects a vehicle (`"dright_sunchaser"` while active, restored on exit). |
| `is_input_enabled() -> bool` | Returns the campaign gameplay-input flag. |
| `set_input_enabled(enabled) -> void` | Suspends campaign input during the session and restores it on exit. |
| `get_active_camera() -> Variant` | Returns the current `Camera3D` (or `null`). |
| `set_active_camera(camera) -> void` | Hands viewport camera reference to the mission and restores it on exit. |
| `report_pr_outcome(report: Dictionary) -> void` | Receives the final PR outcome **exactly once per session**. |

### Outcome report schema

```gdscript
{
  "mission": "first_in_dright",
  "sponsor": "Earl's Mustard",
  "vehicle": "dright_sunchaser",
  "outcome": "success",          # success | crash | bad_pr | cancelled
  "cancelled": false,
  "state": "landed",             # final rules state
  "pr_mode": "success",          # success | failure | bad_pr | ""
  "failure_reason": "",          # e.g. "off_runway", "collision:radio_mast"
  "attempts": 0,                 # rules retry counter (0 on first-try success)
  "retries": 0,                  # equals attempts
  "landing_report": { ... },     # rules touchdown report; empty before touchdown
}
```

## Production campaign connection points for Astra

When connecting `DrightMissionSession` to the real campaign (`PilotSession` / world controller) without touching the mission scene itself:

1. **Host wrapper node** (e.g. `DrightCampaignHostBridge` next to the campaign controller):
   - Implement the 7 contract methods delegating to live campaign state:
     - `get_active_vehicle()` / `set_active_vehicle(id)` -> map to the campaign's active vehicle manager (spawn/select Gladys or on-foot state on restore; keep the temporary `"dright_sunchaser"` ID scoped to the session).
     - `is_input_enabled()` / `set_input_enabled(flag)` -> toggle the campaign player/vehicle controller input gate (and hide/suspend campaign HUD prompts/minimap while `false`).
     - `get_active_camera()` / `set_active_camera(cam)` -> return the live campaign `Camera3D` and re-activate it on restore.
     - `report_pr_outcome(report)` -> validate `report.mission == "first_in_dright"` and `report.outcome`, then persist PR/reputation state and mission completion flags inside the **campaign's own save pipeline** (never inside the adapter).
2. **Entry trigger** (mission beacon / NPC interaction / menu launch):
   - Instantiate `DrightMissionSession` under a persistent host node that survives campaign pauses.
   - Call `adapter.configure(host_bridge)` and `adapter.enter()`.
   - Guard against double-entry with `if adapter.is_active(): return`.
   - Hide or pause ambient city traffic/audio loops if desired while `mission_entered` is active, and restore them on `mission_exited`.
3. **Pause & cancel integration**:
   - The adapter pauses only `mission_scene` (`PROCESS_MODE_DISABLED`) rather than `get_tree().paused`. If the campaign exposes its own global pause menu, either route `P`/`Escape` to the adapter while `adapter.is_active()` or pass `{"pause_enabled": false, "cancel_enabled": false}` to `configure()` and invoke `adapter.pause()` / `adapter.resume()` / `adapter.cancel()` from the campaign menu.
4. **Exit & teardown safety**:
   - Listen to `mission_exited(result)` to re-enable campaign HUD, ambient systems, and mission markers.
   - Keep `report_pr_outcome(report)` idempotent on the campaign side (even though the adapter guarantees exactly-once delivery per session).
   - If the player quits the mission from a terminal PR screen via `cancel()`, the adapter preserves the determined outcome (`success`, `crash`, or `bad_pr`, with `cancelled = false`). Only exiting prior to a terminal result reports `outcome = "cancelled"`, `cancelled = true`.
5. **Save isolation**:
   - Do not write to `user://franklin_permit.cfg` or any campaign save slot during `enter()`, `retry()`, `pause()`, or `resume()`. Persist outcome changes only inside `report_pr_outcome`.

## Verification results

Run on Godot 4.7.2 (GL Compatibility / headless) and Python 3.12:

- Canonical prototype (`godot/station_trial/tools/test_first_in_dright.gd`): **350 checks passed, 0 failed**
- Session adapter (`godot/station_trial/tools/test_dright_mission_adapter.gd`): **170 checks passed, 0 failed**
- Targeted integration regressions (`godot/station_trial/tools/test_dright_session_integration.gd`): **47 checks passed, 0 failed**
- PR asset validation (`tests/test_pr_assets.py`): **15 tests passed, 0 failed**
- Standalone demo render (`capture_session_demo.tscn`): recorded to `godot/station_trial/first_in_dright/capture/session_integration_demo.mp4` (`entered -> countdown -> landed -> pr_mode=success -> returned vehicle=suav reports=1 outcome=success`)

## Reproduce locally

```sh
# 350 canonical prototype checks
godot --headless --path godot/station_trial --script res://tools/test_first_in_dright.gd

# 170 adapter checks
godot --headless --path godot/station_trial --script res://tools/test_dright_mission_adapter.gd

# 47 integration regressions
godot --headless --path godot/station_trial --script res://tools/test_dright_session_integration.gd

# 15 PR asset tests
python -m unittest discover -s tests -p "test_pr_assets.py" -v

# Standalone mock campaign + adapter demo
godot --path godot/station_trial res://first_in_dright/tests/dright_adapter_test_scene.tscn
```
