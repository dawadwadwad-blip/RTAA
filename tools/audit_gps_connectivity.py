#!/usr/bin/env python3
"""Audit the compact GPS routing graph for car connectivity and routing defects.

Classifies every node that is not in the main strongly connected car component:
one-way exit traps, one-way entry stubs, isolated components and foot-only
nodes. Every dead-end terminal is matched against the raw OSM road extract to
tell an intentional boundary stub (the cooked metro selection stops there)
from a real graph construction defect (an unmerged intersection, a direction
mismatch, a malformed edge).

Writes a deterministic machine-readable report grouped by street and location,
including verified findings for destination snapping and route availability
under single-edge and whole-street closures.

Usage:
    python tools/audit_gps_connectivity.py [--graph PATH] [--out PATH]
"""

from __future__ import annotations

import argparse
from collections import Counter, defaultdict, deque
import hashlib
import heapq
import json
import math
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from atomic_output import write_json
from build_gps_graph import _edge_way_id, _extract_scene_generation, _extract_scene_network, _load_raw_ways
from pilot_street_graph import permitted_directions

SCHEMA = "rva-gps-connectivity-audit/1"

DEFAULT_GRAPH = ROOT / "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json"
DEFAULT_SCENE = ROOT / "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn"
DEFAULT_RAW_ROADS = ROOT / "outputs/rva_gis_metro_expansion/rva_roads.geojson"
DEFAULT_METRO = ROOT / "data/metro_drive.json"
DEFAULT_OUT = ROOT / "reports/gps_connectivity_report.json"

CAR_FWD, CAR_BWD, FOOT_FWD, FOOT_BWD, FREEWAY = 1, 2, 4, 8, 16
MAX_SNAP_M = 120.0
NEARBY_ROAD_RADIUS_M = 6.0  # informational: another road passes this close to a dead end
INTERSECTION_REACH_M = 15.0  # a shared OSM node farther than this from every graph node is outside the built network
RAW_MATCH_TOLERANCE_M = 0.06

CLOSURE_PAIRS = [
    ("shockoe_station", "church_hill_wilma"),
    ("shockoe_station", "church_hill_n26"),
    ("shockoe_station", "church_hill_n28"),
    ("church_hill_n28", "downtown_broad"),
    ("downtown_broad", "shockoe_bottom"),
    ("shockoe_station", "broad_i95"),
    ("shockoe_station", "jefferson_park"),
    ("shockoe_station", "libby_hill"),
]

REASONS = {
    "foot_only_node": {
        "severity": "info",
        "title": "Foot-only nodes",
        "action": "No action. Pedestrian-only access; car routing excludes these nodes and foot routing uses them.",
    },
    "one_way_exit_trap": {
        "severity": "warning",
        "title": "One-way exit chains (drive in, cannot return)",
        "action": "Never snap a vehicle route start onto these nodes: they have no path back to the main network. "
                  "To make them re-enterable, extend the cooked metro selection to the OSM continuation named in "
                  "terminal.open_ways (road geometry change, outside the routing graph).",
    },
    "one_way_entry_stub": {
        "severity": "warning",
        "title": "One-way entry stubs (can reach the network, cannot be entered)",
        "action": "Keep destinations off these nodes: they are unreachable from the main network and a route can "
                  "only start there (spawn or teleport). To connect them, extend the cooked metro selection to the "
                  "OSM continuation named in terminal.open_ways (road geometry change, outside the routing graph).",
    },
    "isolated_component": {
        "severity": "defect",
        "title": "Isolated car components",
        "action": "Link the component to the main network at its nearest street or remove it from the cooked road network.",
    },
    "missing_way_connection": {
        "severity": "defect",
        "title": "OSM way passes a dead-end node but has no edge in the graph",
        "action": "Merge the OSM way into the graph node: the OSM way is part of the graph but is missing an edge at this intersection.",
    },
}

TERMINAL_REASONS = {
    "selection_boundary": "Cooked metro selection stops at this OSM node; unselected OSM car ways continue beyond it. "
                          "Intentional boundary of the current map selection.",
    "osm_dead_end": "The selected OSM way itself ends at this node (map boundary or real cul-de-sac).",
    "foot_only": "Node has no car edges; foot access only.",
    "missing_way_connection": "An OSM car way that is part of the graph passes this OSM node, but the graph node has no edge of that way.",
    "raw_context_unavailable": "Raw OSM road data was not supplied; terminal continuation could not be classified.",
}


def _sha256_file(path: Path) -> str:
    if not path.exists():
        return ""
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _car_adjacency(nodes: list, edges: list):
    count = len(nodes)
    out_car: list[list[tuple[int, int]]] = [[] for _ in range(count)]
    in_car: list[list[tuple[int, int]]] = [[] for _ in range(count)]
    incident = [False] * count
    for edge_idx, edge in enumerate(edges):
        u, v, _length, flags = edge[0], edge[1], edge[2], edge[3]
        if flags & CAR_FWD:
            out_car[u].append((v, edge_idx))
            in_car[v].append((u, edge_idx))
            incident[u] = True
            incident[v] = True
        if flags & CAR_BWD:
            out_car[v].append((u, edge_idx))
            in_car[u].append((v, edge_idx))
            incident[u] = True
            incident[v] = True
    return out_car, in_car, incident


def _reachable(adj: list, start: int) -> list[bool]:
    seen = [False] * len(adj)
    if start < 0:
        return seen
    seen[start] = True
    queue = deque([start])
    while queue:
        current = queue.popleft()
        for neighbor, _edge in adj[current]:
            if not seen[neighbor]:
                seen[neighbor] = True
                queue.append(neighbor)
    return seen


def _tarjan_scc(out_adj: list) -> tuple[list[int], list[int]]:
    count = len(out_adj)
    index = [-1] * count
    low = [0] * count
    on_stack = [False] * count
    stack: list[int] = []
    scc_of = [-1] * count
    sizes: list[int] = []
    next_index = 0
    for root in range(count):
        if index[root] != -1 or not out_adj[root]:
            continue
        work: list[tuple[int, int]] = [(root, 0)]
        index[root] = low[root] = next_index
        next_index += 1
        stack.append(root)
        on_stack[root] = True
        while work:
            node, pos = work[-1]
            if pos < len(out_adj[node]):
                work[-1] = (node, pos + 1)
                nxt = out_adj[node][pos][0]
                if index[nxt] == -1:
                    index[nxt] = low[nxt] = next_index
                    next_index += 1
                    stack.append(nxt)
                    on_stack[nxt] = True
                    work.append((nxt, 0))
                elif on_stack[nxt]:
                    low[node] = min(low[node], index[nxt])
            else:
                work.pop()
                if work:
                    low[work[-1][0]] = min(low[work[-1][0]], low[node])
                if low[node] == index[node]:
                    members = 0
                    while True:
                        popped = stack.pop()
                        on_stack[popped] = False
                        scc_of[popped] = len(sizes)
                        members += 1
                        if popped == node:
                            break
                    sizes.append(members)
    return scc_of, sizes


def _nearest_node_index(nodes: list, xz) -> int:
    return min(range(len(nodes)), key=lambda i: (nodes[i][0] - xz[0]) ** 2 + (nodes[i][1] - xz[1]) ** 2)


def _raw_ways_at_points(points: list[tuple[float, float]], raw_ways: dict[int, dict],
                        tolerance: float = RAW_MATCH_TOLERANCE_M) -> list[list[tuple[int, int | None]]]:
    """For each point, list the raw OSM (way_id, node_id) pairs whose geometry touches it."""
    hits: list[list[tuple[int, int | None]]] = [[] for _ in points]
    cell = tolerance
    buckets: dict[tuple[int, int], list[int]] = defaultdict(list)
    for point_idx, (x, z) in enumerate(points):
        buckets[(math.floor(x / cell), math.floor(z / cell))].append(point_idx)
    for way_id, props in raw_ways.items():
        node_ids = props.get("osm_node_ids") or []
        for pos, xy in enumerate(props.get("centerline_local_xz_m") or []):
            gx, gz = math.floor(xy[0] / cell), math.floor(xy[1] / cell)
            for dx in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    for point_idx in buckets.get((gx + dx, gz + dz), ()):
                        px, pz = points[point_idx]
                        if math.hypot(xy[0] - px, xy[1] - pz) <= tolerance:
                            hits[point_idx].append((way_id, node_ids[pos] if pos < len(node_ids) else None))
    return hits


def _terminal_context(point_xz, raw_ways, ways_in_graph, all_raw_ways_index, incident_ways) -> dict:
    if raw_ways is None or all_raw_ways_index is None:
        return {"reason": "raw_context_unavailable", "open_ways": [], "ways_here": [], "missing_graph_ways": []}
    ways_here = []
    for way_id, node_id in all_raw_ways_index:
        props = raw_ways.get(way_id)
        if props is None:
            continue
        tags = props.get("tags", {})
        fwd, bwd = permitted_directions(tags)
        car_ok = ("car" in fwd) or ("car" in bwd)
        ways_here.append({
            "way": int(way_id),
            "node": _as_int(node_id),
            "highway": tags.get("highway", ""),
            "name": tags.get("name") or tags.get("ref") or "",
            "oneway": tags.get("oneway"),
            "car": car_ok,
            "in_graph": int(way_id) in ways_in_graph,
        })
    # de-duplicate the same way listed with several node ids
    unique: dict[int, dict] = {}
    for row in ways_here:
        unique.setdefault(row["way"], row)
    ways_here = sorted(unique.values(), key=lambda row: row["way"])
    open_ways = [row for row in ways_here if row["car"] and not row["in_graph"]]
    graph_car_ways = [row for row in ways_here if row["car"] and row["in_graph"]]
    missing_graph_ways = [row for row in graph_car_ways if row["way"] not in incident_ways]
    if missing_graph_ways:
        reason = "missing_way_connection"
    elif open_ways:
        reason = "selection_boundary"
    elif graph_car_ways:
        reason = "osm_dead_end"
    else:
        reason = "foot_only"
    return {
        "reason": reason,
        "open_ways": open_ways,
        "missing_graph_ways": missing_graph_ways,
        "graph_car_ways": [row["way"] for row in graph_car_ways],
        "ways_here": ways_here,
    }


def _nearest_other_node_grid(grid, cell: float, nodes: list, node_index: int, excluded: set[int],
                             radius: float = 250.0):
    x, z = nodes[node_index]
    cx, cz = int(math.floor(x / cell)), int(math.floor(z / cell))
    reach = int(math.ceil(radius / cell))
    best = None
    best_dist = radius
    for gx in range(cx - reach, cx + reach + 1):
        for gz in range(cz - reach, cz + reach + 1):
            for other in grid.get((gx, gz), ()):
                if other in excluded:
                    continue
                ox, oz = nodes[other]
                dist = math.hypot(ox - x, oz - z)
                if dist < best_dist:
                    best_dist = dist
                    best = other
    return best, best_dist


def _build_node_grid(nodes: list, cell: float = 32.0):
    grid: dict[tuple[int, int], list[int]] = defaultdict(list)
    for idx, (x, z) in enumerate(nodes):
        grid[(int(math.floor(x / cell)), int(math.floor(z / cell)))].append(idx)
    return grid


def _nearest_landmark(destinations: list, x: float, z: float):
    best_name = ""
    best_dist = None
    for dest in destinations:
        xz = dest.get("xz", [0.0, 0.0])
        dist = math.hypot(xz[0] - x, xz[1] - z)
        if best_dist is None or dist < best_dist:
            best_dist = dist
            best_name = str(dest.get("name", dest.get("id", "")))
    return best_name, (round(best_dist, 1) if best_dist is not None else None)


# ---------------------------------------------------------------------------
# Checks that do not depend on the main-component split
# ---------------------------------------------------------------------------

def _integrity_checks(graph: dict) -> dict:
    nodes, edges, streets = graph["nodes"], graph["edges"], graph["streets"]
    count = len(nodes)
    malformed = 0
    flag_zero = 0
    freeway_foot = 0
    foot_only_edges = 0
    car_edges = 0
    pairs: Counter = Counter()
    same_way_pairs: Counter = Counter()
    for edge in edges:
        u, v, length, flags, street_idx = edge[0], edge[1], edge[2], edge[3], edge[4]
        if not (0 <= u < count and 0 <= v < count and 0 <= street_idx < len(streets)) or u == v or length <= 0:
            malformed += 1
            continue
        pairs[(min(u, v), max(u, v))] += 1
        same_way_pairs[(min(u, v), max(u, v), edge[5])] += 1
        if flags == 0:
            flag_zero += 1
        if (flags & FREEWAY) and (flags & (FOOT_FWD | FOOT_BWD)):
            freeway_foot += 1
        if flags & (CAR_FWD | CAR_BWD):
            car_edges += 1
        elif flags & (FOOT_FWD | FOOT_BWD):
            foot_only_edges += 1
    return {
        "node_count": count,
        "edge_count": len(edges),
        "street_count": len(streets),
        "malformed_edges": malformed,
        "flag_zero_edges": flag_zero,
        # Only two edges of the SAME OSM way on the same node pair are an accidental duplicate.
        "duplicate_node_pairs": sum(1 for value in same_way_pairs.values() if value > 1),
        # Parallel edges from different OSM ways are normal on divided streets and twin carriageways.
        "parallel_distinct_way_pairs": sum(1 for value in pairs.values() if value > 1),
        "freeway_with_foot_edges": freeway_foot,
        "car_edges": car_edges,
        "foot_only_edges": foot_only_edges,
    }


def _as_int(value) -> int | None:
    """Parse an OSM id. Synthetic helper ids (for example clip/6035734/13) return None."""
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _base_node_lookup(base_net: dict) -> dict[str, tuple[float, float]]:
    lookup: dict[str, tuple[float, float]] = {}
    for node in base_net.get("nodes", []):
        xz = node.get("xz")
        if isinstance(xz, (list, tuple)) and len(xz) >= 2:
            lookup[str(node.get("id"))] = (float(xz[0]), float(xz[1]))
    return lookup


def _clip_edge_raw_forward(edge: dict, props: dict, node_lookup: dict[str, tuple[float, float]]) -> bool | None:
    """Infer the raw OSM way direction of a base edge that touches synthetic clip nodes.

    The circle cook splits ways at clip/<way>/<n> helper nodes. They have no OSM node id,
    so the raw node order cannot classify the edge. Compare the edge vector with the
    nearest segment of the raw way centerline instead: the sign of the dot product says
    whether the edge runs along (True) or against (False) the raw way direction.
    """
    a = node_lookup.get(str(edge.get("a")))
    b = node_lookup.get(str(edge.get("b")))
    points = props.get("centerline_local_xz_m") or []
    if a is None or b is None or len(points) < 2:
        return None
    mx, mz = (a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5
    ex, ez = b[0] - a[0], b[1] - a[1]
    best_dist: float | None = None
    best_dot = 0.0
    for p1, p2 in zip(points, points[1:]):
        sx, sz = p2[0] - p1[0], p2[1] - p1[1]
        seg_len2 = sx * sx + sz * sz
        if seg_len2 <= 1e-12:
            continue
        t = max(0.0, min(1.0, ((mx - p1[0]) * sx + (mz - p1[1]) * sz) / seg_len2))
        qx, qz = p1[0] + sx * t, p1[1] + sz * t
        dist = (mx - qx) ** 2 + (mz - qz) ** 2
        dot = sx * ex + sz * ez
        if best_dist is None or dist < best_dist - 1e-9:
            best_dist = dist
            best_dot = dot
    if best_dist is None:
        return None
    if best_dot > 1e-6:
        return True
    if best_dot < -1e-6:
        return False
    return None


def _direction_checks(graph: dict, raw_ways: dict | None, base_net: dict | None,
                      metro: dict | None) -> dict:
    """Compare OSM one-way / access tags against the graph edge flags."""
    result = {"osm_available": raw_ways is not None, "metro_edge_flag_mismatches": 0,
              "metro_edge_flag_mismatch_sample": [], "base_network_permission_mismatches": 0,
              "base_network_permission_mismatch_sample": [], "base_network_unverified_edges": 0,
              "base_network_unverified_sample": [], "base_network_clip_edges_checked": 0}
    if raw_ways is None:
        return result
    metro_ids = {int(w["id"]) for w in (metro or {}).get("ways", [])}
    base_ids = {_edge_way_id(e) for e in (base_net or {}).get("edges", [])}
    flags_by_way: dict[int, set[int]] = defaultdict(set)
    for edge in graph["edges"]:
        flags_by_way[int(edge[5])].add(int(edge[3]))
    verified_ways = set()
    for edge in graph["edges"]:
        way_id = int(edge[5])
        if way_id in base_ids or way_id in verified_ways or way_id not in metro_ids:
            continue
        verified_ways.add(way_id)
        props = raw_ways.get(way_id)
        if props is None:
            continue
        tags = props.get("tags", {})
        fwd, bwd = permitted_directions(tags)
        expected = 0
        if "car" in fwd:
            expected |= CAR_FWD
        if "car" in bwd:
            expected |= CAR_BWD
        if "foot" in fwd:
            expected |= FOOT_FWD
        if "foot" in bwd:
            expected |= FOOT_BWD
        if tags.get("highway") in ("motorway", "motorway_link"):
            expected |= FREEWAY
            expected &= ~(FOOT_FWD | FOOT_BWD)
        actual_flags = flags_by_way[way_id]
        if actual_flags != {expected}:
            result["metro_edge_flag_mismatches"] += 1
            if len(result["metro_edge_flag_mismatch_sample"]) < 10:
                result["metro_edge_flag_mismatch_sample"].append({
                    "way": way_id, "name": tags.get("name") or "",
                    "expected_flags": expected, "graph_flags": sorted(actual_flags)})
    # Locked base network: its forward/backward booleans must agree with OSM tags.
    if base_net is not None:
        raw_node_order: dict[int, list[int]] = {}
        for way_id, props in raw_ways.items():
            raw_node_order[way_id] = [nid for nid in (_as_int(v) for v in (props.get("osm_node_ids") or [])) if nid is not None]
        base_node_xz = _base_node_lookup(base_net)
        for edge in base_net.get("edges", []):
            way_id = _edge_way_id(edge)
            props = raw_ways.get(way_id)
            if props is None:
                continue
            tags = props.get("tags", {})
            fwd, bwd = permitted_directions(tags)
            node_order = raw_node_order.get(way_id, [])
            a, b = _as_int(edge.get("a")), _as_int(edge.get("b"))
            raw_forward: bool | None = None
            if a is not None and b is not None:
                raw_forward = True
                # Match adjacent pairs: roundabout ways repeat the first node id at the end.
                if any(node_order[pos:pos + 2] == [b, a] for pos in range(len(node_order) - 1)) and not any(
                        node_order[pos:pos + 2] == [a, b] for pos in range(len(node_order) - 1)):
                    raw_forward = False
            else:
                # Synthetic clip node: decide the raw direction from the raw way geometry.
                raw_forward = _clip_edge_raw_forward(edge, props, base_node_xz)
                if raw_forward is not None:
                    result["base_network_clip_edges_checked"] += 1
            if raw_forward is None:
                # The edge cannot be compared with OSM tags. Report it instead of trusting it.
                result["base_network_unverified_edges"] += 1
                if len(result["base_network_unverified_sample"]) < 10:
                    result["base_network_unverified_sample"].append({
                        "edge": edge.get("id"), "way": way_id, "a": edge.get("a"), "b": edge.get("b")})
                continue
            # Both directions must agree: a base edge may not add a direction OSM forbids
            # (wrong-way routing) and may not drop a direction OSM allows.
            expected_car_fwd = "car" in (fwd if raw_forward else bwd)
            expected_car_bwd = "car" in (bwd if raw_forward else fwd)
            base_fwd = bool(edge.get("forward", False))
            base_bwd = bool(edge.get("backward", False))
            if base_fwd != expected_car_fwd or base_bwd != expected_car_bwd:
                result["base_network_permission_mismatches"] += 1
                if len(result["base_network_permission_mismatch_sample"]) < 10:
                    result["base_network_permission_mismatch_sample"].append({
                        "edge": edge.get("id"), "way": way_id, "name": edge.get("name", ""),
                        "oneway": tags.get("oneway"), "forward": edge.get("forward"), "backward": edge.get("backward"),
                        "expected_car_forward": expected_car_fwd, "expected_car_backward": expected_car_bwd,
                        "grants_forbidden_direction": (base_fwd and not expected_car_fwd) or (base_bwd and not expected_car_bwd),
                        "clip_nodes": a is None or b is None})
    return result


def _intersection_checks(graph: dict, raw_ways: dict | None, metro: dict | None, base_net: dict | None) -> dict:
    """Shared OSM nodes between selected ways must be single graph nodes."""
    result = {"osm_available": raw_ways is not None}
    if raw_ways is None:
        return result
    ways_in_graph = {int(edge[5]) for edge in graph["edges"]}
    selected = set(ways_in_graph)
    for way in (metro or {}).get("ways", []):
        selected.add(int(way["id"]))
    for edge in (base_net or {}).get("edges", []):
        selected.add(_edge_way_id(edge))
    node_ways: dict[int, set[int]] = defaultdict(set)
    node_xy: dict[int, tuple[float, float]] = {}
    for way_id in selected:
        props = raw_ways.get(way_id)
        if not props:
            continue
        for node_id, xy in zip(props.get("osm_node_ids") or [], props.get("centerline_local_xz_m") or []):
            node_key = _as_int(node_id)
            if node_key is None:
                # Synthetic clip ids are helper geometry; only real OSM node ids can be shared junctions.
                continue
            node_ways[node_key].add(way_id)
            node_xy[node_key] = (xy[0], xy[1])
    shared = {nid: ways for nid, ways in node_ways.items() if len(ways) >= 2}
    # graph node coordinates, quantized to 1 cm buckets (exact merge match) and 16 m buckets (proximity)
    buckets: dict[tuple[int, int], list[int]] = defaultdict(list)
    coarse: dict[tuple[int, int], list[int]] = defaultdict(list)
    for idx, (x, z) in enumerate(graph["nodes"]):
        buckets[(round(x * 100), round(z * 100))].append(idx)
        coarse[(int(math.floor(x / 16.0)), int(math.floor(z / 16.0)))].append(idx)
    node_edge_ways: dict[int, set[int]] = defaultdict(set)
    way_node_points: dict[int, list[tuple[float, float]]] = defaultdict(list)
    for edge in graph["edges"]:
        way_id = int(edge[5])
        node_edge_ways[edge[0]].add(way_id)
        node_edge_ways[edge[1]].add(way_id)
        way_node_points[way_id].append(tuple(graph["nodes"][edge[0]]))
        way_node_points[way_id].append(tuple(graph["nodes"][edge[1]]))
    unrepresented = []
    outside_graph = 0
    for node_id in sorted(shared):
        x, z = node_xy[node_id]
        candidates = []
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                candidates.extend(buckets.get((round(x * 100) + dx, round(z * 100) + dz), ()))
        represented = False
        for idx in candidates:
            gx, gz = graph["nodes"][idx]
            if math.hypot(gx - x, gz - z) <= RAW_MATCH_TOLERANCE_M and node_edge_ways[idx] & shared[node_id]:
                represented = True
                break
        if represented:
            continue
        if graph.get("source_mode") == "expanded_scene":
            # Expanded graphs copy the cooked scene's node ids verbatim; a shared raw node
            # missing from the graph was cut by the street cook, not split by the builder.
            outside_graph += 1
            continue
        # A shared OSM node clipped by the cooked road selection is outside the built network.
        # It is an unmerged intersection only when at least two of its ways reach the junction
        # in the graph (each has a graph node within reach), as happens when a cook left both
        # branches present but split across two nearby graph nodes.
        reaching = 0
        nearest_for_reaching = None
        for way_id in shared[node_id]:
            way_best = None
            for gx, gz in way_node_points.get(way_id, ()):
                dist = math.hypot(gx - x, gz - z)
                if way_best is None or dist < way_best:
                    way_best = dist
            if way_best is not None and way_best <= INTERSECTION_REACH_M:
                reaching += 1
                if nearest_for_reaching is None or way_best < nearest_for_reaching:
                    nearest_for_reaching = way_best
        if reaching < 2:
            outside_graph += 1
            continue
        nearest = nearest_for_reaching
        if nearest is None or nearest > INTERSECTION_REACH_M:
            outside_graph += 1
            continue
        unrepresented.append({"osm_node": node_id, "xz": [round(x, 2), round(z, 2)], "ways": sorted(shared[node_id]),
                              "nearest_graph_node_m": round(nearest, 2)})
    result.update({
        "shared_osm_nodes": len(shared),
        "represented_shared_osm_nodes": len(shared) - len(unrepresented) - outside_graph,
        "shared_osm_nodes_outside_built_network": outside_graph,
        "unrepresented_shared_osm_nodes": len(unrepresented),
        "unrepresented_sample": unrepresented[:10],
    })
    return result


# ---------------------------------------------------------------------------
# Main-component split, appendage components, terminals
# ---------------------------------------------------------------------------

def _missing_way_truncated_by_cook(node_xz, row, raw_ways, nodes, edges) -> bool:
    """True when an expanded-scene graph has no edge for the raw way at this junction.

    In an expanded scene the graph copies the cooked street package's edges. If the
    raw way's segments touching this node are absent from the graph, the cook stopped
    the way before the junction (selection boundary), it is not a builder merge error.
    """
    way_id = int(row.get("way", 0))
    way = raw_ways.get(way_id) if raw_ways else None
    if not way:
        return False
    node_ids = way.get("osm_node_ids") or []
    coords = way.get("centerline_local_xz_m") or []
    raw_node = row.get("node")
    indices = [i for i, nid in enumerate(node_ids) if raw_node is not None and nid == raw_node]
    if not indices:
        return False
    px, pz = node_xz
    indices.sort(key=lambda i: (coords[i][0] - px) ** 2 + (coords[i][1] - pz) ** 2)
    if (coords[indices[0]][0] - px) ** 2 + (coords[indices[0]][1] - pz) ** 2 > 4.0:
        return False
    i = indices[0]
    raw_segments = set()
    for a, b in ((i - 1, i), (i, i + 1)):
        if 0 <= a < len(coords) and 0 <= b < len(coords):
            p1 = (round(float(coords[a][0]), 2), round(float(coords[a][1]), 2))
            p2 = (round(float(coords[b][0]), 2), round(float(coords[b][1]), 2))
            raw_segments.add(tuple(sorted((p1, p2))))
    if not raw_segments:
        return False
    graph_segments = set()
    for edge in edges:
        if int(edge[5]) != way_id:
            continue
        p1 = (round(float(nodes[edge[0]][0]), 2), round(float(nodes[edge[0]][1]), 2))
        p2 = (round(float(nodes[edge[1]][0]), 2), round(float(nodes[edge[1]][1]), 2))
        graph_segments.add(tuple(sorted((p1, p2))))
    return not (raw_segments & graph_segments)


def _component_report(node_ids: list, index: int, nodes: list, edges: list, streets: list,
                      classes: list[str], out_car: list, in_car: list, core: set[int],
                      destinations: list, node_grid: dict, raw_ways, raw_hits, ways_in_graph: set[int],
                      source_mode: str = ""):
    member_set = set(node_ids)
    out_degree: Counter = Counter()
    in_degree: Counter = Counter()
    street_counts: Counter = Counter()
    edge_count = 0
    length_m = 0.0
    for u in node_ids:
        for v, edge_idx in out_car[u]:
            if v in member_set:
                out_degree[u] += 1
                in_degree[v] += 1
    seen_edges = set()
    for u in node_ids:
        for _v, edge_idx in out_car[u]:
            seen_edges.add(edge_idx)
        for _u, edge_idx in in_car[u]:
            seen_edges.add(edge_idx)
    for edge_idx in seen_edges:
        edge_count += 1
        length_m += float(edges[edge_idx][2])
        # Count every car edge that touches the component (internal and attachment edges),
        # so sink-only exit traps still get the street name of their incoming one-way edge.
        street_counts[streets[edges[edge_idx][4]]] += 1
    attach_from_core = sorted((u, v, edge_idx) for u in node_ids for v, edge_idx in out_car[u] if v in core)
    # Arcs core -> component are discovered by scanning core adjacency once per component is expensive;
    # build them from the reverse adjacency of the attachment nodes.
    attach_into_component = sorted((u, v, edge_idx) for v in node_ids for u, edge_idx in in_car[v] if u in core)
    ext_in_nodes = {v for _u, v, _ei in attach_into_component}
    ext_out_nodes = {u for u, _v, _ei in attach_from_core}

    terminal_rows = []
    if not any(classes[i] != "foot_only" for i in node_ids):
        for i in node_ids:
            terminal_rows.append((i, "foot_only", "foot_only"))
    else:
        for i in node_ids:
            if out_degree[i] == 0 and in_degree[i] == 0 and not in_car[i] and not out_car[i]:
                continue
            roles = []
            if in_degree[i] == 0 and i not in ext_in_nodes:
                roles.append("source")
            if out_degree[i] == 0 and i not in ext_out_nodes:
                roles.append("sink")
            for role in roles:
                terminal_rows.append((i, role, ""))

    incident_ways = {int(edges[ei][5]) for u in node_ids for _v, ei in list(out_car[u]) + list(in_car[u])}
    terminals = []
    for i, role, forced_reason in terminal_rows:
        nearest_idx, nearest_dist = _nearest_other_node_grid(node_grid, 32.0, nodes, i, member_set,
                                                             NEARBY_ROAD_RADIUS_M + 6.0)
        if forced_reason:
            reason = forced_reason
            context = {"open_ways": [], "ways_here": [], "missing_graph_ways": []}
        else:
            context = _terminal_context(nodes[i], raw_ways, ways_in_graph, raw_hits.get(i), incident_ways)
            reason = context["reason"]
            if reason == "missing_way_connection" and source_mode == "expanded_scene":
                missing = context.get("missing_graph_ways", [])
                if missing and all(_missing_way_truncated_by_cook(nodes[i], row, raw_ways, nodes, edges)
                                   for row in missing):
                    reason = "selection_boundary"
        row = {
            "node": i,
            "role": role,
            "class": classes[i],
            "xz": [round(nodes[i][0], 2), round(nodes[i][1], 2)],
            "reason": reason,
            "other_component_node_nearby": nearest_idx,
            "other_component_class_nearby": classes[nearest_idx] if nearest_idx is not None else "",
            "other_component_distance_m": round(nearest_dist, 2) if nearest_idx is not None else None,
            "open_ways": [{"way": w["way"], "name": w["name"], "highway": w["highway"], "oneway": w["oneway"]}
                          for w in context.get("open_ways", [])],
            "missing_graph_ways": [{"way": w["way"], "name": w["name"], "highway": w["highway"]}
                                   for w in context.get("missing_graph_ways", [])],
        }
        terminals.append(row)

    class_counts = Counter(classes[i] for i in node_ids)
    terminal_reason_counts = Counter(row["reason"] for row in terminals)
    if class_counts.get("foot_only", 0) == len(node_ids):
        reason = "foot_only_node"
    elif not attach_into_component and not attach_from_core:
        reason = "isolated_component"
    elif attach_into_component and not attach_from_core:
        # arcs from core reach this chain, but it has no arc back to core
        reason = "one_way_exit_trap"
    elif attach_from_core and not attach_into_component:
        # this chain feeds the core, but nothing in the core can enter it
        reason = "one_way_entry_stub"
    else:  # pragma: no cover - a node reachable both ways is core and never lands here
        reason = "isolated_component"
    has_defect = reason == "isolated_component" or "missing_way_connection" in terminal_reason_counts
    if "missing_way_connection" in terminal_reason_counts:
        action = REASONS["missing_way_connection"]["action"]
    else:
        action = REASONS[reason]["action"]

    xs = [nodes[i][0] for i in node_ids]
    zs = [nodes[i][1] for i in node_ids]
    cx, cz = sum(xs) / len(xs), sum(zs) / len(zs)
    landmark, landmark_dist = _nearest_landmark(destinations, cx, cz)
    streets_sorted = [name for name, _count in sorted(street_counts.items(), key=lambda kv: (-kv[1], kv[0]))]
    primary_street = streets_sorted[0] if streets_sorted else "Unnamed street"
    open_ways = sorted({(w["way"], w["name"]) for row in terminals for w in row["open_ways"]})
    return {
        "id": f"C{index + 1:03d}",
        "reason": reason,
        "severity": "defect" if has_defect else REASONS[reason]["severity"],
        "primary_street": primary_street,
        "streets": [{"name": name, "car_edges": count} for name, count in
                    sorted(street_counts.items(), key=lambda kv: (-kv[1], kv[0]))],
        "location": {
            "centroid_xz": [round(cx, 1), round(cz, 1)],
            "bbox_xz": [round(min(xs), 1), round(max(xs), 1), round(min(zs), 1), round(max(zs), 1)],
            "nearest_landmark": landmark,
            "nearest_landmark_distance_m": landmark_dist,
        },
        "node_count": len(node_ids),
        "class_counts": dict(sorted(class_counts.items())),
        "car_edge_count": edge_count,
        "length_m": round(length_m, 1),
        "attachment": {
            "arcs_from_core": len(attach_into_component),
            "arcs_to_core": len(attach_from_core),
            "points_xz": [list(point) for point in sorted(
                {(round(nodes[v][0], 1), round(nodes[v][1], 1)) for _u, v, _ei in attach_into_component} |
                {(round(nodes[u][0], 1), round(nodes[u][1], 1)) for u, _v, _ei in attach_from_core})],
        },
        "terminal_reasons": dict(sorted(terminal_reason_counts.items())),
        "terminals": terminals,
        "open_ways": [{"way": way, "name": name} for way, name in open_ways],
        "action": action,
    }


def analyse_components(graph: dict, spawn_xz) -> dict:
    nodes, edges, streets = graph["nodes"], graph["edges"], graph["streets"]
    destinations = graph.get("destinations", [])
    count = len(nodes)
    out_car, in_car, incident = _car_adjacency(nodes, edges)
    spawn_node = _nearest_node_index(nodes, spawn_xz)
    fwd = _reachable(out_car, spawn_node)
    bwd = _reachable(in_car, spawn_node)
    classes: list[str] = []
    for i in range(count):
        if not incident[i]:
            classes.append("foot_only")
        elif fwd[i] and bwd[i]:
            classes.append("core")
        elif bwd[i]:
            classes.append("entry_only")
        elif fwd[i]:
            classes.append("exit_only")
        else:
            classes.append("isolated")
    core = {i for i in range(count) if classes[i] == "core"}
    disconnected = [i for i in range(count) if classes[i] in ("entry_only", "exit_only", "isolated")]
    foot_only = [i for i in range(count) if classes[i] == "foot_only"]
    return {
        "out_car": out_car,
        "in_car": in_car,
        "incident": incident,
        "spawn_node": spawn_node,
        "classes": classes,
        "core": core,
        "disconnected": disconnected,
        "foot_only": foot_only,
    }


def _weak_components(non_core: list[int], out_car: list) -> list[list[int]]:
    non_core_set = set(non_core)
    adjacency: dict[int, list[int]] = {i: [] for i in non_core}
    for u in non_core:
        for v, _edge in out_car[u]:
            if v in non_core_set:
                adjacency[u].append(v)
                adjacency[v].append(u)
    seen: set[int] = set()
    components: list[list[int]] = []
    for start in non_core:
        if start in seen:
            continue
        seen.add(start)
        queue = deque([start])
        members = [start]
        while queue:
            current = queue.popleft()
            for nxt in adjacency[current]:
                if nxt not in seen:
                    seen.add(nxt)
                    queue.append(nxt)
                    members.append(nxt)
        components.append(sorted(members))
    return components


def analyse_connectivity(graph: dict, spawn_xz, raw_ways: dict | None = None) -> dict:
    nodes, edges, streets = graph["nodes"], graph["edges"], graph["streets"]
    destinations = graph.get("destinations", [])
    state = analyse_components(graph, spawn_xz)
    classes = state["classes"]
    out_car, in_car, core = state["out_car"], state["in_car"], state["core"]

    scc_of, scc_sizes = _tarjan_scc(out_car)
    main_scc = scc_of[state["spawn_node"]] if state["spawn_node"] >= 0 else -1
    non_main_multi = []
    for scc_index, size in enumerate(scc_sizes):
        if scc_index == main_scc or size < 2:
            continue
        members = [i for i in range(len(nodes)) if scc_of[i] == scc_index]
        non_main_multi.append({
            "size": size,
            "class": classes[members[0]],
            "streets": sorted({streets[edges[e][4]] for i in members for _v, e in list(out_car[i]) + list(in_car[i])}),
            "xz": [round(nodes[members[0]][0], 1), round(nodes[members[0]][1], 1)],
        })
    non_main_multi.sort(key=lambda row: (-row["size"], row["xz"]))

    comps = _weak_components(state["disconnected"], out_car)
    comps.sort(key=lambda members: (-len(members),
                                    round(sum(nodes[i][0] for i in members) / len(members), 1),
                                    round(sum(nodes[i][1] for i in members) / len(members), 1)))
    # Foot-only singletons are reported as their own components.
    for i in state["foot_only"]:
        comps.append([i])
    node_grid = _build_node_grid(nodes)
    ways_in_graph = {int(edge[5]) for edge in edges}
    raw_hits: dict[int, list] = {}
    if raw_ways is not None:
        points: list[tuple[float, float]] = []
        point_nodes: list[int] = []
        for members in comps:
            members_set = set(members)
            degree_out: Counter = Counter()
            degree_in: Counter = Counter()
            for u in members:
                for v, _edge in out_car[u]:
                    if v in members_set:
                        degree_out[u] += 1
                        degree_in[v] += 1
            for u in members:
                if classes[u] == "foot_only":
                    point_nodes.append(u)
                    points.append((nodes[u][0], nodes[u][1]))
                    continue
                if degree_in[u] == 0 and not any(classes[src] == "core" for src, _e in in_car[u]):
                    point_nodes.append(u)
                    points.append((nodes[u][0], nodes[u][1]))
                if degree_out[u] == 0 and not any(classes[dst] == "core" for dst, _e in out_car[u]):
                    point_nodes.append(u)
                    points.append((nodes[u][0], nodes[u][1]))
        hits = _raw_ways_at_points(points, raw_ways)
        for node_idx, hit in zip(point_nodes, hits):
            raw_hits.setdefault(node_idx, [])
            raw_hits[node_idx].extend(hit)

    source_mode = graph.get("source_mode", "")
    components = [
        _component_report(members, idx, nodes, edges, streets, classes, out_car, in_car, core,
                          destinations, node_grid, raw_ways, raw_hits, ways_in_graph, source_mode)
        for idx, members in enumerate(comps)
    ]
    return {
        "state": state,
        "scc_of": scc_of,
        "scc_sizes": scc_sizes,
        "main_scc": main_scc,
        "non_main_multi_sccs": non_main_multi,
        "components": components,
    }


# ---------------------------------------------------------------------------
# Snapping, routing and closures (mirrors the hardened GPSRouter semantics)
# ---------------------------------------------------------------------------

def _snap(nodes: list, out_car: list, in_car: list, xz, max_dist_m: float = MAX_SNAP_M,
          incoming: bool = False) -> tuple[int, float | None]:
    """Nearest node with a usable car arc: outgoing for a route start, incoming for a destination."""
    adj = in_car if incoming else out_car
    best = -1
    best_d2 = max_dist_m * max_dist_m
    for idx, (x, z) in enumerate(nodes):
        d2 = (x - xz[0]) ** 2 + (z - xz[1]) ** 2
        if d2 >= best_d2 or not adj[idx]:
            continue
        best_d2 = d2
        best = idx
    return best, (math.sqrt(best_d2) if best >= 0 else None)


def _astar(nodes: list, edges: list, streets: list, out_car: list, start: int, goal: int,
           closed_edges=frozenset(), closed_streets=frozenset()):
    if start < 0 or goal < 0:
        return None
    if start == goal:
        return []
    count = len(nodes)
    g_score = [math.inf] * count
    parent_node = [-1] * count
    parent_edge = [-1] * count
    done = bytearray(count)
    g_score[start] = 0.0
    gx, gz = nodes[goal]
    sx, sz = nodes[start]
    heap = [(math.hypot(sx - gx, sz - gz), start)]
    while heap:
        _f, u = heapq.heappop(heap)
        if done[u]:
            continue
        if u == goal:
            path = []
            cur = goal
            while cur != start:
                path.append(parent_edge[cur])
                cur = parent_node[cur]
            path.reverse()
            return path
        done[u] = 1
        gu = g_score[u]
        for v, edge_idx in out_car[u]:
            if done[v]:
                continue
            if edge_idx in closed_edges or streets[edges[edge_idx][4]] in closed_streets:
                continue
            tentative = gu + float(edges[edge_idx][2])
            if tentative < g_score[v]:
                g_score[v] = tentative
                parent_node[v] = u
                parent_edge[v] = edge_idx
                h = math.hypot(nodes[v][0] - gx, nodes[v][1] - gz)
                heapq.heappush(heap, (tentative + h, v))
    return None


def _route_length(edges: list, path: list[int]) -> float:
    return round(sum(float(edges[e][2]) for e in path), 1)


def _snapping_report(graph: dict, out_car: list, in_car: list, classes: list[str]) -> list[dict]:
    nodes = graph["nodes"]
    rows = []
    for dest in graph.get("destinations", []):
        xz = dest.get("xz", [0.0, 0.0])
        start_node, start_dist = _snap(nodes, out_car, in_car, xz, incoming=False)
        goal_node, goal_dist = _snap(nodes, out_car, in_car, xz, incoming=True)
        nearest_any = _nearest_node_index(nodes, xz)
        nearest_any_dist = math.hypot(nodes[nearest_any][0] - xz[0], nodes[nearest_any][1] - xz[1])
        rows.append({
            "id": dest.get("id", ""),
            "name": dest.get("name", ""),
            "xz": [round(float(xz[0]), 2), round(float(xz[1]), 2)],
            "start_snap": {"node": start_node, "distance_m": round(start_dist, 1) if start_dist is not None else None,
                           "class": classes[start_node] if start_node >= 0 else ""},
            "destination_snap": {"node": goal_node, "distance_m": round(goal_dist, 1) if goal_dist is not None else None,
                                 "class": classes[goal_node] if goal_node >= 0 else ""},
            "nearest_node_any_mode": {"node": nearest_any, "distance_m": round(nearest_any_dist, 1),
                                      "class": classes[nearest_any]},
            # Reachable as a destination (goal snap exists); startable means a route can also begin here.
            "car_accessible": goal_node >= 0,
            "car_startable": start_node >= 0,
            "snap_nodes_differ": start_node != goal_node,
        })
    return rows


def _closure_report(graph: dict, out_car: list, in_car: list, classes: list[str]) -> list[dict]:
    nodes, edges, streets = graph["nodes"], graph["edges"], graph["streets"]
    destinations = {d.get("id"): d for d in graph.get("destinations", [])}
    rows = []
    for from_id, to_id in CLOSURE_PAIRS:
        if from_id not in destinations or to_id not in destinations:
            continue
        from_xz = destinations[from_id]["xz"]
        to_xz = destinations[to_id]["xz"]
        start, _ = _snap(nodes, out_car, in_car, from_xz, incoming=False)
        goal, _ = _snap(nodes, out_car, in_car, to_xz, incoming=True)
        base = _astar(nodes, edges, streets, out_car, start, goal)
        row = {"from": from_id, "to": to_id, "ok": base is not None}
        if base is None:
            rows.append(row)
            continue
        row["length_m"] = _route_length(edges, base)
        row["edge_count"] = len(base)
        blocked_edges = []
        for edge_idx in base:
            if _astar(nodes, edges, streets, out_car, start, goal, closed_edges=frozenset({edge_idx})) is None:
                u, v = edges[edge_idx][0], edges[edge_idx][1]
                blocked_edges.append({
                    "edge": edge_idx, "street": streets[edges[edge_idx][4]], "way": int(edges[edge_idx][5]),
                    "xz": [round(nodes[u][0], 1), round(nodes[u][1], 1)],
                })
        route_streets = sorted({streets[edges[e][4]] for e in base})
        blocked_streets = [name for name in route_streets
                           if _astar(nodes, edges, streets, out_car, start, goal, closed_streets=frozenset({name})) is None]
        row["single_edge_closure"] = {
            "tested": len(base),
            "detour_available": len(base) - len(blocked_edges),
            "blocked": len(blocked_edges),
            "blocked_edges": blocked_edges,
            "critical_streets": sorted({entry["street"] for entry in blocked_edges}),
        }
        row["street_closure"] = {"tested": len(route_streets), "blocked_streets": blocked_streets}
        rows.append(row)
    return rows


# ---------------------------------------------------------------------------
# Report assembly
# ---------------------------------------------------------------------------

def audit_graph(graph: dict, spawn_xz, raw_ways: dict | None = None, base_net: dict | None = None,
                metro: dict | None = None, closure_analysis: bool = True,
                source_files: dict | None = None) -> dict:
    connectivity = analyse_connectivity(graph, spawn_xz, raw_ways)
    state = connectivity["state"]
    classes = state["classes"]
    nodes, edges, streets, destinations = graph["nodes"], graph["edges"], graph["streets"], graph.get("destinations", [])
    out_car, in_car = state["out_car"], state["in_car"]
    components = connectivity["components"]

    integrity = _integrity_checks(graph)
    directions = _direction_checks(graph, raw_ways, base_net, metro)
    intersections = _intersection_checks(graph, raw_ways, metro, base_net)

    class_totals = Counter(classes)
    disconnected_car_nodes = int(class_totals.get("entry_only", 0) + class_totals.get("exit_only", 0) + class_totals.get("isolated", 0))
    reasons_by_comp = Counter(comp["reason"] for comp in components)
    nodes_by_reason = Counter()
    for comp in components:
        nodes_by_reason[comp["reason"]] += comp["node_count"]
    terminal_totals = Counter()
    for comp in components:
        for row in comp["terminals"]:
            terminal_totals[row["reason"]] += 1

    snapping = _snapping_report(graph, out_car, in_car, classes)
    closures = _closure_report(graph, out_car, in_car, classes) if closure_analysis else []

    # Street index grouping
    street_groups: dict[str, dict] = {}
    for comp in components:
        for street_row in comp["streets"] or [{"name": comp["primary_street"], "car_edges": 0}]:
            name = street_row["name"]
            if name not in street_groups:
                street_groups[name] = {"components": [], "node_count": 0, "reasons": Counter()}
            group = street_groups[name]
            if comp["id"] not in group["components"]:
                group["components"].append(comp["id"])
                group["node_count"] += comp["node_count"]
                group["reasons"][comp["reason"]] += comp["node_count"]
    street_index = {
        name: {"components": group["components"], "node_count": group["node_count"],
               "reasons": dict(sorted(group["reasons"].items()))}
        for name, group in sorted(street_groups.items())
    }

    defects = []
    if integrity["malformed_edges"]:
        defects.append({"category": "malformed_edge", "count": integrity["malformed_edges"],
                        "action": "Rebuild the graph; edge indices, lengths or flags are invalid."})
    if integrity["flag_zero_edges"]:
        defects.append({"category": "no_access_flags", "count": integrity["flag_zero_edges"],
                        "action": "Drop zero-flag edges from the builder."})
    if integrity["freeway_with_foot_edges"]:
        defects.append({"category": "freeway_allows_foot", "count": integrity["freeway_with_foot_edges"],
                        "action": "Strip foot flags from freeway edges in the builder."})
    if integrity["duplicate_node_pairs"]:
        defects.append({"category": "duplicate_edge", "count": integrity["duplicate_node_pairs"],
                        "action": "Two edges of the same OSM way join the same two nodes; de-duplicate them in the builder."})
    if directions["metro_edge_flag_mismatches"]:
        defects.append({"category": "direction_mismatch", "count": directions["metro_edge_flag_mismatches"],
                        "action": "Regenerate the graph from OSM tags (metro edge flags disagree with permitted_directions)."})
    if directions["base_network_permission_mismatches"]:
        defects.append({"category": "base_direction_mismatch", "count": directions["base_network_permission_mismatches"],
                        "action": "Fix the locked base network forward/backward flags against OSM one-way tags; "
                                  "an edge that grants a direction OSM forbids allows wrong-way routing."})
    if directions["base_network_unverified_edges"]:
        defects.append({"category": "base_direction_unverified", "count": directions["base_network_unverified_edges"],
                        "action": "Rebuild the scene base network so every edge maps to the raw OSM way geometry; "
                                  "an edge whose direction cannot be checked against OSM tags is not trusted."})
    if intersections.get("unrepresented_shared_osm_nodes"):
        defects.append({"category": "unmerged_intersection", "count": intersections["unrepresented_shared_osm_nodes"],
                        "action": "Merge shared OSM intersection nodes in the builder."})
    for comp in components:
        if comp["reason"] == "isolated_component":
            defects.append({"category": "isolated_component", "component": comp["id"],
                            "street": comp["primary_street"], "location": comp["location"],
                            "xz": comp["location"]["centroid_xz"], "count": comp["node_count"],
                            "action": comp["action"]})
        for row in comp["terminals"]:
            if row["reason"] == "missing_way_connection":
                defects.append({"category": "missing_way_connection", "component": comp["id"],
                                "node": row["node"], "xz": row["xz"], "street": comp["primary_street"],
                                "missing_graph_ways": row["missing_graph_ways"],
                                "action": REASONS["missing_way_connection"]["action"]})
    for row in snapping:
        any_node = row["nearest_node_any_mode"]
        if row["destination_snap"]["node"] < 0 and any_node["distance_m"] <= MAX_SNAP_M:
            defects.append({"category": "destination_unusable_car_snap", "destination": row["id"],
                            "xz": row["xz"], "nearest_node": any_node,
                            "action": "A road node exists within snap range but has no usable car arc; check access flags "
                                      "or one-way direction at the destination anchor."})

    findings = []
    for index, defect in enumerate(defects, start=1):
        findings.append({"id": f"GPS-CONN-D{index:03d}", "severity": "defect", "code": defect["category"],
                         "detail": defect})
    for index, (reason, count) in enumerate(sorted(reasons_by_comp.items()), start=1):
        meta = REASONS[reason]
        findings.append({
            "id": f"GPS-CONN-F{index:03d}", "severity": meta["severity"], "code": reason,
            "component_count": count, "node_count": sum(c["node_count"] for c in components if c["reason"] == reason),
            "title": meta["title"], "action": meta["action"],
        })
    blocked_pairs = [row for row in closures if row.get("ok") and row["single_edge_closure"]["blocked"] > 0]
    info_index = len(reasons_by_comp)
    if blocked_pairs:
        info_index += 1
        findings.append({
            "id": f"GPS-CONN-F{info_index:03d}", "severity": "info", "code": "closure_critical_edges",
            "title": "Routes with single-edge closure failures",
            "pairs": [f"{row['from']}->{row['to']}" for row in blocked_pairs],
            "action": "These edges are single points of failure for the tested routes; a closure on one of them "
                      "leaves no detour. Expected on one-way segments; review only if a two-way detour should exist.",
        })
    if integrity["parallel_distinct_way_pairs"]:
        info_index += 1
        findings.append({
            "id": f"GPS-CONN-F{info_index:03d}", "severity": "info", "code": "parallel_distinct_way_edges",
            "count": integrity["parallel_distinct_way_pairs"],
            "title": "Parallel edges from different OSM ways",
            "action": "No action. Divided streets and twin carriageways can join the same two nodes with "
                      "different OSM way ids; direction and access flags are checked per way.",
        })

    return {
        "schema": SCHEMA,
        "deterministic": True,
        "inputs": source_files or {},
        "graph": {
            "schema": graph.get("schema", ""),
            "scene_manifest_sha256": graph.get("scene_manifest_sha256", ""),
            "source_mode": graph.get("source_mode", ""),
            "generation_hash": graph.get("generation_hash", ""),
            "node_count": len(nodes),
            "edge_count": len(edges),
            "street_count": len(streets),
            "destination_count": len(destinations),
        },
        "router_semantics": {
            "start_snap": "nearest node with a usable outgoing car arc",
            "destination_snap": "nearest node with a usable incoming car arc (hardened)",
            "max_snap_m": MAX_SNAP_M,
            "other_component_nearby_radius_m": NEARBY_ROAD_RADIUS_M,
        },
        "summary": {
            "spawn_node": state["spawn_node"],
            "core_strongly_connected_nodes": int(class_totals.get("core", 0)),
            "disconnected_car_nodes": disconnected_car_nodes,
            "node_classes": dict(sorted(class_totals.items())),
            "components_by_reason": dict(sorted(reasons_by_comp.items())),
            "component_nodes_by_reason": dict(sorted(nodes_by_reason.items())),
            "terminal_reasons": dict(sorted(terminal_totals.items())),
            "defect_count": len(defects),
            "finding_count": len(findings),
        },
        "checks": {
            "integrity": integrity,
            "direction_and_access": directions,
            "intersection_connectivity": intersections,
            "strongly_connected_components": {
                "total": len(connectivity["scc_sizes"]),
                "main_component_nodes": connectivity["scc_sizes"][connectivity["main_scc"]] if connectivity["main_scc"] >= 0 else 0,
                "singleton_components": sum(1 for size in connectivity["scc_sizes"] if size == 1),
                "non_main_components_with_multiple_nodes": connectivity["non_main_multi_sccs"],
            },
        },
        "snapping": snapping,
        "closure_resilience": closures,
        "findings": findings,
        "street_index": street_index,
        "components": components,
    }


def default_spawn_xz(scene_path: Path):
    base_net, manifest_sha = _extract_scene_network(scene_path)
    spawn = base_net.get("spawn_xz", [0.0, 0.0])
    return [float(spawn[0]), float(spawn[1])], base_net, manifest_sha


def build_report(graph_path: Path = DEFAULT_GRAPH, scene_path: Path = DEFAULT_SCENE,
                 raw_roads_path: Path = DEFAULT_RAW_ROADS, metro_path: Path = DEFAULT_METRO,
                 closure_analysis: bool = True) -> dict:
    if not graph_path.exists():
        raise FileNotFoundError("GPS graph is missing: " + str(graph_path))
    if not scene_path.exists():
        raise FileNotFoundError("Scene manifest source is missing: " + str(scene_path))
    graph = json.loads(graph_path.read_text(encoding="utf-8"))
    spawn_xz, base_net, manifest_sha = default_spawn_xz(scene_path)
    scene_generation = _extract_scene_generation(scene_path)
    raw_ways = None
    raw_note = "available"
    if raw_roads_path.exists():
        raw_ways = _load_raw_ways(raw_roads_path)
    else:
        raw_note = "unavailable: " + str(raw_roads_path)
    metro_status = "available" if metro_path.exists() else "unavailable: " + str(metro_path)
    if graph.get("source_mode") == "expanded_scene":
        # Expanded scenes carry the complete cooked street network; legacy metro
        # ways are intentionally not merged into this graph or audited against it.
        metro = {}
        metro_status = "skipped: expanded scene network is authoritative"
    else:
        metro = json.loads(metro_path.read_text(encoding="utf-8")) if metro_path.exists() else None
    sources = {
        "graph_sha256": _sha256_file(graph_path),
        "scene_manifest_sha256_from_file": manifest_sha,
        "scene_generation_from_file": scene_generation,
        "scene_file_sha256": _sha256_file(scene_path),
        "raw_roads_sha256": _sha256_file(raw_roads_path),
        "raw_roads_status": raw_note,
        "metro_drive_sha256": _sha256_file(metro_path),
        "metro_drive_status": metro_status,
    }
    report = audit_graph(graph, spawn_xz, raw_ways=raw_ways, base_net=base_net, metro=metro,
                         closure_analysis=closure_analysis, source_files=sources)
    manifest_ok = bool(manifest_sha) and manifest_sha == graph.get("scene_manifest_sha256", "")
    generation_ok = bool(scene_generation) and scene_generation == graph.get("scene_generation", "")
    report["graph"]["scene_manifest_matches_scene_file"] = manifest_ok
    report["graph"]["scene_generation_from_file"] = scene_generation
    report["graph"]["scene_generation_matches_scene_file"] = generation_ok
    if not (manifest_ok and generation_ok):
        # A graph that does not belong to this exact map generation must never pass the audit.
        problems = []
        if not manifest_ok:
            problems.append("scene_manifest_sha256 does not match metadata/source_manifest_sha256 in the scene file")
        if not generation_ok:
            problems.append("scene_generation does not match metadata/free_drive_generation in the scene file")
        detail = {
            "category": "stale_graph_generation",
            "problems": problems,
            "graph_scene_manifest_sha256": graph.get("scene_manifest_sha256", ""),
            "graph_scene_generation": graph.get("scene_generation", ""),
            "scene_manifest_sha256": manifest_sha,
            "scene_generation": scene_generation,
            "action": "Regenerate the GPS graph from the current scene with tools/build_gps_graph.py; "
                      "the checked graph belongs to an older or unknown map generation.",
        }
        defect_count = int(report["summary"]["defect_count"])
        finding = {"id": f"GPS-CONN-D{defect_count + 1:03d}", "severity": "defect", "code": "stale_graph_generation",
                   "detail": detail}
        report["findings"].insert(defect_count, finding)
        report["summary"]["defect_count"] = defect_count + 1
        report["summary"]["finding_count"] = int(report["summary"]["finding_count"]) + 1
    return report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--graph", type=Path, default=DEFAULT_GRAPH)
    parser.add_argument("--scene", type=Path, default=DEFAULT_SCENE)
    parser.add_argument("--raw-roads", type=Path, default=DEFAULT_RAW_ROADS)
    parser.add_argument("--metro", type=Path, default=DEFAULT_METRO)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--no-closures", action="store_true", help="Skip the single-edge and street closure analysis")
    parser.add_argument("--fail-on-defects", action="store_true", help="Exit 1 when any defect-severity finding exists")
    args = parser.parse_args()
    try:
        report = build_report(args.graph, args.scene, args.raw_roads, args.metro, closure_analysis=not args.no_closures)
    except (FileNotFoundError, ValueError) as error:
        print("GPS_CONNECTIVITY_AUDIT_ERROR " + str(error), file=sys.stderr)
        return 2
    write_json(args.out, report)
    summary = report["summary"]
    print("GPS_CONNECTIVITY_AUDIT nodes=%d edges=%d disconnected_car_nodes=%d core=%d components=%d defects=%d report=%s" % (
        report["graph"]["node_count"], report["graph"]["edge_count"], summary["disconnected_car_nodes"],
        summary["core_strongly_connected_nodes"], len(report["components"]), summary["defect_count"], args.out))
    print("  classes: " + ", ".join(f"{key}={value}" for key, value in summary["node_classes"].items()))
    print("  component reasons: " + ", ".join(f"{key}={value}" for key, value in summary["components_by_reason"].items()))
    if args.fail_on_defects and summary["defect_count"] > 0:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
