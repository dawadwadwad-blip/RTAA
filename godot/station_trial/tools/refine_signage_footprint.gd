extends SceneTree
## Live local search for the few sites where the exact base footprint ring
## crosses a narrow sidewalk edge. Scans a 0.25 m grid within 5 m of the
## failed spot and returns the closest fully clear sidewalk position.
## Reads reports/signage_pilot/live_validation.json and writes
## reports/signage_pilot/footprint_refinement.json.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const IN_DEFAULT := "res://../../reports/signage_pilot/live_validation.json"
const OUT_DEFAULT := "res://../../reports/signage_pilot/footprint_refinement.json"

var world: Node
var driver: Node
var stream: Node
var space: PhysicsDirectSpaceState3D


func _initialize() -> void:
	_run.call_deferred()


func _ray(from: Vector3, to: Vector3, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	q.hit_back_faces = true
	return space.intersect_ray(q)


func _layer(hit: Dictionary) -> int:
	var col: Object = hit.get("collider")
	if col is CollisionObject3D:
		return (col as CollisionObject3D).collision_layer
	return 0


func _ground(x: float, z: float) -> Dictionary:
	var hit := _ray(Vector3(x, 300.0, z), Vector3(x, -100.0, z), 0xFFFFFFFF)
	if hit.is_empty():
		return {"hit": false}
	return {"hit": true, "y": float(hit.position.y), "layer": _layer(hit)}


func _blocked(x: float, y: float, z: float) -> bool:
	for dir: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1),
			Vector3(1, 0, 1).normalized(), Vector3(-1, 0, 1).normalized(),
			Vector3(1, 0, -1).normalized(), Vector3(-1, 0, -1).normalized()]:
		var from := Vector3(x, y, z)
		if not _ray(from, from + dir * 1.0, 0xFFFFFFFF).is_empty():
			return true
	return false


func _valid_ground(x: float, z: float, item: Dictionary) -> Dictionary:
	var c := _ground(x, z)
	if not bool(c.get("hit", false)) or (int(c.layer) & 8) == 0:
		return {"ok": false}
	var gy: float = c.y
	# Oriented totem plinth corners + 0.22 m post contact ring.
	var pts: Array[Vector2] = []
	for k in range(8):
		var ang := TAU * float(k) / 8.0
		pts.append(Vector2(x + cos(ang) * 0.22, z + sin(ang) * 0.22))
	if str(item.get("type", "")) == "totem":
		var yaw := deg_to_rad(float(item.get("yaw_deg", 0.0)))
		var bx := Vector3(cos(yaw), 0.0, -sin(yaw))
		var bz := Vector3(sin(yaw), 0.0, cos(yaw))
		var origin := Vector3(x, 0.0, z)
		for sx: float in [-0.48, 0.48]:
			for sz: float in [-0.16, 0.16]:
				var corner: Vector3 = origin + bx * sx + bz * sz
				pts.append(Vector2(corner.x, corner.z))
	for p: Vector2 in pts:
		var g := _ground(p.x, p.y)
		if not bool(g.get("hit", false)) or (int(g.layer) & 8) == 0 or absf(float(g.y) - gy) > 0.12:
			return {"ok": false}
	# Base and walking clearance from roadway: no road within 0.9 m.
	for k in range(16):
		var ang := TAU * float(k) / 16.0
		for r: float in [0.35, 0.9]:
			var g := _ground(x + cos(ang) * r, z + sin(ang) * r)
			if bool(g.get("hit", false)) and (int(g.layer) & (2 | 16)) != 0:
				return {"ok": false}
	if _blocked(x, gy + 0.8, z) or _blocked(x, gy + 1.8, z):
		return {"ok": false}
	return {"ok": true, "y": gy}


func _run() -> void:
	world = (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	driver = world.get_node_or_null("FreeDrive")
	if driver == null:
		driver = world.find_child("FreeDrive", true, false)
	stream = world.get_node_or_null("GISLayers")
	for _i in range(2400):
		await process_frame
		if bool(driver.get("initialized")):
			break
	if not bool(driver.get("initialized")):
		push_error("FreeDrive did not initialize")
		quit(2)
		return
	driver.set_physics_process(false)
	driver.set_process(false)
	space = driver.get_world_3d().direct_space_state
	var in_path := OS.get_environment("RVA_REFINE_IN")
	if in_path.is_empty():
		in_path = ProjectSettings.globalize_path(IN_DEFAULT)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(in_path))
	var fixes: Array = []
	for rec: Dictionary in data.get("records", []):
		if bool(rec.get("passed", false)) or rec.group == "freeway_signs":
			continue
		var path := "res://" + str(rec.file)
		var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var item: Dictionary = doc[rec.group][int(rec.index)]
		var ox := float(rec.pos_xz[0])
		var oz := float(rec.pos_xz[1])
		# Load all cells around the search radius before scanning.
		stream.set_focus(Vector3(ox, 30.0, oz))
		for _w in range(8):
			stream.load_now_critical(Vector3(ox, 30.0, oz))
			await physics_frame
		var best: Dictionary = {}
		var radius := 0.0
		var step := 0.25
		var max_r := 5.0
		while radius <= max_r and best.is_empty():
			var count := int(round(TAU * radius / step)) if radius > 0.0 else 1
			for k in range(count):
				var ang := TAU * float(k) / maxf(1.0, float(count))
				var x := ox + cos(ang) * radius
				var z := oz + sin(ang) * radius
				var v := _valid_ground(x, z, item)
				if bool(v.get("ok", false)):
					var jx := float(item.get("junction_xz", [ox, oz])[0])
					var jz := float(item.get("junction_xz", [ox, oz])[1])
					var dj := Vector2(x, z).distance_to(Vector2(jx, jz))
					if best.is_empty() or dj < float(best.junction_distance_m):
						best = {"pos_xz": [snappedf(x, 0.001), snappedf(z, 0.001)], "ground_y": snappedf(float(v.y), 0.001),
							"junction_distance_m": dj}
			radius += step
		if best.is_empty():
			print("REFINE_FAIL ", rec.group, " ", rec.key)
		else:
			fixes.append({"file": rec.file, "group": rec.group, "index": rec.index, "key": rec.key,
				"old_xz": rec.pos_xz, "pos_xz": best.pos_xz, "ground_y": best.ground_y,
				"move_m": snappedf(Vector2(ox, oz).distance_to(Vector2(best.pos_xz[0], best.pos_xz[1])), 0.01)})
			print("REFINE ", rec.key, " ", rec.pos_xz, " -> ", best.pos_xz, " move=", snappedf(Vector2(ox, oz).distance_to(Vector2(best.pos_xz[0], best.pos_xz[1])), 0.01))
	var out_path := OS.get_environment("RVA_REFINE_OUT")
	if out_path.is_empty():
		out_path = ProjectSettings.globalize_path(OUT_DEFAULT)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"schema": "rva-signage-footprint-refinement/1", "fixes": fixes}, "\t"))
	f.close()
	print("REFINE_DONE fixes=", fixes.size())
	quit(0)
