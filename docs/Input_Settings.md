# Input Settings for The Pilot

## Overview
`input_settings.gd` is the centralized, persistent binding manager. It registers defaults, applies them to the Godot `InputMap`, supports reassignment and conflict detection, and stores controller deadzone/sensitivity.

## Usage in code
```gdscript
const INPUT_SETTINGS := preload("res://input_settings.gd")
INPUT_SETTINGS.apply_defaults()  # load saved settings or defaults, then apply
```

Get a binding label for prompts:
```gdscript
var interact := INPUT_SETTINGS.label_for(&"vehicle_interact")
```

## Rebinding
- Open `input_settings_menu.gd` and call `open()`.
- Select an action and press a key or controller button.
- Conflicts are reported; the edit can be canceled with `Esc`.
- Deadzone and sensitivity sliders adjust controller behavior.
- `Reset to defaults` restores original bindings.

## Persistence
Settings are saved to `user://input_settings.cfg`.

## Tests
Run:
```
godot --headless --path godot/station_trial --script res://tools/verify_input_settings.gd
```