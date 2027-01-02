extends SceneTree
## Live probe of candidate freeway sign anchors on the cooked I-95 and
## VA 195 decks. Reports deck/terrain heights at the span center and at the
## two gantry legs, plus nearby solid obstructions.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"

# [id, x, z, heading_x, heading_z]
const CANDIDATES := [
	["i95_a", -740.7, -88.2, 0.03, -1.0],
	["i95_b", -736.7, -190.8, 0.06, -1.0],
	["i95_c", -731.0, -290.8, 0.05, -1.0],
	["i95_d", -740.2, -11.2, -0.02, -1.0],
	["va195_a", -951.1, -179.7, -0.63, -0.78],
	["va195_b", -968.0, -192.5, -0.64, -0.77],
	["va195_c", -913.7, -150.5, -0.72, -0.69],
	["va195_d", -1030.9, -239.9, -0.62, -0.78],
]


func _initialize() -> void:
	_run.call_deferred()


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, mask := 0xFFFFFFFF) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	q.hit_back_faces = true
	return space.intersect_ray(q)


func _desc(hit: Dictionary) -> Dictionary:
	if hit.is_empty():
		return {"hit": false}
	var col: Object = hit.get("collider")
	var layer := 0
	var cname := ""
	if col is CollisionObject3D:
		layer = (col as CollisionObject3D).collision_layer
	if col is Node:
		cname = str((col as Node).name)
	return {"hit": true, "y": snappedf(float(hit.position.y), 0.001), "layer": layer, "collider": cname, "ny": snappedf(float(hit.normal.y), 0.001)}


func _run() -> void:
	var world := (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node_or_null("FreeDrive")
	var stream: Node = world.get_node_or_null("GISLayers")
	for i in range(2400):
		await process_frame
		if bool(driver.get("initialized")):
			break
	driver.set_physics_process(false)
	driver.set_process(false)
	var space: PhysicsDirectSpaceState3D = driver.get_world_3d().direct_space_state
	var results: Array = []
	for c: Array in CANDIDATES:
		var id: String = c[0]
		var x := float(c[1])
		var z := float(c[2])
		var h := Vector2(float(c[3]), float(c[4])).normalized()
		var right := Vector2(-h.y, h.x)
		stream.set_focus(Vector3(x, 30, z))
		stream.load_now_critical(Vector3(x, 30, z))
		await physics_frame
		await physics_frame
		await physics_frame
		var center := _desc(_ray(space, Vector3(x, 300, z), Vector3(x, -100, z)))
		var legs: Array = []
		for sx: float in [-7.5, 7.5]:
			var lx: float = x + right.x * sx
			var lz: float = z + right.y * sx
			legs.append({
				"xz": [snappedf(lx, 0.01), snappedf(lz, 0.01)],
				"all": _desc(_ray(space, Vector3(lx, 300, lz), Vector3(lx, -100, lz))),
				"terrain": _desc(_ray(space, Vector3(lx, 300, lz), Vector3(lx, -100, lz), 1)),
				"road": _desc(_ray(space, Vector3(lx, 300, lz), Vector3(lx, -100, lz), 2 | 16)),
			})
		# Obstruction ring at center ground+1.2m
		var ground_y := float(center.get("y", 0.0))
		var blocked := []
		for deg in [0, 45, 90, 135, 180, 225, 270, 315]:
			var r := deg_to_rad(float(deg))
			var dir := Vector3(cos(r), 0, sin(r))
			var hit := _ray(space, Vector3(x, ground_y + 1.3, z), Vector3(x, ground_y + 1.3, z) + dir * 4.0)
			if not hit.is_empty():
				blocked.append(deg)
		results.append({"id": id, "xz": [x, z], "heading": [h.x, h.y], "center": center, "legs": legs, "blocked_dirs": blocked})
	var out := {"schema": "rva-signage-freeway-probe/1", "candidates": results}
	var out_path := ProjectSettings.globalize_path("res://../../reports/signage_pilot/freeway_probe.json")
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	print("FREEWAY_PROBE_DONE")
	quit(0)
