"""Build a compact indexed GPS routing graph from FreeDrive.network, metro_drive.json, and OSM tags.

Avoids loading the 15+ MB raw GIS geojson at runtime by pre-indexing nodes,
directed car/foot permissions, freeway flags, and street names into a compact
integer-indexed graph under godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json.

The scene must carry explicit metadata: source_manifest_sha256 and
free_drive_generation (written by tools/assemble_free_drive.gd). Both are copied
into the graph, so GPSRouter.verify_generation() rejects a graph built for a
different map generation even when the base GIS manifest is unchanged.

The generation_hash fingerprints every input that can change routing: scene
manifest, scene generation, metro_drive.json, FreeDrive.network, and the OSM
direction / access tags of every way that contributes an edge. A stale graph
therefore fails verification even when only OSM permissions changed.

Usage:
    python tools/build_gps_graph.py [--scene PATH] [--metro PATH] [--raw-roads PATH] [--out PATH]
"""

import argparse
from collections import deque
import hashlib
import json
import math
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from atomic_output import write_json
from pilot_street_graph import permitted_directions

SCENE_PATH = ROOT / "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn"
METRO_PATH = ROOT / "data/metro_drive.json"
RAW_ROADS_PATH = ROOT / "outputs/rva_gis_metro_expansion/rva_roads.geojson"
OUT_PATH = ROOT / "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json"

FLAG_CAR_FWD = 1
FLAG_CAR_BWD = 2
FLAG_FOOT_FWD = 4
FLAG_FOOT_BWD = 8
FLAG_FREEWAY = 16

FREEWAY_HIGHWAYS = ("motorway", "motorway_link")


def _extract_scene_network(scene_path: Path) -> tuple[dict, str]:
    txt = scene_path.read_text(encoding="utf-8")
    sha_marker = 'metadata/source_manifest_sha256 = "'
    sha_start = txt.find(sha_marker)
    manifest_sha = ""
    if sha_start >= 0:
        sha_start += len(sha_marker)
        sha_end = txt.find('"', sha_start)
        if sha_end > sha_start:
            manifest_sha = txt[sha_start:sha_end]
    start = txt.find("network = {")
    if start < 0:
        raise ValueError("Could not find network = { in " + str(scene_path))
    end = txt.find("\n[node ", start)
    if end < 0:
        end = len(txt)
    return json.loads(txt[start + len("network = "):end].strip()), manifest_sha


def _extract_scene_generation(scene_path: Path) -> str:
    """Return the explicit map generation id embedded in the scene metadata."""
    txt = scene_path.read_text(encoding="utf-8")
    match = re.search(r'metadata/free_drive_generation = "([^"]+)"', txt)
    if match:
        return match.group(1)
    fallback = re.search(r'(free_drive_[0-9a-f]{16})/', txt)
    return fallback.group(1) if fallback else ""


def _is_expanded_scene(scene_path: Path) -> bool:
    """An expanded cooked scene already carries its complete street network."""
    return "metadata/neighborhood_extension = " in scene_path.read_text(encoding="utf-8")


def _edge_way_id(edge: dict) -> int:
    """Return the OSM way id of a cooked base-network edge.

    The circle cook can write a different value into the edge's ``way`` field than the
    way encoded in its ``osm/way/<id>/<index>`` id (306 edges on the circle map). The id
    way matches the raw OSM node order and the edge one-way flags, so prefer it and use
    ``way`` only when the id has no OSM way form.
    """
    parts = str(edge.get("id", "")).split("/")
    if len(parts) == 4 and parts[0] == "osm" and parts[1] == "way" and parts[2].isdigit():
        return int(parts[2])
    return int(float(edge.get("way", 0)))


def _load_raw_ways(path: Path = RAW_ROADS_PATH) -> dict[int, dict]:
    """Load OSM way metadata. The raw road file is required: without it one-way
    and access tags cannot be evaluated and every metro way would silently
    degrade to two-way car access."""
    if not path.exists():
        raise FileNotFoundError(
            "Raw OSM road data is required to build the GPS graph (one-way and access rules): " + str(path))
    raw_geojson = json.loads(path.read_text(encoding="utf-8"))
    raw_ways: dict[int, dict] = {}
    for feat in raw_geojson.get("features", []):
        props = feat.get("properties", {})
        if "osm_id" not in props:
            continue
        try:
            way_id = int(props["osm_id"])
        except (TypeError, ValueError):
            # Clipped helper features can carry synthetic ids such as "clip/...";
            # they are not OSM ways and never match a graph way id.
            continue
        raw_ways[way_id] = props
    return raw_ways


def _quant_key(x: float, z: float) -> tuple[int, int]:
    return (round(x * 10.0), round(z * 10.0))


def _osm_flags(tags: dict) -> int:
    fwd_modes, bwd_modes = permitted_directions(tags)
    flags = 0
    if "car" in fwd_modes:
        flags |= FLAG_CAR_FWD
    if "car" in bwd_modes:
        flags |= FLAG_CAR_BWD
    if "foot" in fwd_modes:
        flags |= FLAG_FOOT_FWD
    if "foot" in bwd_modes:
        flags |= FLAG_FOOT_BWD
    if tags.get("highway") in FREEWAY_HIGHWAYS:
        flags |= FLAG_FREEWAY
        flags &= ~(FLAG_FOOT_FWD | FLAG_FOOT_BWD)
    return flags


def _raw_permission_signature(way_ids: list[int], raw_ways: dict[int, dict]) -> dict[str, int]:
    """Routing-relevant OSM permissions per way, used in generation_hash."""
    signature: dict[str, int] = {}
    for way_id in sorted(set(way_ids)):
        raw_props = raw_ways.get(way_id)
        if raw_props:
            signature[str(way_id)] = _osm_flags(raw_props.get("tags", {}))
    return signature


def build_graph_from_sources(base_net: dict, manifest_sha: str, metro_bytes: bytes, metro: dict,
                             raw_ways: dict[int, dict], scene_generation: str = "",
                             source_mode: str = "base_plus_metro") -> dict:
    """Pure graph construction from already loaded sources (deterministic)."""
    if (not isinstance(base_net, dict) or not isinstance(base_net.get("nodes"), list)
            or not isinstance(base_net.get("edges"), list) or not base_net["nodes"] or not base_net["edges"]):
        raise ValueError("Scene base network is missing nodes or edges.")
    for edge in base_net["edges"]:
        # A missing direction flag must never silently become a two-way street.
        if not isinstance(edge.get("forward"), bool) or not isinstance(edge.get("backward"), bool):
            raise ValueError("Base network edge " + str(edge.get("id", "?"))
                             + " has no explicit boolean forward/backward flag; one-way rules cannot be trusted.")
    nodes: list[list[float]] = []
    id_to_idx: dict[str, int] = {}
    pos_to_idx: dict[tuple[int, int], int] = {}
    street_to_idx: dict[str, int] = {}
    streets: list[str] = []

    def get_street_idx(name: str) -> int:
        clean = (name or "").strip() or "Unnamed street"
        idx = street_to_idx.get(clean)
        if idx is None:
            idx = len(streets)
            streets.append(clean)
            street_to_idx[clean] = idx
        return idx

    def add_node(x: float, z: float, node_id: str | None = None) -> int:
        if node_id is not None and node_id in id_to_idx:
            return id_to_idx[node_id]
        qk = _quant_key(x, z)
        if qk in pos_to_idx:
            idx = pos_to_idx[qk]
            if node_id is not None:
                id_to_idx[node_id] = idx
            return idx
        idx = len(nodes)
        nodes.append([round(x, 2), round(z, 2)])
        pos_to_idx[qk] = idx
        if node_id is not None:
            id_to_idx[node_id] = idx
        return idx

    edges: list[list] = []
    seen_pairs: set[tuple[int, int, int]] = set()

    # 1. Add all core FreeDrive.network nodes & edges first.
    for n in base_net["nodes"]:
        add_node(float(n["xz"][0]), float(n["xz"][1]), str(n["id"]))

    for e in base_net["edges"]:
        u = id_to_idx[str(e["a"])]
        v = id_to_idx[str(e["b"])]
        if u == v:
            continue
        way_id = _edge_way_id(e)
        raw_props = raw_ways.get(way_id)
        flags = 0
        if e.get("forward", True):
            flags |= FLAG_CAR_FWD | FLAG_FOOT_FWD
        if e.get("backward", True):
            flags |= FLAG_CAR_BWD | FLAG_FOOT_BWD
        if raw_props:
            tags = raw_props.get("tags", {})
            if tags.get("highway") in FREEWAY_HIGHWAYS:
                flags |= FLAG_FREEWAY
                flags &= ~(FLAG_FOOT_FWD | FLAG_FOOT_BWD)
        length = math.hypot(nodes[v][0] - nodes[u][0], nodes[v][1] - nodes[u][1])
        if length < 0.05:
            continue
        s_idx = get_street_idx(e.get("name", ""))
        pair_key = (min(u, v), max(u, v), way_id)
        seen_pairs.add(pair_key)
        edges.append([u, v, round(length, 2), flags, s_idx, way_id])

    # 2. Add expanded metro_drive.json ways, preserving OSM one-way & vehicle tags.
    for w in metro.get("ways", []):
        way_id = int(w["id"])
        hw = str(w.get("hw", "residential"))
        is_freeway = bool(w.get("freeway", False)) or hw in FREEWAY_HIGHWAYS
        raw_props = raw_ways.get(way_id)
        if raw_props is None:
            raise ValueError(
                f"Metro way {way_id} has no OSM metadata; one-way and access rules cannot be evaluated. "
                "Do not guess permissions: rebuild metro_drive.json from rva_roads.geojson.")
        tags = raw_props.get("tags", {})
        flags = _osm_flags(tags)
        if is_freeway:
            flags |= FLAG_FREEWAY
            flags &= ~(FLAG_FOOT_FWD | FLAG_FOOT_BWD)
        if flags == 0:
            continue

        name = str(w.get("name") or w.get("ref") or "")
        if not name and is_freeway:
            name = "I-95"
        s_idx = get_street_idx(name)
        pts = w.get("pts", [])
        if len(pts) < 2:
            continue
        prev_idx = add_node(float(pts[0][0]), float(pts[0][2]))
        for pt in pts[1:]:
            cur_idx = add_node(float(pt[0]), float(pt[2]))
            if cur_idx == prev_idx:
                continue
            length = math.hypot(nodes[cur_idx][0] - nodes[prev_idx][0], nodes[cur_idx][1] - nodes[prev_idx][1])
            if length < 0.05:
                continue
            pair_key = (min(prev_idx, cur_idx), max(prev_idx, cur_idx), way_id)
            if pair_key not in seen_pairs:
                seen_pairs.add(pair_key)
                edges.append([prev_idx, cur_idx, round(length, 2), flags, s_idx, way_id])
            prev_idx = cur_idx

    spawn_xz = base_net.get("spawn_xz", [-154.0, -169.0])

    # Prune isolated perimeter fragments unreachable from the main Richmond component
    adj_undir: list[list[int]] = [[] for _ in range(len(nodes))]
    for u, v, _, flags, _, _ in edges:
        if flags != 0:
            adj_undir[u].append(v)
            adj_undir[v].append(u)
    start_idx = min(range(len(nodes)), key=lambda i: (nodes[i][0] - float(spawn_xz[0])) ** 2 + (nodes[i][1] - float(spawn_xz[1])) ** 2)
    reachable_main: set[int] = {start_idx}
    q = deque([start_idx])
    while q:
        cur = q.popleft()
        for nxt in adj_undir[cur]:
            if nxt not in reachable_main:
                reachable_main.add(nxt)
                q.append(nxt)
    if len(reachable_main) < len(nodes):
        remap: dict[int, int] = {}
        new_nodes: list[list[float]] = []
        for old_i in sorted(reachable_main):
            remap[old_i] = len(new_nodes)
            new_nodes.append(nodes[old_i])
        new_edges: list[list] = []
        for u, v, l, f, s_idx, w_id in edges:
            if u in remap and v in remap:
                new_edges.append([remap[u], remap[v], l, f, s_idx, w_id])
        nodes = new_nodes
        edges = new_edges

    raw_permissions = _raw_permission_signature([e[5] for e in edges], raw_ways)
    gen_hasher = hashlib.sha256()
    gen_hasher.update(manifest_sha.encode("utf-8"))
    gen_hasher.update(scene_generation.encode("utf-8"))
    gen_hasher.update(source_mode.encode("utf-8"))
    gen_hasher.update(metro_bytes)
    gen_hasher.update(json.dumps(base_net, sort_keys=True, separators=(",", ":")).encode("utf-8"))
    gen_hasher.update(json.dumps(raw_permissions, sort_keys=True, separators=(",", ":")).encode("utf-8"))
    generation_hash = gen_hasher.hexdigest()

    destinations = [
        {"id": "shockoe_station", "name": "Main Street Station", "neighborhood": "Shockoe Bottom", "xz": [round(float(spawn_xz[0]), 2), round(float(spawn_xz[1]), 2)]},
        {"id": "shockoe_bottom", "name": "Shockoe Bottom · East Main", "neighborhood": "Shockoe Bottom", "xz": [-615.9, -230.6]},
        {"id": "franklin_office", "name": "Franklin Field Office", "neighborhood": "Shockoe Bottom", "xz": [-305.7, -138.1]},
        {"id": "church_hill_wilma", "name": "Church Hill · East Grace & 22nd", "neighborhood": "Church Hill", "xz": [-198.0, -206.0]},
        {"id": "church_hill_n26", "name": "Church Hill · North 26th St", "neighborhood": "Church Hill", "xz": [862.0, -623.65]},
        {"id": "church_hill_n28", "name": "Church Hill · North 28th St", "neighborhood": "Church Hill", "xz": [1292.94, -838.31]},
        {"id": "jefferson_park", "name": "Jefferson Park", "neighborhood": "Church Hill", "xz": [-82.71, -471.76]},
        {"id": "libby_hill", "name": "Libby Hill", "neighborhood": "Church Hill", "xz": [294.0, 391.0]},
        {"id": "downtown_broad", "name": "Downtown · East Broad St", "neighborhood": "Downtown", "xz": [-1054.0, -1058.0]},
        {"id": "broad_i95", "name": "Broad St · I-95 Interchange", "neighborhood": "Downtown", "xz": [-630.0, -708.0]},
        {"id": "james_river_ramp", "name": "James River · Boat Ramp", "neighborhood": "Riverfront", "xz": [-1000.0, -35.0]},
        {"id": "belle_isle_quarry", "name": "Belle Isle · Quarry Spring (Foot)", "neighborhood": "James River", "xz": [-3117.34, 253.17]},
    ]

    return {
        "schema": "rva-gps-graph/1",
        "scene_manifest_sha256": manifest_sha,
        "scene_generation": scene_generation,
        "source_mode": source_mode,
        "generation_hash": generation_hash,
        "streets": streets,
        "nodes": nodes,
        "edges": edges,
        "destinations": destinations,
    }


def build_graph(scene_path: Path = SCENE_PATH, raw_roads_path: Path = RAW_ROADS_PATH,
                metro_path: Path = METRO_PATH) -> dict:
    base_net, manifest_sha = _extract_scene_network(scene_path)
    scene_generation = _extract_scene_generation(scene_path)
    if not manifest_sha:
        raise ValueError("Scene has no metadata/source_manifest_sha256; the graph could not be verified: "
                         + str(scene_path))
    if not scene_generation:
        raise ValueError("Scene has no metadata/free_drive_generation; assemble the scene with "
                         "tools/assemble_free_drive.gd before building the GPS graph: " + str(scene_path))
    raw_ways = _load_raw_ways(raw_roads_path)
    if _is_expanded_scene(scene_path):
        # The expanded circle scene already contains its complete cooked street
        # network. Legacy metro_drive.json predates this geometry and would add
        # stale duplicate ways and disconnected near-intersections.
        return build_graph_from_sources(base_net, manifest_sha, b"", {}, raw_ways,
                                        scene_generation=scene_generation, source_mode="expanded_scene")
    if not metro_path.exists():
        raise FileNotFoundError("Metro drive data is missing: " + str(metro_path))
    metro_bytes = metro_path.read_bytes()
    metro = json.loads(metro_bytes.decode("utf-8"))
    return build_graph_from_sources(base_net, manifest_sha, metro_bytes, metro, raw_ways,
                                    scene_generation=scene_generation, source_mode="base_plus_metro")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--scene", type=Path, default=SCENE_PATH)
    parser.add_argument("--metro", type=Path, default=METRO_PATH)
    parser.add_argument("--raw-roads", type=Path, default=RAW_ROADS_PATH)
    parser.add_argument("--out", type=Path, default=OUT_PATH)
    args = parser.parse_args()
    try:
        graph = build_graph(args.scene, args.raw_roads, args.metro)
    except (FileNotFoundError, ValueError) as error:
        print("GPS_GRAPH_BUILD_ERROR " + str(error), file=sys.stderr)
        return 2
    write_json(args.out, graph)
    print(f"Wrote {args.out}: {len(graph['nodes'])} nodes, {len(graph['edges'])} edges, "
          f"{len(graph['streets'])} streets, mode={graph['source_mode']}, "
          f"generation={graph['scene_generation']}, "
          f"hash={graph['generation_hash'][:16]}, {args.out.stat().st_size} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
