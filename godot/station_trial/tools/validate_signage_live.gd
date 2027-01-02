extends SceneTree
## Live placement verification for the corrected pilot and expansion chunks.
## Loads the real cooked Richmond city and checks each sign against live
## collision: surface type, base footprint, building/road obstruction,
## overlap, and freeway deck/leg/clearance/orientation constraints.
## Writes reports/signage_pilot/live_validation.json.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const KIT_DIR := "res://assets/richmond_street_signage/"
const OUT_DEFAULT := "res://../../reports/signage_pilot/live_validation.json"
const FREE_GAP_MIN_M := 4.9
const EXISTING_GANTRY_XZ := [[-738.0, -110.0], [-708.0, -465.0], [-1145.0, -315.0], [-560.0, -695.0]]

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


func _settle_at(x: float, z: float) -> void:
	var p := Vector3(x, 30.0, z)
	stream.set_focus(p)
	stream.load_now_critical(p)
	for _i in range(40):
		await physics_frame
		if stream.pending_count() == 0:
			break
	await physics_frame


func _ground_at(x: float, z: float) -> Dictionary:
	var hit := _ray(Vector3(x, 300.0, z), Vector3(x, -100.0, z), 0xFFFFFFFF)
	if hit.is_empty():
		return {"hit": false}
	return {"hit": true, "y": float(hit.position.y), "layer": _layer(hit), "normal_y": float(hit.normal.y)}


func _blocked(x: float, y: float, z: float, dist: float) -> bool:
	for dir: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1),
			Vector3(1, 0, 1).normalized(), Vector3(-1, 0, 1).normalized(),
			Vector3(1, 0, -1).normalized(), Vector3(-1, 0, -1).normalized()]:
		var from := Vector3(x, y, z)
		if not _ray(from, from + dir * dist, 0xFFFFFFFF).is_empty():
			return true
	return false


func _load_entries() -> Array:
	var entries: Array = []
	var files: Array[String] = [KIT_DIR + "pilot_placements_corrected.json"]
	var index_path := KIT_DIR + "expansion/index.json"
	if FileAccess.file_exists(index_path):
		var idx: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(index_path))
		for c: Dictionary in idx.get("chunks", []):
			files.append(KIT_DIR + "expansion/" + str(c.file))
	for path: String in files:
		if not FileAccess.file_exists(path):
			continue
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for group: String in ["street_assemblies", "one_way_signs", "historic_signs", "freeway_signs"]:
			var arr: Array = data.get(group, [])
			for i in range(arr.size()):
				var item: Dictionary = arr[i]
				entries.append({"file": path, "group": group, "index": i, "item": item})
	return entries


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
	var entries := _load_entries()
	var records: Array = []
	for e: Dictionary in entries:
		var item: Dictionary = e.item
		var group: String = e.group
		var px := float(item.pos_xz[0])
		var pz := float(item.pos_xz[1])
		await _settle_at(px, pz)
		var reasons: Array[String] = []
		var center := _ground_at(px, pz)
		var rec := {
			"file": str(e.file).replace("res://", ""),
			"group": group,
			"index": e.index,
			"key": str(item.get("junction_id", item.get("id", item.get("edge_id", str(e.index))))),
			"pos_xz": [px, pz],
			"reasons": reasons,
		}
		if not bool(center.get("hit", false)):
			reasons.append("no_ground_below_base")
			records.append(rec)
			continue
		var gy: float = center.y
		var layer: int = center.layer
		rec["ground_y"] = snappedf(gy, 0.001)
		rec["center_layer"] = layer
		if group == "freeway_signs":
			# Deck surface, leg contact, overhead clearance and facing.
			if not bool(item.get("type", "") == "overhead_gantry") or (layer & 16) == 0:
				reasons.append("freeway_not_on_metro_deck")
			var yaw := deg_to_rad(float(item.get("yaw_deg", 0.0)))
			var normal := Vector3(sin(yaw), 0.0, cos(yaw))
			var heading: Array = item.get("verified_heading_xz", [0.0, -1.0])
			var h := Vector3(float(heading[0]), 0.0, float(heading[1])).normalized()
			rec["facing_dot"] = snappedf(normal.dot(-h), 4)
			if normal.dot(-h) < 0.995:
				reasons.append("freeway_panel_not_facing_traffic")
			var span := float(item.get("span_m", 11.0))
			var right := Vector3(cos(yaw), 0.0, -sin(yaw))
			for sx: float in [-span * 0.5, span * 0.5]:
				var leg_pos: Vector3 = Vector3(px, gy, pz) + right * sx
				var leg := _ground_at(leg_pos.x, leg_pos.z)
				if not bool(leg.get("hit", false)) or (int(leg.layer) & 16) == 0 or absf(float(leg.y) - gy) > 0.05:
					reasons.append("freeway_leg_not_on_same_deck")
			var clr := float(item.get("clearance_height_m", 5.8)) - 0.4
			rec["overhead_clearance_m"] = snappedf(clr, 0.01)
			if clr < FREE_GAP_MIN_M:
				reasons.append("freeway_overhead_clearance_below_4_9m")
			for g: Array in EXISTING_GANTRY_XZ:
				if Vector2(px, pz).distance_to(Vector2(float(g[0]), float(g[1]))) < 30.0:
					reasons.append("too_close_to_existing_gantry")
			rec["passed"] = reasons.is_empty()
			records.append(rec)
			continue
		# Ground-mounted signs: must stand on sidewalk, not road/terrain.
		if (layer & 8) == 0:
			reasons.append("base_not_on_sidewalk_layer")
		# Footprint: sample the actual post/plinth contact ring at 0.22 m
		# (totem plinths also check their 0.96 x 0.32 m oriented base corners).
		var footprint_ok := true
		var min_foot_y := gy
		var max_foot_y := gy
		var foot_pts: Array[Vector2] = []
		for k in range(8):
			var ang := TAU * float(k) / 8.0
			foot_pts.append(Vector2(px + cos(ang) * 0.22, pz + sin(ang) * 0.22))
		if group == "historic_signs" and str(item.get("type", "")) == "totem":
			var yaw := deg_to_rad(float(item.get("yaw_deg", 0.0)))
			var bx := Vector3(cos(yaw), 0.0, -sin(yaw))
			var bz := Vector3(sin(yaw), 0.0, cos(yaw))
			var origin := Vector3(px, 0.0, pz)
			for sx: float in [-0.48, 0.48]:
				for sz: float in [-0.16, 0.16]:
					var corner: Vector3 = origin + bx * sx + bz * sz
					foot_pts.append(Vector2(corner.x, corner.z))
		for fp: Vector2 in foot_pts:
			var g := _ground_at(fp.x, fp.y)
			if not bool(g.get("hit", false)) or (int(g.layer) & 8) == 0:
				footprint_ok = false
				continue
			min_foot_y = minf(min_foot_y, float(g.y))
			max_foot_y = maxf(max_foot_y, float(g.y))
		if not footprint_ok:
			reasons.append("base_footprint_not_fully_on_sidewalk")
		if max_foot_y - min_foot_y > 0.15:
			reasons.append("base_footprint_sloped_or_buried")
		rec["footprint_dy_m"] = snappedf(max_foot_y - min_foot_y, 0.001)
		# Clearance from building/prop obstructions around the post at two heights.
		if _blocked(px, gy + 0.8, pz, 1.0) or _blocked(px, gy + 1.8, pz, 1.0):
			reasons.append("building_or_prop_obstruction")
		# The post base must not overlap the roadway/curb at 0.35 m.
		for k in range(8):
			var ang := TAU * float(k) / 8.0
			var g := _ground_at(px + cos(ang) * 0.35, pz + sin(ang) * 0.35)
			if bool(g.get("hit", false)) and (int(g.layer) & (2 | 16)) != 0:
				reasons.append("post_base_overlaps_roadway")
				break
		rec["passed"] = reasons.is_empty()
		records.append(rec)
		print("CHECK ", group, " ", rec.key, " ", rec.pos_xz, " -> ", "PASS" if rec.passed else str(reasons))

	# Pairwise overlap audit.
	for i in range(records.size()):
		var a: Dictionary = records[i]
		if not a.has("ground_y"):
			continue
		for j in range(i + 1, records.size()):
			var b: Dictionary = records[j]
			if not b.has("ground_y"):
				continue
			var d := Vector2(float(a.pos_xz[0]), float(a.pos_xz[1])).distance_to(
				Vector2(float(b.pos_xz[0]), float(b.pos_xz[1])))
			var min_d := 1.8 if (a.group == "street_assemblies" or a.group == "historic_signs") else 1.1
			if d < min_d:
				if not a.reasons.has("overlap_with_other_sign"):
					a.reasons.append("overlap_with_other_sign")
				if not b.reasons.has("overlap_with_other_sign"):
					b.reasons.append("overlap_with_other_sign")
				a.passed = false
				b.passed = false

	var failed := 0
	for r: Dictionary in records:
		if not bool(r.get("passed", false)):
			failed += 1
	var out_path := OS.get_environment("RVA_LIVE_VALIDATE_OUT")
	if out_path.is_empty():
		out_path = ProjectSettings.globalize_path(OUT_DEFAULT)
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"schema": "rva-street-signage-live-validation/1",
		"scene": SCENE,
		"total": records.size(),
		"passed": records.size() - failed,
		"failed": failed,
		"records": records,
	}, "\t"))
	f.close()
	print("LIVE_VALIDATION total=", records.size(), " passed=", records.size() - failed, " failed=", failed)
	quit(0 if failed == 0 else 1)
