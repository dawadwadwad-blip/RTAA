"""Build the input table for the runtime street-completion validator.

Reads the intended network rebuilt from the expanded snapshot, the cooked
package terrain/extension metadata, and the three neighbourhood polygons.
Writes compact Godot XZ geometry that the in-engine validator
(`godot/station_trial/tools/verify_street_completion.gd`) samples with real
physics raycasts and drives with the real player controller.
"""

import argparse
from collections import defaultdict
import heapq
import json
import math
from pathlib import Path
import sys

from shapely.geometry import Point

from street_completion_audit import ROOT, _load, intended_network, polygon_xz, _rect_union, _load as _read

SCHEMA = "rva-street-completion-validation-inputs/1"

# Named routes are given as (start OSM junction description, target OSM junction
# description). Junctions are rebuilt from the intended network by street pair.
ROUTE_SPECS = [
    {"name": "broad_east", "label": "East Broad Street: North 25th Street to North 31st Street",
     "start_pair": ["East Broad Street", "North 25th Street"], "end_pair": ["East Broad Street", "North 31st Street"]},
    {"name": "church_hill_north", "label": "North 25th Street / East Broad Street to Church Hill North (North 30th Street)",
     "start_pair": ["East Broad Street", "North 25th Street"], "start_point": None, "end_point": [1016.5, -172.5]},
    {"name": "shockoe_bottom", "label": "24th/25th Street corridor to deep Shockoe Bottom (Williamsburg Avenue)",
     "start_pair": ["East Broad Street", "North 25th Street"], "end_point": [899.8, 1596.3]},
    # Targeted routes across the repaired defects: the North 14th Street viaduct
    # cut and streets whose DEM steps were removed by localized grade smoothing.
    {"name": "repair_north14", "label": "North 14th Street through the repaired viaduct cut",
     "start_point": [-722.4931, -660.8749], "end_point": [-663.1132, -744.7656]},
    {"name": "repair_monteiro", "label": "Monteiro Street grade repair",
     "start_point": [-731.697, -2776.906], "end_point": [-695.448, -3090.033]},
    {"name": "repair_south_randolph", "label": "South Randolph Street grade repair",
     "start_point": [-3279.783, -1524.152], "end_point": [-3397.751, -1273.611]},
    {"name": "repair_south_4th", "label": "South 4th Street grade repair",
     "start_point": [-1902.624, -805.047], "end_point": [-1685.856, -1076.481]},
    {"name": "repair_idlewood", "label": "Idlewood Avenue grade repair",
     "start_point": [-5379.841, -2326.707], "end_point": [-5670.266, -2466.791]},
    {"name": "repair_juniper", "label": "Juniper Street grade repair",
     "start_point": [-563.081, -3717.205], "end_point": [-452.325, -3723.359]},
    {"name": "repair_sheppard", "label": "Sheppard Park Circle grade repair",
     "start_point": [-456.261, -3824.477], "end_point": [-452.325, -3723.359]},
]


# Network nodes and road centrelines are already stored in Godot XZ metres.
def _xz(point):
    return [round(float(point[0]), 3), round(float(point[1]), 3)]


def _graph(nodes_xz, edges, reverse=False):
    arcs = defaultdict(list)
    for edge in edges:
        a, b = edge["a"], edge["b"]
        dist = math.dist(nodes_xz[a], nodes_xz[b])
        if not reverse:
            if edge["forward"]:
                arcs[a].append((b, dist, edge))
            if edge["backward"]:
                arcs[b].append((a, dist, edge))
        else:
            if edge["backward"]:
                arcs[a].append((b, dist, edge))
            if edge["forward"]:
                arcs[b].append((a, dist, edge))
    return arcs


def _dijkstra(arcs, start):
    dist = {start: 0.0}
    prev = {}
    queue = [(0.0, start)]
    while queue:
        d, u = heapq.heappop(queue)
        if d > dist.get(u, 1e18):
            continue
        for v, weight, edge in arcs[u]:
            nd = d + weight
            if nd < dist.get(v, 1e18):
                dist[v] = nd
                prev[v] = (u, edge)
                heapq.heappush(queue, (nd, v))
    return dist, prev


def _path(prev, start, end):
    out = []
    u = end
    while u != start:
        p, edge = prev[u]
        out.append((edge, p, u))
        u = p
    return out[::-1]


def _densify(nodes_xz, path, spacing=16.0, lateral=0.0):
    points = []
    if not path:
        return points
    first_edge, a, _ = path[0]
    points.append(nodes_xz[a])
    for edge, a, b in path:
        pa, pb = nodes_xz[a], nodes_xz[b]
        dx, dz = pb[0] - pa[0], pb[1] - pa[1]
        length = math.hypot(dx, dz)
        if length < 1e-6:
            continue
        ux, uz = dx / length, dz / length
        nx, nz = -uz, ux
        steps = max(1, int(math.ceil(length / spacing)))
        for i in range(1, steps + 1):
            t = i / steps
            points.append([pa[0] + dx * t + nx * lateral, pa[1] + dz * t + nz * lateral])
    return [[round(x, 3), round(z, 3)] for x, z in points]


def _pair_junction(nodes_xz, edges, names):
    a = {e[k] for e in edges if e["name"] == names[0] for k in ("a", "b")}
    b = {e[k] for e in edges if e["name"] == names[1] for k in ("a", "b")}
    common = sorted(a & b)
    if not common:
        return None
    return min(common, key=lambda node: abs(nodes_xz[node][0]) + abs(nodes_xz[node][1]))


def _nearest(nodes_xz, point):
    return min(nodes_xz, key=lambda n: math.hypot(nodes_xz[n][0] - point[0], nodes_xz[n][1] - point[1]))


def build_routes(nodes_xz, edges):
    forward = _graph(nodes_xz, edges, reverse=False)
    backward = _graph(nodes_xz, edges, reverse=True)
    routes = {}
    for spec in ROUTE_SPECS:
        if spec.get("start_pair"):
            start = _pair_junction(nodes_xz, edges, spec["start_pair"])
        elif spec.get("start_point"):
            start = _nearest(nodes_xz, (spec["start_point"][0], spec["start_point"][1]))
        else:
            raise ValueError("route needs a start")
        if spec.get("end_pair"):
            end = _pair_junction(nodes_xz, edges, spec["end_pair"])
        else:
            end = _nearest(nodes_xz, (spec["end_point"][0], spec["end_point"][1]))
        if start is None or end is None:
            raise ValueError("junction not found for route " + spec["name"])
        dist, prev = _dijkstra(forward, start)
        if end not in dist:
            raise ValueError("no forward route for " + spec["name"])
        out_path = _path(prev, start, end)
        rdist, rprev = _dijkstra(backward, end)
        if start not in rdist:
            raise ValueError("no return route for " + spec["name"])
        back_path = _path(rprev, end, start)
        streets = defaultdict(float)
        for edge, a, b in out_path:
            streets[edge["name"]] += math.dist(nodes_xz[a], nodes_xz[b])
        routes[spec["name"]] = {
            "label": spec["label"],
            "start_node": start, "end_node": end,
            "start_xz": _xz(nodes_xz[start]), "end_xz": _xz(nodes_xz[end]),
            "length_out_m": round(dist[end], 1), "length_back_m": round(rdist[start], 1),
            "out": _densify(nodes_xz, out_path),
            "back": _densify(nodes_xz, back_path),
            "streets": {k: round(v, 1) for k, v in sorted(streets.items(), key=lambda kv: -kv[1])},
        }
    return routes


def _tile_rects(package):
    rects = []
    extension = package.get("neighborhood_extension", {})
    for tile in extension.get("tiles", []):
        rows = tile["heights"]
        span_x = (len(rows[0]) - 1) * tile["spacing"][0]
        span_z = (len(rows) - 1) * tile["spacing"][1]
        rects.append([tile["xz"][0], tile["xz"][1], tile["xz"][0] + span_x, tile["xz"][1] + span_z, "extension"])
    for tile in package.get("modeled_site_approach", {}).get("tiles", []):
        rows = tile["heights"]
        span_x = (len(rows[0]) - 1) * tile["spacing"][0]
        span_z = (len(rows) - 1) * tile["spacing"][1]
        rects.append([tile["xz"][0], tile["xz"][1], tile["xz"][0] + span_x, tile["xz"][1] + span_z, "modeled"])
    return rects


def _edge_samples(rect, spacing=24.0):
    x0, z0, x1, z1 = rect[:4]
    out = []
    for z in (z0, z1):
        n = int(max(1, round((x1 - x0) / spacing)))
        for i in range(n):
            t = (i + 0.5) / n
            out.append(((x0 + (x1 - x0) * t, z), (0.0, 1.0 if z == z0 else -1.0)))
    for x in (x0, x1):
        n = int(max(1, round((z1 - z0) / spacing)))
        for i in range(n):
            t = (i + 0.5) / n
            out.append(((x, z0 + (z1 - z0) * t), (1.0 if x == x0 else -1.0, 0.0)))
    return out


def seam_samples(package, existing_extent_xz):
    """Sample points on seams between new extension terrain tiles and their neighbours.

    Only tiles tagged "extension" belong to the repaired terrain grid. The
    pre-existing modeled-site tiles keep their own authored seams and are not
    part of this repair.
    """
    tiles = [rect for rect in _tile_rects(package) if rect[4] == "extension"]
    other_tiles = _tile_rects(package)
    samples = {}

    def add(point, normal):
        key = (round(point[0] * 2) / 2, round(point[1] * 2) / 2, normal[0], normal[1])
        samples[key] = {"p": [round(point[0], 2), round(point[1], 2)], "n": list(normal)}

    def inside_strict(rect, x, z, margin=0.01):
        return rect[0] + margin < x < rect[2] - margin and rect[1] + margin < z < rect[3] - margin

    def inside_or_on(rect, x, z, margin=0.05):
        return rect[0] - margin <= x <= rect[2] + margin and rect[1] - margin <= z <= rect[3] + margin

    for rect in tiles:
        for (point, normal) in _edge_samples(rect):
            # Seam against the pre-existing terrain rectangle (including its boundary).
            if inside_or_on(existing_extent_xz, point[0], point[1]):
                add(point, normal)
                continue
            # Seam between the extension tile and another tile.
            for other in other_tiles:
                if other is rect:
                    continue
                if other[4] == "extension":
                    if inside_strict(other, point[0], point[1]):
                        add(point, normal)
                        break
                elif inside_or_on(other, point[0], point[1]):
                    add(point, normal)
                    break
    return list(samples.values())


def terrain_samples(neighborhoods_xz, spacing=22.0):
    union = None
    for poly in neighborhoods_xz.values():
        union = poly if union is None else union.union(poly)
    minx, minz, maxx, maxz = union.bounds
    samples = []
    z = minz
    while z <= maxz:
        x = minx
        while x <= maxx:
            if union.contains(Point(x, z)):
                samples.append([round(x, 2), round(z, 2)])
            x += spacing
        z += spacing
    return samples


def junctions(nodes_xz, edges, terrain_rects):
    incident = defaultdict(list)
    for edge in edges:
        for key in ("a", "b"):
            incident[edge[key]].append(edge)
    rows = []
    for node, attached in sorted(incident.items()):
        names = sorted({e["name"] for e in attached})
        if len(attached) < 3 and len(names) < 2:
            continue
        p = nodes_xz[node]
        approaches = []
        for edge in attached:
            other = edge["b"] if edge["a"] == node else edge["a"]
            q = nodes_xz[other]
            dx, dz = q[0] - p[0], q[1] - p[1]
            length = math.hypot(dx, dz)
            if length < 3.0:
                continue
            approaches.append([round(p[0] + dx / length * 3.0, 2), round(p[1] + dz / length * 3.0, 2)])
        rows.append({"id": node, "xz": _xz(p), "names": names[:4], "approaches": approaches})
    return rows


def build(args):
    nodes, edges, coverage, manifest, config = intended_network(args.snapshot, args.config, args.neighborhoods)
    package = _load(args.package)
    neighborhoods_xz = polygon_xz(_load(args.neighborhoods), manifest)
    nodes_xz = {key: [value[0], value[1]] for key, value in nodes.items()}
    nodes_en = nodes_xz
    extension = package.get("neighborhood_extension")
    if extension:
        w, s, e, n = extension["extent_en"]
        existing = extension["existing_extent_en"]
        existing_xz = [existing[0], -existing[3], existing[2], -existing[1]]
    else:
        w, s, e, n = manifest["bounds_grid_m_en"] if "bounds_grid_m_en" in manifest else (0, 0, 0, 0)
        existing_xz = None
    tiles = _tile_rects(package)
    bridge_edges = set(coverage.get("bridge_edges", []))
    routes = build_routes(nodes_xz, edges)
    # On-foot sidewalk route: repaired East Broad Street sidewalk at North 31st.
    # The truck parks in the right (south) lane; the real door exit lands on the
    # left (north) side, so the walker first goes behind the truck, crosses the
    # street, steps on to the south sidewalk and then walks east along it.
    broad_edge = next((e for e in edges if e["name"] == "East Broad Street"), None)
    broad_width = float(broad_edge["width_m"]) if broad_edge is not None else 12.0
    sidewalk_centre = broad_width * 0.5 + 0.18 + 0.9
    broad = routes["broad_east"]
    forward_points = list(reversed(broad["back"]))
    road = []
    for x, z in forward_points:
        if 600.0 <= x <= 790.0 and 280.0 <= z <= 420.0:
            road.append([x, z])
    on_foot = {}
    if len(road) >= 3:
        x0, z0 = road[0]
        x1, z1 = road[1]
        dx, dz = x1 - x0, z1 - z0
        length = math.hypot(dx, dz)
        ux, uz = dx / length, dz / length
        rx, rz = -uz, ux  # right of travel: south side of eastbound Broad Street

        def at(along, side, base=None):
            bx, bz = (x0, z0) if base is None else base
            return [round(bx + ux * along + rx * side, 2), round(bz + uz * along + rz * side, 2)]

        lane_offset = 1.6
        started = at(0.0, lane_offset)
        walked = [
            at(-0.6, -2.6, started),   # step on to the north shoulder behind the truck
            at(-6.5, 0.6),              # cross the roadway behind the truck
            at(-6.5, sidewalk_centre),  # step over the south curb to the sidewalk
            at(-2.0, sidewalk_centre),
            at(3.0, sidewalk_centre),
            at(8.0, sidewalk_centre),
            at(13.0, sidewalk_centre),
            at(18.0, sidewalk_centre),
        ]
        on_foot = {
            "label": "East Broad Street south sidewalk east of North 30th Street",
            "start": started,
            "yaw": round(math.atan2(ux, uz), 4),
            "sidewalk_offset_m": round(sidewalk_centre, 2),
            "waypoints": walked,
            "road": road,
        }
    doc = {
        "schema": SCHEMA,
        "neighborhoods": {name: [[round(float(x), 3), round(float(z), 3)] for x, z in poly.exterior.coords]
                          for name, poly in neighborhoods_xz.items()},
        "edges": [{"id": e["id"], "name": e["name"], "width_m": round(float(e["width_m"]), 2),
                   "a": _xz(nodes_xz[e["a"]]), "b": _xz(nodes_xz[e["b"]]),
                   "forward": bool(e["forward"]), "backward": bool(e["backward"]),
                   "bridge": e["id"] in bridge_edges} for e in edges],
        "junctions": junctions(nodes_xz, edges, None),
        "terrain_rects": [r[:4] for r in tiles],
        "terrain_samples": terrain_samples(neighborhoods_xz),
        "seam_samples": seam_samples(package, existing_xz) if existing_xz else [],
        "existing_extent_xz": existing_xz,
        "routes": routes,
        "on_foot": on_foot,
        "excluded_public_ways": [],
    }
    return doc


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--snapshot", type=Path, default=ROOT / "outputs/rva_gis_neighborhoods")
    parser.add_argument("--config", type=Path, default=ROOT / "data/richmond_free_drive.json")
    parser.add_argument("--neighborhoods", type=Path, default=ROOT / "data/richmond_drive_neighborhoods.geojson")
    parser.add_argument("--package", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    doc = build(args)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(doc, separators=(",", ":")) + "\n", encoding="utf-8")
    print(json.dumps({
        "output": str(args.output),
        "edges": len(doc["edges"]), "junctions": len(doc["junctions"]),
        "terrain_rects": len(doc["terrain_rects"]), "terrain_samples": len(doc["terrain_samples"]),
        "seam_samples": len(doc["seam_samples"]),
        "routes": {k: [v["length_out_m"], v["length_back_m"]] for k, v in doc["routes"].items()},
        "on_foot": {"start": doc["on_foot"].get("start"), "sidewalk_offset_m": doc["on_foot"].get("sidewalk_offset_m"),
                    "waypoints": len(doc["on_foot"].get("waypoints", []))},
    }, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
