extends Node3D
## Verified overpass structural repair for the three confirmed real-world crossings
## whose OSM ways lacked bridge=yes tags and rendered as thin single-sided ribbons:
##   - South 9th Street (osm/way/374729954/1, osm/way/38231001/1) over Downtown Expressway (VA-195)
##   - South 10th Street (osm/way/6038562/4) over Downtown Expressway (VA-195)
##   - South Sheppard Street (osm/way/266493115/2) south approach to I-195 bridge osm/way/38173942
##
## Wired into assemble_free_drive.gd so future rebuilds reproduce the geometry
## deterministically without duplicates. Preserves road grades, terrain heights,
## GPS coordinates, and full freeway clearance below. Never places piers or
## abutments inside the METRO_MASK (expressway) envelope.

const HitchProbe := preload("res://tools/hitch_probe.gd")
const NODE_NAME := "OverpassStructurePilot"
const DECK_MESH_NAME := "DeckSoffitAndAbutments"
const PARAPET_MESH_NAME := "BridgeParapets"

const ROAD_MASK := 2
const TERRAIN_MASK := 1
const METRO_MASK := 16

const STATION_STEP := 2.0
const MIN_GAP_FOR_STRUCTURE := 0.35
const MIN_GAP_FOR_PARAPET := 0.85
const DEFAULT_SLAB_DEPTH := 0.65
const MIN_SLAB_DEPTH := 0.25
const MIN_FREEWAY_CLEARANCE := 3.90
const TOP_OFFSET_BELOW_ROAD := 0.14
const PARAPET_HEIGHT := 0.82
const PARAPET_THICKNESS := 0.32
const EDGE_MARGIN := 0.35
const METRO_BUFFER_RADIUS := 3.2

const CROSSING_EDGES := [
	{
		"id": "osm/way/374729954/1",
		"name": "South 9th Street (NB)",
		"a": Vector2(-1500.428, -573.778),
		"b": Vector2(-1535.924, -530.126),
		"width_m": 8.0,
	},
	{
		"id": "osm/way/38231001/1",
		"name": "South 9th Street (SB)",
		"a": Vector2(-1522.430, -515.462),
		"b": Vector2(-1484.653, -561.132),
		"width_m": 8.0,
	},
	{
		"id": "osm/way/6038562/4",
		"name": "South 10th Street",
		"a": Vector2(-1397.098, -485.916),
		"b": Vector2(-1423.652, -452.181),
		"width_m": 8.0,
	},
	{
		"id": "osm/way/266493115/2",
		"name": "South Sheppard Street Approach",
		"a": Vector2(-5124.161, -2191.993),
		"b": Vector2(-5125.865, -2183.710),
		"width_m": 8.0,
	},
]

const VERIFIED_OVERPASS_EDGES := {
	"osm/way/374729954/1": "South 9th St (US-60) overpass over Downtown Expressway (VA-195)",
	"osm/way/38231001/1": "South 9th St (US-60) overpass over Downtown Expressway (VA-195)",
	"osm/way/6038562/4": "South 10th St overpass over Downtown Expressway (VA-195)",
	"osm/way/266493115/2": "South Sheppard St south approach to I-195 bridge (osm/way/38173942)",
}

var _mat_concrete: StandardMaterial3D
var _mat_concrete_dark: StandardMaterial3D
var _auto_built := false
var _build_complete := false
var auto_build_on_ready := true
var stats := {}


func is_build_complete() -> bool:
	return _build_complete


static func edge_node_name(edge_id: String) -> String:
	return edge_id.replace("/", "_")


static func has_structure_for_probe(world: Node, edge_id: String, xz: Vector2, tolerance_m: float = 1.5) -> bool:
	if world == null or not VERIFIED_OVERPASS_EDGES.has(edge_id):
		return false
	var pilot := world.get_node_or_null(NODE_NAME)
	if pilot == null:
		return false
	var holder := pilot.get_node_or_null(edge_node_name(edge_id))
	if holder == null:
		return false
	var deck := holder.get_node_or_null(DECK_MESH_NAME) as MeshInstance3D
	if deck == null or deck.mesh == null or deck.mesh.get_surface_count() == 0:
		return false
	var aabb := deck.global_transform * deck.get_aabb()
	if aabb.size.x <= 0.01 or aabb.size.z <= 0.01:
		return false
	var rect := Rect2(aabb.position.x, aabb.position.z, aabb.size.x, aabb.size.z).grow(tolerance_m)
	return rect.has_point(xz)


func _ready() -> void:
	if auto_build_on_ready and not _auto_built:
		_auto_build_deferred.call_deferred()


func _auto_build_deferred() -> void:
	if _auto_built:
		return
	var parent_world := get_parent() as Node3D
	if parent_world == null or not is_inside_tree():
		return
	# Wait briefly so GISLayers and I95ShockoeViaduct physics shapes exist.
	for _i in 6:
		await get_tree().physics_frame
	if _auto_built or not is_inside_tree():
		return
	var stream := parent_world.get_node_or_null("GISLayers")
	var prev_focus := Vector3.ZERO
	var restore_focus := false
	if stream != null:
		if stream.has_method("current_focus"):
			prev_focus = stream.current_focus()
			restore_focus = true
		elif "preview_focus" in stream:
			prev_focus = stream.preview_focus
			restore_focus = prev_focus != Vector3.ZERO
	_auto_built = true
	var _probe_t := Time.get_ticks_usec()
	build_all(parent_world, stream)
	HitchProbe.mark("overpass.build_all", _probe_t)
	# Restore the live player/startup focus, never the scene's preview point.
	if stream != null and restore_focus:
		_probe_t = Time.get_ticks_usec()
		stream.load_now(prev_focus)
		HitchProbe.mark("overpass.restore_focus_load_now", _probe_t)
	_build_complete = true


func _reset_stats() -> void:
	stats = {
		"edges_built": 0,
		"deck_segments": 0,
		"parapet_segments": 0,
		"abutment_walls": 0,
		"min_freeway_clearance_m": 999.0,
		"abutments_blocked_by_metro": 0,
		"build_calls": int(stats.get("build_calls", 0)) + 1,
	}


func _clear_children_immediately() -> void:
	var existing := get_children()
	for child in existing:
		remove_child(child)
		child.free()


func _init_materials() -> void:
	_mat_concrete = StandardMaterial3D.new()
	_mat_concrete.resource_name = "overpass_concrete"
	_mat_concrete.albedo_color = Color(0.62, 0.61, 0.58)
	_mat_concrete.roughness = 0.88
	_mat_concrete.cull_mode = BaseMaterial3D.CULL_DISABLED

	_mat_concrete_dark = StandardMaterial3D.new()
	_mat_concrete_dark.resource_name = "overpass_concrete_soffit"
	_mat_concrete_dark.albedo_color = Color(0.45, 0.44, 0.42)
	_mat_concrete_dark.roughness = 0.92
	_mat_concrete_dark.cull_mode = BaseMaterial3D.CULL_DISABLED


func _ray_y(space: PhysicsDirectSpaceState3D, x: float, z: float, mask: int, top_y: float = 140.0, bot_y: float = -20.0) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, top_y, z), Vector3(x, bot_y, z), mask)
	var h := space.intersect_ray(q)
	if h.is_empty():
		return NAN
	return float(h.position.y)


func _metro_near(space: PhysicsDirectSpaceState3D, x: float, z: float, road_y: float) -> float:
	var min_metro := INF
	var offsets := [
		Vector2(0.0, 0.0),
		Vector2(METRO_BUFFER_RADIUS, 0.0),
		Vector2(-METRO_BUFFER_RADIUS, 0.0),
		Vector2(0.0, METRO_BUFFER_RADIUS),
		Vector2(0.0, -METRO_BUFFER_RADIUS),
	]
	for off: Vector2 in offsets:
		var my := _ray_y(space, x + off.x, z + off.y, METRO_MASK, road_y - 0.5, road_y - 20.0)
		if not is_nan(my):
			min_metro = minf(min_metro, my)
	return min_metro


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)


func _add_box_segment(st: SurfaceTool, p0_l: Vector3, p0_r: Vector3, p1_l: Vector3, p1_r: Vector3,
		depth0: float, depth1: float) -> void:
	var b0_l := p0_l - Vector3.UP * depth0
	var b0_r := p0_r - Vector3.UP * depth0
	var b1_l := p1_l - Vector3.UP * depth1
	var b1_r := p1_r - Vector3.UP * depth1
	# Top cap (just beneath road asphalt)
	_add_quad(st, p0_l, p1_l, p1_r, p0_r)
	# Bottom soffit
	_add_quad(st, b0_l, b0_r, b1_r, b1_l)
	# Left fascia
	_add_quad(st, p0_l, b0_l, b1_l, p1_l)
	# Right fascia
	_add_quad(st, p0_r, p1_r, b1_r, b0_r)


func _add_parapet_segment(st: SurfaceTool, p0: Vector3, p1: Vector3, right: Vector3, side: float) -> void:
	var inner_off := Vector3.ZERO
	var outer_off := right * (side * PARAPET_THICKNESS)
	var a0 := p0 + inner_off
	var b0 := p0 + outer_off
	var a1 := p1 + inner_off
	var b1 := p1 + outer_off
	var up := Vector3.UP * PARAPET_HEIGHT
	_add_quad(st, a0, a1, a1 + up, a0 + up)
	_add_quad(st, b0, b0 + up, b1 + up, b1)
	_add_quad(st, a0 + up, a1 + up, b1 + up, b0 + up)


func _add_abutment_wall(st: SurfaceTool, p0: Vector3, p1: Vector3, soffit_y0: float, soffit_y1: float,
		terr_y0: float, terr_y1: float, right: Vector3, side: float) -> void:
	var foot_y0 := minf(terr_y0, soffit_y0) - 0.6
	var foot_y1 := minf(terr_y1, soffit_y1) - 0.6
	var out_off := right * (side * 0.45)
	var t0 := Vector3(p0.x, soffit_y0, p0.z)
	var t1 := Vector3(p1.x, soffit_y1, p1.z)
	var b0 := Vector3(p0.x, foot_y0, p0.z)
	var b1 := Vector3(p1.x, foot_y1, p1.z)
	# Outer face
	_add_quad(st, t0 + out_off, b0 + out_off, b1 + out_off, t1 + out_off)
	# Inner face
	_add_quad(st, t0, t1, b1, b0)
	# End caps
	_add_quad(st, t0, b0, b0 + out_off, t0 + out_off)
	_add_quad(st, t1, t1 + out_off, b1 + out_off, b1)


func build_all(world: Node3D, stream: Node) -> Dictionary:
	_auto_built = true
	_reset_stats()
	_init_materials()
	_clear_children_immediately()
	var space := world.get_world_3d().direct_space_state

	for edge: Dictionary in CROSSING_EDGES:
		var a: Vector2 = edge.a
		var b: Vector2 = edge.b
		var mid := (a + b) * 0.5
		if stream != null:
			stream.load_now(Vector3(mid.x, 30.0, mid.y))
		var length := a.distance_to(b)
		var dir := (b - a) / maxf(length, 0.01)
		var right := Vector2(-dir.y, dir.x)
		var right3 := Vector3(right.x, 0.0, right.y)
		var half_w := float(edge.width_m) * 0.5 + EDGE_MARGIN
		var steps := maxi(2, int(ceil(length / STATION_STEP)))

		var stations: Array = []
		for i in steps + 1:
			var t := float(i) / float(steps)
			var p := a.lerp(b, t)
			var pl := p - right * half_w
			var pr := p + right * half_w
			var ry_c := _ray_y(space, p.x, p.y, ROAD_MASK)
			if is_nan(ry_c):
				continue
			var ry_l := _ray_y(space, pl.x, pl.y, ROAD_MASK)
			var ry_r := _ray_y(space, pr.x, pr.y, ROAD_MASK)
			if is_nan(ry_l):
				ry_l = ry_c
			if is_nan(ry_r):
				ry_r = ry_c
			var ty_c := _ray_y(space, p.x, p.y, TERRAIN_MASK, ry_c + 5.0, ry_c - 30.0)
			var ty_l := _ray_y(space, pl.x, pl.y, TERRAIN_MASK, ry_l + 5.0, ry_l - 30.0)
			var ty_r := _ray_y(space, pr.x, pr.y, TERRAIN_MASK, ry_r + 5.0, ry_r - 30.0)
			if is_nan(ty_c):
				continue
			if is_nan(ty_l):
				ty_l = ty_c
			if is_nan(ty_r):
				ty_r = ty_c
			var gap := maxf(ry_c - ty_c, maxf(ry_l - ty_l, ry_r - ty_r))
			var metro_y := _metro_near(space, p.x, p.y, ry_c)
			var slab_depth := DEFAULT_SLAB_DEPTH
			if not is_inf(metro_y):
				var avail_clearance := (ry_c - TOP_OFFSET_BELOW_ROAD) - metro_y
				slab_depth = clampf(avail_clearance - MIN_FREEWAY_CLEARANCE, MIN_SLAB_DEPTH, DEFAULT_SLAB_DEPTH)
				var actual_clear := (ry_c - TOP_OFFSET_BELOW_ROAD - slab_depth) - metro_y
				stats.min_freeway_clearance_m = minf(stats.min_freeway_clearance_m, actual_clear)
			stations.append({
				"p": p, "pl": pl, "pr": pr,
				"ry_c": ry_c, "ry_l": ry_l, "ry_r": ry_r,
				"ty_c": ty_c, "ty_l": ty_l, "ty_r": ty_r,
				"gap": gap, "slab_depth": slab_depth,
				"metro_below": not is_inf(metro_y),
			})

		var st_deck := SurfaceTool.new()
		st_deck.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_parapet := SurfaceTool.new()
		st_parapet.begin(Mesh.PRIMITIVE_TRIANGLES)
		var edge_deck := 0
		var edge_parapets := 0

		for i in stations.size() - 1:
			var s0: Dictionary = stations[i]
			var s1: Dictionary = stations[i + 1]
			var max_gap := maxf(s0.gap, s1.gap)
			if max_gap < MIN_GAP_FOR_STRUCTURE:
				continue
			var p0_l := Vector3(s0.pl.x, s0.ry_l - TOP_OFFSET_BELOW_ROAD, s0.pl.y)
			var p0_r := Vector3(s0.pr.x, s0.ry_r - TOP_OFFSET_BELOW_ROAD, s0.pr.y)
			var p1_l := Vector3(s1.pl.x, s1.ry_l - TOP_OFFSET_BELOW_ROAD, s1.pl.y)
			var p1_r := Vector3(s1.pr.x, s1.ry_r - TOP_OFFSET_BELOW_ROAD, s1.pr.y)
			_add_box_segment(st_deck, p0_l, p0_r, p1_l, p1_r, s0.slab_depth, s1.slab_depth)
			edge_deck += 1
			stats.deck_segments += 1

			# Add outer concrete bridge parapets along elevated trench spans
			if max_gap >= MIN_GAP_FOR_PARAPET:
				_add_parapet_segment(st_parapet, p0_l + Vector3.UP * TOP_OFFSET_BELOW_ROAD, p1_l + Vector3.UP * TOP_OFFSET_BELOW_ROAD, right3, -1.0)
				_add_parapet_segment(st_parapet, p0_r + Vector3.UP * TOP_OFFSET_BELOW_ROAD, p1_r + Vector3.UP * TOP_OFFSET_BELOW_ROAD, right3, 1.0)
				edge_parapets += 2
				stats.parapet_segments += 2

			# Grounded abutment/wingwall skirts strictly outside the freeway envelope
			if not s0.metro_below and not s1.metro_below:
				var m_l0 := _metro_near(space, s0.pl.x, s0.pl.y, s0.ry_l)
				var m_l1 := _metro_near(space, s1.pl.x, s1.pl.y, s1.ry_l)
				if is_inf(m_l0) and is_inf(m_l1) and maxf(s0.ry_l - s0.ty_l, s1.ry_l - s1.ty_l) >= MIN_GAP_FOR_STRUCTURE:
					_add_abutment_wall(st_deck, p0_l, p1_l,
						p0_l.y - s0.slab_depth, p1_l.y - s1.slab_depth,
						s0.ty_l, s1.ty_l, right3, -1.0)
					stats.abutment_walls += 1
				var m_r0 := _metro_near(space, s0.pr.x, s0.pr.y, s0.ry_r)
				var m_r1 := _metro_near(space, s1.pr.x, s1.pr.y, s1.ry_r)
				if is_inf(m_r0) and is_inf(m_r1) and maxf(s0.ry_r - s0.ty_r, s1.ry_r - s1.ty_r) >= MIN_GAP_FOR_STRUCTURE:
					_add_abutment_wall(st_deck, p0_r, p1_r,
						p0_r.y - s0.slab_depth, p1_r.y - s1.slab_depth,
						s0.ty_r, s1.ty_r, right3, 1.0)
					stats.abutment_walls += 1
			else:
				stats.abutments_blocked_by_metro += 1

		if edge_deck > 0:
			var holder := Node3D.new()
			holder.name = edge_node_name(edge.id)
			add_child(holder)

			st_deck.generate_normals()
			var mi_deck := MeshInstance3D.new()
			mi_deck.name = DECK_MESH_NAME
			mi_deck.mesh = st_deck.commit()
			mi_deck.material_override = _mat_concrete_dark
			holder.add_child(mi_deck)

			if edge_parapets > 0:
				st_parapet.generate_normals()
				var mi_par := MeshInstance3D.new()
				mi_par.name = PARAPET_MESH_NAME
				mi_par.mesh = st_parapet.commit()
				mi_par.material_override = _mat_concrete
				holder.add_child(mi_par)

			stats.edges_built += 1
			print("OVERPASS_BUILT ", edge.id, " (", edge.name, ") deck_segs=", edge_deck, " parapets=", edge_parapets)

	if stats.min_freeway_clearance_m > 900.0:
		stats.min_freeway_clearance_m = -1.0
	else:
		stats.min_freeway_clearance_m = snappedf(stats.min_freeway_clearance_m, 0.001)
	print("OVERPASS_PILOT_STATS ", stats)
	return stats
