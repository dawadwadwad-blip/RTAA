# Unified pause and session-lifecycle: remaining local integration checks

These checks require the Godot editor/export and cooked Church Hill assets that are
not present in this checkout.

1. Run the Godot headless session fixture:
   `godot --headless --path godot/station_trial --script res://tools/verify_pilot_session.gd`
   Confirm pause/resume, held-input release, permit decisions and checkpoint loading.

2. Run the new menu and controller fixtures:
   `godot --headless --path godot/station_trial --script res://tools/verify_pause_menus.gd`
   `godot --headless --path godot/station_trial --script res://tools/verify_pause_controller.gd`

3. In-editor playtest:
   - Pause and resume repeatedly in vehicle and on-foot modes.
   - Open Field Map, GPS picker, graphics settings and input settings from the pause menu.
   - Verify no driving or walking while any menu has focus.
   - Test window focus loss, controller disconnect/reconnect, and cancel/back actions.
   - Confirm resume does not trigger actions from held keys or buttons.

4. Run `python -m unittest tests.test_godot_project_check` in an environment with cooked assets present.