extends SceneTree
## Profiles MeshInstance3D counts, surface counts (effective draw call
## contributors), and material uniqueness across the First in Dright scene.
##
## Usage:
##   godot --path godot/station_trial --rendering-method gl_compatibility \
##     -s res://first_in_dright/capture/profile_draw_calls.gd -- --tag=before_opt

const MISSION_SCENE := "res://first_in_dright/first_in_dright.tscn"
const RULES := preload("res://first_in_dright/first_in_dright_rules.gd")

var tag := "before_opt"


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
	run.call_deferred()


func _tally_node(node: Node, stats: Dictionary, dist_origin: Vector3) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.visible and mi.mesh != null:
			var d := mi.global_position.distance_to(dist_origin)
			var in_range := (mi.visibility_range_begin <= 0.0 or d >= mi.visibility_range_begin) \
				and (mi.visibility_range_end <= 0.0 or d <= mi.visibility_range_end)
			if in_range:
				var surfs := mi.mesh.get_surface_count()
				stats["meshes"] = int(stats["meshes"]) + 1
				stats["surfaces"] = int(stats["surfaces"]) + surfs
				if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					stats["shadow_meshes"] = int(stats["shadow_meshes"]) + 1
					stats["shadow_surfaces"] = int(stats["shadow_surfaces"]) + surfs
				stats["tris"] = int(stats["tris"]) + mi.mesh.get_faces().size() / 3
	if node is MultiMeshInstance3D:
		var mmi := node as MultiMeshInstance3D
		if mmi.visible and mmi.multimesh != null and mmi.multimesh.mesh != null:
			var surfs := mmi.multimesh.mesh.get_surface_count()
			var count := mmi.multimesh.instance_count
			stats["meshes"] = int(stats["meshes"]) + 1
			stats["surfaces"] = int(stats["surfaces"]) + surfs
			if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				stats["shadow_meshes"] = int(stats["shadow_meshes"]) + 1
				stats["shadow_surfaces"] = int(stats["shadow_surfaces"]) + surfs
			stats["tris"] = int(stats["tris"]) + (mmi.multimesh.mesh.get_faces().size() / 3) * count
	for c in node.get_children():
		_tally_node(c, stats, dist_origin)


func _group_key(env_child: Node) -> String:
	var n := String(env_child.name)
	if n.begins_with("Obstacle_"):
		return n
	if n.begins_with("Barrier_"):
		return "Props_Barriers"
	if n.begins_with("SponsorBanner_"):
		return "Props_SponsorBanners"
	if n.begins_with("Chair_"):
		return "Props_FoldingChairs"
	if n.begins_with("Camera_"):
		return "Props_PortableCameras"
	if n.begins_with("MustardBottle_"):
		return "Props_MustardBottles"
	if n.begins_with("LaunchEventArch") or n.begins_with("PressPodium") or n.begins_with("SolarDemoStand"):
		return "Props_HeroStaging"
	if n.begins_with("BackdropHill_"):
		return "Horizon_Hills"
	if n.begins_with("StartArch"):
		return "StartArch"
	if n.begins_with("Runway") or n.begins_with("ThresholdBar") or n == "YellowRunway" or n.begins_with("Windsock"):
		return "Runway_And_Markers"
	if n.begins_with("LaunchRamp") or n.begins_with("Ramp") or n == "StartPad" or n == "ApronEdgeLine" or n == "StartLine" or n == "CenterlineStripe" or n == "TestField":
		return "Ground_Pad_Ramp"
	if n.begins_with("MeshInstance3D") or n.begins_with("@MeshInstance3D"):
		return "Horizon_Trees"
	return "Other_" + n


func run() -> void:
	root.size = Vector2i(1280, 720)
	var mission: Node = load(MISSION_SCENE).instantiate()
	root.add_child(mission)

	# Match benchmark flight approach viewpoint.
	mission.rules.state = RULES.STATE_FLIGHT
	mission.rules.position = Vector3(0.0, 10.5, 92.0)
	mission.rules.pitch = -0.04
	mission.rules.yaw = 0.0
	mission.rules.speed = 24.0
	mission.rules.grounded = false
	mission.rules.wing_deploy = 1.0
	mission.rules.prop_spin = 0.9
	mission.camera_snap_requested = true
	mission._sync_visuals()
	mission._update_camera(0.0)
	for i in range(6):
		await process_frame

	var cam_pos: Vector3 = mission.camera.global_position
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var objects := int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))

	print("=== PROFILE tag=%s cam=%s draw_calls=%d objects=%d primitives=%d ===" % [
		tag, str(cam_pos), draw_calls, objects, primitives])

	# Breakdown: Vehicle
	var v_stats := {"meshes": 0, "surfaces": 0, "shadow_meshes": 0, "shadow_surfaces": 0, "tris": 0}
	_tally_node(mission.vehicle_root, v_stats, cam_pos)
	print("  %-24s meshes=%3d surfs=%3d shadow_surfs=%3d tris=%6d" % [
		"DrightSunchaser", v_stats.meshes, v_stats.surfaces, v_stats.shadow_surfaces, v_stats.tris])

	# Breakdown: Environment groups
	var groups := {}
	var total_env := {"meshes": 0, "surfaces": 0, "shadow_meshes": 0, "shadow_surfaces": 0, "tris": 0}
	for c in mission.environment_root.get_children():
		if not (c is Node3D):
			continue
		var k := _group_key(c)
		if not groups.has(k):
			groups[k] = {"meshes": 0, "surfaces": 0, "shadow_meshes": 0, "shadow_surfaces": 0, "tris": 0}
		_tally_node(c, groups[k], cam_pos)
		_tally_node(c, total_env, cam_pos)

	var keys: Array = groups.keys()
	keys.sort_custom(func(a, b): return int(groups[a].surfaces) > int(groups[b].surfaces))
	for k in keys:
		var s: Dictionary = groups[k]
		if int(s.surfaces) == 0:
			continue
		print("  %-24s meshes=%3d surfs=%3d shadow_surfs=%3d tris=%6d" % [
			k, s.meshes, s.surfaces, s.shadow_surfaces, s.tris])

	print("  TOTAL_ACTIVE             meshes=%3d surfs=%3d shadow_surfs=%3d tris=%6d" % [
		int(v_stats.meshes) + int(total_env.meshes),
		int(v_stats.surfaces) + int(total_env.surfaces),
		int(v_stats.shadow_surfaces) + int(total_env.shadow_surfaces),
		int(v_stats.tris) + int(total_env.tris)])
	quit(0)
