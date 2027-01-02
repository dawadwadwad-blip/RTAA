extends SceneTree
## Live clearance probe for the signage pilot. For each approved placement
## anchor, samples the real cooked city collision on a local grid and records
## surface type, distance to road, and nearby building/solid obstructions.
## Also records existing street signage nodes in the cooked dressing.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const PLACEMENTS := "res://assets/richmond_street_signage/pilot_placements.json"
const STEP := 0.75
const HALF := 11.25


func _initialize() -> void:
	_run.call_deferred()


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	q.hit_back_faces = true
	return space.intersect_ray(q)


func _run() -> void:
	var world := (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	var driver: Node = world.get_node_or_null("FreeDrive")
	if driver == null:
		driver = world.find_child("FreeDrive", true, false)
	var stream: Node = world.get_node_or_null("GISLayers")
	for i in range(2400):
		await process_frame
		if bool(driver.get("initialized")):
			break
	if not bool(driver.get("initialized")):
		push_error("FreeDrive did not initialize")
		quit(2)
		return
	driver.set_physics_process(false)
	driver.set_process(false)
	var space: PhysicsDirectSpaceState3D = driver.get_world_3d().direct_space_state
	var placements_path := OS.get_environment("RVA_PROBE_SITES")
	if placements_path.is_empty():
		placements_path = PLACEMENTS
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(placements_path))

	var entries: Array = []
	for key in ["street_assemblies", "one_way_signs", "historic_signs", "freeway_signs"]:
		for item: Dictionary in data.get(key, []):
			var copy: Dictionary = item.duplicate(true)
			copy["_group"] = key
			entries.append(copy)

	# Existing street-sign dressing in the cooked city.
	var existing: Array = []
	for node in world.find_children("*", "", true, false):
		var n := str(node.name)
		if not (n.begins_with("Corridor sign") or n.findn("Street Sign") >= 0):
			continue
		var pos := Vector3.ZERO
		if node is Node3D:
			pos = (node as Node3D).global_position
		existing.append({"path": str(node.get_path()), "name": n, "pos": [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01)]})
		if node is MeshInstance3D:
			var bb: AABB = (node as MeshInstance3D).get_aabb()
			existing.back()["aabb_min"] = [snappedf(bb.position.x, 0.01), snappedf(bb.position.y, 0.01), snappedf(bb.position.z, 0.01)]
			existing.back()["aabb_max"] = [snappedf(bb.end.x, 0.01), snappedf(bb.end.y, 0.01), snappedf(bb.end.z, 0.01)]

	var sites: Array = []
	for item: Dictionary in entries:
		var ax := float(item.pos_xz[0])
		var az := float(item.pos_xz[1])
		if item._group == "street_assemblies" or item._group == "historic_signs":
			ax = float(item.junction_xz[0]) if item.has("junction_xz") else ax
			az = float(item.junction_xz[1]) if item.has("junction_xz") else az
			if not item.has("junction_xz"):
				# Historic placements use their own position as anchor.
				ax = float(item.pos_xz[0])
				az = float(item.pos_xz[1])
		stream.set_focus(Vector3(ax, 30, az))
		stream.load_now_critical(Vector3(ax, 30, az))
		await physics_frame
		await physics_frame
		await physics_frame
		var n := int(round(HALF * 2.0 / STEP))
		var cells: Array = []
		var road_pts: Array = []
		var ground_pts: Array = []
		for iz in range(n + 1):
			var row_s := ""
			var row_road := ""
			for ix in range(n + 1):
				var x := ax - HALF + float(ix) * STEP
				var z := az - HALF + float(iz) * STEP
				var top := Vector3(x, 300, z)
				var bot := Vector3(x, -100, z)
				var all_hit := _ray(space, top, bot, 0xFFFFFFFF)
				var code := 0
				if not all_hit.is_empty():
					var layer := 0
					var col: Object = all_hit.get("collider")
					if col is CollisionObject3D:
						layer = (col as CollisionObject3D).collision_layer
					var ny := float(all_hit.normal.y)
					var y := float(all_hit.position.y)
					ground_pts.append([x, y, z, layer, ny])
					if ny > 0.6:
						if layer & 8:
							code = 2 # sidewalk
						elif layer & (2 | 16):
							code = 1 # road
						else:
							code = 3 # terrain / other walkable
				var road_hit := _ray(space, top, bot, 2 | 16)
				var road_here := not road_hit.is_empty()
				row_s += str(code)
				row_road += "1" if road_here else "0"
				if road_here:
					road_pts.append([x, z])
			cells.append(row_s)
		# Building/solid obstruction test on an independent coarse grid:
		# horizontal ray at 1.4m above local ground in 8 directions.
		var solid: Array = []
		for iz in range(0, n + 1, 3):
			var row_b := ""
			for ix in range(0, n + 1, 3):
				var x := ax - HALF + float(ix) * STEP
				var z := az - HALF + float(iz) * STEP
				var g := _ray(space, Vector3(x, 300, z), Vector3(x, -100, z), 1 | 2 | 8 | 16)
				if g.is_empty():
					row_b += "0"
					continue
				var gy := float(g.position.y)
				var blocked := false
				for dir in [Vector3(1,0,0), Vector3(-1,0,0), Vector3(0,0,1), Vector3(0,0,-1), Vector3(1,0,1).normalized(), Vector3(-1,0,1).normalized(), Vector3(1,0,-1).normalized(), Vector3(-1,0,-1).normalized()]:
					var h := _ray(space, Vector3(x, gy + 1.3, z), Vector3(x, gy + 1.3, z) + dir * 2.0, 0xFFFFFFFF)
					if not h.is_empty():
						blocked = true
						break
				row_b += "1" if blocked else "0"
			solid.append(row_b)
		sites.append({
			"group": item._group,
			"id": str(item.get("id", item.get("edge_id", item.get("junction_id", "?")))),
			"anchor_xz": [ax, az],
			"origin_xz": [float(item.pos_xz[0]), float(item.pos_xz[1])],
			"n": n,
			"step": STEP,
			"half": HALF,
			"cells": cells,
			"solid_solid": solid,
			"ground_count": ground_pts.size(),
		})
		print("PROBED ", item._group, " ", str(item.pos_xz), " n=", n)
	var out := {
		"schema": "rva-signage-clearance-probe/1",
		"scene": SCENE,
		"existing_signs": existing,
		"sites": sites,
	}
	# Ground samples are large; write separate file per site grid summary.
	var out_path := OS.get_environment("RVA_PROBE_OUT")
	if out_path.is_empty():
		out_path = ProjectSettings.globalize_path("res://../../reports/signage_pilot/clearance_probe.json")
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("CLEARANCE_DONE sites=", sites.size(), " existing=", existing.size())
	quit(0)
