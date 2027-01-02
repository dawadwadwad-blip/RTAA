extends SceneTree
## Probes the cooked city shoreline at fixed x intervals on both banks.
## Usage: Godot --headless --fixed-fps 60 --path godot/station_trial \
##   --script res://tools/map_shore_access.gd -- <out_csv>

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_path := args[0] if args.size() > 0 else "user://shore_access_map.csv"
	var w: Node = load("res://assets/rva_gis/pilot/richmond_free_drive.tscn").instantiate()
	var d: Node = w.get_node("FreeDrive")
	root.add_child(w)
	await d.session_ready
	var r = d.river
	d.on_foot = true
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		printerr("cannot open ", out_path)
		quit(1)
		return
	file.store_line("x,side,usable,reason,land_height,normal_y,distance,boat_z,bank_z,approach_gain,terrain_limit")
	var counts := {"usable": 0, "blocked": 0}
	var x := -3000.0
	while x <= -550.0:
		var zn: float = r.bank(r.NORTH, x)
		var zs: float = r.bank(r.SOUTH, x)
		d.survey_stream.load_now(Vector3(x, 8.0, zn + 10.0))
		await physics_frame
		await physics_frame
		r.approach_cache.clear()
		var lim: Dictionary = r.shore_limits_at(x)
		for north in [true, false]:
			var bz: float = zn if north else zs
			var old_z: float = bz + (10.0 if north else -10.0)
			var terrain_limit: float = float(lim.north) if north else float(lim.south)
			var has_limit := not is_nan(terrain_limit)
			var boat_z: float = (terrain_limit + 0.05) if north else (terrain_limit - 0.05)
			if not has_limit:
				boat_z = old_z
			var p := Vector3(x, r.level(x), boat_z)
			r.afloat = true
			r.boat.position = p
			var a: Dictionary = r.landing_assessment(d, p)
			var usable := bool(a.get("possible", false))
			if usable:
				counts.usable += 1
			else:
				counts.blocked += 1
			var gain: float = (old_z - boat_z) if north else (boat_z - old_z)
			file.store_line("%.0f,%s,%s,%s,%.3f,%.3f,%.2f,%.2f,%.2f,%.2f,%.2f" % [
				x, "north" if north else "south", str(usable), str(a.get("reason", "")),
				float(a.get("land_height", 0.0)), float(a.get("normal_y", 0.0)), float(a.get("distance", 0.0)),
				boat_z, bz, gain, terrain_limit if has_limit else NAN])
		await physics_frame
		x += 25.0
	file.close()
	print("MAP_DONE usable=", counts.usable, " blocked=", counts.blocked, " path=", out_path)
	quit()

func _initialize() -> void:
	run.call_deferred()
