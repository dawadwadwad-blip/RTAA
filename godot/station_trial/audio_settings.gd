class_name AudioSettings
extends RefCounted
## Unified, persistent audio settings and idempotent Godot AudioServer bus layout.
## Preserves existing default volumes (1.0 / 0 dB across all buses) and provides
## independent controls for Master, Vehicle, Ambience, SFX, and Dialogue.

signal changed

const DEFAULT_SAVE_PATH := "user://audio_settings.cfg"
const SECTION := "audio"
const BUS_MASTER := "Master"
const BUS_VEHICLE := "Vehicle"
const BUS_AMBIENCE := "Ambience"
const BUS_SFX := "SFX"
const BUS_DIALOGUE := "Dialogue"
const CHANNELS: Array[String] = ["master", "vehicle", "ambience", "sfx", "dialogue"]
const BUS_BY_CHANNEL := {
	"master": BUS_MASTER,
	"vehicle": BUS_VEHICLE,
	"ambience": BUS_AMBIENCE,
	"sfx": BUS_SFX,
	"dialogue": BUS_DIALOGUE,
}
const DEFAULTS := {
	"master": 1.0,
	"vehicle": 1.0,
	"ambience": 1.0,
	"sfx": 1.0,
	"dialogue": 1.0,
	"muted": false,
}
const SILENT_LINEAR := 0.0001

var save_path := DEFAULT_SAVE_PATH
var master_volume := 1.0
var vehicle_volume := 1.0
var ambience_volume := 1.0
var sfx_volume := 1.0
var dialogue_volume := 1.0
var muted := false
var last_error := ""


static func ensure_buses() -> void:
	for channel: String in ["vehicle", "ambience", "sfx", "dialogue"]:
		var bus_name: String = BUS_BY_CHANNEL[channel]
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, BUS_MASTER)


func get_channel_volume(channel: String) -> float:
	match channel:
		"master":
			return master_volume
		"vehicle":
			return vehicle_volume
		"ambience":
			return ambience_volume
		"sfx":
			return sfx_volume
		"dialogue":
			return dialogue_volume
	return 1.0


func set_channel_volume(channel: String, value: float, persist := true) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if not CHANNELS.has(channel):
		return
	var prev := get_channel_volume(channel)
	match channel:
		"master":
			master_volume = clamped
		"vehicle":
			vehicle_volume = clamped
		"ambience":
			ambience_volume = clamped
		"sfx":
			sfx_volume = clamped
		"dialogue":
			dialogue_volume = clamped
	apply_to_buses()
	if not is_equal_approx(prev, clamped):
		changed.emit()
	if persist:
		save_to_disk()


func set_muted(value: bool, persist := true) -> void:
	var prev := muted
	muted = value
	apply_to_buses()
	if prev != muted:
		changed.emit()
	if persist:
		save_to_disk()


func toggle_mute(persist := true) -> bool:
	set_muted(not muted, persist)
	return muted


func reset_defaults(persist := true) -> void:
	master_volume = float(DEFAULTS["master"])
	vehicle_volume = float(DEFAULTS["vehicle"])
	ambience_volume = float(DEFAULTS["ambience"])
	sfx_volume = float(DEFAULTS["sfx"])
	dialogue_volume = float(DEFAULTS["dialogue"])
	muted = bool(DEFAULTS["muted"])
	apply_to_buses()
	changed.emit()
	if persist:
		save_to_disk()


func apply_to_buses() -> void:
	ensure_buses()
	for channel: String in CHANNELS:
		var bus_name: String = BUS_BY_CHANNEL[channel]
		var idx := AudioServer.get_bus_index(bus_name)
		if idx == -1:
			continue
		var linear := get_channel_volume(channel)
		var is_silent := linear <= SILENT_LINEAR
		if channel == "master":
			AudioServer.set_bus_mute(idx, muted or is_silent)
		else:
			AudioServer.set_bus_mute(idx, is_silent)
		AudioServer.set_bus_volume_db(idx, -80.0 if is_silent else linear_to_db(linear))


func snapshot() -> Dictionary:
	return {
		"master": master_volume,
		"vehicle": vehicle_volume,
		"ambience": ambience_volume,
		"sfx": sfx_volume,
		"dialogue": dialogue_volume,
		"muted": muted,
	}


func load_from_disk(path := "") -> bool:
	if not path.is_empty():
		save_path = path
	ensure_buses()
	var cfg := ConfigFile.new()
	if not FileAccess.file_exists(save_path):
		master_volume = float(DEFAULTS["master"])
		vehicle_volume = float(DEFAULTS["vehicle"])
		ambience_volume = float(DEFAULTS["ambience"])
		sfx_volume = float(DEFAULTS["sfx"])
		dialogue_volume = float(DEFAULTS["dialogue"])
		muted = bool(DEFAULTS["muted"])
		apply_to_buses()
		last_error = ""
		return false
	var err := cfg.load(save_path)
	if err != OK:
		last_error = "Could not load audio settings (%s)" % error_string(err)
		master_volume = float(DEFAULTS["master"])
		vehicle_volume = float(DEFAULTS["vehicle"])
		ambience_volume = float(DEFAULTS["ambience"])
		sfx_volume = float(DEFAULTS["sfx"])
		dialogue_volume = float(DEFAULTS["dialogue"])
		muted = bool(DEFAULTS["muted"])
		apply_to_buses()
		return false
	master_volume = _read_float(cfg, "master", float(DEFAULTS["master"]))
	vehicle_volume = _read_float(cfg, "vehicle", float(DEFAULTS["vehicle"]))
	ambience_volume = _read_float(cfg, "ambience", float(DEFAULTS["ambience"]))
	sfx_volume = _read_float(cfg, "sfx", float(DEFAULTS["sfx"]))
	dialogue_volume = _read_float(cfg, "dialogue", float(DEFAULTS["dialogue"]))
	var raw_muted = cfg.get_value(SECTION, "muted", bool(DEFAULTS["muted"]))
	muted = raw_muted if raw_muted is bool else bool(DEFAULTS["muted"])
	last_error = ""
	apply_to_buses()
	changed.emit()
	return true


func save_to_disk(path := "") -> bool:
	if not path.is_empty():
		save_path = path
	var cfg := ConfigFile.new()
	for channel: String in CHANNELS:
		cfg.set_value(SECTION, channel, get_channel_volume(channel))
	cfg.set_value(SECTION, "muted", muted)
	var err := cfg.save(save_path)
	if err != OK:
		last_error = "Could not save audio settings (%s)" % error_string(err)
		return false
	last_error = ""
	return true


func _read_float(cfg: ConfigFile, key: String, fallback: float) -> float:
	var raw = cfg.get_value(SECTION, key, fallback)
	if raw is float or raw is int:
		var value := float(raw)
		if is_nan(value) or is_inf(value):
			return fallback
		return clampf(value, 0.0, 1.0)
	return fallback
