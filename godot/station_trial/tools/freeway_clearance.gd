extends RefCounted
const HitchProbe := preload("res://tools/hitch_probe.gd")
## Keeps the freeway overlay corridor clear of cooked street skirts and island
## terrain. The overlay decks are the drivable freeway; where a cooked bridge
## sidewalk or the Belle Isle heightmap intrudes into the truck clearance
## envelope, trim the lower faces or lower the terrain. Deck top surfaces stay.

const NETWORK = preload("res://tools/metro_network.gd")
const BUCKET := 32.0
const CELL := 126.0
const COLLISION_MARGIN := 0.65
const TERRAIN_MARGIN := 0.9
const TERRAIN_BLEND := 8.0
const TERRAIN_DROP := 0.45
const CLEARANCE_LOW := 0.55
const CLEARANCE_HIGH := 2.0
const DECK_BIAS := 0.12

static var _built := false
static var _buckets := {}
static var _hit_cells := {}
static var _street_paths := {}
static var _terrain_paths := {}
static var _max_half := 0.0
static var _sax: PackedFloat32Array = PackedFloat32Array()
static var _say: PackedFloat32Array = PackedFloat32Array()
static var _saz: PackedFloat32Array = PackedFloat32Array()
static var _sdx: PackedFloat32Array = PackedFloat32Array()
static var _sdy: PackedFloat32Array = PackedFloat32Array()
static var _sdz: PackedFloat32Array = PackedFloat32Array()
static var _sinv: PackedFloat32Array = PackedFloat32Array()
static var _shalf: PackedFloat32Array = PackedFloat32Array()
static var _sreach2: PackedFloat32Array = PackedFloat32Array()

static func _deck_width(highway: String, lanes: int) -> float:
	if highway == "motorway_link" or lanes <= 1:
		return 5.4
	if lanes == 2:
		return 8.6
	if lanes == 3:
		return 11.5
	return 14.8

static func _ensure() -> void:
	if _built:
		return
	_built = true
	NETWORK.load_network()
	for way in NETWORK.ways:
		if not way.get("freeway", false):
			continue
		var pts: Array = way.get("pts", [])
		if pts.size() < 2:
			continue
		var half := _deck_width(str(way.get("hw", "motorway")), int(way.get("ln", 2))) * 0.5
		_max_half = maxf(_max_half, half)
		var reach := half + maxf(COLLISION_MARGIN, TERRAIN_MARGIN + TERRAIN_BLEND) + 1.0
		var hit_reach := half + COLLISION_MARGIN + 0.5
		for i in range(1, pts.size()):
			var p: Array = pts[i - 1]
			var q: Array = pts[i]
			var ax := float(p[0])
			var ay := float(p[1])
			var az := float(p[2])
			var dx := float(q[0]) - ax
			var dy := float(q[1]) - ay
			var dz := float(q[2]) - az
			var flat_sq := dx * dx + dz * dz
			if flat_sq < 0.01:
				continue
			var idx := _sax.size()
			_sax.append(ax)
			_say.append(ay)
			_saz.append(az)
			_sdx.append(dx)
			_sdy.append(dy)
			_sdz.append(dz)
			_sinv.append(1.0 / flat_sq)
			_shalf.append(half)
			_sreach2.append(hit_reach * hit_reach)
			var bx := ax + dx
			var bz := az + dz
			var x0 := floori((minf(ax, bx) - reach) / BUCKET)
			var x1 := floori((maxf(ax, bx) + reach) / BUCKET)
			var z0 := floori((minf(az, bz) - reach) / BUCKET)
			var z1 := floori((maxf(az, bz) + reach) / BUCKET)
			for x in range(x0, x1 + 1):
				for z in range(z0, z1 + 1):
					var key := Vector2i(x, z)
					if not _buckets.has(key):
						_buckets[key] = []
					_buckets[key].append(idx)
			var cx0 := floori((minf(ax, bx) - reach) / CELL)
			var cx1 := floori((maxf(ax, bx) + reach) / CELL)
			var cz0 := floori((minf(az, bz) - reach) / CELL)
			var cz1 := floori((maxf(az, bz) + reach) / CELL)
			for x in range(cx0, cx1 + 1):
				for z in range(cz0, cz1 + 1):
					_hit_cells[Vector2i(x, z)] = true

## Lower heightmap vertices that would stand in or above the freeway deck.
static func terrain_height(x: float, z: float, original: float) -> float:
	_ensure()
	var list: Array = _buckets.get(Vector2i(floori(x / BUCKET), floori(z / BUCKET)), [])
	if list.is_empty():
		return original
	var limit := original
	for idx: int in list:
		var t := clampf(((x - _sax[idx]) * _sdx[idx] + (z - _saz[idx]) * _sdz[idx]) * _sinv[idx], 0.0, 1.0)
		var deck := _say[idx] + _sdy[idx] * t + DECK_BIAS
		var floor_y := deck - TERRAIN_DROP
		if original <= floor_y:
			continue
		var half := _shalf[idx] + TERRAIN_MARGIN
		var ex := x - (_sax[idx] + _sdx[idx] * t)
		var ez := z - (_saz[idx] + _sdz[idx] * t)
		var d2 := ex * ex + ez * ez
		if d2 <= half * half:
			limit = minf(limit, floor_y)
		elif d2 < (half + TERRAIN_BLEND) * (half + TERRAIN_BLEND):
			var blend := (sqrt(d2) - half) / TERRAIN_BLEND
			limit = minf(limit, lerpf(floor_y, original, smoothstep(0.0, 1.0, blend)))
	return limit

## True when a triangle intrudes into the truck clearance band over a deck.
static func blocks_clearance(w0: Vector3, w1: Vector3, w2: Vector3) -> bool:
	_ensure()
	var cx := (w0.x + w1.x + w2.x) / 3.0
	var cz := (w0.z + w1.z + w2.z) / 3.0
	var list: Array = _buckets.get(Vector2i(floori(cx / BUCKET), floori(cz / BUCKET)), [])
	if list.is_empty():
		return false
	var low := minf(w0.y, minf(w1.y, w2.y))
	var high := maxf(w0.y, maxf(w1.y, w2.y))
	for idx: int in list:
		var ax := _sax[idx]
		var az := _saz[idx]
		var dx := _sdx[idx]
		var dz := _sdz[idx]
		var t := clampf(((cx - ax) * dx + (cz - az) * dz) * _sinv[idx], 0.0, 1.0)
		var ex := cx - (ax + dx * t)
		var ez := cz - (az + dz * t)
		if ex * ex + ez * ez > _sreach2[idx]:
			continue
		var deck := _say[idx] + _sdy[idx] * t + DECK_BIAS
		if low >= deck + CLEARANCE_HIGH:
			continue
		if high <= deck + CLEARANCE_LOW:
			continue
		return true
	return false

static func _bounds_hits_corridor(b: Rect2) -> bool:
	var cx0 := floori(b.position.x / CELL)
	var cx1 := floori((b.position.x + maxf(b.size.x - 0.001, 0.0)) / CELL)
	var cz0 := floori(b.position.y / CELL)
	var cz1 := floori((b.position.y + maxf(b.size.y - 0.001, 0.0)) / CELL)
	for x in range(cx0, cx1 + 1):
		for z in range(cz0, cz1 + 1):
			if _hit_cells.has(Vector2i(x, z)):
				return true
	return false

# Index only surface streets under a deck. Protect one terrain grid diagonal
# outside each curb so interpolated triangles still support the entire lane.
static var _streets := {}
static func _index_streets(stream: Node) -> void:
	_streets.clear()
	var root := stream.get_parent()
	var graph: Dictionary = root.get_node("FreeDrive").network
	var separated: Dictionary = root.get_meta("grade_separated", {})
	var nodes := {}
	for n in graph.nodes:
		nodes[n.id] = Vector2(n.xz[0],n.xz[1])
	for edge in graph.edges:
		if separated.get("osm/way/"+str(edge.way)) == "bridge": continue
		var a: Vector2 = nodes[edge.a]
		var b: Vector2 = nodes[edge.b]
		var r := float(edge.width_m)*0.5 + 3.0
		for x in range(floori((minf(a.x,b.x)-r)/BUCKET),floori((maxf(a.x,b.x)+r)/BUCKET)+1):
			for z in range(floori((minf(a.y,b.y)-r)/BUCKET),floori((maxf(a.y,b.y)+r)/BUCKET)+1):
				var key := Vector2i(x,z)
				if not _buckets.has(key): continue
				if not _streets.has(key): _streets[key]=[]
				_streets[key].append([a,b,r*r])

static func _protected(p: Vector3) -> bool:
	var q := Vector2(p.x,p.z)
	for e in _streets.get(Vector2i(floori(p.x/BUCKET),floori(p.z/BUCKET)),[]):
		if q.distance_squared_to(Geometry2D.get_closest_point_to_segment(q,e[0],e[1])) <= e[2]:
			return true
	return false

static func install(stream: Node) -> void:
	_ensure()
	if stream.has_meta("freeway_clearance_installed"):
		return
	stream.set_meta("freeway_clearance_installed", true)
	_index_streets(stream)
	for entry: Dictionary in stream.cells:
		var kind := str(entry.get("kind", ""))
		# The circle terrain is already fitted with ground-street protection.
		# Cutting it again removes support under unrelated surface streets.
		if kind != "street" and kind != "terrain":
			continue
		if not _bounds_hits_corridor(entry.bounds):
			continue
		if kind == "street":
			_street_paths[entry.path] = true
		else:
			_terrain_paths[entry.path] = true
	stream.cell_ready.connect(_on_cell)
	for path in stream.loaded_paths():
		_patch_path(path, stream.resident_layer(path))

static func _on_cell(path: String, layer: Node3D) -> void:
	_patch_path(path, layer)

static func _patch_path(path: String, layer: Node3D) -> void:
	if _street_paths.has(path):
		var probe_started := Time.get_ticks_usec()
		_patch_layer(layer)
		HitchProbe.mark("cb.freeway_clearance_street", probe_started)
	elif _terrain_paths.has(path):
		var probe_started := Time.get_ticks_usec()
		_patch_terrain(layer)
		HitchProbe.mark("cb.freeway_clearance_terrain", probe_started)

static func _patch_layer(layer: Node3D) -> void:
	if layer == null or layer.has_meta("freeway_clearance_done"):
		return
	layer.set_meta("freeway_clearance_done", true)
	var removed := 0
	for cs in layer.find_children("*", "CollisionShape3D", true, false):
		var body := cs.get_parent() as CollisionObject3D
		if body == null or (body.collision_layer & 8) == 0:
			continue
		var shape := cs.shape as ConcavePolygonShape3D
		if shape == null:
			continue
		var faces := shape.get_faces()
		if faces.is_empty():
			continue
		var xf: Transform3D = cs.global_transform
		var kept := PackedVector3Array()
		var cut := 0
		for i in range(0, faces.size(), 3):
			if blocks_clearance(xf * faces[i], xf * faces[i + 1], xf * faces[i + 2]):
				cut += 1
			else:
				kept.append(faces[i])
				kept.append(faces[i + 1])
				kept.append(faces[i + 2])
		if cut > 0:
			var trimmed := ConcavePolygonShape3D.new()
			trimmed.backface_collision = shape.backface_collision
			trimmed.set_faces(kept)
			cs.shape = trimmed
			removed += cut
	if removed > 0:
		layer.set_meta("freeway_clearance_faces", removed)
	for node in layer.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh is ArrayMesh:
			_trim_mesh(mi)

## Lower streamed terrain vertices and collision under the freeway corridor.
static func _patch_terrain(layer: Node3D) -> void:
	if layer == null or layer.has_meta("freeway_clearance_terrain_done") or layer.get_meta("freeway_cut_applied", false):
		return
	var probe_started := Time.get_ticks_usec()
	layer.set_meta("freeway_clearance_terrain_done", true)
	var ground := layer.get_node_or_null("Ground") as MeshInstance3D
	if ground == null:
		for node in layer.find_children("*", "MeshInstance3D", true, false):
			var candidate := node as MeshInstance3D
			if candidate.mesh is ArrayMesh and candidate.mesh.get_surface_count() > 0:
				ground = candidate
				break
	if ground == null or not (ground.mesh is ArrayMesh):
		return
	# Reject tiles whose ground bounds miss the corridor or contain no corridor
	# bucket before copying and scanning every terrain vertex.
	var tile_box: AABB = ground.global_transform * ground.mesh.get_aabb()
	var tile_rect := Rect2(tile_box.position.x, tile_box.position.z, tile_box.size.x, tile_box.size.z)
	if not _bounds_hits_corridor(tile_rect):
		if HitchProbe.enabled:
			HitchProbe.note("fc.terrain_skipped", 1)
		return
	var bucket_hit := false
	for bx in range(floori(tile_rect.position.x / BUCKET), floori(tile_rect.end.x / BUCKET) + 1):
		for bz in range(floori(tile_rect.position.y / BUCKET), floori(tile_rect.end.y / BUCKET) + 1):
			if _buckets.has(Vector2i(bx, bz)):
				bucket_hit = true
				break
		if bucket_hit:
			break
	if not bucket_hit:
		if HitchProbe.enabled:
			HitchProbe.note("fc.terrain_skipped", 1)
		return
	var collision: CollisionShape3D = null
	var body := layer.get_node_or_null("TerrainCollision") as StaticBody3D
	if body != null and body.get_child_count() > 0:
		collision = body.get_child(0) as CollisionShape3D
	if collision == null:
		for node in layer.find_children("*", "CollisionShape3D", true, false):
			var cs := node as CollisionShape3D
			var owner_body := cs.get_parent() as CollisionObject3D
			if owner_body != null and (owner_body.collision_layer & 1) != 0 and cs.shape is ConcavePolygonShape3D:
				collision = cs
				break
	var mesh := ground.mesh as ArrayMesh
	if mesh.get_surface_count() != 1:
		return
	var arrays := mesh.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_VERTEX or arrays[Mesh.ARRAY_VERTEX] == null:
		return
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var upper := arrays.duplicate()
	upper[Mesh.ARRAY_VERTEX] = vertices.duplicate()
	var raised := {}
	var moved := {}
	var xf := ground.global_transform
	var identity_xf := xf.is_equal_approx(Transform3D.IDENTITY)
	var inverse := xf.affine_inverse()
	var buckets := _buckets
	var changed := 0
	for i in vertices.size():
		var p: Vector3 = vertices[i] if identity_xf else xf * vertices[i]
		if not buckets.has(Vector2i(floori(p.x / BUCKET), floori(p.z / BUCKET))):
			continue
		var cut := terrain_height(p.x, p.z, p.y)
		if cut < p.y - 0.001:
			moved[i] = true
			if p.y - cut >= 3.5 and _protected(p):
				raised[i] = true
			p.y = cut
			vertices[i] = p if identity_xf else inverse * p
			changed += 1
	probe_started = HitchProbe.mark("fc.patch_terrain_verts", probe_started)
	if HitchProbe.enabled:
		HitchProbe.note("fc.terrain_changed" if changed > 0 else "fc.terrain_unchanged", 1)
	if changed == 0:
		return
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var updated := ArrayMesh.new()
	updated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if mesh.surface_get_material(0) != null:
		updated.surface_set_material(0, mesh.surface_get_material(0))
	# A single height field would connect the top of South 9th/10th to
	# the depressed freeway with a near-vertical wall. Keep the original
	# upper roadbed as a separate surface with the same material and UVs.
	if not raised.is_empty():
		var indices: PackedInt32Array = upper[Mesh.ARRAY_INDEX] if upper[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if indices.is_empty():
			indices.resize(vertices.size())
			for i in vertices.size(): indices[i] = i
		var deck := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			var a := indices[i]
			var b := indices[i+1]
			var c := indices[i+2]
			if not (raised.has(a) or raised.has(b) or raised.has(c)): continue
			var clear := true
			for j in [a,b,c]:
				if moved.has(j) and upper[Mesh.ARRAY_VERTEX][j].y - vertices[j].y < 3.5:
					clear = false
			if clear:
				deck.append(a)
				deck.append(b)
				deck.append(c)
		if not deck.is_empty():
			upper[Mesh.ARRAY_INDEX] = deck
			updated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, upper)
			updated.surface_set_material(1,mesh.surface_get_material(0))
	ground.mesh = updated
	probe_started = HitchProbe.mark("fc.patch_terrain_mesh", probe_started)
	if collision != null:
		var replacement := ConcavePolygonShape3D.new()
		replacement.set_faces(updated.get_faces())
		collision.shape = replacement
	HitchProbe.mark("fc.patch_terrain_collision", probe_started)
	layer.set_meta("freeway_clearance_terrain_vertices", changed)


static func _trim_mesh(mi: MeshInstance3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var xf := mi.global_transform
	var surfaces: Array = []
	var any_cut := false
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			surfaces.append({"arrays": null, "source": s})
			continue
		var arrays := mesh.surface_get_arrays(s)
		if arrays.size() <= Mesh.ARRAY_VERTEX or arrays[Mesh.ARRAY_VERTEX] == null:
			surfaces.append({"arrays": null, "source": s})
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices := PackedInt32Array()
		if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			indices.resize(verts.size())
			for i in verts.size():
				indices[i] = i
		var kept := PackedInt32Array()
		var cut := 0
		for t in range(0, indices.size() - 2, 3):
			var ia := indices[t]
			var ib := indices[t + 1]
			var ic := indices[t + 2]
			if blocks_clearance(xf * verts[ia], xf * verts[ib], xf * verts[ic]):
				cut += 1
			else:
				kept.append(ia)
				kept.append(ib)
				kept.append(ic)
		if cut > 0:
			var out := arrays.duplicate()
			out[Mesh.ARRAY_INDEX] = kept
			surfaces.append({"arrays": out, "source": s})
			any_cut = true
		else:
			surfaces.append({"arrays": null, "source": s})
	if not any_cut:
		return
	var trimmed := ArrayMesh.new()
	for item: Dictionary in surfaces:
		var s: int = item["source"]
		if item["arrays"] != null:
			trimmed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, item["arrays"])
		else:
			var arrays := mesh.surface_get_arrays(s)
			var prim := mesh.surface_get_primitive_type(s)
			if arrays == null or arrays.is_empty():
				trimmed.add_surface_from_arrays(prim, [])
			else:
				trimmed.add_surface_from_arrays(prim, arrays)
		var mat := mesh.surface_get_material(s)
		if mat != null:
			trimmed.surface_set_material(trimmed.get_surface_count() - 1, mat)
	mi.mesh = trimmed
