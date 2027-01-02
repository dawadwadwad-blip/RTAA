extends SceneTree
## Validation probe: loads the real cooked city and reports live collision
## surfaces, building obstructions, and existing sign-like nodes at each
## approved pilot signage placement.

const SCENE := "res://assets/rva_gis/pilot/richmond_free_drive.tscn"
const PLACEMENTS := "res://assets/richmond_street_signage/pilot_placements.json"


func _initialize() -> void:
	_run.call_deferred()


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	q.hit_back_faces = true
	return space.intersect_ray(q)


func _describe(hit: Dictionary) -> Dictionary:
	if hit.is_empty():
		return {"hit": false}
	var col: Object = hit.get("collider")
	var layer := 0
	var cname := ""
	if col is CollisionObject3D:
		layer = (col as CollisionObject3D).collision_layer
		cname = str((col as Node).name) if col is Node else ""
	return {
		"hit": true,
		"y": snappedf(float(hit.position.y), 0.001),
		"layer": layer,
		"collider": cname,
		"normal_y": snappedf(float(hit.normal.y), 0.001),
	}


func _run() -> void:
	var world := (load(SCENE) as PackedScene).instantiate()
	root.add_child(world)
	var driver := world.get_node_or_null("FreeDrive")
	if driver == null:
		driver = world.find_child("FreeDrive", true, false)
	var stream: Node = world.get_node_or_null("GISLayers")
	if driver == null or stream == null:
		push_error("Missing FreeDrive or GISLayers")
		quit(1)
		return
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
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PLACEMENTS))
	var entries: Array = []
	for key in ["street_assemblies", "one_way_signs", "historic_signs", "freeway_signs"]:
		for item: Dictionary in data.get(key, []):
			var copy: Dictionary = item.duplicate(true)
			copy["_group"] = key
			entries.append(copy)

	var results: Array = []
	for item: Dictionary in entries:
		var x := float(item.pos_xz[0])
		var z := float(item.pos_xz[1])
		var at := Vector3(x, 0, z)
		stream.set_focus(Vector3(x, 30, z))
		stream.load_now_critical(Vector3(x, 30, z))
		await physics_frame
		await physics_frame
		await physics_frame
		var top := Vector3(x, 260, z)
		var bottom := Vector3(x, -80, z)
		var all: Dictionary = _describe(_ray(space, top, bottom, 0xFFFFFFFF))
		var terrain: Dictionary = _describe(_ray(space, top, bottom, 1))
		var road: Dictionary = _describe(_ray(space, top, bottom, 2))
		var sidewalk: Dictionary = _describe(_ray(space, top, bottom, 8))
		var metro: Dictionary = _describe(_ray(space, top, bottom, 16))
		var building: Dictionary = _describe(_ray(space, top, bottom, 4))
		# Building obstruction: ray at post/torso height in 8 directions around base.
		var blocked := []
		for deg in [0, 45, 90, 135, 180, 225, 270, 315]:
			var r := deg_to_rad(float(deg))
			var p := Vector3(x + cos(r) * 1.2, 0, z + sin(r) * 1.2)
			var base_y := float(all.get("y", 0.0))
			var h := _ray(space, Vector3(p.x, base_y + 2.0, p.z), Vector3(p.x, base_y + 2.0, p.z) + Vector3(cos(r), 0, sin(r)) * 12.0, 4)
			if not h.is_empty():
				blocked.append(deg)
		results.append({
			"group": item._group,
			"id": str(item.get("id", item.get("edge_id", item.get("junction_id", "?")))),
			"xz": [x, z],
			"all": all,
			"terrain": terrain,
			"road": road,
			"sidewalk": sidewalk,
			"metro": metro,
			"building": building,
			"blocked_dirs": blocked,
			"road_height_driver": snappedf(float(driver.road_height(at)), 0.001),
		})
	var sign_like := []
	for node in world.find_children("*", "", true, false):
		var n := str(node.name).to_lower()
		if n.contains("sign") or n.contains("oneway") or n.contains("one_way"):
			if not n.contains("richmondsignage"):
				sign_like.append(str(node.get_path()))
	var out := {
		"renderer": RenderingServer.get_video_adapter_name(),
		"render_method": RenderingServer.get_current_rendering_method(),
		"scene": SCENE,
		"entries": results,
		"existing_sign_like_nodes": sign_like.slice(0, 80),
		"root_children": world.get_children().map(func(c): return str(c.name)),
	}
	var out_path := OS.get_environment("RVA_PROBE_OUT")
	if out_path.is_empty():
		out_path = ProjectSettings.globalize_path("res://../../reports/signage_pilot/live_geometry_probe.json")
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	print("PROBE_DONE ", out_path, " entries=", results.size(), " sign_like=", sign_like.size())
	quit(0)
