extends Node
## Standalone production entry/exit flow for Miss Birdie's House.
##
## Source-run review slice: enter from a Pilot profile, play the existing
## Birdie scene, record the authored outcome once through pilot_campaign, then
## exit back to the profile summary. No map wiring or scene placement.

signal exited(outcome: String)

const CAMPAIGN := preload("res://pilot_campaign.gd")
const PROFILES := preload("res://pilot_profiles.gd")
const BIRDIE_SCENE_PATHS := ["res://setpieces/birdie/birdie_scene.gd",
	"res://../gameplay_core/setpieces/birdie/birdie_scene.gd"]
const REVIEW_FOLDER := "user://pilot_birdie_review"
const REVIEW_LEGACY := "user://pilot_birdie_review/legacy.cfg"

var profile_path := ""
var campaign
var external_campaign: Node = null
var map_mode := false
var owns_campaign := true
var encounter: Node3D
var phase := "entry"
var last_outcome := ""
var last_error := ""
var recording := false
var layer: CanvasLayer
var heading: Label
var body: Label
var prompt: Label


## Starts the Birdie scene from the production world/map with the live campaign.
## The overlay runs even when its host world is paused for the encounter.
static func launch_from_map(host: Node, live_campaign: Node, on_exit := Callable()) -> Node:
	var overlay = new()
	overlay.external_campaign = live_campaign
	overlay.map_mode = true
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	if on_exit.is_valid():
		overlay.exited.connect(on_exit)
	host.add_child(overlay)
	return overlay


func _ready() -> void:
	if external_campaign != null:
		campaign = external_campaign
		owns_campaign = false
		_build_ui()
		_enter_scene()
		return
	if profile_path.is_empty():
		var profiles = PROFILES.new(REVIEW_FOLDER, REVIEW_LEGACY)
		profile_path = profiles.create()
		if profile_path.is_empty():
			push_error(profiles.error)
			return
	_build_ui()
	_load_campaign()
	_show_entry()


func _load_campaign() -> void:
	if campaign != null:
		campaign.free()
	campaign = CAMPAIGN.new(profile_path)
	last_error = campaign.error


func _exit_tree() -> void:
	if owns_campaign and campaign != null:
		campaign.free()
	campaign = null


func _build_ui() -> void:
	layer = CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var screen := Control.new()
	layer.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color("102126")
	screen.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	screen.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -430
	panel.offset_right = 430
	panel.offset_top = -230
	panel.offset_bottom = 230
	var style := StyleBoxFlat.new()
	style.bg_color = Color("142c31")
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 24
	style.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", style)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	panel.add_child(rows)
	heading = Label.new()
	heading.add_theme_font_size_override("font_size", 28)
	rows.add_child(heading)
	body = Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 18)
	rows.add_child(body)
	prompt = Label.new()
	prompt.add_theme_font_size_override("font_size", 16)
	prompt.add_theme_color_override("font_color", Color("e2c48d"))
	rows.add_child(prompt)


func _show_entry() -> void:
	phase = "entry"
	layer.visible = true
	if campaign == null or campaign.data.is_empty():
		heading.text = "Miss Birdie's House"
		body.text = "The Pilot profile could not be loaded."
		prompt.text = "Esc  Quit"
		return
	heading.text = "Miss Birdie's House"
	var text := "Profile · " + String(campaign.data.session.label) + "\n"
	text += campaign.summary("Church Hill") + "\n\n"
	text += "Enter her house to examine the evidence, take a decision and save it once to this Pilot profile."
	var recorded: Dictionary = campaign.setpiece_receipt("setpiece_birdie")
	if not recorded.is_empty():
		text += "\n\nRecorded outcome · " + String(recorded.get("outcome", ""))
	if not last_error.is_empty():
		text += "\n\n" + last_error
	body.text = text
	prompt.text = "Enter  Enter Birdie's house     Esc  Quit"


func _enter_scene() -> void:
	if campaign == null or not campaign.writable:
		last_error = campaign.error if campaign != null else "The profile could not be loaded."
		if map_mode:
			exited.emit("")
			queue_free()
		else:
			_show_entry()
		return
	var scene_script: Script = null
	for path: String in BIRDIE_SCENE_PATHS:
		if ResourceLoader.exists(path):
			scene_script = load(path) as Script
			if scene_script != null:
				break
	if scene_script == null:
		last_error = "The Miss Birdie scene is unavailable."
		if map_mode:
			exited.emit("")
			queue_free()
		else:
			_show_entry()
		return
	last_outcome = ""
	last_error = ""
	recording = false
	encounter = scene_script.new()
	add_child(encounter)
	phase = "playing"
	layer.visible = false


func _show_result(saved: bool) -> void:
	phase = "result"
	layer.visible = true
	heading.text = "Miss Birdie's House · Outcome saved" if saved else "Miss Birdie's House · Not recorded"
	if campaign == null or campaign.data.is_empty():
		body.text = last_error
		prompt.text = "Enter  Exit     Esc  Exit"
		return
	var ledger: Dictionary = campaign.setpiece_ledger()
	var effects: Dictionary = ledger.get("effects", {})
	var project: Dictionary = effects.get("project", {})
	var text := "Outcome · " + last_outcome + "\n"
	text += "Church Hill Trust · %d     Scandal · %d     Month · %d\n" % [
		int(campaign.data.trust["Church Hill"]), int(campaign.data.scandal), int(campaign.data.month)]
	text += "Displacement · %d     Rail alignment · %s\n" % [
		int(effects.get("displacement", 0)), String(project.get("rail_alignment", ""))]
	text += "Profile · " + String(campaign.data.session.label)
	if not saved and not last_error.is_empty():
		text += "\n\n" + last_error
	body.text = text
	prompt.text = "Enter  Exit Birdie's house     Esc  Exit"


## Cancels a playing encounter or exits a completed result safely.
func cancel() -> bool:
	if phase == "playing":
		_cancel_play()
		return true
	if phase == "result":
		_exit_scene()
		return true
	return false


func _cancel_play() -> void:
	if phase != "playing":
		return
	if encounter != null:
		encounter.queue_free()
		encounter = null
	recording = false
	last_outcome = ""
	if map_mode:
		layer.visible = false
		campaign = null
		phase = "closed"
		exited.emit("")
		queue_free()
		return
	_load_campaign()
	last_error = "Cancelled without saving."
	_show_entry()


func _exit_scene() -> void:
	if phase == "closed":
		return
	if encounter != null:
		encounter.queue_free()
		encounter = null
	if map_mode:
		var outcome := last_outcome
		layer.visible = false
		campaign = null
		phase = "closed"
		exited.emit(outcome)
		queue_free()
		return
	_load_campaign()
	_show_entry()
	exited.emit(last_outcome)


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).physical_keycode
	if key == KEY_F10 and map_mode:
		# Keep the session pause menu from opening over the Birdie scene.
		get_viewport().set_input_as_handled()
		return
	if key != KEY_ESCAPE:
		return
	if phase == "playing":
		# Cancel back to the caller without recording an outcome.
		get_viewport().set_input_as_handled()
		cancel()
	elif phase == "result":
		# Exit safely after the outcome is saved; never close the host game.
		get_viewport().set_input_as_handled()
		cancel()


func _process(_delta: float) -> void:
	if phase != "playing" or encounter == null or campaign == null or recording:
		return
	var mission = encounter.mission
	if mission == null or mission.core.status != "completed":
		return
	var receipt: Dictionary = mission.receipt_data
	if receipt.is_empty():
		return
	recording = true
	last_outcome = String(receipt.get("outcome", ""))
	var saved: bool = campaign.record_birdie(receipt)
	last_error = campaign.error
	_show_result(saved)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if phase == "playing" or phase == "closed":
		return
	var key := (event as InputEventKey).physical_keycode
	if key == KEY_ESCAPE:
		if not map_mode and phase == "entry":
			get_tree().quit()
		else:
			cancel()
	else:
		if key == KEY_ENTER or key == KEY_KP_ENTER:
			if phase == "entry":
				_enter_scene()
			elif phase == "result":
				_exit_scene()
	get_viewport().set_input_as_handled()
