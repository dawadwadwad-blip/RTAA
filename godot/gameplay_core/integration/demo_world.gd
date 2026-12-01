class_name RVAIntegrationWorld
extends Node3D

## Static and moving geometry for the integration neighborhood.
##
## Streets, sidewalks, junctions, signals and crosswalks are built from the real
## traffic graph (`traffic/synthetic_city.json`), buildings and interaction
## markers come from `demo_layout.gd`, and browsers/agents are the procedural art
## catalogue's own models. Nothing here is Richmond geography: the layout is an
## integration test neighborhood and the world says so on a sign.

const Graph := preload("res://traffic/rva_traffic_graph.gd")
const Factory := preload("res://art/rva_asset_factory.gd")
const Animations := preload("res://art/rva_animation_library.gd")
const Layout := preload("res://integration/demo_layout.gd")
const TrialScript := preload("res://autumn/autumn_trial.gd")

const ROAD_Y := 0.02
const SIDEWALK_WIDTH := 1.2
const CAR_ASSETS := ["ambient_hatch", "ambient_wagon", "ambient_sedan", "ambient_crossover",
	"outback_pickup", "delivery_truck", "hybrid_hatch"]
const DISTRICT_CARS := {
	"church_hill": ["ambient_hatch", "ambient_wagon", "outback_pickup"],
	"shockoe_bottom": ["ambient_sedan", "delivery_truck", "ambient_crossover"],
	"downtown": ["ambient_sedan", "ambient_crossover", "ambient_hatch"],
	"carytown": ["ambient_wagon", "ambient_hatch", "delivery_truck"],
}
const DISTRICT_PRESETS := {
	"church_hill": ["resident", "tourist", "office"],
	"shockoe_bottom": ["office", "municipal", "resident"],
	"downtown": ["office", "tourist", "cyclist"],
	"carytown": ["festival", "brewery", "resident"],
}
const DISTRICT_COLORS := {
	"church_hill": Color(0.30, 0.31, 0.29),
	"shockoe_bottom": Color(0.27, 0.28, 0.31),
	"downtown": Color(0.24, 0.25, 0.28),
	"carytown": Color(0.32, 0.29, 0.25),
}

var graph
var sim
var root_streets: Node3D
var root_buildings: Node3D
var root_props: Node3D
var root_sites: Node3D
var root_traffic: Node3D
var site_markers := {}
var _tracked_markers := {}
var parked_nodes := {}
var barricade_nodes := {}
var notice_sign: Label3D
var vending_machine: Node3D
var festival_dressing: Node3D

var vehicle_nodes := {}
var pedestrian_nodes := {}
var _visible_sites: Array = []
var _materials := {}


func build(traffic_sim) -> bool:
	sim = traffic_sim
	# Use the simulation's own graph instance so a civic street closure changes
	# the traffic the player actually sees.
	if sim != null and sim.graph != null:
		graph = sim.graph
	else:
		graph = Layout.load_graph()
	if graph == null:
		return false
	root_streets = _group("Streets")
	root_buildings = _group("Buildings")
	root_props = _group("StreetFurniture")
	root_sites = _group("InteractionSites")
	root_traffic = _group("Agents")
	_build_environment()
	_build_streets()
	_build_buildings()
	_build_aprons()
	_build_parked_vehicles()
	_build_sidewalk_props()
	_build_signage()
	_build_festival()
	return true


func _group(node_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = node_name
	add_child(node)
	return node


func _material(tint: String) -> StandardMaterial3D:
	var key := tint if Factory.PALETTE.has(tint) else "concrete"
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = Factory.PALETTE[key]
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[key] = material
	return _materials[key]


func _box(parent: Node3D, node_name: String, at: Vector3, size: Vector3, tint: String,
		with_collision: bool = false) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = _material(tint)
	node.position = at
	parent.add_child(node)
	if with_collision:
		var body := StaticBody3D.new()
		body.name = node_name + "_body"
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
		body.position = at
		parent.add_child(body)
	return node


func _label(parent: Node3D, text: String, at: Vector3, size: int = 48) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.pixel_size = 0.012
	label.modulate = Color(0.96, 0.94, 0.86)
	label.outline_size = 8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = at
	parent.add_child(label)
	return label


func _strip_collision(asset: Node3D) -> void:
	var collision := asset.get_node_or_null("Collision")
	if collision != null:
		asset.remove_child(collision)
		collision.free()


# --- Environment and streets ------------------------------------------------

func _build_environment() -> void:
	var light := DirectionalLight3D.new()
	light.name = "Sun"
	light.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	light.light_energy = 1.15
	light.shadow_enabled = true
	add_child(light)
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.62, 0.68, 0.72)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.72, 0.68)
	environment.ambient_light_energy = 0.9
	world.environment = environment
	add_child(world)

	# One ground body for the whole sandbox; every prop keeps its own collision
	# only where the player or Gladys must actually hit it.
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	var plane := PlaneMesh.new()
	plane.size = Vector2(460, 340)
	ground.mesh = plane
	ground.material_override = _material("foliage")
	ground.position = Vector3(90.0, 0.0, 60.0)
	root_streets.add_child(ground)
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(460, 0.2, 340)
	shape.shape = box
	shape.position.y = -0.1
	body.add_child(shape)
	body.position = Vector3(90.0, 0.0, 60.0)
	root_streets.add_child(body)


func _build_streets() -> void:
	for edge_id in graph.edge_ids():
		var edge: Dictionary = graph.edge(edge_id)
		var a: Vector2 = graph.nodes[String(edge.a)].position
		var b: Vector2 = graph.nodes[String(edge.b)].position
		var midpoint := (a + b) * 0.5
		var forward := _flat(b - a)
		var width: float = float(edge.lanes) * 2.0 * graph.lane_width
		_add_slab("road_" + edge_id, Vector3(midpoint.x, ROAD_Y, midpoint.y),
			Vector3(width, 0.08, float(edge.length)), forward, "asphalt")
		for side in [-1, 1]:
			var walk: Vector2 = graph.sidewalk_position(edge_id, 1, side, float(edge.length) * 0.5)
			_add_slab("sidewalk_%s_%d" % [edge_id, side],
				Vector3(walk.x, 0.01, walk.y),
				Vector3(SIDEWALK_WIDTH, 0.12, float(edge.length)), forward, "concrete")
	for node_id in graph.node_ids():
		var node_point: Vector2 = graph.nodes[node_id].position
		var control: String = String(graph.control(node_id))
		_add_slab("junction_" + node_id, Vector3(node_point.x, 0.05, node_point.y),
			Vector3(6.0, 0.04, 6.0), Vector3.RIGHT, "asphalt")
		# Crosswalk markers on the junction's edges.
		for offset in [Vector2(6.0, 0.0), Vector2(-6.0, 0.0), Vector2(0.0, 6.0), Vector2(0.0, -6.0)]:
			var marker := Factory.build("crosswalk_marker")
			_strip_collision(marker)
			marker.position = Vector3(node_point.x + offset.x, 0.09, node_point.y + offset.y)
			marker.rotation.y = 0.0 if absf(offset.x) > 0.0 else PI * 0.5
			root_props.add_child(marker)
		if control == "signal":
			var signal_art := Factory.build("traffic_signal")
			_strip_collision(signal_art)
			signal_art.position = Vector3(node_point.x + 5.5, 0.0, node_point.y + 5.5)
			root_props.add_child(signal_art)
		elif control == "all":
			var stop := Factory.build("stop_sign")
			_strip_collision(stop)
			stop.position = Vector3(node_point.x - 5.5, 0.0, node_point.y - 5.5)
			root_props.add_child(stop)


func _add_slab(node_name: String, center: Vector3, size: Vector3, forward: Vector3,
		tint: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = _material(tint)
	node.transform = Transform3D(Basis.looking_at(forward, Vector3.UP), center)
	root_streets.add_child(node)
	return node


func _flat(vector: Vector2) -> Vector3:
	if vector.length_squared() < 0.000001:
		return Vector3.FORWARD
	return Vector3(vector.x, 0.0, vector.y).normalized()


func _flat_from_heading(heading: float) -> Vector3:
	return Vector3(sin(heading), 0.0, cos(heading))


# --- Buildings and landmarks ------------------------------------------------

func _build_buildings() -> void:
	for spec in Layout.BUILDINGS:
		_build_structure(spec)


func _build_structure(spec: Dictionary) -> void:
	var size: Vector3 = spec["size"]
	var at: Vector3 = spec["at"]
	var tint := String(spec["tint"])
	var body := _box(root_buildings, String(spec["label"]), at + Vector3(0.0, size.y * 0.5, 0.0),
		size, tint, true)
	_box(root_buildings, String(spec["label"]) + "_roof",
		at + Vector3(0.0, size.y + 0.18, 0.0),
		Vector3(size.x + 0.5, 0.36, size.z + 0.5), "brick_dark")
	# Door and windows face the block interior (+Z side of the shell).
	_box(root_buildings, String(spec["label"]) + "_door",
		at + Vector3(0.0, 1.05, size.z * 0.5 + 0.08), Vector3(1.1, 2.1, 0.16), "ink")
	for index in 3:
		_box(root_buildings, "%s_window_%d" % [String(spec["label"]), index],
			at + Vector3(-size.x * 0.3 + index * size.x * 0.3, size.y * 0.66,
				size.z * 0.5 + 0.08), Vector3(1.5, 1.1, 0.16), "glass")
	if String(spec.get("kind", "")) == "residential":
		var porch := Factory.build("porch_railing")
		_strip_collision(porch)
		porch.position = at + Vector3(0.0, 0.0, size.z * 0.5 + 1.2)
		root_buildings.add_child(porch)
	body.set_meta("kind", String(spec.get("kind", "")))


func _build_aprons() -> void:
	for apron in Layout.APRONS:
		var size: Vector3 = apron["size"]
		var at: Vector3 = apron["at"]
		var tint := String(apron["tint"])
		if tint == "grass":
			tint = "foliage"
		_box(root_props, "apron_" + String(apron["label"]), at + Vector3(0.0, 0.03, 0.0),
			size, tint)
		_label(root_props, String(apron["label"]), at + Vector3(0.0, 0.9, size.z * 0.5), 40)


func _build_parked_vehicles() -> void:
	for row in Layout.PARKED:
		var art := Factory.build(String(row["id"]))
		_strip_collision(art)
		var at: Vector3 = row["at"]
		art.position = at
		art.rotation.y = float(row["heading"])
		root_props.add_child(art)
		parked_nodes[String(row["id"])] = art


func _build_sidewalk_props() -> void:
	var index := 0
	for edge_id in graph.edge_ids():
		var edge: Dictionary = graph.edge(edge_id)
		var length := float(edge.length)
		for step in 2:
			for side in [-1, 1]:
				var along := length * (0.32 + 0.36 * step)
				var point: Vector2 = graph.sidewalk_position(edge_id, 1, side, along)
				var prop_id := String(Layout.SIDEWALK_PROPS[index % Layout.SIDEWALK_PROPS.size()])
				var art := Factory.build(prop_id)
				_strip_collision(art)
				art.position = Vector3(point.x, 0.0, point.y)
				art.rotation.y = fmod(float(index) * 0.7, TAU)
				root_props.add_child(art)
				index += 1
	# Trees inside the blocks, away from the interaction courtyards.
	for building in Layout.BUILDINGS:
		var at: Vector3 = building["at"]
		var tree_id := String(Layout.BLOCK_TREES[int(at.x + at.z) % Layout.BLOCK_TREES.size()])
		var tree := Factory.build(tree_id)
		_strip_collision(tree)
		tree.position = at + Vector3(-6.0, 0.0, 4.0)
		root_props.add_child(tree)


func _build_signage() -> void:
	for sign in Layout.SIGNS:
		_label(root_props, String(sign["text"]), sign["at"], 40 if sign["text"].length() < 30 else 32)
	# The notice board is the demo's visible city notice, driven by campaign state.
	var notice := Factory.build("notice_board")
	_strip_collision(notice)
	notice.position = Vector3(15.0, 0.0, 24.0)
	root_props.add_child(notice)
	notice_sign = _label(root_props, "NOTICES", Vector3(15.0, 1.9, 24.4), 28)


func _build_festival() -> void:
	festival_dressing = Node3D.new()
	festival_dressing.name = "FestivalDressing"
	root_props.add_child(festival_dressing)
	for row in [{"id": "festival_tent", "at": Vector3(164.0, 0.0, 96.0)},
			{"id": "portable_barrier", "at": Vector3(158.0, 0.0, 100.0)},
			{"id": "folding_table", "at": Vector3(152.0, 0.0, 104.0)},
			{"id": "folding_chair", "at": Vector3(155.0, 0.0, 106.0)},
			{"id": "donor_signage", "at": Vector3(164.0, 0.0, 104.0)}]:
		var art := Factory.build(String(row["id"]))
		_strip_collision(art)
		art.position = row["at"]
		festival_dressing.add_child(art)
	vending_machine = Factory.build("vending_machine")
	_strip_collision(vending_machine)
	vending_machine.position = Vector3(158.0, 0.0, 108.0)
	vending_machine.visible = false
	festival_dressing.add_child(vending_machine)


# --- Campaign interaction sites --------------------------------------------

## Builds one marker per campaign interaction. Two interactions can share a
## node (the battery and the jump-start both happen at Gladys), so a shared node
## gets its own marker offset around the same place instead of one marker
## silently standing in for both.
func _build_sites(interactions: Array) -> void:
	if root_sites == null:
		root_sites = _group("InteractionSites")
	for marker in site_markers.values():
		marker.queue_free()
	site_markers.clear()
	var seen := {}
	for row in interactions:
		var interaction: Dictionary = row
		var interaction_id := String(interaction.get("id", ""))
		var node := String(interaction.get("node", ""))
		var index := int(seen.get(node, 0))
		seen[node] = index + 1
		if not Layout.SITES.has(node) or interaction_id.is_empty():
			continue
		var offset: Vector3 = _site_offset(index)
		var marker := Node3D.new()
		marker.name = "site_" + interaction_id
		marker.position = Layout.site(node) + offset
		marker.set_meta("interaction", interaction_id)
		marker.set_meta("node", node)
		marker.set_meta("offset", offset)
		var art_id := String(TrialScript.PEDESTAL_ART.get(node, "bollard"))
		var art := Factory.build(art_id)
		_strip_collision(art)
		marker.add_child(art)
		marker.set_meta("art_asset", art_id)
		_label(marker, String(interaction.get("speaker", node)),
			Vector3(0.0, Factory.bounds(art).y + 0.6, 0.0), 32)
		marker.visible = false
		root_sites.add_child(marker)
		site_markers[interaction_id] = marker
		if node == "gladys":
			_tracked_markers[interaction_id] = true
	# Keep a visible reference for the battery/jump-start pair even if the
	# campaign order changes: any marker on the gladys node follows the truck.
	for interaction_id in site_markers:
		var tracked: Node3D = site_markers[interaction_id]
		if String(tracked.get_meta("node", "")) == "gladys":
			_tracked_markers[interaction_id] = true


## Offsets for interactions that share one node: the first stays in place, the
## next ones sit either side of it, still inside walking range of each other.
func _site_offset(index: int) -> Vector3:
	match index:
		0:
			return Vector3.ZERO
		1:
			return Vector3(-1.9, 0.0, 0.0)
		2:
			return Vector3(1.9, 0.0, 0.0)
		_:
			return Vector3(0.0, 0.0, 1.9 * float(index - 2))


## Shows only the listed interaction markers.
func set_visible_sites(interaction_ids: Array) -> void:
	_visible_sites = interaction_ids.duplicate()
	for interaction_id in site_markers:
		site_markers[interaction_id].visible = interaction_ids.has(String(interaction_id))


func visible_sites() -> Array:
	return _visible_sites.duplicate()


func site_marker(interaction_id: String) -> Node3D:
	return site_markers.get(interaction_id)


func site_art(interaction_id: String) -> String:
	var marker: Node3D = site_markers.get(interaction_id)
	return "" if marker == null else String(marker.get_meta("art_asset", ""))


## Moves every marker anchored to the truck's node with the truck itself.
func track_gladys(vehicle_position: Vector3) -> void:
	for interaction_id in _tracked_markers:
		var marker: Node3D = site_markers.get(interaction_id)
		if marker == null:
			continue
		marker.global_position = vehicle_position + Vector3(marker.get_meta("offset", Vector3.ZERO))


func add_sites(interactions: Array) -> void:
	_build_sites(interactions)


# --- Traffic and pedestrian visuals ---------------------------------------

func sync_traffic() -> void:
	if sim == null:
		return
	var live := {}
	for vehicle in sim.vehicles:
		var key := int(vehicle.id)
		live[key] = true
		var node: Node3D = vehicle_nodes.get(key)
		if node == null:
			var asset := _vehicle_asset(String(vehicle.district), key)
			node = Factory.build(asset)
			_strip_collision(node)
			node.set_meta("asset", asset)
			root_traffic.add_child(node)
			vehicle_nodes[key] = node
		_place_vehicle(node, vehicle)
	var stale: Array = []
	for key in vehicle_nodes:
		if not live.has(key):
			stale.append(key)
	for key in stale:
		vehicle_nodes[key].queue_free()
		vehicle_nodes.erase(key)

	var live_peds := {}
	for pedestrian in sim.pedestrians:
		var key := int(pedestrian.id)
		live_peds[key] = true
		var node: Node3D = pedestrian_nodes.get(key)
		if node == null:
			var preset := _pedestrian_preset(String(pedestrian.district), key)
			node = Factory.build_pedestrian(preset, key)
			node.set_meta("preset", preset)
			var player := Animations.attach_player(node)
			if player != null:
				player.play("shared/walk")
				node.set_meta("anim", player)
			root_traffic.add_child(node)
			pedestrian_nodes[key] = node
		_place_pedestrian(node, pedestrian)
	var stale_peds: Array = []
	for key in pedestrian_nodes:
		if not live_peds.has(key):
			stale_peds.append(key)
	for key in stale_peds:
		pedestrian_nodes[key].queue_free()
		pedestrian_nodes.erase(key)


func _vehicle_asset(district: String, id: int) -> String:
	var pool: Array = DISTRICT_CARS.get(district, CAR_ASSETS)
	return String(pool[id % pool.size()])


func _pedestrian_preset(district: String, id: int) -> String:
	var pool: Array = DISTRICT_PRESETS.get(district, ["resident"])
	return String(pool[id % pool.size()])


func _place_vehicle(node: Node3D, vehicle) -> void:
	var point: Vector2 = vehicle.position(graph)
	var heading := float(graph.arc(vehicle.current_arc()).get("heading", 0.0))
	node.transform = Transform3D(Basis.looking_at(_flat_from_heading(heading), Vector3.UP),
		Vector3(point.x, 0.0, point.y))
	if node.has_meta("wheels"):
		var wheels: Dictionary = node.get_meta("wheels")
		for label in wheels:
			var wheel: Node3D = wheels[label]
			wheel.rotation.x = fmod(float(vehicle.odometer) / 0.32, TAU)
	else:
		var pivots := {}
		for label in ["FL", "FR", "RL", "RR"]:
			var wheel := node.get_node_or_null("Wheel_" + label)
			if wheel != null:
				var pivot := Node3D.new()
				pivot.position = (wheel as Node3D).position
				node.add_child(pivot)
				node.remove_child(wheel)
				(wheel as Node3D).position = Vector3.ZERO
				pivot.add_child(wheel)
				pivots[label] = wheel
		node.set_meta("wheels", pivots)


func _place_pedestrian(node: Node3D, pedestrian) -> void:
	var point: Vector2 = pedestrian.position(graph)
	var heading := _pedestrian_heading(pedestrian)
	node.transform = Transform3D(Basis.looking_at(_flat_from_heading(heading), Vector3.UP),
		Vector3(point.x, 0.0, point.y))
	node.visible = String(pedestrian.lod) != "cull"


func _pedestrian_heading(pedestrian) -> float:
	if String(pedestrian.state) == "crossing":
		return float(pedestrian.crossing_heading(graph))
	var edge_data: Dictionary = graph.edge(pedestrian.edge)
	if edge_data.is_empty():
		return 0.0
	var a: Vector2 = graph.nodes[String(edge_data.a)].position
	var b: Vector2 = graph.nodes[String(edge_data.b)].position
	return ((b - a) * float(pedestrian.direction)).angle()


func agent_counts() -> Dictionary:
	return {"vehicles": vehicle_nodes.size(), "pedestrians": pedestrian_nodes.size()}


# --- Visible civic consequences -------------------------------------------

## Street closure for the Block Party consequence: barricades plus a graph edit,
## so traffic routing really changes rather than the sign merely saying so.
func set_street_closed(edge_id: String, closed: bool) -> bool:
	if graph == null or not graph.set_edge_closed(edge_id, closed):
		return false
	if closed:
		var edge: Dictionary = graph.edge(edge_id)
		var a: Vector2 = graph.nodes[String(edge.a)].position
		var b: Vector2 = graph.nodes[String(edge.b)].position
		var midpoint := (a + b) * 0.5
		var group := Node3D.new()
		group.name = "closure_" + edge_id
		for offset in [Vector2(-3.0, 0.0), Vector2(3.0, 0.0)]:
			var barrier := Factory.build("barricade")
			_strip_collision(barrier)
			barrier.position = Vector3(midpoint.x + offset.x, 0.0, midpoint.y + offset.y)
			barrier.rotation.y = _flat(b - a).x
			group.add_child(barrier)
		root_props.add_child(group)
		barricade_nodes[edge_id] = group
	elif barricade_nodes.has(edge_id):
		barricade_nodes[edge_id].queue_free()
		barricade_nodes.erase(edge_id)
	return true


func set_notices(text: String) -> void:
	if notice_sign != null:
		notice_sign.text = text


func set_vending_available(available: bool) -> void:
	if vending_machine != null:
		vending_machine.visible = available


func set_festival_active(active: bool) -> void:
	if festival_dressing != null:
		festival_dressing.visible = active


func street_closed(edge_id: String) -> bool:
	return graph != null and graph.is_edge_closed(edge_id)


func barricade_count() -> int:
	return barricade_nodes.size()
