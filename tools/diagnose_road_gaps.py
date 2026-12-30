"""Diagnose disconnected road ends and excluded OSM features in the cooked network.

Usage: python tools/diagnose_road_gaps.py
Writes outputs/street-completion/network-gap-analysis.json and prints a summary.
"""
import argparse
import json
import math
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import prepare_richmond_free_drive as prep  # noqa: E402
from shapely.geometry import LineString, Point  # noqa: E402


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=ROOT / "outputs/street-completion/network-gap-analysis.json")
    args = parser.parse_args()
    folder = ROOT / "outputs/rva_gis"
    manifest = prep.read_json(folder / "rva_gis_manifest.json")
    surface = prep.read_surface(folder, manifest)
    config_path = ROOT / "data/richmond_free_drive.json"
    config = prep.read_json(config_path)
    legacy_path = ROOT / "outputs/rva_gis_east_main/east_main.json"
    preserved = prep.read_json(ROOT / "outputs/development/cache/streets.json")
    expanded_folder = ROOT / "outputs/rva_gis_neighborhoods"
    expanded_manifest_path = expanded_folder / "rva_gis_manifest.json"
    expanded_manifest = prep.read_json(expanded_manifest_path)
    expanded_surface = prep.read_surface(expanded_folder, expanded_manifest)
    existing_extent = preserved.get("modeled_site_approach", {}).get("extent_en", list(surface.bounds))
    surface = prep.expanded_neighborhood_scope(surface, expanded_surface, existing_extent)
    features = prep.read_json(prep.checked_file(expanded_folder, expanded_manifest, "rva_roads.geojson"))["features"]
    base_network = prep.plan_network(features, config)
    nodes, edges, corners, circuit, area_xz = base_network
    scope = prep.neighborhood_scope(config_path.with_name(config["neighborhoods"]), expanded_manifest, surface)
    nodes, edges, corners, circuit, coverage = prep.extend_network(features, config, base_network, scope)
    style = prep.read_json(legacy_path)
    legacy = prep.legacy_footprint(style)
    print("planned edges", len(edges), "nodes", len(nodes))
    cooked = prep.read_json(ROOT / "outputs/neighborhoods_extension/streets.json")
    cooked_ids = {e["id"] for e in cooked["network"]["edges"]}
    planned_ids = {e["id"] for e in edges}
    print("cooked vs planned diff:", len(cooked_ids - planned_ids), len(planned_ids - cooked_ids))

    # Index every raw feature segment by way.
    neighborhoods, terrain, snapshot = scope
    import shapely
    district = shapely.union_all(list(neighborhoods.values())).buffer(6.0)
    ways = {}
    for props, ids, points in prep.road_feature_rows(features):
        ways[props["osm_id"]] = (props, ids, points)

    skipped_reason = {row["id"]: row["reason"] for row in coverage["skipped"]}
    # Base edges are all present; classify each candidate edge.
    included = {}
    for edge in edges:
        included[edge["id"]] = edge

    def edge_reason(props, ids, points, index):
        tags = props["tags"]
        id_ = f"osm/way/{props['osm_id']}/{index}"
        line = LineString(points[index:index + 2])
        if id_ in included:
            return "included"
        if tags.get("highway") not in prep.PUBLIC_STREETS:
            return "highway_not_public:" + str(tags.get("highway"))
        if not prep.ground_road(tags):
            if tags.get("bridge", "no") not in {"no", "0", "false"}:
                return "bridge"
            if tags.get("tunnel", "no") not in {"no", "0", "false"}:
                return "tunnel"
            if tags.get("layer", "0") != "0":
                return "layer:" + str(tags.get("layer"))
            if tags.get("location") == "underground":
                return "underground"
            return "no_car_access:" + str(prep.permitted_directions(tags))
        if not district.intersects(line):
            return "outside_district"
        if id_ in skipped_reason:
            return "skipped:" + skipped_reason[id_]
        return "not_candidate"

    # Undirected degree of network nodes.
    degree = Counter()
    directions = defaultdict(set)
    for edge in edges:
        degree[edge["a"]] += 1
        degree[edge["b"]] += 1
        if edge["forward"]:
            directions[edge["a"]].add(edge["b"])
        if edge["backward"]:
            directions[edge["b"]].add(edge["a"])

    def euclid(a, b):
        return math.dist(a, b)

    # For each raw way: how many of its segments are in the network, and where the
    # first/last network node of the way sits relative to the way's own nodes.
    way_rows = []
    for wid, (props, ids, points) in sorted(ways.items()):
        tags = props["tags"]
        if tags.get("highway") is None:
            continue
        seg_reasons = Counter(edge_reason(props, ids, points, i) for i in range(len(ids) - 1))
        seg_in = seg_reasons.get("included", 0)
        if seg_in == 0 and not (tags.get("highway") in prep.PUBLIC_STREETS):
            continue
        way_rows.append({
            "way": wid, "name": tags.get("name"), "highway": tags.get("highway"),
            "bridge": tags.get("bridge"), "layer": tags.get("layer"), "tunnel": tags.get("tunnel"),
            "junction": tags.get("junction"), "oneway": tags.get("oneway"),
            "segments": len(ids) - 1, "included": seg_in,
            "reasons": dict(seg_reasons),
            "start_xz": [round(v, 1) for v in points[0]], "end_xz": [round(v, 1) for v in points[-1]],
            "length_m": round(sum(euclid(points[i], points[i + 1]) for i in range(len(points) - 1)), 1),
        })

    # Dead ends: network nodes with one undirected edge, or with no outgoing arc.
    dead = []
    for node, deg in sorted(degree.items()):
        if deg == 1:
            dead.append(node)
    dead_rows = []
    for node in dead:
        p = nodes[node]
        node_edges = [e for e in edges if node in (e["a"], e["b"])]
        # Find network continuation: any other network node within 25 m not on this edge.
        ends = {node_edges[0]["a"], node_edges[0]["b"]}
        near_net = sorted(((euclid(p, qp), q) for q, qp in nodes.items() if q not in ends), key=lambda x: x[0])[:1]
        # Find excluded raw segments ending near this node.
        candidates = []
        for wid, (props, ids, points) in ways.items():
            if props["tags"].get("highway") is None:
                continue
            for i in range(len(ids) - 1):
                d = min(euclid(p, points[i]), euclid(p, points[i + 1]))
                if d < 15.0:
                    r = edge_reason(props, ids, points, i)
                    if r != "included":
                        candidates.append((round(d, 1), wid, i, props["tags"].get("name"), props["tags"].get("highway"), r))
        candidates.sort()
        dead_rows.append({
            "node": node, "xz": [round(p[0], 2), round(p[1], 2)],
            "street": node_edges[0]["name"], "edge": node_edges[0]["id"],
            "excluded_near": [list(c) for c in candidates[:4]],
        })

    out = {
        "network": {"edges": len(edges), "nodes": len(nodes), "skipped": len(coverage["skipped"])},
        "dead_ends": len(dead_rows),
        "dead_end_rows": dead_rows,
        "ways": way_rows,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print("dead ends:", len(dead_rows))
    for row in dead_rows:
        print(row["xz"], row["street"], row["edge"], "| near excluded:", row["excluded_near"][:2])
    return out


if __name__ == "__main__":
    main()
