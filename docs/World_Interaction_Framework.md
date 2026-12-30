# World Interaction Framework

Story-agnostic interaction layer for The Pilot. Doors, signs, switches, pickups and
contextual actions all use one component, one registry and one event stream.
The framework contains no narrative, dialogue, rewards or campaign rules. Missions
and story code subscribe to generic events and own their own state.

## Files

| Path | Role |
| --- | --- |
| `godot/station_trial/world_interaction/world_interactable.gd` | Reusable interaction component: kind, distance, facing, line of sight, actions, conditions, hold, cooldown and invoke callback. |
| `godot/station_trial/world_interaction/world_interaction_registry.gd` | Duplicate-safe registry and single `interaction_event` signal hub. |
| `godot/station_trial/world_interaction/world_interaction_controller.gd` | Focus selection, directional selection, input prompts, hold cancellation, cooldowns and event publishing. |
| `godot/station_trial/world_interaction/world_interaction_stream.gd` | Bridge between a streamed chunk loader and the registry. |
| `godot/station_trial/world_interaction/interaction_bindings.gd` | Existing InputMap reuse and keyboard/controller prompt labels. |
| `godot/station_trial/world_interaction/pilot_world_adapter.gd` | FreeDrive integration. Reuses the existing vehicle entry/exit API. |
| `godot/station_trial/world_interaction/test_scene.tscn` | Small headless scene with representative objects and streamed chunk fixtures. |
| `godot/station_trial/tools/verify_world_interaction.gd` | Deterministic regression suite. |

## Input bindings

The framework reuses the existing Pilot actions and adds controller buttons without
replacing the existing keyboard bindings.

| InputMap action | Keyboard | Controller | Primary use |
| --- | --- | --- | --- |
| `vehicle_interact` | E | A | Primary interaction |
| `permit_keep` | 1 | X | Secondary action example |
| `permit_close` | 2 | Y | Secondary action example |

An interactable action has an `input_action` field. The default is
`vehicle_interact`. Prompt labels come from the active device seen by the controller,
so the same action shows `E` or `A` as appropriate.

## Adding an interactable

Add a `WorldInteractable` node in the scene (or create one in code), give it a unique
`interaction_id` and set an invoke callback. The component self-registers when it
enters the tree if a registry exists in group `world_interaction_registry`, or set
`registry` explicitly for a known registry.

```gdscript
extends Node3D

const WorldInteractable := preload("res://world_interaction/world_interactable.gd")

var _opened := false

func _ready() -> void:
	var door := WorldInteractable.new()
	door.name = "FrontDoor"
	door.interaction_id = &"church_hill.front_door"
	door.kind = WorldInteractable.Kind.DOOR
	door.display_name = "Front door"
	door.max_distance = 2.2
	door.max_angle_deg = 60.0
	door.requires_facing = true
	door.require_line_of_sight = true
	door.sight_mask = 1
	door.focus_offset = Vector3(0, 1.2, 0)
	door.add_condition(func() -> bool: return not _locked)
	door.add_action(&"open", {
		"verb": "Open",
		"hold_seconds": 0.6,
		"cooldown_seconds": 1.5,
		"payload": {"source": &"street"},
	})
	door.set_invoke(_invoke)
	add_child(door)

func _invoke(action_id: StringName, context: Dictionary) -> bool:
	if action_id == &"open":
		_opened = not _opened
		return true
	return false
```

Action fields:

- `id`: action identifier, unique on the interactable.
- `input_action`: InputMap action, default `vehicle_interact`.
- `verb` or `text`: prompt text. `text` overrides `verb`; the controller renders
  `<input label>  <text or verb + display_name>`.
- `enabled`: false hides the action without changing the interactable.
- `conditions`: array of zero-argument callables; all must return true.
- `hold_seconds`: hold duration. Zero or less is an instant action.
- `cooldown_seconds`: delay before the action can run again.
- `payload`: free-form Dictionary copied into completion events.

Interactable-level settings also include `available`, `hold_seconds`,
`cooldown_seconds`, `default_verb`, `focus_offset` and `dynamic_focus` (a callable
returning a world-space Vector3). `set_available`, `add_condition` and
`set_action_text` support dynamic state changes. `set_actions` replaces all actions.

## Observing interactions

Subscribe once to the registry. The registry never interprets events.

```gdscript
func _ready() -> void:
	var registry := get_tree().get_first_node_in_group(&"world_interaction_registry")
	if registry != null:
		registry.interaction_event.connect(_on_interaction_event)

func _on_interaction_event(event: Dictionary) -> void:
	if event.interactable_id == &"church_hill.front_door" and event.type == &"completed":
		print("Mission saw door action: ", event.action_id)
```

Every event contains:

- `type`: `started`, `progress`, `completed`, `cancelled` or `failed`.
- `interactable_id`, `action_id`, `kind`: identity and category.
- `position`: actor position when the event was published.
- `payload`: copy of the action payload.

Optional keys are `progress` (0 to 1 on hold progress) and `reason` (cancel or failure
cause such as `released`, `lost_focus`, `unavailable`, `removed`, `disabled` or
`invoke_failed`). Subscription is to the registry signal, not to individual objects,
so streamed chunks do not add listeners.

## Controller behaviour

- Focus selection picks the nearest available interactable inside `max_distance`
  and inside the facing cone when `requires_facing` is true. `max_angle_deg` is the
  cone half-angle. Directional selection uses the actor's forward direction and
  `select_direction` / `clear_preferred_direction` for gamepad or camera bias.
- Line of sight uses a physics ray from actor eye height (`actor_eye_offset`) to the
  target's focus point with `obstacle_mask` and optional `sight_exclude`.
  `require_line_of_sight = false` skips the ray.
- Availability is the interactable `available` flag, all conditions and the action's
  `enabled` flag. Per-action `conditions` are evaluated with the interactable's.
- Rejected input does not fall through to another action or the legacy handlers when
  the focused target owns that input (`owns_input`).
- Hold actions cancel on release, lost focus, loss of availability, line-of-sight
  loss, target removal, or disabled input. A cancelled hold runs no invoke callback.
- Cooldowns start only after a successful invoke. `advance_cooldowns` is driven by
  the controller each step.
- Step the controller with a fixed `delta` in tests. The FreeDrive adapter sets
  `auto_step = false` and calls `step(delta)` once per physics frame.

## Streamed chunks

`WorldInteractionStream.install(stream, registry)` connects to the chunk loader's
`cell_ready(path, layer)`, `cell_removed(path, layer)` and layer `tree_exiting`
signals. `cell_ready` scans the new layer for interactables. `cell_removed` and
`tree_exiting` unregister the layer's entries before they are freed. Installing the
bridge again replaces the old connections instead of duplicating them.

`godot/station_trial/tools/gis_pilot_stream.gd` emits `cell_removed(path, layer)`
before removing a layer during culling. The streaming policy branch
`perf/multi-district-streaming-fix` (`5cf8e3c`) uses `cell_detached(path, kind)` and
removes the layer from the tree before freeing it. The bridge does not require either
removal signal: layer `tree_exiting` unregisters the layer's entries on both streamer
versions. Interactables self-register on tree enter and self-unregister on tree exit.
The registry rejects a duplicate live `interaction_id` and keeps the existing entry.
Unloading removes only the entries owned by the unloaded layer; restoring the chunk
registers fresh objects with no stale references or duplicate events. Use the bridge
for standard streamed chunks. For custom loaders call `register_subtree(layer)` after
adding a layer and `unregister_subtree(layer)` before freeing it.

## FreeDrive integration

`godot/station_trial/free_drive.gd` creates a `WorldInteractions` child in `_ready` and
calls `world_interactions.install(self)`:

- `pilot_world_adapter.gd` creates the registry, controller and stream bridge, then
  registers the contextual `pilot.suav` target. Its action calls the existing
  `driver.interact_with_truck()` API. On foot, the target is available only next to
  a clear truck door (`door_position` within `ENTRY_DISTANCE`). When driving, it is
  always available. Prompts come from `Enter SUAV`, `Exit SUAV` and
  `Stop SUAV to exit`.
- `_physics_process` calls `world_interactions.step(delta)` before existing input
  handling. Existing E, 1 and 2 handlers are skipped when the framework consumes or
  owns that input (`_interaction_claimed`).
- After a successful consumed vehicle action the legacy early return is preserved.
  After a rejected action (for example `Stop the truck to get out.`) the normal
  physics frame continues so driving and walking behave as before.
- `_process` uses the framework prompt as a fallback where no timed or climb hint is
  showing.

The existing Franklin permit flow, story, tour and truck physics flow remain outside
the framework. Only the vehicle entry/exit action is exposed as an interactable.

## Test scene and regression suite

`world_interaction/test_scene.tscn` contains a front door, parking notice, breaker
switch, supply crate, roof latch, multi-action junction panel, two directional
plaques, an occluded beacon and an occluder wall. Two chunk fixtures are loaded
through the real `tools/gis_pilot_stream.gd` with the stream bridge installed.

Run the deterministic headless suite from the station trial project:

```sh
cd godot/station_trial
<godot console binary> --headless --fixed-fps 60 --path . --script res://tools/verify_world_interaction.gd
```

The suite steps the controller with fixed deltas and covers registration, distance,
facing, keyboard and controller prompts, physical E and joypad A events, availability
conditions, hold release/lost-focus/inactive/unavailable cancellation, hold completion,
cooldown blocking and expiry, pickup single use, multi-action selection, directional
selection, line-of-sight occlusion, streamed chunk unload/swap/unload-all/restore
with repeated bridge installation, generic event shape and adapter reuse of
`interact_with_truck()`. It accepts streamers that emit either `cell_removed` or
`cell_detached`, and passed 189 checks against the baseline streamer and against
`perf/multi-district-streaming-fix` (`5cf8e3c`) streamer code.

## Vehicle interaction regression gate

`godot/station_trial/tools/verify_vehicle_interaction.gd` exercises the real Free Drive
world at 20th and Franklin with fixed physics ticks. It covers keyboard E and controller
A input events, adapter ownership and single-shot consumption, rejected moving and
remote entry, blocked exits at both doors, passenger-door fallback, repeated exit and
re-entry, driving and walking reset, and the original truck, walker and camera. It
checks the real interaction hint label, message and visibility, and brakes until the
truck stops instead of using a fixed brake duration.

The gate runs against the baseline and against the world-interaction adapter:

```sh
cd godot/station_trial
<godot console binary> --headless --fixed-fps 60 --path . --script res://tools/verify_vehicle_interaction.gd
```

`godot/station_trial/tools/verify_vehicle_interaction_negative.gd` runs the same gate
with test-only faults from `vehicle_interaction_faults.gd`. Each fault must make the
gate fail with the matching check: moving exit, blocked exit, remote entry, missing
passenger-door fallback, rejected re-entry, duplicate toggle and missing feedback.

```sh
<godot console binary> --headless --fixed-fps 60 --path . --script res://tools/verify_vehicle_interaction_negative.gd
```

Exact results on the corrected branch:

- Baseline `53f8c54` without the adapter: gate passed; park `3.25 m` from the junction
  with speed `0.0`, walk `22.17 m`, reset and re-entry checks passed.
- Branch `feat/world-interaction` with the adapter: gate passed; adapter outcomes
  `5` completed and `3` failed, keyboard/controller ownership, blocked exits and
  repeated interactions passed.
- Framework suite: `189` checks passed on both the baseline streamer and the
  `perf/multi-district-streaming-fix` streamer.
- Negative controls: `7` of `7` faults caught on both the baseline and the adapter
  build.

Remaining integration requirements:

- The gate needs the generated `godot/station_trial/assets` and `.godot` data, which
  are not stored in the worktree; use a temporary project copy with junctions to the
  main checkout, or run it in an integrated checkout that has those assets.
- Keep existing E, 1 and 2 handlers behind `_interaction_claimed`; a consumed rejected
  vehicle action must continue the normal physics frame. A consumed successful action
  keeps the original early return.
- When porting to a newer streamer, no signal change is required for interaction
  cleanup because layer `tree_exiting` is handled. The optional `cell_removed` emission
  in `gis_pilot_stream.gd` is still useful for other listeners.
- Do not expose story, dialogue, permit, reward or campaign state as interactables
  unless a later mission explicitly owns that state outside this framework.
