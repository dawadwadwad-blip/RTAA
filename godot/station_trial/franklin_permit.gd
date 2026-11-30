extends Node3D
## A local Utopia Pilot Program decision with its own saved outcome.

enum Phase { OFFERED, ISSUED, READY, KEEP, CLOSE }

const NORTH := Vector3(0.628157, 0, -0.778087)
const EAST := Vector3(0.778087, 0, 0.628157)
const CORNER := Vector3(-305.7197, 0, -138.1128)
const PAVEMENT_MASK := 8
const ROAD_MASK := 2
const REACH := 1.85
const SAVE_PATH := "user://franklin_permit.cfg"

var phase := Phase.OFFERED
var desk: Node3D
var bay: Node3D
var bay_sign: Label3D
var outcome_mark: MeshInstance3D
var available := false
var campaign: Node


func place() -> void:
	var desk_at := surface_at(CORNER + NORTH * 9.0 + EAST * 5.8, PAVEMENT_MASK)
	var bay_at := surface_at(CORNER + NORTH * 28.0 + EAST * 5.5, PAVEMENT_MASK)
	if not desk_at.is_finite() or not bay_at.is_finite():
		return
	desk = street_fixture("PermitDesk", desk_at, Vector3(-EAST.x, 0, -EAST.z))
	var counter := fixture_box(desk, Vector3(0, 0.47, 0), Vector3(0.83, 0.94, 0.42), Color("30494e"))
	var obstacle := StaticBody3D.new()
	obstacle.collision_layer = PAVEMENT_MASK
	obstacle.collision_mask = 0
	counter.add_child(obstacle)
	var shape := CollisionShape3D.new()
	shape.shape = (counter.mesh as BoxMesh).create_convex_shape()
	obstacle.add_child(shape)
	fixture_box(desk, Vector3(0, 0.94, 0), Vector3(0.96, 0.08, 0.54), Color("b89159"))
	fixture_box(desk, Vector3(0.19, 0.99, 0.03), Vector3(0.28, 0.018, 0.21), Color("e5dcbf"))
	fixture_box(desk, Vector3(0, 1.36, -0.12), Vector3(1.14, 0.44, 0.12), Color("143238"))
	add_sign(desk, "PERMIT DESK", Vector3(0, 1.43, -0.051), Color("fff4d9"), 0.0030)
	add_sign(desk, "UTOPIA PILOT PROGRAM", Vector3(0, 1.26, -0.051), Color("d6c39a"), 0.0014)
	bay = street_fixture("LoadingBay", bay_at, -EAST)
	fixture_box(bay, Vector3(0, 0.5, 0), Vector3(0.08, 1.0, 0.08), Color("444840"))
	fixture_box(bay, Vector3(0, 1.02, 0), Vector3(0.76, 0.35, 0.07), Color("29484c"))
	bay_sign = add_sign(bay, "LOADING BAY\nDECISION PENDING", Vector3(0, 1.02, 0.041), Color("fff4d9"), 0.0018)
	available = true
	load_outcome()
	if phase in [Phase.KEEP, Phase.CLOSE]:
		show_outcome(make_paint(phase), phase)


func accepts_at(at: Vector3, obstruction_mask: int) -> bool:
	return available and phase == Phase.OFFERED and reachable(desk, at, obstruction_mask)


func choose_at(at: Vector3, obstruction_mask: int) -> bool:
	return available and phase == Phase.READY and reachable(bay, at, obstruction_mask)


func reachable(fixture: Node3D, at: Vector3, obstruction_mask: int) -> bool:
	if at.distance_to(fixture.global_position) > REACH:
		return false
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.1,
		fixture.global_position + Vector3.UP * 1.1, obstruction_mask)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func objective(player_at: Vector3, walking: bool) -> String:
	if not available:
		return ""
	match phase:
		Phase.OFFERED:
			if walking and player_at.distance_to(desk.global_position) <= REACH:
				return "E  Review the pilot request"
			return "Permit desk · 20th & Franklin · %d m" % roundi(player_at.distance_to(desk.global_position))
		Phase.ISSUED:
			return "Request received · Return to the truck for marking supplies."
		Phase.READY:
			if walking and player_at.distance_to(bay.global_position) <= REACH:
				return "1  Keep the loading bay     2  Close the loading bay"
			return "Mark the loading bay · North 20th · %d m" % roundi(player_at.distance_to(bay.global_position))
		Phase.KEEP:
			return "Receipt · Deliveries stay. Walking space deferred to the next meeting."
		Phase.CLOSE:
			return "Receipt · Walking space approved. Deliveries referred to another curb."
	return ""


func complete(choice: Phase) -> bool:
	if phase != Phase.READY or choice not in [Phase.KEEP, Phase.CLOSE]:
		return false
	var paint := make_paint(choice)
	if paint == null:
		return false
	if not campaign.commit_outcome("keep" if choice == Phase.KEEP else "close"):
		paint.free()
		return false
	show_outcome(paint, choice)
	return true


func load_outcome() -> void:
	match campaign.data.outcome:
		"keep":
			phase = Phase.KEEP
		"close":
			phase = Phase.CLOSE


func show_outcome(paint: MeshInstance3D, choice: Phase) -> void:
	phase = choice
	var kept := choice == Phase.KEEP
	bay_sign.text = "LOADING BAY\nOPEN" if kept else "LOADING BAY\nCLOSED"
	bay_sign.modulate = Color("fff4d9") if kept else Color("ffd392")
	if paint != null:
		outcome_mark = paint
		add_child(paint)
	if not kept:
		var foot := fixture_box(bay, Vector3(0, 0.15, 0.42), Vector3(0.56, 0.3, 0.27), Color("c87129"))
		foot.rotation.y = 0.12


func make_paint(choice: Phase) -> MeshInstance3D:
	var center := CORNER + NORTH * 28.0 + EAST * 3.19
	var lines: Array[PackedVector3Array] = []
	if choice == Phase.KEEP:
		lines.append(PackedVector3Array([center + NORTH * 2.0, center - NORTH * 2.0]))
		for end: float in [-2.0, 2.0]:
			var tip := center + NORTH * end
			lines.append(PackedVector3Array([tip, tip + EAST * 0.57]))
	else:
		for direction: float in [-1.0, 1.0]:
			lines.append(PackedVector3Array([center + NORTH * 1.9 + EAST * 0.43 * direction,
				center - NORTH * 1.9 - EAST * 0.43 * direction]))
	var draw := SurfaceTool.new()
	draw.begin(Mesh.PRIMITIVE_TRIANGLES)
	for line in lines:
		var half_width := (line[1] - line[0]).normalized().cross(Vector3.UP) * 0.055
		var sections := ceili(line[0].distance_to(line[1]) / 0.5)
		var previous := PackedVector3Array()
		for index in range(sections + 1):
			var at := line[0].lerp(line[1], float(index) / sections)
			var left := surface_at(at - half_width, ROAD_MASK)
			var right := surface_at(at + half_width, ROAD_MASK)
			if not left.is_finite() or not right.is_finite():
				return null
			if index > 0:
				for point: Vector3 in [previous[0], previous[1], right, previous[0], right, left]:
					draw.add_vertex(point + Vector3.UP * 0.018)
			previous = PackedVector3Array([left, right])
	draw.generate_normals()
	var finish := StandardMaterial3D.new()
	finish.albedo_color = Color("d4e5aa") if choice == Phase.KEEP else Color("ffa349")
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	draw.set_material(finish)
	var marking := MeshInstance3D.new()
	marking.name = "BayCurbMark"
	marking.mesh = draw.commit()
	return marking


func surface_at(at: Vector3, mask: int) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 25, at + Vector3.UP * 8, mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.get("position", Vector3.INF)


func street_fixture(label: String, at: Vector3, facing: Vector3) -> Node3D:
	var fixture := Node3D.new()
	fixture.name = label
	add_child(fixture)
	fixture.global_position = at
	fixture.rotation.y = atan2(facing.x, facing.z)
	return fixture


func fixture_box(parent: Node3D, at: Vector3, size: Vector3, tint: Color) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var geometry := BoxMesh.new()
	var finish := StandardMaterial3D.new()
	finish.albedo_color = tint
	finish.roughness = 0.85
	geometry.material = finish
	geometry.size = size
	part.mesh = geometry
	part.position = at
	parent.add_child(part)
	return part


func add_sign(parent: Node3D, title: String, at: Vector3, ink: Color, size: float) -> Label3D:
	var label := Label3D.new()
	label.text = title
	label.modulate = ink
	label.outline_size = 0
	label.font_size = 54
	label.pixel_size = size
	label.position = at
	parent.add_child(label)
	return label
