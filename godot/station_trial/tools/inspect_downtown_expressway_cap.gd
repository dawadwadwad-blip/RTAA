extends SceneTree
## Read-only inspection of the Downtown Expressway (VA-195) covered/capped section
## around Kanawha Plaza (7th–10th/11th St corridor) in richmond_free_drive.tscn.
## Also captures matched BEFORE screenshots for comparison.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const PILOT_SCRIPT := "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\godot\\station_trial\\tools\\overpass_structure_pilot.gd"

const TERRAIN_MASK := 1
const ROAD_MASK := 2
const METRO_MASK := 16

var world: Node3D
var stream: Node
var space: PhysicsDirectSpaceState3D
var out_dir: String = ""


func _initialize() -> void:
	out_dir = OS.get_environment("EXPWY_OUT")
	if out_dir.is_empty():
		out_dir = "C:\\Users\\dan-w\\OneDrive\\Documents\\ChatGPT\\Game\\Downtown-expressway-cap\\reports\\downtown_expressway_cap\\before"
	DirAccess.make_dir_recursive_absolute(out_dir)
	run.call_deferred()


func ticks(n: int) -> void:
	for _i in n:
		await physics_frame


func frames(n: int) -> void:
	for _i in n:
		await process_frame


func _node_path_short(node: Object) -> String:
	var n := node as Node
	if n == null:
		return ""
	var parts := []
	for _i in 4:
		if n == null:
			break
		parts.append(str(n.name))
		n = n.get_parent()
	parts.reverse()
	return "/".join(parts)


func _ray(x: float, z: float, mask: int, top_y: float = 120.0, bot_y: float = -20.0) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, top_y, z), Vector3(x, bot_y, z), mask))


func _scan_route_ways() -> Array:
	var raw := FileAccess.get_file_as_string("res://data/i95_corridor_extended_route.json")
	if raw.begins_with("\ufeff"):
		raw = raw.substr(1)
	var data = JSON.parse_string(raw)
	var hits := []
	if not (data is Dictionary and data.has("ways")):
		return hits
	for w in data["ways"]:
		if not (w is Dictionary):
			continue
		var pts: Array = w.get("points", [])
		var in_box := false
		var min_x := INF
		var max_x := -INF
		var min_z := INF
		var max_z := -INF
		for p in pts:
			if p is Array and p.size() >= 2:
				var px := float(p[0])
				var pz := float(p[1])
				min_x = minf(min_x, px)
				max_x = maxf(max_x, px)
				min_z = minf(min_z, pz)
				max_z = maxf(max_z, pz)
				if px >= -1850.0 and px <= -1150.0 and pz >= -850.0 and pz <= -200.0:
					in_box = true
		if in_box:
			hits.append({
				"osm_id": int(w.get("osm_id", 0)),
				"name": str(w.get("name", "")),
				"ref": str(w.get("ref", "")),
				"highway": str(w.get("highway", "")),
				"lanes": int(w.get("lanes", 0)),
				"tunnel": str(w.get("tunnel", "")),
				"bridge": str(w.get("bridge", "")),
				"layer": str(w.get("layer", "")),
				"num_pts": pts.size(),
				"bbox_xz": [snappedf(min_x, 0.1), snappedf(min_z, 0.1), snappedf(max_x, 0.1), snappedf(max_z, 0.1)],
			})
	return hits


func _scan_grid() -> Dictionary:
	# Scan the expressway corridor from x=-1780 to x=-1260, z=-780 to z=-340
	var metro_samples := []
	var road_over_metro := []
	var x := -1780.0
	while x <= -1260.0:
		var z := -780.0
		while z <= -340.0:
			var mh := _ray(x, z, METRO_MASK)
			if not mh.is_empty():
				var my: float = mh.position.y
				var th := _ray(x, z, TERRAIN_MASK)
				var ty: float = th.position.y if not th.is_empty() else NAN
				var rh := _ray(x, z, ROAD_MASK, 100.0, my + 0.5)
				var ry: float = rh.position.y if not rh.is_empty() else NAN
				var rsrc: String = _node_path_short(rh.collider) if not rh.is_empty() else ""
				metro_samples.append({
					"x": x, "z": z,
					"my": snappedf(my, 0.01),
					"ty": snappedf(ty, 0.01) if not is_nan(ty) else null,
					"ry": snappedf(ry, 0.01) if not is_nan(ry) else null,
					"gap": snappedf(ry - my, 0.01) if not is_nan(ry) else null,
					"rsrc": rsrc,
				})
				if not is_nan(ry) and (ry - my) > 1.5:
					road_over_metro.append({
						"x": x, "z": z,
						"my": snappedf(my, 0.01),
						"ry": snappedf(ry, 0.01),
						"sep": snappedf(ry - my, 0.01),
						"rsrc": rsrc,
					})
			z += 8.0
		x += 8.0
	return {
		"metro_count": metro_samples.size(),
		"road_over_metro_count": road_over_metro.size(),
		"metro_samples": metro_samples,
		"road_over_metro": road_over_metro,
	}


func run() -> void:
	world = load(SCENE).instantiate()
	root.add_child(world)
	stream = world.get_node_or_null("GISLayers")
	var driver := world.get_node_or_null("FreeDrive")
	space = world.get_world_3d().direct_space_state
	await ticks(12)
	if driver != null:
		driver.set_physics_process(false)
		driver.set_process(false)
	if stream != null:
		stream.set_process(false)
		stream.load_radius_m = 280.0
		stream.unload_margin_m = 40.0

	# Load the whole Kanawha Plaza / 7th-11th St corridor
	stream.load_now(Vector3(-1560.0, 26.0, -580.0))
	await ticks(6)
	stream.load_now(Vector3(-1480.0, 26.0, -520.0))
	await ticks(6)
	stream.load_now(Vector3(-1410.0, 26.0, -470.0))
	await ticks(6)

	# Build OverpassStructurePilot (6dd87d1 baseline) so BEFORE shots include verified 6dd87d1 repairs
	var pilot_res := load(PILOT_SCRIPT)
	var pilot: Node3D = pilot_res.new()
	pilot.name = "OverpassStructurePilot"
	pilot.auto_build_on_ready = false
	world.add_child(pilot)
	var pilot_stats: Dictionary = pilot.build_all(world, stream)

	var route_ways := _scan_route_ways()
	print("ROUTE_WAYS_IN_BOX ", route_ways.size())
	for w: Dictionary in route_ways:
		print("  WAY ", w)

	var grid := _scan_grid()
	print("METRO_SAMPLES ", grid.metro_count, " ROAD_OVER_METRO ", grid.road_over_metro_count)

	# Compute bounding box of road_over_metro hits
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	for r: Dictionary in grid.road_over_metro:
		min_x = minf(min_x, float(r.x))
		max_x = maxf(max_x, float(r.x))
		min_z = minf(min_z, float(r.z))
		max_z = maxf(max_z, float(r.z))
	print("ROAD_OVER_METRO_BBOX x=[", min_x, ", ", max_x, "] z=[", min_z, ", ", max_z, "]")

	var report := {
		"pilot_stats": pilot_stats,
		"route_ways_in_box": route_ways,
		"grid_summary": {
			"metro_count": grid.metro_count,
			"road_over_metro_count": grid.road_over_metro_count,
			"road_over_metro_bbox": [min_x, min_z, max_x, max_z],
		},
		"road_over_metro": grid.road_over_metro,
		"metro_samples": grid.metro_samples,
	}
	var f := FileAccess.open(out_dir.path_join("before_inspection.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()

	# Capture matched BEFORE screenshots if not headless
	if DisplayServer.get_name() != "headless":
		var cam := Camera3D.new()
		cam.fov = 62.0
		cam.far = 2500.0
		world.add_child(cam)
		cam.current = true
		var shots := [
			{"name": "aerial_kanawha", "focus": Vector3(-1520.0, 26.0, -540.0), "pos": Vector3(-1640.0, 120.0, -680.0), "target": Vector3(-1480.0, 24.0, -515.0)},
			{"name": "west_portal_eb", "focus": Vector3(-1620.0, 25.0, -620.0), "pos": Vector3(-1680.0, 27.5, -665.0), "target": Vector3(-1550.0, 24.5, -565.0)},
			{"name": "east_portal_wb", "focus": Vector3(-1420.0, 24.0, -470.0), "pos": Vector3(-1350.0, 26.0, -420.0), "target": Vector3(-1480.0, 23.5, -515.0)},
			{"name": "surface_kanawha_9th", "focus": Vector3(-1520.0, 27.0, -540.0), "pos": Vector3(-1585.0, 32.0, -515.0), "target": Vector3(-1490.0, 27.0, -555.0)},
			{"name": "trench_9th_to_10th", "focus": Vector3(-1465.0, 22.0, -505.0), "pos": Vector3(-1495.0, 24.5, -525.0), "target": Vector3(-1425.0, 23.0, -475.0)},
		]
		for s: Dictionary in shots:
			stream.load_now(s.focus)
			await ticks(6)
			cam.look_at_from_position(s.pos, s.target, Vector3.UP)
			await frames(3)
			var img := root.get_viewport().get_texture().get_image()
			var p := out_dir.path_join(str(s.name) + ".png")
			img.save_png(p)
			print("BEFORE_SHOT ", p)

	print("INSPECT_DONE")
	quit(0)
