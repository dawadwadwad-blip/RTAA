extends "res://station_trial.gd"
## Free steering and swept body collision. Only prebuilt local scenes are loaded.
## Reuses the existing trial's truck art, lighting and label/material helpers.

@export var network: Dictionary = {}
signal session_ready

const TOP_SPEED := 14.0
## Longitudinal acceleration (m/s^2) on the normal road; unchanged baseline.
const ACCELERATION := 4.0
## Extra acceleration (m/s^2) for a short window after stepping back into Gladys
## (or after re-entry) so drive controls recover promptly (driven_m >= 3.0 within
## 55 physics ticks, verify_church_hill_mobility.gd). Does NOT change braking,
## steering, TOP_SPEED, road support, or scripted parking from rest.
const RECOVERY_ACCELERATION := 8.0
const RECOVERY_SECONDS := 1.0
const WHEELBASE := 2.65
const ROAD_MASK := 2
const STREET_MASK := 1 | ROAD_MASK
const WALK_MASK := STREET_MASK | 8
const TRUCK_LAYER := 4
const DOOR_FORWARD := 0.65
const EXIT_DISTANCE := 1.58
const ENTRY_DISTANCE := 1.05
const MAX_EXIT_STEP := 0.65
const WALKER := preload("res://on_foot.gd")
const PERMIT := preload("res://franklin_permit.gd")
const CAMPAIGN := preload("res://pilot_campaign.gd")
const STORY := preload("res://pilot_story.gd")
const OPENING := preload("res://pilot_opening.gd")
const CHECKPOINTS := preload("res://pilot_checkpoints.gd")
const TOUR := preload("res://pilot_tour.gd")
const TRAFFIC := preload("res://ambient_traffic.gd")
const AMBIENT := preload("res://ambient_pedestrians.gd")
const FACADES := preload("res://facade_runtime.gd")
const HILL_ARCHITECTURE := {
	"buildings_rva_church_hill_ep000_nm001": preload("res://assets/church_hill_architecture/rva_church_hill_ep000_nm001.tscn"),
	"buildings_rva_church_hill_ep000_np000": preload("res://assets/church_hill_architecture/rva_church_hill_ep000_np000.tscn"),
}
const SCHOOL_LAWN := preload("res://church_hill_lawn.gdshader")
const SCHOOL_LAWN_BOUNDS := Rect2(-11, -44, 45, 70)
const ROAD_SEAM_PROBES := [Vector3(0.004, 0, 0), Vector3(-0.004, 0, 0),
	Vector3(0, 0, 0.004), Vector3(0, 0, -0.004)]

var body: CharacterBody3D
var walker: WALKER
var permit: PERMIT
var permit_objective: Label
var campaign: Node
var story: Node
var program_status: Label
var opening: Node
var opening_status: Label
var location_label: Label
var campaign_path: String = CAMPAIGN.SAVE_PATH
var session_mode := false
var session_locked := false
var save_notice: Label
var save_notice_until := 0
var tour: Node
var facades: Node
var ambient: AMBIENT
var traffic: TRAFFIC
var tour_status: Label
var input_resume_frame := 0
var on_foot := false
var walk_yaw := 0.0
var interaction_message := ""
var interaction_time := 0.0
var boundary_message := ""
var distance_driven := 0.0
var last_road := "East Main Street"
var checkpoint_index := 0
var completed_laps := 0
var road_poll := 0.0
var recovery_remaining := 0.0


func _ready() -> void:
	DisplayServer.window_set_title("RVA | The Pilot")
	survey_stream = get_parent().get_node("GISLayers")
	survey_stream.cell_ready.connect(tone_school_lawn)
	survey_stream.cell_ready.connect(attach_hill_architecture)
	for path: String in survey_stream.loaded_paths():
		tone_school_lawn(path, survey_stream.resident_layer(path))
		attach_hill_architecture(path, survey_stream.resident_layer(path))
	preload("res://tools/broad_terrace.gd").install(survey_stream)
	register_keyboard()
	var interactions := {&"vehicle_interact": KEY_E, &"permit_keep": KEY_1, &"permit_close": KEY_2}
	for action: StringName in interactions:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var key := InputEventKey.new()
		key.physical_keycode = interactions[action]
		InputMap.action_add_event(action, key)
	body = CharacterBody3D.new()
	body.name = "Truck"
	body.collision_layer = TRUCK_LAYER
	body.collision_mask = STREET_MASK
	body.floor_snap_length = 0.8
	body.floor_max_angle = deg_to_rad(42)
	body.safe_margin = 0.015
	truck = body
	add_child(body)
	# Rounded axle volumes sweep over terrain triangle joins without a flat box
	# catching its leading lower edge on small changes in uphill grade.
	for axle: float in [-0.95, 0.95]:
		var shape := CollisionShape3D.new()
		var hull := CapsuleShape3D.new()
		hull.radius = 0.86
		hull.height = 1.9
		shape.shape = hull
		shape.position = Vector3(0, 0.95, axle)
		body.add_child(shape)
	build_truck()
	walker = WALKER.new()
	walker.name = "Ren"
	walker.collision_mask = WALK_MASK | TRUCK_LAYER
	add_child(walker)
	campaign = CAMPAIGN.new(campaign_path)
	add_child(campaign)
	permit = PERMIT.new()
	permit.campaign = campaign
	permit.name = "FranklinPermit"
	add_child(permit)
	camera = Camera3D.new()
	camera.current = true
	camera.fov = 67.0
	camera.far = 1100.0
	add_child(camera)
	sun = DirectionalLight3D.new()
	var daylight := add_lighting().environment
	var panorama := PanoramaSkyMaterial.new()
	panorama.panorama = preload("res://assets/shockoe_materials/kloofendal_48d_partly_cloudy_puresky_1k.hdr")
	daylight.sky.sky_material = panorama
	daylight.tonemap_mode = Environment.TONE_MAPPER_ACES
	daylight.tonemap_exposure = 0.78
	daylight.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	daylight.ambient_light_color = Color("d3dae3")
	daylight.ambient_light_sky_contribution = 0.18
	daylight.ambient_light_energy = 0.80
	daylight.background_energy_multiplier = 0.85
	sun.light_color = Color("faf5ef")
	build_hud(network.attribution)
	campaign.saved.connect(show_save_message.bind("Progress saved"))
	campaign.save_failed.connect(show_save_message)
	await reset_spawn()
	if initialized:
		permit.place()
	if permit.available:
		story = STORY.new()
		story.driver = self
		story.campaign = campaign
		add_child(story)
		story.place()
		opening = OPENING.new()
		opening.driver = self
		opening.campaign = campaign
		opening.story = story
		add_child(opening)
		opening.place()
		tour = TOUR.new()
		tour.driver = self
		tour.campaign = campaign
		tour.story = story
		add_child(tour)
		tour.place()
		facades = FACADES.new()
		facades.driver = self
		add_child(facades)
		ambient = AMBIENT.new()
		add_child(ambient)
		if OS.get_environment("RVA_TRAFFIC_TRIAL") == "1":
			traffic = TRAFFIC.new()
			add_child(traffic)
		sync_cargo()
		if session_mode:
			await restore_pedestrian()
	if not campaign.error.is_empty():
		show_save_message(campaign.error)
	await prewarm_compatibility_shaders()
	session_locked = false
	session_ready.emit()


func prewarm_compatibility_shaders() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return
	if camera == null or not is_inside_tree():
		return
	var holder := Node3D.new()
	holder.name = "ShaderPrewarm"
	holder.position = Vector3(0.0, 0.0, -1.6)
	camera.add_child(holder)
	var image := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.5, 0.5, 1.0, 1.0))
	var dummy_tex := ImageTexture.create_from_image(image)
	var tri := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.01, -0.01, 0), Vector3(0.01, -0.01, 0), Vector3(0.0, 0.01, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.UP])
	arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, -1, 1, 0, 0, -1, 1, 0, 0, -1])
	tri.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var variants := [
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, false, false, false, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, false, false, false, 0.5, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, false, false, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, true, true, false, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, true, true, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, false, false, false, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, false, false, false, 0.3, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, false, false, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, true, false, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_DISABLED, true, true, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS, BaseMaterial3D.CULL_DISABLED, false, false, false, 0.1, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.CULL_DISABLED, false, false, true, 0.0, BaseMaterial3D.SHADING_MODE_PER_PIXEL],
		[BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.CULL_BACK, false, false, false, 0.0, BaseMaterial3D.SHADING_MODE_UNSHADED],
	]
	var materials_to_warm: Array[Material] = []
	for spec: Array in variants:
		var mat := StandardMaterial3D.new()
		mat.transparency = spec[0]
		mat.cull_mode = spec[1]
		mat.normal_enabled = spec[2]
		if spec[2]:
			mat.normal_texture = dummy_tex
		if spec[3]:
			mat.roughness_texture = dummy_tex
		if spec[4]:
			mat.albedo_texture = dummy_tex
		mat.metallic = spec[5]
		mat.shading_mode = spec[6]
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		materials_to_warm.append(mat)
	var lawn := ShaderMaterial.new()
	lawn.shader = SCHOOL_LAWN
	lawn.set_shader_parameter("aerial", dummy_tex)
	lawn.set_shader_parameter("lawn_xz", Vector4.ZERO)
	materials_to_warm.append(lawn)
	materials_to_warm.append(preload("res://assets/shockoe_materials/display_glass.tres"))
	for mat: Material in materials_to_warm:
		var mi := MeshInstance3D.new()
		mi.mesh = tri
		mi.material_override = mat
		holder.add_child(mi)
	var lbl := Label3D.new()
	lbl.text = "."
	lbl.pixel_size = 0.0005
	holder.add_child(lbl)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	holder.queue_free()


func reset_spawn() -> void:
	initialized = false
	seat_driver()
	var pose: Dictionary = CHECKPOINTS.vehicle(network, campaign.data.session.checkpoint) if session_mode else {
		"xz": network.spawn_xz, "direction": network.spawn_direction_xz}
	var spawn: Array = pose.xz
	var at := Vector3(spawn[0], 0, spawn[1])
	survey_stream.load_now(at)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var ground := road_height(at)
	if not is_finite(ground) and session_mode:
		spawn = network.spawn_xz
		at = Vector3(spawn[0], 0, spawn[1])
		pose.direction = network.spawn_direction_xz
		survey_stream.load_now(at)
		await get_tree().physics_frame
		await get_tree().physics_frame
		ground = road_height(at)
		show_save_message("Checkpoint surface unavailable. Recovered at East Main.")
	if not is_finite(ground):
		boundary_message = "Starting street failed to load. Press R to retry."
		push_error("Free Drive requires prebuilt road collision at spawn.")
		update_hud()
		return
	var direction: Array = pose.direction
	yaw = atan2(float(direction[0]), float(direction[1]))
	body.position = Vector3(at.x, ground + 0.04, at.z)
	body.rotation.y = yaw
	body.velocity = Vector3.ZERO
	speed = 0
	boundary_message = ""
	checkpoint_index = 0
	update_drive_camera(1.0)
	if session_mode and opening != null:
		await restore_pedestrian()
	initialized = true
	update_hud()


func _physics_process(delta: float) -> void:
	if not initialized or session_locked or Engine.get_physics_frames() < input_resume_frame:
		return
	if tour != null and tour.map != null and tour.map.is_open:
		update_hud()
		return
	if story != null and story.opened:
		update_hud()
		return
	if Input.is_action_just_pressed("retry"):
		reset_spawn()
		return
	if Input.is_action_just_pressed("quality"):
		sun.shadow_enabled = not sun.shadow_enabled
		get_viewport().scaling_3d_scale = 1.0 if sun.shadow_enabled else 0.75
	if ambient != null:
		var focus := walker.global_position if on_foot else body.global_position
		ambient.update_population(delta, focus)
		if traffic != null:
			traffic.update_traffic(delta, self, focus)
	interaction_time = maxf(0.0, interaction_time - delta)
	if Input.is_action_just_pressed(&"vehicle_interact"):
		if on_foot and permit.accepts_at(walker.global_position, STREET_MASK | TRUCK_LAYER):
			permit.phase = PERMIT.Phase.ISSUED
			show_interaction("Keep deliveries here, or close the bay for walking space.")
		elif interact_with_truck():
			update_hud()
			return
	if on_foot:
		var keep := Input.is_action_just_pressed(&"permit_keep")
		var close := Input.is_action_just_pressed(&"permit_close")
		if (keep or close) and permit.choose_at(walker.global_position, STREET_MASK | TRUCK_LAYER):
			if not permit.complete(PERMIT.Phase.KEEP if keep else PERMIT.Phase.CLOSE):
				show_interaction("Could not save the pilot decision. Try again.")
		var ahead := Vector3(sin(walk_yaw), 0, cos(walk_yaw))
		walker.walk(delta, ahead)
		survey_stream.set_focus(walker.global_position)
		road_poll -= delta
		if road_poll <= 0:
			road_poll = 0.2
			update_street(walker.global_position)
		update_walk_camera()
		update_hud()
		return
	if opening != null and opening.engine_blocked():
		speed = 0
		body.velocity = Vector3.ZERO
		boundary_message = "Gladys needs a jump-start · E to step out"
		update_hud()
		return
	var gas := Input.get_action_strength("gas")
	var brake := Input.get_action_strength("brake")
	var accel := RECOVERY_ACCELERATION if recovery_remaining > 0.0 else ACCELERATION
	recovery_remaining = maxf(0.0, recovery_remaining - delta)
	if brake > 0:
		speed = move_toward(speed, 0.0 if speed > 0.15 else -5.0, 10.0 * brake * delta)
	elif gas > 0:
		speed = move_toward(speed, TOP_SPEED, accel * gas * delta)
	else:
		speed = move_toward(speed, 0, 3.0 * delta)
	var steering := Input.get_axis("left", "right")
	yaw -= steering * speed / WHEELBASE * tan(0.46) * delta
	body.rotation.y = yaw
	var forward := heading()
	var destination := body.position + forward * speed * delta
	boundary_message = ""
	# Hold at unfinished streets and while their collision is streaming in.
	# Heights use the road layer, so an overpass cannot pull the truck off the street.
	if not road_supports(destination, forward):
		speed = 0
		boundary_message = "End of prepared street · turn back or press R"
	body.velocity.x = forward.x * speed
	body.velocity.z = forward.z * speed
	if body.is_on_floor():
		body.velocity.y = -1.0
	else:
		body.velocity.y -= 20.0 * delta
	var before := body.position
	body.move_and_slide()
	var travelled := Vector2(body.position.x - before.x, body.position.z - before.z).length()
	distance_driven += travelled
	var hit_wall := false
	for index: int in range(body.get_slide_collision_count()):
		hit_wall = hit_wall or body.get_slide_collision(index).get_normal().y < 0.7
	if hit_wall and travelled < absf(speed) * delta * 0.3:
		speed = 0
		boundary_message = "Obstruction · reverse to clear"
	survey_stream.set_focus(body.global_position + forward * minf(absf(speed) * 2.0, 35.0))
	road_poll -= delta
	if road_poll <= 0:
		road_poll = 0.2
		update_street(body.global_position)
		update_checkpoints()
	update_drive_camera(1.0 - exp(-7.0 * delta))
	update_hud()


func restore_pedestrian() -> void:
	var at := CHECKPOINTS.pedestrian(self)
	if not at.is_finite():
		return
	survey_stream.load_now(at)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3, at - Vector3.UP * 3, WALK_MASK)
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < cos(walker.floor_max_angle):
		show_save_message("Walkway unavailable. Recovered in Gladys.")
		return
	at = hit.position + Vector3.UP * 0.025
	var standing := PhysicsShapeQueryParameters3D.new()
	standing.shape = walker.capsule
	standing.collision_mask = WALK_MASK | TRUCK_LAYER
	standing.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * walker.capsule.height * 0.5)
	if not space.intersect_shape(standing, 1).is_empty():
		show_save_message("Walkway blocked. Recovered in Gladys. Use a clear truck door.")
		return
	on_foot = true
	walk_yaw = yaw
	var facing: Vector3 = opening.target_position() - at
	facing.y = 0
	if facing.length_squared() > 0.01:
		walk_yaw = atan2(facing.x, facing.z)
	walker.step_out(at, walk_yaw)
	sync_cargo()
	update_walk_camera()


func show_save_message(message: String) -> void:
	if save_notice != null:
		save_notice.text = message
		save_notice_until = Time.get_ticks_msec() + 5000


func sync_cargo() -> void:
	walker.set_parcel(campaign.data.opening.parcel or not campaign.data.tour.cargo.is_empty())


func _process(_delta: float) -> void:
	if save_notice != null:
		save_notice.visible = Time.get_ticks_msec() < save_notice_until


func _unhandled_input(event: InputEvent) -> void:
	if on_foot and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		walk_yaw = wrapf(walk_yaw - event.relative.x * 0.005, -PI, PI)


func interact_with_truck() -> bool:
	if not on_foot and (absf(speed) > 0.1 or not body.is_on_floor()):
		show_interaction("Stop the truck to get out.")
		return false
	for side: float in [1.0, -1.0]:
		var door := door_position(side)
		if not door.is_finite():
			continue
		if on_foot:
			var feet := walker.global_position
			if feet.distance_to(door) > ENTRY_DISTANCE:
				continue
			var clear := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.85,
				door + Vector3.UP * 0.85, STREET_MASK, [walker.get_rid()])
			if not get_world_3d().direct_space_state.intersect_ray(clear).is_empty():
				continue
			seat_driver()
			recovery_remaining = RECOVERY_SECONDS
			if permit.phase == PERMIT.Phase.ISSUED:
				permit.phase = PERMIT.Phase.READY
			update_drive_camera(1.0)
			return true
		speed = 0.0
		body.velocity = Vector3.ZERO
		on_foot = true
		interaction_time = 0.0
		walk_yaw = yaw
		walker.step_out(door, yaw)
		update_walk_camera()
		return true
	show_interaction("Move beside a clear truck door." if on_foot else "Both truck exits are blocked.")
	return false


func door_position(side: float) -> Vector3:
	var door := body.to_global(Vector3(side * EXIT_DISTANCE, 0, DOOR_FORWARD))
	var space := get_world_3d().direct_space_state
	var floor_ray := PhysicsRayQueryParameters3D.create(door + Vector3.UP * MAX_EXIT_STEP,
		door - Vector3.UP * MAX_EXIT_STEP, WALK_MASK)
	var hit := space.intersect_ray(floor_ray)
	if hit.is_empty() or hit.normal.y < cos(walker.floor_max_angle):
		return Vector3.INF
	door.y = hit.position.y + 0.025
	# Check the standing capsule and the short sweep out from the cab. The truck
	# body is outside this mask. The destination is also clear of the mirrors.
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = walker.capsule
	query.collision_mask = WALK_MASK
	query.transform.origin = door + Vector3.UP * (walker.capsule.height * 0.5 + 0.04)
	if not space.intersect_shape(query, 1).is_empty():
		return Vector3.INF
	var toward_cab := body.global_basis.x * side * -0.45
	query.transform.origin += toward_cab + Vector3.UP * maxf(0.0, body.global_position.y - door.y)
	query.motion = -toward_cab
	if not space.intersect_shape(query, 1).is_empty() or space.cast_motion(query)[0] < 1.0:
		return Vector3.INF
	return door


func attach_hill_architecture(path: String, layer: Node) -> void:
	var scene := HILL_ARCHITECTURE.get(path.get_file().get_basename()) as PackedScene
	if scene != null and not layer.has_node("ChurchHillArchitecture"):
		var detail := scene.instantiate() as Node3D
		layer.add_child(detail)
		detail.global_transform = Transform3D.IDENTITY


func tone_school_lawn(_path: String, layer: Node) -> void:
	var ground := layer.get_node_or_null("Ground") as MeshInstance3D
	if ground == null or ground.mesh == null or ground.material_override != null:
		return
	var bounds := ground.global_transform * ground.get_aabb()
	if not SCHOOL_LAWN_BOUNDS.intersects(Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)):
		return
	var original := ground.get_active_material(0) as StandardMaterial3D
	if original == null or original.albedo_texture == null:
		return
	var material := ShaderMaterial.new()
	material.shader = SCHOOL_LAWN
	material.set_shader_parameter("aerial", original.albedo_texture)
	material.set_shader_parameter("lawn_xz", Vector4(SCHOOL_LAWN_BOUNDS.position.x, SCHOOL_LAWN_BOUNDS.position.y,
		SCHOOL_LAWN_BOUNDS.end.x, SCHOOL_LAWN_BOUNDS.end.y))
	ground.material_override = material


func seat_driver() -> void:
	on_foot = false
	interaction_time = 0.0
	walker.step_in()


func show_interaction(message: String) -> void:
	interaction_message = message
	interaction_time = 2.0


func update_walk_camera() -> void:
	var ahead := Vector3(sin(walk_yaw), 0, cos(walk_yaw))
	var aim := walker.global_position + Vector3.UP * 1.40
	var desired := aim - ahead * 3.25 + Vector3.UP * 1.15
	var view := PhysicsRayQueryParameters3D.create(aim, desired, WALK_MASK | TRUCK_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(view)
	if not hit.is_empty():
		desired = hit.position.move_toward(aim, 0.18)
	camera.look_at_from_position(desired, aim)


func road_height(at: Vector3) -> float:
	var from := Vector3(at.x, 150, at.z)
	var to := Vector3(at.x, -50, at.z)
	var query := PhysicsRayQueryParameters3D.create(
		from, to, ROAD_MASK)
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		return float(hit.position.y)
	# The road cook clears 2 mm between legacy and new meshes. A tire's point
	# sample can land inside that gap even on an otherwise continuous road.
	for offset: Vector3 in ROAD_SEAM_PROBES:
		query.from = from + offset
		query.to = to + offset
		hit = space.intersect_ray(query)
		if not hit.is_empty():
			return float(hit.position.y)
	return NAN


func road_supports(at: Vector3, forward: Vector3) -> bool:
	var right := Vector3(-forward.z, 0, forward.x)
	for along: float in [-1.35, 1.35]:
		for side: float in [-0.72, 0.72]:
			var ground := road_height(at + forward * along + right * side)
			if not is_finite(ground) or absf(ground - body.position.y) > 1.2:
				return false
	return true


func update_street(location: Vector3) -> void:
	var positions := {}
	for node: Dictionary in network.nodes:
		positions[node.id] = Vector2(node.xz[0], node.xz[1])
	var at := Vector2(location.x, location.z)
	var best := INF
	for edge: Dictionary in network.edges:
		var a: Vector2 = positions[str(edge.a)]
		var b: Vector2 = positions[str(edge.b)]
		var gap := at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b))
		if gap < best:
			best = gap
			last_road = edge.name


func update_checkpoints() -> void:
	var corners: Array = network.corners_xz
	var next := (checkpoint_index + 1) % corners.size()
	var goal: Array = corners[next]
	if Vector2(body.position.x, body.position.z).distance_to(Vector2(goal[0], goal[1])) < 13.0:
		checkpoint_index = next
		if next == 0:
			completed_laps += 1


func update_drive_camera(weight: float) -> void:
	var forward := heading()
	var target := body.position - forward * 8.0 + Vector3.UP * 4.4
	camera.position = camera.position.lerp(target, weight)
	camera.look_at(body.position + forward * 9.0 + Vector3.UP * 2.0)


func build_hud(attribution: String) -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var hud := Control.new()
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.position = Vector2(22, 22)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.085, 0.10, 0.94)
	style.border_color = Color("dcb071")
	style.border_width_top = 2
	style.set_corner_radius_all(6)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 12
	style.content_margin_bottom = 13
	panel.add_theme_stylebox_override("panel", style)
	hud.add_child(panel)
	var rows := VBoxContainer.new()
	panel.add_child(rows)
	location_label = make_label("BICHMOND  /  SHOCKOE BOTTOM", 13, Color("dbb983"))
	rows.add_child(location_label)
	rows.add_child(make_label("The Pilot", 28, Color("f5f0e5")))
	status = make_label("Loading local streets…", 16, Color("f5f0e5"))
	rows.add_child(status)
	rows.add_child(make_label("Ren Marlowe · Utopia Pilot Program", 14, Color("c7d5d8")))
	program_status = make_label("", 13, Color("c7d5d8"))
	rows.add_child(program_status)
	opening_status = make_label("", 13, Color("c7d5d8"))
	rows.add_child(opening_status)
	tour_status = make_label("", 13, Color("e2c48d"))
	rows.add_child(tour_status)
	save_notice = make_label("", 15, Color("fff4d9"))
	save_notice.position = Vector2(24, 575)
	save_notice.size = Vector2(1000, 48)
	save_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	save_notice.add_theme_color_override("font_outline_color", Color("10262a"))
	save_notice.add_theme_constant_override("outline_size", 5)
	hud.add_child(save_notice)
	permit_objective = make_label("", 15, Color("e2c48d"))
	rows.add_child(permit_objective)
	speedometer = make_label("", 19, Color("f5f0e5"))
	hud.add_child(speedometer)
	speedometer.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	speedometer.offset_left = -290
	speedometer.offset_right = -24
	speedometer.offset_top = 24
	speedometer.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	controls = make_label("", 16, Color("f5f0e5"))
	hud.add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	controls.offset_left = -440
	controls.offset_right = 440
	controls.offset_top = -52
	controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var credit := make_label(attribution, 10, Color("bacbcd"))
	hud.add_child(credit)
	credit.position = Vector2(22, 686)
	credit.clip_text = true
	credit.size.x = 1220
	update_hud()


func update_hud() -> void:
	if status == null:
		return
	var district := "Church Hill" if opening != null and opening.in_district() else "Shockoe Bottom"
	location_label.text = "BICHMOND  /  " + district.to_upper()
	program_status.text = campaign.summary(district)
	opening_status.text = opening.guidance() if opening != null else ""
	tour_status.text = tour.guidance() if tour != null and (campaign.data.seen.has("opening_debrief") or not campaign.data.hearing.is_empty()) else ""
	if campaign.data.seen.has("opening_debrief") and not tour_status.text.is_empty() \
			and campaign.data.tour.districts[campaign.data.tour.active].stage != "none":
		opening_status.text = "Day One complete · Franklin field office available"
	if interaction_time > 0.0:
		status.text = interaction_message
	elif on_foot:
		status.text = "On foot · %s" % last_road
	else:
		status.text = boundary_message if not boundary_message.is_empty() else "%s · %d / 4 corners · %d loops" % [last_road, checkpoint_index, completed_laps]
	var player_at := walker.global_position if on_foot else body.global_position
	permit_objective.text = permit.objective(player_at, on_foot)
	permit_objective.visible = not permit_objective.text.is_empty()
	var pace := "On foot" if on_foot else "%s · %d mph" % ["Gladys" if campaign.data.seen.has("birdie") else "Truck", roundi(absf(speed) * 2.23694)]
	speedometer.text = "%s · %d FPS%s" % [pace, Engine.get_frames_per_second(), " · Low" if sun != null and not sun.shadow_enabled else ""]
	controls.text = ("WASD / arrows  Walk    Right drag  Look    E  Enter truck    R  Reset    F2  Graphics" if on_foot
		else "WASD / arrows  Drive    S  Brake / reverse    E  Exit when stopped    R  Reset    F2  Graphics")


