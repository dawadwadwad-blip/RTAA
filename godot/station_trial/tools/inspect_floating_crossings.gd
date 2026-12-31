extends SceneTree
## Read-only inspection of the South 9th, South 10th, and South Sheppard crossings
## in the cooked Free Drive scene (free_drive_f79f3ddfd1a21456).
## Captures raycast profiles (road, metro/freeway, walk, terrain) and side/road-level
## screenshots to distinguish legitimate overpass clearance from missing structure.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const ROAD_MASK := 2
const METRO_MASK := 16
const TERRAIN_MASK := 1
const WALK_MASK := 8
const ALL_MASK := 31

var world: Node3D
var stream: Node
var space: PhysicsDirectSpaceState3D
var out_dir: String = ""

var sites := [
	{
		"id": "s9th_374729954",
		"label": "South 9th St (osm/way/374729954/1, worst 4.698m)",
		"focus": Vector3(-1523.66, 27.12, -539.82),
		"probes": [
			Vector2(-1523.66, -539.82),
			Vector2(-1507.37, -565.24),
			Vector2(-1510.01, -567.39),
			Vector2(-1527.56, -540.42),
			Vector2(-1535.92, -530.13),
			Vector2(-1500.43, -573.78),
			Vector2(-1491.20, -553.22),
			Vector2(-1514.21, -530.73),
		],
		"shots": [
			{"name": "s9th_driver", "pos": Vector3(-1548.0, 29.8, -514.0), "target": Vector3(-1516.0, 26.8, -549.0)},
			{"name": "s9th_under_side", "pos": Vector3(-1555.0, 25.0, -565.0), "target": Vector3(-1515.0, 25.0, -545.0)},
			{"name": "s9th_trench_overview", "pos": Vector3(-1560.0, 42.0, -595.0), "target": Vector3(-1512.0, 25.5, -548.0)},
		],
	},
	{
		"id": "s10th_6038562",
		"label": "South 10th St (osm/way/6038562/4, worst 3.836m)",
		"focus": Vector3(-1411.0, 25.7, -470.0),
		"probes": [
			Vector2(-1422.65, -458.95),
			Vector2(-1417.31, -454.74),
			Vector2(-1421.22, -455.27),
			Vector2(-1400.19, -481.99),
			Vector2(-1398.95, -483.56),
			Vector2(-1402.86, -484.09),
			Vector2(-1433.91, -437.69),
			Vector2(-1387.10, -498.23),
		],
		"shots": [
			{"name": "s10th_driver", "pos": Vector3(-1442.0, 28.0, -435.0), "target": Vector3(-1408.0, 25.5, -474.0)},
			{"name": "s10th_under_side", "pos": Vector3(-1448.0, 23.5, -490.0), "target": Vector3(-1410.0, 24.0, -468.0)},
			{"name": "s10th_trench_overview", "pos": Vector3(-1460.0, 40.0, -512.0), "target": Vector3(-1410.0, 24.5, -470.0)},
		],
	},
	{
		"id": "ssheppard_266493115",
		"label": "South Sheppard St (osm/way/266493115/2, 1.282m)",
		"focus": Vector3(-5128.90, 63.33, -2185.82),
		"probes": [
			Vector2(-5128.90, -2185.82),
			Vector2(-5125.87, -2183.71),
			Vector2(-5124.16, -2191.99),
			Vector2(-5123.03, -2197.99),
			Vector2(-5121.89, -2204.06),
			Vector2(-5126.50, -2175.00),
		],
		"shots": [
			{"name": "ssheppard_driver", "pos": Vector3(-5120.0, 66.0, -2215.0), "target": Vector3(-5126.0, 63.0, -2182.0)},
			{"name": "ssheppard_under_side", "pos": Vector3(-5148.0, 62.5, -2192.0), "target": Vector3(-5126.0, 62.5, -2184.0)},
			{"name": "ssheppard_overview", "pos": Vector3(-5158.0, 74.0, -2212.0), "target": Vector3(-5126.0, 62.8, -2186.0)},
		],
	},
]


func _initialize() -> void:
	out_dir = OS.get_environment("INSPECT_OUT")
	if out_dir.is_empty():
		out_dir = "res://outputs/floating_inspect"
	DirAccess.make_dir_recursive_absolute(out_dir)
	run.call_deferred()


func ticks(count: int) -> void:
	for _i in count:
		await physics_frame


func frames(count: int) -> void:
	for _i in count:
		await process_frame


func _node_path_short(node: Object) -> String:
	var n := node as Node
	if n == null:
		return ""
	var parts: Array = []
	for _d in 5:
		if n == null:
			break
		parts.append(str(n.name))
		n = n.get_parent()
	parts.reverse()
	return "/".join(parts)


func multi_ray(x: float, z: float, mask: int, from_y: float = 120.0, to_y: float = -40.0) -> Array:
	var hits: Array = []
	var cur_y := from_y
	var exclude: Array[RID] = []
	for _i in 8:
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, cur_y, z), Vector3(x, to_y, z), mask, exclude)
		var h := space.intersect_ray(q)
		if h.is_empty():
			break
		var col: CollisionObject3D = h.collider as CollisionObject3D
		hits.append({
			"y": snappedf(float(h.position.y), 0.001),
			"normal_y": snappedf(float(h.normal.y), 0.001),
			"layer": col.collision_layer if col != null else -1,
			"source": _node_path_short(h.collider),
		})
		exclude.append(h.rid)
	return hits


func run() -> void:
	world = load(SCENE).instantiate()
	root.add_child(world)
	var driver := world.get_node_or_null("FreeDrive")
	stream = world.get_node_or_null("GISLayers")
	space = world.get_world_3d().direct_space_state
	await ticks(12)
	if driver != null:
		driver.set_physics_process(false)
		driver.set_process(false)
		if driver is Node3D:
			(driver as Node3D).visible = false
	if stream != null:
		stream.set_process(false)
		stream.load_radius_m = 180.0
		stream.unload_margin_m = 30.0

	var cam := Camera3D.new()
	cam.fov = 58.0
	cam.far = 2500.0
	world.add_child(cam)
	cam.current = true

	var report := {"sites": []}
	for site: Dictionary in sites:
		var focus: Vector3 = site.focus
		print("LOADING ", site.id, " at ", focus)
		if stream != null:
			stream.load_now(focus)
		await ticks(8)
		await frames(6)

		var site_out := {"id": site.id, "label": site.label, "probes": [], "shots": [], "nearby_nodes": []}
		# Collect visible meshes/structures near focus (bridges, piers, walls, expressway)
		for probe: Vector2 in site.probes:
			var road_hits := multi_ray(probe.x, probe.y, ROAD_MASK, 120.0, -20.0)
			var metro_hits := multi_ray(probe.x, probe.y, METRO_MASK, 120.0, -20.0)
			var terr_hits := multi_ray(probe.x, probe.y, TERRAIN_MASK, 120.0, -20.0)
			var walk_hits := multi_ray(probe.x, probe.y, WALK_MASK, 120.0, -20.0)
			var entry := {
				"xz": [snappedf(probe.x, 0.01), snappedf(probe.y, 0.01)],
				"road": road_hits,
				"metro": metro_hits,
				"terrain": terr_hits,
				"walk": walk_hits,
			}
			site_out.probes.append(entry)
			var ry := str(road_hits[0].y) if not road_hits.is_empty() else "NONE"
			var my := str(metro_hits[0].y) if not metro_hits.is_empty() else "NONE"
			var ty := str(terr_hits[0].y) if not terr_hits.is_empty() else "NONE"
			print("PROBE ", site.id, " (", probe.x, ",", probe.y, ") road=", ry, " metro=", my, " terrain=", ty)

		for shot: Dictionary in site.shots:
			cam.look_at_from_position(shot.pos, shot.target, Vector3.UP)
			await frames(5)
			var img := root.get_viewport().get_texture().get_image()
			var path := out_dir.path_join(shot.name + ".jpg")
			var err := img.save_jpg(path, 0.88)
			print("SHOT ", path, " err=", err)
			site_out.shots.append(path)

		report.sites.append(site_out)

	var f := FileAccess.open(out_dir.path_join("inspection.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	print("INSPECTION_DONE ", out_dir)
	quit()
