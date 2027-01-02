extends SceneTree
## Final live check of deck-mounted overhead gantry anchors.
## [id, x, z, heading_x, heading_z, span]
const CANDIDATES := [
	["i95_190", -736.7, -190.8, 0.06, -1.0, 11.0],
	["i95_291", -731.0, -290.8, 0.05, -1.0, 11.0],
	["va195_968", -968.0, -192.5, 0.84, 0.54, 8.0],
	["va195_1031", -1030.9, -239.9, 0.82, 0.57, 8.0],
	["va195_980", -979.6, -201.5, 0.79, 0.61, 8.6],
]
const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"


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
	if col is CollisionObject3D:
		layer = (col as CollisionObject3D).collision_layer
	return {"hit": true, "y": snappedf(float(hit.position.y), 0.001), "layer": layer, "ny": snappedf(float(hit.normal.y), 0.001)}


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
		var span := float(c[5])
		stream.set_focus(Vector3(x, 30, z))
		stream.load_now_critical(Vector3(x, 30, z))
		await physics_frame
		await physics_frame
		await physics_frame
		var center := _desc(_ray(space, Vector3(x, 300, z), Vector3(x, -100, z)))
		var legs: Array = []
		for sx: float in [-span * 0.5, span * 0.5]:
			var lx: float = x + right.x * sx
			var lz: float = z + right.y * sx
			legs.append({
				"xz": [snappedf(lx, 0.01), snappedf(lz, 0.01)],
				"top": _desc(_ray(space, Vector3(lx, 300, lz), Vector3(lx, -100, lz))),
				"terrain": _desc(_ray(space, Vector3(lx, 300, lz), Vector3(lx, -100, lz), 1)),
			})
		results.append({"id": id, "xz": [x, z], "heading": [h.x, h.y], "span": span, "center": center, "legs": legs})
	var out := {"schema": "rva-signage-freeway-final/1", "candidates": results}
	var f := FileAccess.open(ProjectSettings.globalize_path("res://../../reports/signage_pilot/freeway_final_probe.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	print("FREEWAY_FINAL_DONE")
	quit(0)
