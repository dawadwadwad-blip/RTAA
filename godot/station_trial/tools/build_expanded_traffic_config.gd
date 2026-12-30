extends SceneTree
## Generates res://data/richmond_expanded_traffic.json strictly from the validated
## cooked road graph (res://assets/rva_gis/pilot/rva_gps_graph.json) via gps_router.gd.
## Preserves the Church Hill 3-intersection N 21st St pilot routes verbatim and expands
## into connected blocks across Church Hill, Shockoe Bottom, and Downtown including
## two-way corridors, one-way streets, and multi-block turning routes.

const BASE_CHURCH_HILL_CONFIG := "res://data/church_hill_traffic.json"
const OUTPUT_PATH := "res://data/richmond_expanded_traffic.json"
const LANE_OFFSET_M := 1.8

func _init() -> void:
	var router = load("res://gps_router.gd").new()
	if not router.load_default_graph():
		push_error("Failed to load rva_gps_graph.json")
		quit(1)
		return
	if router.generation_hash.is_empty() or router.scene_manifest_sha256.is_empty() or router.scene_generation.is_empty():
		push_error("GPS graph lacks scene generation metadata; rebuild it against the active scene.")
		quit(1)
		return

	var base_cfg: Dictionary = {}
	if FileAccess.file_exists(BASE_CHURCH_HILL_CONFIG):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BASE_CHURCH_HILL_CONFIG))
		if parsed is Dictionary:
			base_cfg = parsed

	var intersections: Array = []
	var inter_by_id: Dictionary = {}
	for raw_i in base_cfg.get("intersections", []):
		if raw_i is Dictionary:
			var cp: Dictionary = raw_i.duplicate(true)
			intersections.append(cp)
			inter_by_id[String(cp.id)] = cp

	var routes: Array = []
	# 1. Preserve original Church Hill N 21st St 3-intersection pilot routes verbatim
	for raw_r in base_cfg.get("routes", []):
		if raw_r is Dictionary:
			var rc: Dictionary = raw_r.duplicate(true)
			rc["district"] = "church_hill"
			rc["one_way"] = false
			rc["waypoints_xz"] = [rc.start_xz.duplicate(), rc.end_xz.duplicate()]
			routes.append(rc)

	# 2. Define validated multi-block corridors across Church Hill, Shockoe Bottom & Downtown
	# Every route is computed strictly from rva_gps_graph.json with mode="car", avoid_freeways=true.
	var specs := [
		# Church Hill cross-blocks
		{
			"id": "ch_grace_wb",
			"district": "church_hill",
			"direction": "westbound",
			"from": Vector2(-198.0, -206.0), # East Grace & 22nd
			"to": Vector2(-305.7, -138.1),   # Franklin Field Office (Shockoe edge)
			"vehicles": 2,
			"initial_delays_s": [1.5, 16.0],
			"right_lane": true,
		},
		{
			"id": "ch_grace_eb",
			"district": "church_hill",
			"direction": "eastbound",
			"from": Vector2(-305.7, -138.1),
			"to": Vector2(-198.0, -206.0),
			"vehicles": 2,
			"initial_delays_s": [4.0, 20.0],
			"right_lane": true,
		},
		# Church Hill -> Shockoe Bottom -> Downtown via East Broad St (multi-block hill descent)
		{
			"id": "ch_sb_broad_wb",
			"district": "church_hill_shockoe",
			"direction": "westbound",
			"from": Vector2(-74.95, -263.63),  # N 21st x E Broad
			"to": Vector2(-711.12, -783.91),     # Broad St / I-95 edge (Downtown)
			"vehicles": 3,
			"initial_delays_s": [0.5, 14.0, 28.0],
			"right_lane": true,
		},
		{
			"id": "ch_sb_broad_eb",
			"district": "church_hill_shockoe",
			"direction": "eastbound",
			"from": Vector2(-711.12, -783.91),
			"to": Vector2(-74.95, -263.63),
			"vehicles": 3,
			"initial_delays_s": [3.0, 17.0, 31.0],
			"right_lane": true,
		},
		# Shockoe Bottom: Main Street Station <-> East Main St
		{
			"id": "sb_main_wb",
			"district": "shockoe_bottom",
			"direction": "westbound",
			"from": Vector2(-310.9, 10.62),    # Main Street Station
			"to": Vector2(-615.9, -230.6),     # Shockoe Bottom · East Main
			"vehicles": 2,
			"initial_delays_s": [1.0, 15.0],
			"right_lane": true,
		},
		{
			"id": "sb_main_eb",
			"district": "shockoe_bottom",
			"direction": "eastbound",
			"from": Vector2(-615.9, -230.6),
			"to": Vector2(-310.9, 10.62),
			"vehicles": 2,
			"initial_delays_s": [5.0, 19.0],
			"right_lane": true,
		},
		# Downtown: East Broad St blocks (validated ~300 m local pair so cars complete/recycle)
		{
			"id": "dt_broad_wb",
			"district": "downtown",
			"direction": "westbound",
			"from": Vector2(-1000.41, -1143.41),
			"to": Vector2(-1054.0, -1058.0),   # Downtown · East Broad St
			"vehicles": 2,
			"initial_delays_s": [2.0, 18.0],
			"right_lane": true,
		},
		{
			"id": "dt_broad_eb",
			"district": "downtown",
			"direction": "eastbound",
			"from": Vector2(-1054.0, -1058.0),
			"to": Vector2(-1000.41, -1143.41),
			"vehicles": 2,
			"initial_delays_s": [6.0, 22.0],
			"right_lane": true,
		},
		# Multi-block turning connector: Main Street Station -> Franklin Field Office -> N 21st x Grace
		{
			"id": "sb_ch_turn_loop",
			"district": "shockoe_church_hill",
			"direction": "northbound",
			"from": Vector2(-310.9, 10.62),
			"to": Vector2(-150.34, -168.75),
			"vehicles": 2,
			"initial_delays_s": [2.5, 19.0],
			"right_lane": true,
		},
		{
			"id": "ch_sb_turn_return",
			"district": "shockoe_church_hill",
			"direction": "southbound",
			"from": Vector2(-150.34, -168.75),
			"to": Vector2(-310.9, 10.62),
			"vehicles": 2,
			"initial_delays_s": [7.5, 24.0],
			"right_lane": true,
		},
	]

	# Also discover real validated ONE-WAY street corridors in Shockoe Bottom & Downtown!
	var oneway_routes := _find_oneway_corridors(router)
	for ow in oneway_routes:
		specs.append(ow)

	var next_inter_idx := 0
	for spec in specs:
		var pts: PackedVector2Array
		var edge_ids: PackedInt32Array
		var node_ids: PackedInt32Array
		var is_oneway := false
		var total_m := 0.0

		if spec.has("prebuilt_nodes"):
			node_ids = spec.prebuilt_nodes
			edge_ids = spec.prebuilt_edges
			is_oneway = true
			pts = PackedVector2Array()
			for ni in node_ids:
				pts.append(router.get_node_xz(ni))
			for ei in edge_ids:
				total_m += router._edges_len[ei]
		else:
			var res: Dictionary = router.compute_route(spec.from, spec.to, {
				"mode": "car",
				"avoid_freeways": true,
				"destination_name": String(spec.id),
			})
			if not bool(res.get("ok", false)):
				push_warning("Skipping unroutable corridor: " + String(spec.id))
				continue
			pts = res.points
			edge_ids = res.edges
			node_ids = res.nodes
			total_m = float(res.total_m)
			var ow_count := 0
			for ei in edge_ids:
				var fl: int = router._edges_flags[ei]
				if (fl & 3) != 3:
					ow_count += 1
			is_oneway = (edge_ids.size() > 0 and ow_count == edge_ids.size())

		if pts.size() < 2 or total_m < 25.0:
			push_warning("Skipping short corridor: " + String(spec.id))
			continue

		# Build simplified lane-offset waypoints strictly from validated graph nodes.
		var offset_pts := _offset_polyline(pts, edge_ids, router, LANE_OFFSET_M if bool(spec.get("right_lane", true)) else 0.0)
		var wp_json: Array = []
		for p in offset_pts:
			wp_json.append([snappedf(p.x, 0.01), snappedf(p.y, 0.01)])

		# Detect real intersections (node degree >= 3) along the route, spaced >= 28m apart.
		var route_inters: Array = []
		var last_inter_pt := Vector2(1e9, 1e9)
		var turn_count := 0
		for i in range(1, node_ids.size() - 1):
			var ni: int = node_ids[i]
			var raw_p: Vector2 = pts[i]
			var deg: int = _undirected_car_degree(router, ni)
			var prev_d: Vector2 = (pts[i] - pts[i - 1]).normalized()
			var next_d: Vector2 = (pts[i + 1] - pts[i]).normalized()
			var angle_deg := rad_to_deg(acos(clampf(prev_d.dot(next_d), -1.0, 1.0)))
			if angle_deg >= 25.0:
				turn_count += 1
			if deg < 3 and angle_deg < 35.0:
				continue
			if raw_p.distance_to(last_inter_pt) < 28.0:
				continue
			# Reuse existing intersection if within 16m
			var found_id := ""
			for ex_id in inter_by_id.keys():
				var ex_xz: Array = inter_by_id[ex_id].xz
				if raw_p.distance_to(Vector2(float(ex_xz[0]), float(ex_xz[1]))) <= 16.0:
					found_id = ex_id
					break
			if found_id.is_empty():
				found_id = "int_%s_%d" % [String(spec.district).left(2), next_inter_idx]
				next_inter_idx += 1
				var street_a: String = router.get_street_name(edge_ids[i - 1])
				var street_b: String = router.get_street_name(edge_ids[i])
				var perp := Vector2(-prev_d.y, prev_d.x)
				var cw_center := raw_p - prev_d * 5.0
				var ctrl := "stop" if (deg >= 4 or angle_deg >= 35.0) else "yield"
				var inter_entry := {
					"id": found_id,
					"name": "%s / %s" % [street_a, street_b] if street_a != street_b else street_a,
					"node_id": str(ni),
					"xz": [snappedf(raw_p.x, 0.01), snappedf(raw_p.y, 0.01)],
					"control": ctrl,
					"stop_seconds": 1.15 if ctrl == "stop" else 0.75,
					"clearance_radius_m": 10.5 if deg >= 4 else 9.0,
					"stop_setback_m": 9.5,
					"crosswalk": {
						"center_xz": [snappedf(cw_center.x, 0.01), snappedf(cw_center.y, 0.01)],
						"a_xz": [snappedf(cw_center.x - perp.x * 4.2, 0.01), snappedf(cw_center.y - perp.y * 4.2, 0.01)],
						"b_xz": [snappedf(cw_center.x + perp.x * 4.2, 0.01), snappedf(cw_center.y + perp.y * 4.2, 0.01)],
					},
				}
				intersections.append(inter_entry)
				inter_by_id[found_id] = inter_entry
			if not route_inters.has(found_id):
				route_inters.append(found_id)
			last_inter_pt = raw_p

		routes.append({
			"id": String(spec.id),
			"district": String(spec.district),
			"direction": String(spec.direction),
			"one_way": is_oneway,
			"length_m": snappedf(total_m, 0.1),
			"turns": turn_count,
			"start_xz": wp_json[0],
			"end_xz": wp_json[wp_json.size() - 1],
			"waypoints_xz": wp_json,
			"vehicles": int(spec.vehicles),
			"initial_delays_s": spec.initial_delays_s,
			"intersections": route_inters,
		})
		print("ROUTE %-20s district=%-20s len=%6.1fm wps=%2d inters=%2d turns=%d one_way=%s" % [
			String(spec.id), String(spec.district), total_m, wp_json.size(), route_inters.size(), turn_count, str(is_oneway)
		])

	var out_cfg := {
		"schema": "rva-neighborhood-traffic/2",
		"corridor_id": "richmond_expanded_ch_sb_dt",
		"source": "assets/rva_gis/pilot/rva_gps_graph.json",
		"source_generation_hash": router.generation_hash,
		"source_scene_manifest_sha256": router.scene_manifest_sha256,
		"source_scene_generation": router.scene_generation,
		"center_xz": [-420.0, -320.0],
		"spawn_radius_m": 260.0,
		"despawn_radius_m": 320.0,
		"near_physics_radius_m": 95.0,
		"mid_kinematic_radius_m": 220.0,
		"spawn_min_player_dist_m": 14.0,
		"exit_clearance_m": 16.0,
		"target_speed_mps": 6.2,
		"turn_speed_mps": 3.8,
		"respawn_delay_s": 3.5,
		"gridlock_timeout_s": 9.0,
		"traffic_density": 1.0,
		"lane_offset_m": LANE_OFFSET_M,
		"models": base_cfg.get("models", ["sedan", "camry_2004", "prius_2004"]),
		"paint_palette": base_cfg.get("paint_palette", ["#3d5770", "#8c292e", "#4a634f", "#a8b0b8", "#c2b8a3", "#30363d", "#9e7a38", "#2e6166"]),
		"intersections": intersections,
		"routes": routes,
		"sidewalk_tracks": base_cfg.get("sidewalk_tracks", []),
	}

	var f := FileAccess.open(OUTPUT_PATH, FileAccess.WRITE)
	if f == null:
		push_error("Cannot write " + OUTPUT_PATH)
		quit(1)
		return
	f.store_string(JSON.stringify(out_cfg, "  "))
	f.close()
	print("WROTE %s routes=%d intersections=%d generation=%s hash=%s" % [OUTPUT_PATH, routes.size(), intersections.size(), router.scene_generation, router.generation_hash.left(16)])
	quit(0)


func _undirected_car_degree(router, node_idx: int) -> int:
	var seen := {}
	for entry in router._adj[node_idx]:
		var ei: int = entry[0]
		var fl: int = router._edges_flags[ei]
		if (fl & 16) != 0 or (fl & 3) == 0:
			continue
		var nb: int = entry[1]
		seen[nb] = true
	return seen.size()


func _offset_polyline(pts: PackedVector2Array, edge_ids: PackedInt32Array, router, lane_off: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.size() < 2:
		return pts
	for i in range(pts.size()):
		var d := Vector2.ZERO
		var use_offset := false
		if i > 0 and i - 1 < edge_ids.size():
			var fl_p: int = router._edges_flags[edge_ids[i - 1]]
			if (fl_p & 3) == 3:
				use_offset = true
			d += (pts[i] - pts[i - 1]).normalized()
		if i < pts.size() - 1 and i < edge_ids.size():
			var fl_n: int = router._edges_flags[edge_ids[i]]
			if (fl_n & 3) == 3:
				use_offset = true
			d += (pts[i + 1] - pts[i]).normalized()
		if d.length() < 0.001 or not use_offset or lane_off <= 0.0:
			out.append(pts[i])
		else:
			d = d.normalized()
			# Right-hand side of travel in Godot XZ (forward=(dx,dz), right=(-dz,dx) since UP=+Y and right=fwd x UP)
			var right := Vector2(-d.y, d.x)
			out.append(pts[i] + right * lane_off)
	return out


func _find_oneway_corridors(router) -> Array:
	var out: Array = []
	var targets := [
		["sb_cary_oneway", "shockoe_bottom", "East Cary Street", Vector2(-780.0, -350.0), Vector2(-280.0, 120.0)],
		["dt_slip_oneway", "downtown", "Shockoe Slip", Vector2(-1380.0, -450.0), Vector2(-780.0, 220.0)],
		["dt_canal_oneway", "downtown", "East Canal Street", Vector2(-2150.0, -1160.0), Vector2(-1170.0, -380.0)],
		["dt_9th_oneway", "downtown", "South 9th Street", Vector2(-1660.0, -790.0), Vector2(-1280.0, -360.0)],
	]
	for t in targets:
		var rid: String = t[0]
		var dist_name: String = t[1]
		var target_street: String = t[2]
		var bmin: Vector2 = t[3]
		var bmax: Vector2 = t[4]
		# Find all directed one-way edges matching this street inside bbox
		var best_nodes := PackedInt32Array()
		var best_edges := PackedInt32Array()
		var best_len := 0.0
		var next_map := {}
		for ei in range(router.edge_count):
			var fl: int = router._edges_flags[ei]
			if (fl & 16) != 0 or (fl & 3) == 0 or (fl & 3) == 3:
				continue
			if router.get_street_name(ei) != target_street:
				continue
			var u: int = router._edges_u[ei]
			var v: int = router._edges_v[ei]
			if (fl & 1) == 0:
				var tmp := u; u = v; v = tmp
			var pu: Vector2 = router.get_node_xz(u)
			if pu.x < bmin.x or pu.x > bmax.x or pu.y < bmin.y or pu.y > bmax.y:
				continue
			if not next_map.has(u):
				next_map[u] = []
			next_map[u].append([v, ei])
		# Trace longest simple chain from every start node
		for start_u in next_map.keys():
			var cur_nodes := PackedInt32Array([int(start_u)])
			var cur_edges := PackedInt32Array()
			var visited := {int(start_u): true}
			var cur_len := 0.0
			var cur := int(start_u)
			while next_map.has(cur):
				var options: Array = next_map[cur]
				var picked: Array = []
				for opt in options:
					if not visited.has(int(opt[0])):
						picked = opt
						break
				if picked.is_empty():
					break
				cur = int(picked[0])
				var ei: int = int(picked[1])
				visited[cur] = true
				cur_nodes.append(cur)
				cur_edges.append(ei)
				cur_len += router._edges_len[ei]
			if cur_len > best_len:
				best_len = cur_len
				best_nodes = cur_nodes
				best_edges = cur_edges
		if best_len >= 45.0:
			out.append({
				"id": rid,
				"district": dist_name,
				"direction": "one_way",
				"prebuilt_nodes": best_nodes,
				"prebuilt_edges": best_edges,
				"vehicles": 2,
				"initial_delays_s": [1.0, 14.0],
				"right_lane": false,
			})
	return out
