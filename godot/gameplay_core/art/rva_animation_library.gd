class_name RVAAnimationLibrary
extends RefCounted

## Shared procedural animation library for the modular rig.
##
## Every character asset from `RVAArtFactory` names the same nodes (LegL, LegR,
## ArmL, ArmR, Torso, Head), so one AnimationLibrary serves the whole cast and the
## pedestrian generator. Clips are simple transform tracks at a documented
## duration; they are placeholder timing for review, not hand-authored animation.
##
## Durations and loop behaviour are exported in the catalogue so the suite and the
## art-assets gate can validate references without a renderer.

const RIG_NODES := ["LegL", "LegR", "ArmL", "ArmR", "Torso", "Head"]

const CLIPS := {
	"idle": {"length": 2.0, "loop": true, "nodes": ["Torso", "Head"], "swing": 0.04},
	"walk": {"length": 1.0, "loop": true, "nodes": ["LegL", "LegR", "ArmL", "ArmR"], "swing": 0.55},
	"jog": {"length": 0.7, "loop": true, "nodes": ["LegL", "LegR", "ArmL", "ArmR"], "swing": 0.8},
	"turn": {"length": 0.6, "loop": false, "nodes": ["Torso"], "swing": 0.3},
	"sit": {"length": 1.2, "loop": false, "nodes": ["LegL", "LegR"], "swing": 0.7},
	"talk": {"length": 1.8, "loop": true, "nodes": ["Head", "ArmR"], "swing": 0.18},
	"point": {"length": 0.9, "loop": false, "nodes": ["ArmR"], "swing": 1.1},
	"wave": {"length": 1.1, "loop": true, "nodes": ["ArmR"], "swing": 0.9},
	"carry": {"length": 1.2, "loop": true, "nodes": ["ArmL", "ArmR"], "swing": 0.25},
	"carry_tools": {"length": 1.3, "loop": true, "nodes": ["ArmL", "ArmR", "Torso"], "swing": 0.2},
	"inspect_paperwork": {"length": 2.2, "loop": true, "nodes": ["ArmL", "ArmR", "Head"], "swing": 0.12},
	"use_clipboard": {"length": 2.0, "loop": true, "nodes": ["ArmL", "ArmR"], "swing": 0.15},
	"use_phone": {"length": 1.6, "loop": true, "nodes": ["ArmR", "Head"], "swing": 0.1},
	"enter_vehicle": {"length": 1.4, "loop": false, "nodes": ["LegL", "LegR", "Torso"], "swing": 0.6},
	"exit_vehicle": {"length": 1.4, "loop": false, "nodes": ["LegL", "LegR", "Torso"], "swing": 0.6},
	"operate_door": {"length": 1.0, "loop": false, "nodes": ["ArmR"], "swing": 0.5},
	"surprise": {"length": 0.8, "loop": false, "nodes": ["Torso", "ArmL", "ArmR", "Head"], "swing": 0.7},
}


static func clip_ids() -> Array:
	var ids: Array = CLIPS.keys()
	ids.sort()
	return ids


static func build() -> AnimationLibrary:
	var library := AnimationLibrary.new()
	for id in clip_ids():
		library.add_animation(String(id), _clip(String(id), CLIPS[id]))
	return library


static func _clip(id: String, spec: Dictionary) -> Animation:
	var animation := Animation.new()
	animation.length = float(spec.get("length", 1.0))
	animation.loop_mode = Animation.LOOP_LINEAR if bool(spec.get("loop", true)) else Animation.LOOP_NONE
	var swing := float(spec.get("swing", 0.3))
	var index := 0
	for node in spec.get("nodes", []):
		var track := animation.add_track(Animation.TYPE_ROTATION_3D)
		animation.track_set_path(track, NodePath("%s:rotation" % String(node)))
		var start := Quaternion(Vector3.RIGHT, 0.0)
		var peak := Quaternion(Vector3.RIGHT, swing * (1.0 if index % 2 == 0 else -1.0))
		animation.rotation_track_insert_key(track, 0.0, start)
		animation.rotation_track_insert_key(track, animation.length * 0.5, peak)
		animation.rotation_track_insert_key(track, animation.length, start)
		index += 1
	animation.set_meta("clip", id)
	return animation


## A ready-to-use player for a built character asset.
static func attach_player(root: Node3D) -> AnimationPlayer:
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.add_animation_library("shared", build())
	root.add_child(player)
	return player


static func validate() -> Array:
	var problems: Array = []
	for id in clip_ids():
		var spec: Dictionary = CLIPS[id]
		if float(spec.get("length", 0.0)) <= 0.0:
			problems.append("clip %s has no length" % id)
		var nodes: Array = spec.get("nodes", [])
		if nodes.is_empty():
			problems.append("clip %s animates nothing" % id)
		for node in nodes:
			if not RIG_NODES.has(String(node)):
				problems.append("clip %s targets unknown rig node %s" % [id, String(node)])
	return problems
