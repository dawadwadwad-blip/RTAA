extends RefCounted
## Each profile is a standalone campaign transaction. Discovery needs no registry write.

const CAMPAIGN := preload("res://pilot_campaign.gd")
var folder: String
var legacy_path: String
var error := ""


func _init(directory := "user://pilot_saves", legacy := CAMPAIGN.SAVE_PATH) -> void:
	folder = directory
	legacy_path = legacy


func list() -> Array[Dictionary]:
	var paths: Array[String] = []
	if FileAccess.file_exists(legacy_path):
		paths.append(legacy_path)
	var directory := DirAccess.open(folder)
	if directory != null:
		for name in directory.get_files():
			if name.begins_with("game_") and name.ends_with(".cfg"):
				paths.append(folder.path_join(name))
	var rows: Array[Dictionary] = []
	for path in paths:
		var campaign := CAMPAIGN.new(path)
		var label: String = campaign.data.session.label
		if path == legacy_path:
			label = "Existing Richmond game"
		var timestamp := maxi(campaign.data.session.saved_unix, FileAccess.get_modified_time(path) * 1000)
		var local_status := ""
		if not campaign.data.tour.cargo.is_empty():
			local_status = "Work kit · " + campaign.data.tour.cargo
		elif campaign.data.tour.ratified:
			local_status = "Local covenant recorded"
		elif campaign.data.tour.districts.values().any(func(row: Dictionary) -> bool: return row.stage != "none"):
			local_status = "Local promises · %d / 2 signatures" % campaign.TOUR.signatures(campaign.data)
		rows.append({"path": path, "label": label, "checkpoint": campaign.data.session.checkpoint,
			"modified": timestamp, "compatible": campaign.writable, "error": campaign.error,
			"stage": campaign.data.opening.stage, "tour_status": local_status})
		campaign.free()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.modified > b.modified if a.modified != b.modified else a.path > b.path)
	return rows


func latest() -> String:
	for row: Dictionary in list():
		if row.compatible:
			return row.path
	return ""


func create() -> String:
	error = ""
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		error = "The local save folder could not be created."
		return ""
	var id := "%d_%s" % [int(Time.get_unix_time_from_system() * 1000), Crypto.new().generate_random_bytes(8).hex_encode()]
	var path := folder.path_join("game_" + id + ".cfg")
	if FileAccess.file_exists(path):
		error = "A unique local profile could not be allocated. Try again."
		return ""
	var campaign := CAMPAIGN.new(path)
	var next: Dictionary = campaign.data.duplicate(true)
	next.session.label = "Day One · " + Time.get_datetime_string_from_system().replace("T", " ")
	next.session.checkpoint = "church_hill"
	next.opening.stage = "meet"
	next.events.opening_begin = true
	var stored: bool = campaign.persist(next)
	error = campaign.error
	campaign.free()
	return path if stored else ""
