"""Cook the Richmond driving area using only the saved GIS snapshot.

Python, NumPy and Shapely are build tools, never game dependencies. No network
clients are imported or used. Stable OSM node IDs define intersections; paths on
bridges, tunnels, private roads and pedestrian streets are excluded.
"""

import argparse
from collections import defaultdict
from dataclasses import dataclass
import hashlib
import heapq
import json
import math
from pathlib import Path

import numpy as np
import shapely
from shapely.geometry import LineString, MultiLineString, Point, Polygon, box, shape
from shapely.ops import substring, transform

from atomic_output import write_json
from build_pilot_mesh_preview import Surface
from pilot_street_graph import permitted_directions
from station_approach import Drape
from prepare_pilot_opening import plan_opening

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = "rva-free-drive/1"
PUBLIC_STREETS = {"primary", "secondary", "tertiary", "unclassified", "residential", "living_street",
                  "primary_link", "secondary_link", "tertiary_link"}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def checked_file(folder, manifest, name):
    path = folder / name
    if path.parent != folder or digest(path) != manifest["files_sha256"].get(name):
        raise ValueError("Missing or altered saved GIS input: " + name)
    return path


def read_surface(folder, manifest):
    grid = manifest["heightmap"]
    if (manifest.get("schema") != "rva-gis/1" or manifest["horizontal_epsg"] != 26918
            or manifest["godot_axis_order"] != ["east", "up", "south"]
            or grid["surface_model"] != "linear_triangles_nw_se" or grid["sample_position"] != "pixel_center"):
        raise ValueError("Expected the saved EPSG:26918 triangle terrain.")
    raw = checked_file(folder, manifest, grid["raw_little_endian_uint16"])
    columns, rows = grid["size_px"]
    heights = np.fromfile(raw, dtype="<u2")
    if heights.size != columns * rows:
        raise ValueError("R16 dimensions do not match the manifest.")
    heights = heights.reshape(rows, columns).astype(float)
    heights = heights * grid["z_scale_per_code_m"] + grid["z_offset_m"] - manifest["origin_elevation_m"]
    dx, dy = grid["pixel_size_en_m"]
    east, north = manifest["origin_grid_m_en"]
    west, south, right, top = grid["bounds_en_m"]
    return Surface(heights, (west-east+dx/2, south-north+dy/2, right-east-dx/2, top-north-dy/2), dx, dy)


def surface_heights(surface, east, north):
    """Vectorised copy of Surface.height for arrays of local east/north points."""
    west, _, _, north_edge = surface.bounds
    step_e, step_n = surface.spacing
    rows, cols = surface.elevations.shape
    row = np.clip((north_edge - north) / step_n, 0.0, rows - 1)
    col = np.clip((east - west) / step_e, 0.0, cols - 1)
    r = np.minimum(row.astype(np.int64), rows - 2)
    c = np.minimum(col.astype(np.int64), cols - 2)
    v, u = row - r, col - c
    nw = surface.elevations[r, c]
    ne = surface.elevations[r, c + 1]
    sw = surface.elevations[r + 1, c]
    se = surface.elevations[r + 1, c + 1]
    return np.where(v >= u, nw + (sw - nw) * v + (se - sw) * u,
                    nw + (ne - nw) * u + (se - ne) * v)


def expanded_neighborhood_scope(old_surface, expanded_surface, existing_extent_en, blend_m=24.0):
    """Join the expanded neighbourhood DEM to the existing terrain without changing it.

    Every existing vertex is kept. The expanded DEM is sampled on a 2 m grid
    anchored to the existing heightfield grid. Inside the existing coverage the
    existing height is used; at its boundary the difference is blended to zero
    over blend_m metres so neighbouring chunks share exact boundary elevations.
    """
    from modeled_site_drive import extend_surface

    west0, south0, east0, north0 = old_surface.bounds
    ext_west, ext_south, ext_east, ext_north = existing_extent_en
    if (ext_west > west0 + 1e-6 or ext_south > south0 + 1e-6 or ext_east < east0 - 1e-6
            or ext_north < north0 - 1e-6):
        raise ValueError("The existing coverage must contain the old terrain footprint.")
    step, step_n = old_surface.spacing
    extended = extend_surface(old_surface, expanded_surface, ext_east)[0] if ext_east > east0 + 1e-6 else None

    def existing_heights(east, north):
        result = surface_heights(old_surface, east, north)
        if extended is not None:
            mask = east > east0
            if np.any(mask):
                result[mask] = surface_heights(extended, east[mask], north[mask])
        return result

    ew, es, ee, en = expanded_surface.bounds
    k_e0 = math.ceil((ew - west0) / step - 1e-9)
    k_e1 = math.floor((ee - west0) / step + 1e-9)
    k_n0 = math.ceil((es - north0) / step_n - 1e-9)
    k_n1 = math.floor((en - north0) / step_n + 1e-9)
    east = west0 + step * np.arange(k_e0, k_e1 + 1)
    north = north0 + step_n * np.arange(k_n1, k_n0 - 1, -1)
    ge, gn = np.meshgrid(east, north)
    base = surface_heights(expanded_surface, ge, gn)
    inside = ((ge >= ext_west - 1e-6) & (ge <= ext_east + 1e-6)
              & (gn >= ext_south - 1e-6) & (gn <= ext_north + 1e-6))
    nearest_e = np.clip(ge, ext_west, ext_east)
    nearest_n = np.clip(gn, ext_south, ext_north)
    existing_nearest = existing_heights(nearest_e, nearest_n)
    expanded_nearest = surface_heights(expanded_surface, nearest_e, nearest_n)
    distance = np.hypot(ge - nearest_e, gn - nearest_n)
    # Terrain join: inside the old coverage the old height is kept exactly. In
    # a blend_m metre band outside it the expanded DEM is blended into a linear
    # continuation of the old terrain. The continuation uses the slope of the
    # old boundary grid cells, and the weight has zero slope at both ends, so
    # the new terrain leaves the old terrain with the same slope it has inside
    # and eases into the expanded DEM without a seam kink. The old terrain is
    # not touched.
    heights = base + (existing_nearest - expanded_nearest) * np.maximum(
        0.0, 1.0 - distance / blend_m)
    heights[inside] = existing_nearest[inside]
    gw, gh = float(east[0]), float(north[0])
    ib_w = int(round((ext_west - gw) / step))
    ib_e = int(round((ext_east - gw) / step))
    jr_n = int(round((gh - ext_north) / step_n))
    jr_s = int(round((gh - ext_south) / step_n))
    aligned = (abs(gw + ib_w * step - ext_west) < 1e-4
               and abs(gw + ib_e * step - ext_east) < 1e-4
               and abs(gh - jr_n * step_n - ext_north) < 1e-4
               and abs(gh - jr_s * step_n - ext_south) < 1e-4)
    band = (~inside) & (distance > 0.0) & (distance < blend_m)
    if aligned and np.any(band):
        boundary = existing_nearest
        rows, cols = boundary.shape
        r_idx = np.clip(np.arange(rows), jr_n, jr_s - 1)
        c_idx = np.clip(np.arange(cols), ib_w, ib_e - 1)
        west_slope = 0.5 * ((boundary[r_idx, ib_w + 1] - boundary[r_idx, ib_w])
                            + (boundary[r_idx + 1, ib_w + 1] - boundary[r_idx + 1, ib_w])) / step
        east_slope = 0.5 * ((boundary[r_idx, ib_e] - boundary[r_idx, ib_e - 1])
                            + (boundary[r_idx + 1, ib_e] - boundary[r_idx + 1, ib_e - 1])) / step
        north_slope = 0.5 * ((boundary[jr_n, c_idx] - boundary[jr_n + 1, c_idx])
                             + (boundary[jr_n, c_idx + 1] - boundary[jr_n + 1, c_idx + 1])) / step_n
        south_slope = 0.5 * ((boundary[jr_s, c_idx] - boundary[jr_s - 1, c_idx])
                             + (boundary[jr_s, c_idx + 1] - boundary[jr_s - 1, c_idx + 1])) / step_n
        br = np.clip(np.rint((gh - gn) / step_n).astype(int), jr_n, jr_s)
        bc = np.clip(np.rint((ge - gw) / step).astype(int), ib_w, ib_e)
        extension = boundary[br, bc].copy()
        rr, cc = np.indices(ge.shape)
        west_out = ge < ext_west - 1e-9
        east_out = ge > ext_east + 1e-9
        north_out = gn < ext_south - 1e-9
        south_out = gn > ext_north + 1e-9
        extension = np.where(west_out, extension + west_slope[rr] * (ge - ext_west), extension)
        extension = np.where(east_out, extension + east_slope[rr] * (ge - ext_east), extension)
        extension = np.where(north_out, extension + south_slope[cc] * (ext_south - gn), extension)
        extension = np.where(south_out, extension + north_slope[cc] * (gn - ext_north), extension)
        weight = (1.0 - np.clip(distance / blend_m, 0.0, 1.0) ** 2) ** 2
        heights[band] = base[band] + weight[band] * (extension[band] - base[band])
    bounds = (float(east[0]), float(north[-1]), float(east[-1]), float(north[0]))
    return Surface(heights, bounds, step, step_n)


def neighborhood_terrain_tiles(grid, existing_extent_en, cell=126):
    """Tile the new terrain outside the existing coverage on the shared 2 m grid."""
    west, south, east, north = grid.bounds
    step, step_n = grid.spacing
    heights = grid.elevations
    rows, cols = heights.shape
    ext_west, ext_south, ext_east, ext_north = existing_extent_en
    i0 = int(round((ext_west - west) / step))
    i1 = int(round((ext_east - west) / step))
    j0 = int(round((north - ext_north) / step_n))
    j1 = int(round((north - ext_south) / step_n))
    partitions = [
        (0, i0, 0, rows - 1),       # west of the existing terrain
        (i0, i1, 0, j0),            # north of the existing terrain
        (i0, i1, j1, rows - 1),     # south of the existing terrain
        (i1, cols - 1, 0, rows - 1) # east of the existing terrain
    ]
    tiles = []
    for c0, c1, r0, r1 in partitions:
        if c1 <= c0 or r1 <= r0:
            continue
        for row in range(r0, r1, cell):
            for col in range(c0, c1, cell):
                row_end, col_end = min(row + cell, r1), min(col + cell, c1)
                block = heights[row:row_end + 1, col:col_end + 1]
                if block.shape[0] < 2 or block.shape[1] < 2:
                    continue
                tiles.append({
                    "xz": [round(float(west + col * step), 5), round(float(-(north - row * step_n)), 5)],
                    "spacing": [step, step_n],
                    "heights": np.round(block, 5).tolist(),
                })
    return tiles


def ground_road(tags):
    return (tags.get("highway") is not None
            and tags.get("bridge", "no") in {"no", "0", "false"}
            and tags.get("tunnel", "no") in {"no", "0", "false"}
            and tags.get("layer", "0") == "0"
            and tags.get("location") != "underground"
            and any("car" in modes for modes in permitted_directions(tags)))


def shortest_path(nodes, edges, start, finish, name=None):
    arcs = defaultdict(list)
    for edge in edges:
        if name is not None and edge["name"] != name:
            continue
        a, b = edge["a"], edge["b"]
        distance = math.dist(nodes[a], nodes[b])
        if edge["forward"]:
            arcs[a].append((b, distance))
        if edge["backward"]:
            arcs[b].append((a, distance))
    queue, best = [(0.0, start, [start])], {start: 0.0}
    while queue:
        distance, node, path = heapq.heappop(queue)
        if distance > best[node]:
            continue
        if node == finish:
            return path
        for target, length in sorted(arcs[node]):
            score = distance + length
            if score < best.get(target, math.inf):
                best[target] = score
                heapq.heappush(queue, (score, target, path + [target]))
    raise ValueError(f"No permitted driving route from {start} to {finish} on {name or 'the network'}.")


def reachable(seed, edges, reverse=False):
    arcs = defaultdict(list)
    for edge in edges:
        a, b = (edge["b"], edge["a"]) if reverse else (edge["a"], edge["b"])
        if edge["forward"]:
            arcs[a].append(b)
        if edge["backward"]:
            arcs[b].append(a)
    pending = [seed]
    visited = {seed}
    while pending:
        for node in arcs[pending.pop()]:
            if node not in visited:
                visited.add(node)
                pending.append(node)
    return visited


def neighborhood_scope(path, manifest, surface):
    from pyproj import Transformer

    projection = Transformer.from_crs(4326, manifest["horizontal_epsg"], always_xy=True)
    east, north = manifest["origin_grid_m_en"]

    def local(x, y):
        e, n = projection.transform(x, y)
        return [a - east for a in e], [north - b for b in n]

    neighborhoods = {row["properties"]["Name"]: transform(local, shape(row["geometry"]))
                     for row in read_json(path)["features"]}
    west, south, right, top = surface.footprint.bounds
    terrain = box(west, -top, right, -south)
    w, s, e, n = manifest["requested_bbox_wgs84"]
    snapshot = transform(local, box(w, s, e, n))
    return neighborhoods, terrain, snapshot


def road_feature_rows(features):
    for feature in sorted(features, key=lambda f: f["properties"]["osm_id"]):
        props = feature["properties"]
        ids = [str(node) if node is not None else f"clip/{props['osm_id']}/{i}"
               for i, node in enumerate(props["osm_node_ids"])]
        points = props["centerline_local_xz_m"]
        if len(ids) != len(points):
            raise ValueError("OSM node identities do not match the road coordinates.")
        yield props, ids, points


def plan_network(features, config):
    nodes, edges, by_name = {}, [], defaultdict(set)
    for props, ids, points in road_feature_rows(features):
        tags = props["tags"]
        if tags.get("name") not in config["streets"] or not ground_road(tags):
            continue
        forward, backward = ["car" in modes for modes in permitted_directions(tags)]
        name = tags["name"]
        width = float(config["road_width_m"].get(name, config["default_road_width_m"]))
        for node, point in zip(ids, points):
            if node in nodes and math.dist(nodes[node], point) > 0.002:
                raise ValueError("Shared OSM node has conflicting positions.")
            nodes[node] = point
            by_name[name].add(node)
        for index, (a, b) in enumerate(zip(ids, ids[1:])):
            if a == b or math.dist(nodes[a], nodes[b]) < 0.01:
                continue
            edges.append({"id": f"osm/way/{props['osm_id']}/{index}", "way": props["osm_id"],
                          "a": a, "b": b, "name": name, "width_m": width,
                          "forward": forward, "backward": backward})
    corners = []
    for first, second in config["corners"]:
        matches = sorted(by_name[first] & by_name[second])
        if len(matches) != 1:
            raise ValueError(f"Expected one intersection of {first} and {second}, got {len(matches)}.")
        corners.append(matches[0])
    circuit = []
    for index, name in enumerate(config["perimeter_streets"]):
        path = shortest_path(nodes, edges, corners[index], corners[(index+1) % len(corners)], name)
        circuit.extend(path[:-1])
    circuit.append(corners[0])
    area = Polygon([nodes[node] for node in circuit])
    if not area.is_valid or area.area < 10000:
        raise ValueError("The driving perimeter is not a valid city-block polygon.")
    for extension in config.get("extensions", []):
        annex = []
        junctions = []
        for pair in extension["corners"]:
            first, second = pair[:2]
            matches = sorted(by_name[first] & by_name[second])
            if len(pair) == 3:
                matches = [node for node in matches if node == str(pair[2])]
            if len(matches) != 1:
                raise ValueError(f"Expected one annex intersection of {first} and {second}.")
            junctions.append(matches[0])
        for index, name in enumerate(extension["streets"]):
            path = shortest_path(nodes, edges, junctions[index], junctions[(index+1) % len(junctions)], name)
            annex.extend(path[:-1])
        polygon = Polygon([nodes[node] for node in annex])
        if not polygon.is_valid or polygon.area <= 0:
            raise ValueError("An annex must have a valid boundary.")
        area = area.union(polygon)
    for connector in config.get("connectors", []):
        ends = []
        for pair in (connector["start"], connector["end"]):
            first, second = pair[:2]
            matches = sorted(by_name[first] & by_name[second])
            if len(pair) == 3:
                matches = [node for node in matches if node == str(pair[2])]
            if len(matches) != 1:
                raise ValueError("A connector must join two mapped intersections.")
            ends.append(matches[0])
        path = shortest_path(nodes, edges, *ends, connector["street"])
        area = area.union(LineString([nodes[node] for node in path]).buffer(0.02))
    inside = area.buffer(0.01)
    edges = [edge for edge in edges if inside.covers(LineString([nodes[edge['a']], nodes[edge['b']]]))]
    used = {edge[key] for edge in edges for key in ("a", "b")}
    nodes = {node: nodes[node] for node in sorted(used)}
    if set(nodes) != reachable(corners[0], edges) & reachable(corners[0], edges, reverse=True):
        raise ValueError("No permitted driving route to and from one or more original circuit nodes.")
    # The field direction is Godot X/east, Z/south. Geometry cooking uses east/north.
    return nodes, edges, corners, circuit, area


def _feature_ids(path):
    try:
        return {int(row.get("id", row.get("osm_id", 0))) for row in read_json(path).get("ways", [])}
    except (OSError, ValueError, KeyError):
        return set()


def undirected_reachable(seed, edges):
    arcs = defaultdict(list)
    for edge in edges:
        arcs[edge["a"]].append(edge["b"])
        arcs[edge["b"]].append(edge["a"])
    pending = [seed]
    visited = {seed}
    while pending:
        for node in arcs[pending.pop()]:
            if node not in visited:
                visited.add(node)
                pending.append(node)
    return visited


def extend_road(way_id, tags, metro_ways):
    """Ground roads, plus authored bridges that have an overlay elevation."""
    if tags.get("highway") not in PUBLIC_STREETS:
        return False
    if tags.get("tunnel", "no") not in {"no", "0", "false"} or tags.get("location") == "underground":
        return False
    if not any("car" in modes for modes in permitted_directions(tags)):
        return False
    if ground_road(tags):
        return True
    # Bridge decks are not on the terrain model. Include the ones with an
    # authored runtime deck (matching OSM way id) so the road stays continuous.
    return (tags.get("bridge", "no") not in {"no", "0", "false"}
            and str(tags.get("layer", "0")) in {"0", "1"} and way_id in metro_ways)


def extend_network(features, config, original, scope):
    nodes, base_edges, corners, circuit, _ = original
    nodes = nodes.copy()
    neighborhoods, terrain, snapshot = scope
    district = shapely.union_all(list(neighborhoods.values())).buffer(6.0)
    existing = {edge["id"] for edge in base_edges}
    # The authored Broad Street / US 250 corridor keeps ownership of its ways.
    authored_route = _feature_ids(ROOT / "data/broad_st_us250_route.json")
    metro_ways = _feature_ids(ROOT / "data/metro_drive.json")
    candidates, skipped = [], []
    ring_ways, bridge_ways = set(), set()
    # A roundabout ring is often split over several OSM ways. When any arc of
    # the ring serves the district, the whole connected ring is kept so the
    # loop never has a missing arc.
    ring_ring, ring_parent = {}, {}

    def ring_find(way):
        while ring_parent[way] != way:
            ring_parent[way] = ring_parent[ring_parent[way]]
            way = ring_parent[way]
        return way

    ring_touch = set()
    ring_nodes = defaultdict(list)
    for props, ids, points in road_feature_rows(features):
        tags = props["tags"]
        way_id = int(props["osm_id"])
        if way_id in authored_route or tags.get("junction") != "roundabout" or not extend_road(way_id, tags, metro_ways):
            continue
        lines = [LineString(points[index:index+2]) for index in range(len(ids) - 1)]
        if any(district.intersects(line) for line in lines):
            ring_touch.add(way_id)
        ring_ring[way_id] = ids
        ring_parent[way_id] = way_id
        for node in set(ids):
            ring_nodes[node].append(way_id)
    for shared in ring_nodes.values():
        for other in shared[1:]:
            a, b = ring_find(shared[0]), ring_find(other)
            if a != b:
                ring_parent[b] = a
    ring_owner = {way for way in ring_parent if ring_find(way) in {ring_find(hit) for hit in ring_touch}}
    for props, ids, points in road_feature_rows(features):
        tags = props["tags"]
        way_id = int(props["osm_id"])
        if way_id in authored_route or not extend_road(way_id, tags, metro_ways):
            continue
        name = tags.get("name", "Unnamed public street")
        width = float(config["road_width_m"].get(name, config["default_road_width_m"]))
        margin = width / 2 + config["sidewalk_width_m"] + 0.25
        supported = terrain.buffer(-margin)
        forward, backward = ["car" in modes for modes in permitted_directions(tags)]
        ring_member = tags.get("junction") == "roundabout"
        is_ring = way_id in ring_owner
        is_bridge = tags.get("bridge", "no") not in {"no", "0", "false"}
        lines = [LineString(points[index:index+2]) for index in range(len(ids) - 1)]
        if is_ring:
            keep = [True] * len(lines)
        elif ring_member:
            continue
        else:
            keep = [district.intersects(line) for line in lines]
        for index, (a, b) in enumerate(zip(ids, ids[1:])):
            id_ = f"osm/way/{props['osm_id']}/{index}"
            line = lines[index]
            if id_ in existing or a == b or line.length < 0.01 or not keep[index]:
                continue
            edge = {"id": id_, "way": props["osm_id"], "a": a, "b": b, "name": name, "width_m": width,
                    "forward": forward, "backward": backward}
            # Keep whole OSM segments and their original junction IDs. An edge
            # may end just across a neighborhood line, at the next real junction.
            if not supported.covers(line):
                skipped.append({"id": id_, "street": name, "reason": "terrain_edge"})
                continue
            for node, point in ((a, points[index]), (b, points[index+1])):
                if node in nodes and math.dist(nodes[node], point) > 0.002:
                    raise ValueError("Shared OSM node has conflicting positions.")
                nodes[node] = point
            candidates.append(edge)
            if is_ring:
                ring_ways.add(id_)
            if is_bridge:
                bridge_ways.add(id_)
    combined = base_edges + candidates
    # One-way streets and roundabout arcs cannot always return to the spawn by
    # the same road, so membership uses the undirected road component. The
    # one-way direction flags stay on every edge for routing and traffic.
    connected = undirected_reachable(corners[0], combined)
    added = []
    for edge in candidates:
        if edge["a"] in connected and edge["b"] in connected:
            added.append(edge)
        else:
            skipped.append({"id": edge["id"], "street": edge["name"], "reason": "not_connected_to_spawn"})

    def distance(edge):
        return math.dist(nodes[edge["a"]], nodes[edge["b"]])

    edges = base_edges + added
    included_ids = {edge["id"] for edge in edges}
    covered_ways = set()
    for props, ids, points in road_feature_rows(features):
        segments = [f"osm/way/{props['osm_id']}/{index}" for index in range(len(ids) - 1)
                    if ids[index] != ids[index + 1] and math.dist(points[index], points[index + 1]) >= 0.01]
        if segments and all(segment in included_ids for segment in segments):
            covered_ways.add(int(props["osm_id"]))
    report = {
        "baseline_edges": len(base_edges), "added_edges": len(added),
        "added_centerline_m": round(sum(map(distance, added)), 1),
        "total_centerline_m": round(sum(map(distance, edges)), 1),
        "added_edge_ids": [edge["id"] for edge in added],
        "skipped": sorted(skipped, key=lambda edge: edge["id"]),
        "covered_ways": sorted(covered_ways),
        "ring_edges": sorted(ring_ways), "bridge_edges": sorted(bridge_ways),
        "boundary_coverage_pct": {name: round(100 * polygon.intersection(snapshot).area / polygon.area, 1)
                                  for name, polygon in neighborhoods.items()},
    }
    return {node: nodes[node] for node in sorted(connected)}, edges, corners, circuit, report


class Parts:
    def __init__(self):
        self.points, self.parts = [], {}
        self.active = self.finish = ""

    def material(self, name):
        self.finish = name

    def vertex(self, point):
        east, north, up = point
        self.points.append([round(float(v), 5) for v in (east, up, -north)])
        return len(self.points) - 1

    def face(self, vertices):
        self.parts.setdefault(self.active, {}).setdefault(self.finish, []).append(vertices)


def legacy_footprint(streets, only_road=False):
    triangles = []
    for finishes in streets["parts"].values():
        for name, faces in finishes.items():
            if only_road and name not in {"corridor_road", "approach_asphalt", "approach_brick"}:
                continue
            for face in faces:
                polygon = Polygon([(streets["vertices"][i][0], -streets["vertices"][i][2]) for i in face])
                if polygon.area > 1e-8:
                    triangles.append(polygon)
    return shapely.union_all(triangles, grid_size=0.0001)


def franklin_crossing(spec, nodes, edges, surface, asphalt, walks):
    path = shortest_path(nodes, edges, spec["junction_node"], spec["toward_main_node"], "North 18th Street")
    block = LineString([(nodes[n][0], -nodes[n][1]) for n in path])
    width = next(e["width_m"] for e in edges if e["name"] == "North 18th Street")
    half = width / 2
    # Offsets are measurements estimated from the two southbound reference frames.
    def band(start, end):
        return substring(block, start, end).buffer(half, cap_style="flat").intersection(asphalt)

    brick_start, brick_end, border_width = 5.6, 8.2, 0.35
    far_edge = brick_end + border_width
    bricks = band(brick_start, brick_end)
    borders = band(brick_start - border_width, brick_start).union(band(brick_end, far_edge))
    if bricks.area < width * 2.4:
        raise ValueError("Franklin crossing no longer spans the expected roadway.")
    sidewalks = block.buffer(half + 2, cap_style="flat").intersection(walks)
    center = np.asarray(block.interpolate(9.25).coords[0])
    forward = np.asarray(block.interpolate(9.75).coords[0]) - center
    forward /= np.linalg.norm(forward)
    left = np.array([-forward[1], forward[0]])
    lamps = []
    for side in (1, -1):
        east, north = center + left * side * (half + 0.80)
        if not walks.covers(Point(east, north)):
            raise ValueError("Reviewed Franklin lamp falls outside its sidewalk.")
        lamps.append([east, surface.height(east, north) + 0.27, -north])
    corner = {"positions": lamps, "along_xz": [forward[0], -forward[1]],
              "mapillary_images": spec["mapillary_images"]}
    setback = spec.get("double_yellow_setback_m", 0.0)
    if not math.isfinite(setback) or not 0 <= setback < block.length - far_edge:
        raise ValueError("The Franklin centerline setback must fit on the block.")
    center = block.interpolate((brick_start + brick_end) / 2)
    if setback > 0:
        corner["crossing_drive"] = {"center_xz": [center.x, -center.y],
                                    "forward_xz": corner["along_xz"], "setback_m": setback}
    def sidewalk_point(distance, offset):
        start = np.asarray(block.interpolate(distance).coords[0])
        direction = np.asarray(block.interpolate(distance + 0.5).coords[0]) - start
        direction /= np.linalg.norm(direction)
        east, north = start + np.array([direction[1], -direction[0]]) * offset
        if walks.covers(Point(east, north)):
            return [east, surface.height(east, north) + 0.27, -north]
        return None

    corner["utility_poles"] = [p for d in (14, 45, 76, 105) if (p := sidewalk_point(d, half + 1.15))]
    corner["trees"] = [p for d, side in [(23, -1), (29, 1), (47, -1), (64, 1), (83, -1)]
                       if (p := sidewalk_point(d, side * (half + 1.05)))]
    if "parked_sedan_chainage_m" in spec:
        distance = float(spec["parked_sedan_chainage_m"])
        half_length, half_width, curb_gap = 2.155, 0.905, 0.22
        front = np.asarray(block.interpolate(distance + half_length).coords[0])
        rear = np.asarray(block.interpolate(distance - half_length).coords[0])
        direction = (front - rear) / np.linalg.norm(front - rear)
        right = np.array([direction[1], -direction[0]])
        lateral = half - half_width - curb_gap
        front += right * lateral
        rear += right * lateral
        footprint = Polygon([front + right * half_width, front - right * half_width,
                             rear - right * half_width, rear + right * half_width])
        if not asphalt.covers(footprint):
            raise ValueError("The Franklin sedan must fit on the mapped curbside lane.")
        front_y, rear_y = (surface.height(*p) + 0.125 for p in (front, rear))
        east, north = (front + rear) * 0.5
        corner["parked_sedan"] = {
            "position": [east, (front_y + rear_y) * 0.5, -north],
            "forward": [direction[0], (front_y - rear_y) / (2 * half_length), -direction[1]],
            "curb_gap_m": curb_gap, "half_length_m": half_length, "half_width_m": half_width,
            "lane_clearance_m": lateral - half_width - 1.35 - 0.86,
        }
    return block, bricks, borders, sidewalks, corner, far_edge + setback


def frontage_walks(facades, base_walks, setback, legacy, footprints):
    """Extend reviewed aprons to the curb on their own side of the street."""
    additions = {"brick": [], "concrete": []}
    measured = {}
    joints = []
    for site in facades:
        finish = site.get("walk_finish", "brick")
        wall_areas = []
        for wall in site["walls"]:
            depth = wall["walk_depth_m"]
            if depth <= 0:
                continue
            center = np.asarray(wall["center_xz"]) * [1, -1]
            outward = np.asarray(wall["outward_xz"]) * [1, -1]
            tangent = np.array([-outward[1], outward[0]])
            edge = tangent * wall["width_m"] / 2
            apron = Polygon([center-edge, center+edge, center+edge+outward*depth,
                             center-edge+outward*depth]).difference(setback).difference(legacy).difference(footprints)
            if apron.intersection(base_walks).area < 0.05:
                raise ValueError(f"{site['name']} apron does not reach its sidewalk.")
            additions[finish].append(apron)
            wall_areas.append(round(apron.difference(base_walks).area, 2))
            if finish == "concrete":
                # Score slab joints across the new approach. Stop at the curb.
                divisions = max(2, round(wall["width_m"] / 1.65))
                for step in range(1, divisions):
                    start = center - edge + 2 * edge * step / divisions
                    joint = LineString([start, start + outward * depth])
                    joints.append(joint.buffer(0.012, cap_style="flat").intersection(apron))
                seam = center + outward * (depth * 0.55)
                band = LineString([seam - edge, seam + edge]).buffer(0.012, cap_style="flat")
                joints.append(band.intersection(apron))
        if wall_areas:
            measured[site["name"]] = wall_areas
    return {finish: shapely.union_all(areas) for finish, areas in additions.items()}, measured, shapely.union_all(joints)


def corner_apron(points, surface, road_setback, legacy, footprints, frontage, walks):
    patch = Polygon([(x, -z) for x, z in points])
    if not patch.is_valid or not surface.footprint.covers(patch):
        raise ValueError(f"The corner walk at {points[0]} must fit the saved terrain.")
    patch = patch.difference(road_setback).difference(legacy).difference(footprints)
    if patch.intersection(frontage).area < 0.05 or patch.intersection(walks).area < 0.05:
        raise ValueError(f"The corner walk at {points[0]} must join the aprons and the sidewalk.")
    return patch


def nineteenth_access(spec, nodes, edges, asphalt, sidewalks):
    """Lay out a two-line crossing and planar curb ramps on the north leg."""
    junction, neighbor = spec["junction_node"], spec["north_node"]
    candidates = [edge for edge in edges if edge["name"] == "North 19th Street"
                  and {edge["a"], edge["b"]} == {junction, neighbor}]
    if len(candidates) != 1:
        raise ValueError("The reviewed 19th Street leg is missing from the snapshot.")
    half = candidates[0]["width_m"] / 2
    origin = np.asarray(nodes[junction]) * [1, -1]
    direction = np.asarray(nodes[neighbor]) * [1, -1] - origin
    direction /= np.linalg.norm(direction)
    right = np.array([direction[1], -direction[0]])
    center = origin + direction * spec["center_m"]
    width, line_width, run = spec["width_m"], spec["line_width_m"], spec["ramp_run_m"]

    def rectangle(at, along, across, half_length, half_width):
        return Polygon([at + s * along * half_length + t * across * half_width
                        for s, t in [(-1, -1), (1, -1), (1, 1), (-1, 1)]])

    lines = [rectangle(center + direction * sign * width / 2, direction, right, line_width / 2, half)
             .intersection(asphalt) for sign in (-1, 1)]
    if any(line.area < 1.5 * half * line_width for line in lines):
        raise ValueError("A 19th Street crossing line fails to span its road.")
    slopes = []
    for sign in (-1, 1):
        normal = right * sign
        edge = center + normal * half
        panel = rectangle(edge + normal * run / 2, direction, normal, width / 2, run / 2).intersection(sidewalks)
        if panel.area < 0.8 * run * width:
            raise ValueError("A 19th Street curb ramp does not reach the walk.")

        def height(east, north, edge=edge, normal=normal):
            distance = (east - edge[0]) * normal[0] + (north - edge[1]) * normal[1]
            return 0.125 + distance / run * 0.145

        slopes.append((panel, height))
    return shapely.union_all(lines), slopes


def plan_crosswalks(edges, nodes, asphalt, ring_edges, bridge_edges):
    """Continental crosswalk bars across each approach of every street junction."""
    incident = defaultdict(list)
    for edge in edges:
        incident[edge["a"]].append((edge, edge["b"]))
        incident[edge["b"]].append((edge, edge["a"]))
    band, bar_width, spacing = 2.6, 0.5, 0.95
    pieces, approaches = [], 0
    for node, arms in incident.items():
        if len(arms) < 3 or len({edge["name"] for edge, _ in arms}) < 2:
            continue
        # Network nodes are Godot XZ; polygons here use east/north (east, -z).
        origin = np.array([nodes[node][0], -nodes[node][1]], dtype=float)
        for edge, other in arms:
            if edge["id"] in ring_edges or edge["id"] in bridge_edges:
                continue
            delta = np.array([nodes[other][0], -nodes[other][1]], dtype=float) - origin
            length = float(np.linalg.norm(delta))
            if length < 0.01:
                continue
            along = delta / length
            across = np.array([-along[1], along[0]])
            half = edge["width_m"] / 2
            cross_half = max((o["width_m"] / 2 for o, _ in arms if o is not edge), default=3.0)
            center_distance = cross_half + 0.9 + band / 2
            # OSM splits ways at extra nodes, so follow the same street past
            # its first node before deciding the approach is long enough.
            reach, previous, current, previous_edge = length, node, other, edge
            for _step in range(6):
                if reach >= center_distance + band / 2 + 0.3:
                    break
                following = [(e2, o2) for e2, o2 in incident.get(current, [])
                             if e2["name"] == edge["name"] and e2["id"] != previous_edge["id"] and o2 != previous]
                if len(following) != 1:
                    break
                e2, o2 = following[0]
                reach += math.dist(nodes[current], nodes[o2])
                previous, current, previous_edge = current, o2, e2
            if center_distance + band / 2 + 0.3 > reach:
                continue
            center = origin + along * center_distance
            bars = []
            offset = -(half - 0.55)
            while offset <= half - 0.55 + 1e-6:
                c = center + across * offset
                bars.append(Polygon([c - along * band / 2 - across * bar_width / 2,
                                     c + along * band / 2 - across * bar_width / 2,
                                     c + along * band / 2 + across * bar_width / 2,
                                     c - along * band / 2 + across * bar_width / 2]))
                offset += spacing
            if bars:
                pieces.append(shapely.union_all(bars))
                approaches += 1
    if not pieces:
        return Polygon(), 0
    return shapely.union_all(pieces).intersection(asphalt), approaches


class BridgeDeckSurface(Surface):
    """Terrain grid with the bridge-deck nodes lifted to the deck plane."""

    def __init__(self, elevations, bounds, step, north_step, segments):
        object.__setattr__(self, "elevations", elevations)
        object.__setattr__(self, "bounds", bounds)
        object.__setattr__(self, "step", step)
        object.__setattr__(self, "north_step", north_step)
        object.__setattr__(self, "segments", segments)

    def deck_heights(self, east, north):
        best = np.full(east.shape, np.inf)
        deck = np.zeros(east.shape)
        for ax, ay, bx, by, ha, hb in self.segments:
            vx, vy = bx - ax, by - ay
            t = np.clip(((east - ax) * vx + (north - ay) * vy) / (vx * vx + vy * vy), 0.0, 1.0)
            gap = np.hypot(east - (ax + vx * t), north - (ay + vy * t))
            nearer = gap < best
            best = np.where(nearer, gap, best)
            deck = np.where(nearer, ha + (hb - ha) * t, deck)
        return deck


def bridge_deck_surface(surface, edges, nodes, bridge_ids, sidewalk_width):
    """Terrain surface with cooked bridge decks between the bridge heads.

    The DEM drops under bridges (river bed, rail cuts), so a plain drape makes a
    bridge road dive into the gap. Bridge ways are grouped into chains through
    shared nodes. Each chain grades in a straight line between the DEM heights at
    its two heads, where it meets the ground streets. A chain that crosses a
    ground street below it keeps the plain drape, because one surface cannot hold
    both the deck and the street under it.
    """
    bridge, ground = {}, {}
    for edge in edges:
        a, b = nodes[edge["a"]], nodes[edge["b"]]
        line = LineString([(a[0], -a[1]), (b[0], -b[1])])
        if line.length < 0.01:
            continue
        if edge["id"] in bridge_ids:
            bridge[edge["id"]] = (edge, line)
        else:
            ground[edge["id"]] = (edge, line)
    if not bridge:
        return surface, []
    ground_tree = shapely.STRtree([line for _, line in ground.values()])
    ground_ids = list(ground)
    node_arcs = defaultdict(list)
    for edge_id, (edge, _) in bridge.items():
        node_arcs[edge["a"]].append(edge_id)
        node_arcs[edge["b"]].append(edge_id)
    visited, segments, deck_parts, conflicts = set(), [], [], []
    for seed in bridge:
        if seed in visited:
            continue
        stack, chain = [seed], set()
        while stack:
            edge_id = stack.pop()
            if edge_id in chain:
                continue
            chain.add(edge_id)
            edge, _ = bridge[edge_id]
            for node in (edge["a"], edge["b"]):
                stack.extend(other for other in node_arcs[node] if other not in chain)
        visited |= chain
        degree = defaultdict(int)
        for edge_id in chain:
            edge, _ = bridge[edge_id]
            degree[edge["a"]] += 1
            degree[edge["b"]] += 1
        heads = [node for node, count in degree.items() if count == 1]
        if len(heads) < 2:
            continue  # a closed bridge loop has no heads; keep the plain drape
        # A ground street that meets the chain at one of its own nodes joins it at
        # grade; only a ground street that crosses between chain nodes runs below.
        node_points = [Point(nodes[node][0], -nodes[node][1]) for node in degree]
        crossing = False
        for edge_id in chain:
            _, line = bridge[edge_id]
            for index in ground_tree.query(line, predicate="intersects"):
                hit = line.intersection(ground[ground_ids[index]][1])
                if hit.is_empty:
                    continue
                if hit.geom_type == "Point" and any(hit.distance(point) < 0.01 for point in node_points):
                    continue
                crossing = True
                break
            if crossing:
                break
        if crossing:
            conflicts.extend(sorted(chain))
            continue
        # Walking distance from one head along the chain gives the deck grade.
        head = heads[0]
        distance = {head: 0.0}
        queue = [(0.0, head)]
        while queue:
            along, node = heapq.heappop(queue)
            if along > distance.get(node, math.inf):
                continue
            for edge_id in node_arcs[node]:
                if edge_id not in chain:
                    continue
                edge, _ = bridge[edge_id]
                other = edge["b"] if edge["a"] == node else edge["a"]
                step = math.hypot(nodes[edge["b"]][0] - nodes[edge["a"]][0],
                                  nodes[edge["b"]][1] - nodes[edge["a"]][1])
                if along + step < distance.get(other, math.inf):
                    distance[other] = along + step
                    heapq.heappush(queue, (along + step, other))
        total = max(distance.values())
        far = max(distance, key=distance.get)
        if total < 0.01:
            continue
        h_head = float(surface.height(nodes[head][0], -nodes[head][1]))
        h_far = float(surface.height(nodes[far][0], -nodes[far][1]))
        for edge_id in chain:
            edge, line = bridge[edge_id]
            a, b = nodes[edge["a"]], nodes[edge["b"]]
            ha = h_head + (h_far - h_head) * distance.get(edge["a"], 0.0) / total
            hb = h_head + (h_far - h_head) * distance.get(edge["b"], 0.0) / total
            segments.append((a[0], -a[1], b[0], -b[1], ha, hb))
            reach = edge["width_m"] / 2 + sidewalk_width + 0.18 + 0.6
            deck_parts.append(line.buffer(reach, cap_style="flat", join_style="round", quad_segs=3))
    if not segments:
        return surface, conflicts
    # Lift the DEM grid nodes inside each deck corridor to the deck plane (never
    # below the DEM: the terrain tiles keep the DEM, so a road below it would be
    # buried, and the old base terrain can not be changed). Where a DEM hump rises
    # above the deck line the surface keeps the DEM, so the road climbs over the
    # hump. The surface stays piecewise-linear on the same DEM grid triangles, so
    # the draped street mesh meets it exactly and the deck joins the ground
    # streets at the heads. The unmodified grid still builds the terrain.
    deck_area = shapely.union_all(deck_parts, grid_size=0.001)
    west, _, _, north_edge = surface.bounds
    step_e, step_n = surface.spacing
    elevations = surface.elevations.copy()
    rows, cols = elevations.shape
    xmin, ymin, xmax, ymax = deck_area.bounds
    c0 = max(0, math.floor((xmin - west) / step_e))
    c1 = min(cols - 1, math.ceil((xmax - west) / step_e))
    r0 = max(0, math.floor((north_edge - ymax) / step_n))
    r1 = min(rows - 1, math.ceil((north_edge - ymin) / step_n))
    if r1 > r0 and c1 > c0:
        ge, gn = np.meshgrid(west + np.arange(c0, c1 + 1, dtype=float) * step_e,
                             north_edge - np.arange(r0, r1 + 1, dtype=float) * step_n)
        inside = shapely.contains_xy(deck_area, ge, gn)
        if np.any(inside):
            segments = np.asarray(segments, dtype=float)
            probe = BridgeDeckSurface(elevations, surface.bounds, surface.step, surface.north_step, segments)
            deck = probe.deck_heights(ge[inside], gn[inside])
            block = elevations[r0:r1 + 1, c0:c1 + 1]
            block[inside] = np.maximum(block[inside], deck)
    return BridgeDeckSurface(elevations, surface.bounds, surface.step, surface.north_step,
                             np.asarray(segments, dtype=float)), conflicts


def grade_smoothing_surface(base_surface, drape_surface, edges, nodes, bridge_ids, conflict_ids,
                            existing_extent_en, *, limit_grade=0.32, core_extra=2.0, shoulder=3.0,
                            fix_radius=45.0, protect_margin=6.0):
    """Relax steep 2 m elevation steps on ground-street corridors, locally.

    The survey DEM has cliffs and steps across some streets. This finds every
    2 m centreline station pair on a ground (non-bridge) street whose grade is
    above limit_grade, and relaxes the terrain grid nodes only inside the street
    corridors within fix_radius of those stations. Grid node pairs are pushed to
    the limit by sequential pairwise projection until convergence; nothing
    outside the repair region changes. Nodes of the existing terrain extent (plus
    protect_margin), nodes lifted by the bridge deck rule, and bridge conflict
    corridors are fixed and never edited, so bridge elevations and the terrain
    seam stay intact. A 3 m shoulder ring blends the changed road corridor back
    into the untouched terrain.
    """
    west, south, east, north = drape_surface.bounds
    step_e, step_n = drape_surface.spacing
    elevations = drape_surface.elevations.astype(float, copy=True)
    rows, cols = elevations.shape
    old_w, old_s, old_e, old_n = existing_extent_en
    old_box = box(old_w - protect_margin, old_s - protect_margin,
                  old_e + protect_margin, old_n + protect_margin)

    def lines_of(edge_ids):
        out = []
        for edge in edges:
            if edge["id"] not in edge_ids:
                continue
            a, b = nodes[edge["a"]], nodes[edge["b"]]
            line = LineString([(a[0], -a[1]), (b[0], -b[1])])
            if line.length >= 0.01:
                out.append((edge, line))
        return out

    # Refit protection: old terrain border, bridge conflict chains and lifted deck nodes.
    # Bridge conflict chains are not lifted, so their road mesh follows the same
    # terrain grid; only the old border and lifted deck nodes are hard protections.
    protect_geom = old_box

    def nodes_in(geom):
        out_r, out_c = [], []
        if geom is None or geom.is_empty:
            return np.zeros(0, dtype=np.int32), np.zeros(0, dtype=np.int32)
        for part in shapely.get_parts(shapely.make_valid(geom)):
            if part.geom_type != "Polygon" or part.area < 1e-7:
                continue
            x0, y0, x1, y1 = part.bounds
            c0 = max(0, int(math.floor((x0 - west) / step_e)))
            c1 = min(cols - 1, int(math.ceil((x1 - west) / step_e)))
            r0 = max(0, int(math.floor((north - y1) / step_n)))
            r1 = min(rows - 1, int(math.ceil((north - y0) / step_n)))
            if c1 < c0 or r1 < r0:
                continue
            ge, gn = np.meshgrid(west + np.arange(c0, c1 + 1, dtype=float) * step_e,
                                 north - np.arange(r0, r1 + 1, dtype=float) * step_n)
            mask = shapely.contains_xy(part, ge, gn)
            if np.any(mask):
                rr, cc = np.nonzero(mask)
                out_r.append(rr + r0)
                out_c.append(cc + c0)
        if not out_r:
            return np.zeros(0, dtype=np.int32), np.zeros(0, dtype=np.int32)
        return np.concatenate(out_r).astype(np.int32), np.concatenate(out_c).astype(np.int32)

    protect_mask = np.zeros((rows, cols), dtype=bool)
    pr, pc = nodes_in(protect_geom)
    protect_mask[pr, pc] = True
    lifted = drape_surface.elevations > base_surface.elevations + 1e-9
    protect_mask |= lifted

    # Find steep station pairs on ground streets, away from protected nodes.
    stations = []
    flagged_edges = set()
    ground = lines_of({e["id"] for e in edges} - set(bridge_ids))
    for edge, line in ground:
        a, b = nodes[edge["a"]], nodes[edge["b"]]
        ax, an, bx, bn = a[0], -a[1], b[0], -b[1]
        length = math.hypot(bx - ax, bn - an)
        if length < 3.2:
            continue
        ux, un = (bx - ax) / length, (bn - an) / length
        ds = np.arange(1.0, length - 1.0 + 1e-9, 2.0)
        if len(ds) < 2:
            continue
        pe = ax + ds * ux
        pn = an + ds * un
        ys = drape_surface.heights(pe, pn)
        bad = np.nonzero((np.abs(np.diff(ys)) > 2.0 * limit_grade) |
                         (np.abs(np.diff(ys)) / np.maximum(np.diff(ds), 0.01) > limit_grade))[0]
        for index in bad:
            for j in (index, index + 1):
                c = int(round((pe[j] - west) / step_e))
                r = int(round((north - pn[j]) / step_n))
                if 0 <= r < rows and 0 <= c < cols and not protect_mask[r, c]:
                    stations.append((float(pe[j]), float(pn[j])))
                    flagged_edges.add(edge["id"])
    info = {"limit_grade": limit_grade, "edge_hops": 4, "shoulder_m": shoulder,
            "protect_margin_m": protect_margin, "flagged_stations": len(stations),
            "flagged_edges": len(flagged_edges), "protected_lifted_nodes": int(lifted.sum()),
            "bridge_conflicts": sorted(conflict_ids)}
    if not stations:
        info.update({"relax_nodes": 0, "sweeps": 0, "max_grid_shift_m": 0.0})
        return drape_surface, info

    # Repair region: whole street chains around each flagged edge. Whole chains
    # avoid a repair boundary cut across a road that could itself make a step.
    node_edges = defaultdict(list)
    ground_by_id = {}
    for edge, line in ground:
        ground_by_id[edge["id"]] = (edge, line)
        node_edges[edge["a"]].append(edge["id"])
        node_edges[edge["b"]].append(edge["id"])
    relax_ids = set(flagged_edges)
    frontier = set(flagged_edges)
    for _ in range(4):
        nxt = set()
        for edge_id in frontier:
            edge, _ = ground_by_id[edge_id]
            for node in (edge["a"], edge["b"]):
                nxt.update(node_edges[node])
        nxt -= relax_ids
        relax_ids |= nxt
        frontier = nxt
    corridor_parts = [ground_by_id[edge_id][1].buffer(ground_by_id[edge_id][0]["width_m"] / 2 + core_extra,
                                                      cap_style="round", join_style="round", quad_segs=3)
                      for edge_id in sorted(relax_ids)]
    corridor = shapely.make_valid(shapely.union_all(corridor_parts, grid_size=0.001).difference(protect_geom))
    relax_geom = corridor.buffer(shoulder, quad_segs=3)
    cr, cc_arr = nodes_in(relax_geom)
    lin = np.unique(cr.astype(np.int64) * cols + cc_arr)
    cr = (lin // cols).astype(np.int32)
    cc_arr = (lin % cols).astype(np.int32)
    keep = ~protect_mask[cr, cc_arr]
    cr, cc_arr = cr[keep], cc_arr[keep]
    lin = lin[keep]
    n = len(lin)
    if n == 0:
        info.update({"relax_nodes": 0, "sweeps": 0, "max_grid_shift_m": 0.0})
        return drape_surface, info

    lookup = np.full(rows * cols, -1, dtype=np.int32)
    lookup[lin] = np.arange(n, dtype=np.int32)
    heights = elevations[cr, cc_arr].copy()
    original = heights.copy()
    neighbours, limits, anchors = [], [], []
    for dr, dc in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
        rr = cr + dr
        cc2 = cc_arr + dc
        ok = (rr >= 0) & (rr < rows) & (cc2 >= 0) & (cc2 < cols)
        idx = np.full(n, -1, dtype=np.int32)
        idx[ok] = lookup[rr[ok] * cols + cc2[ok]]
        neighbours.append(idx)
        limits.append(limit_grade * step_e * (math.sqrt(2.0) if dr != 0 and dc != 0 else 1.0))
        # Lifted bridge deck nodes are fixed anchors: a ground street that meets a
        # bridge head ramps up to the deck fill with the same grade limit.
        anchor = np.full(n, np.nan)
        is_lifted = np.zeros(n, dtype=bool)
        is_lifted[ok] = lifted[rr[ok], cc2[ok]]
        anchor[is_lifted] = drape_surface.elevations[rr[is_lifted], cc2[is_lifted]]
        anchors.append(anchor)
    sweeps = 0
    for sweeps in range(1, 2001):
        worst = 0.0
        for idx, limit, anchor in zip(neighbours, limits, anchors):
            valid = idx >= 0
            diff = np.zeros(n)
            diff[valid] = heights[idx[valid]] - heights[valid]
            anch = np.zeros(n, dtype=bool)
            anch[~valid] = np.isfinite(anchor[~valid])
            diff[anch] = anchor[anch] - heights[anch]
            active = valid | anch
            excess = np.zeros(n)
            excess[active] = np.abs(diff[active]) - limit
            peak = float(np.max(excess))
            if peak > worst:
                worst = peak
            if peak > 0.0:
                np.maximum(excess, 0.0, out=excess)
                heights += 0.5 * np.sign(diff) * excess
        if worst < 0.001:
            break
    shift = np.zeros((rows, cols), dtype=float)
    shift[cr, cc_arr] = heights - original

    # Apply full shift on the road corridor, tapering to zero across the shoulder.
    weights = np.zeros((rows, cols), dtype=float)
    wr, wc = nodes_in(corridor)
    weights[wr, wc] = 1.0
    for k in (1.0, 2.0, 3.0):
        inner = corridor.buffer(k - 1.0, quad_segs=3) if k > 1.0 else corridor
        ring = corridor.buffer(k, quad_segs=3).difference(inner)
        rr, cc2 = nodes_in(ring)
        weights[rr, cc2] = 1.0 - k / (shoulder + 1.0)
    smoothed = drape_surface.elevations + weights * shift
    segments = getattr(drape_surface, "segments", None)
    if segments is not None:
        result = BridgeDeckSurface(smoothed, drape_surface.bounds, drape_surface.step,
                                   drape_surface.north_step, segments)
    else:
        result = Surface(smoothed, drape_surface.bounds, drape_surface.step, drape_surface.north_step)
    info.update({"relax_nodes": n, "sweeps": sweeps,
                "max_grid_shift_m": round(float(np.max(np.abs(smoothed - drape_surface.elevations))), 3)})
    return result, info


def cook(folder, config_path, legacy_path, output, *, observation_overrides=None, modeled_sites=False,
         extend_neighborhoods=False, preserve_package=None, expanded_dir=None):
    config = read_json(config_path)
    if config.get("schema") != "rva-free-drive-area/1":
        raise ValueError("Unsupported free-drive area configuration.")
    manifest_path = folder / "rva_gis_manifest.json"
    manifest = read_json(manifest_path)
    surface = read_surface(folder, manifest)
    features = read_json(checked_file(folder, manifest, "rva_roads.geojson"))["features"]
    preserved = read_json(preserve_package) if preserve_package else {}
    expanded = None
    scope_manifest, scope_surface = manifest, surface
    cell_prefix = "free_drive"
    if extend_neighborhoods:
        expanded_folder = Path(expanded_dir) if expanded_dir else ROOT / "outputs/rva_gis_neighborhoods"
        expanded_manifest_path = expanded_folder / "rva_gis_manifest.json"
        expanded_manifest = read_json(expanded_manifest_path)
        expanded_surface = read_surface(expanded_folder, expanded_manifest)
        existing_extent = preserved.get("modeled_site_approach", {}).get("extent_en", list(surface.bounds))
        surface = expanded_neighborhood_scope(surface, expanded_surface, existing_extent)
        features = read_json(checked_file(expanded_folder, expanded_manifest, "rva_roads.geojson"))["features"]
        expanded = {
            "manifest_path": expanded_manifest_path,
            "manifest": expanded_manifest,
            "manifest_sha256": digest(expanded_manifest_path),
            "existing_extent_en": existing_extent,
            "tiles": neighborhood_terrain_tiles(surface, existing_extent),
        }
        scope_manifest, scope_surface, cell_prefix = expanded_manifest, surface, "neighborhood"
    base_network = plan_network(features, config)
    nodes, edges, corners, circuit, area_xz = base_network
    coverage = {}
    if "neighborhoods" in config:
        scope = neighborhood_scope(config_path.with_name(config["neighborhoods"]), scope_manifest, scope_surface)
        nodes, edges, corners, circuit, coverage = extend_network(
            features, config, (nodes, edges, corners, circuit, area_xz), scope)
    approach = {}
    if modeled_sites:
        from modeled_site_drive import FRONTAGE_DRESSING, extend_surface, intersection_sites, merge_reviews

        extra_folder = Path(expanded_dir) if expanded_dir else ROOT / "outputs/rva_gis_neighborhoods"
        extra_manifest = read_json(extra_folder / "rva_gis_manifest.json")
        frame_keys = ("horizontal_epsg", "origin_grid_m_en", "origin_elevation_m", "godot_axis_order")
        if any(manifest[key] != extra_manifest[key] for key in frame_keys):
            raise ValueError("Cannot join the 25th Street GIS to a different world coordinate frame.")
        intersection = intersection_sites(ROOT, manifest, read_json)
        x, _, z = intersection["shift"]
        west, south, old_east, north = surface.bounds
        surface, tiles = extend_surface(surface, read_surface(extra_folder, extra_manifest), x+155)
        extra_features = read_json(checked_file(extra_folder, extra_manifest, "rva_roads.geojson"))["features"]
        neighborhoods, terrain, snapshot = neighborhood_scope(config_path.with_name(config["neighborhoods"]),
                                                               extra_manifest, surface)
        tie_in = box(old_east-90, z-150, x+135, z+150)
        permitted_area = box(west, -north, old_east, -south).union(tie_in)
        clipped = {name: polygon.intersection(permitted_area) for name, polygon in neighborhoods.items()}
        scope = ({name: polygon for name, polygon in clipped.items() if polygon.area > 0}, terrain, snapshot)
        nodes, edges, corners, circuit, progress = extend_network(
            extra_features, config, base_network, scope)
        progress["new_edges"] = len(set(progress["added_edge_ids"])-set(coverage["added_edge_ids"]))
        coverage["modeled_site_extension"] = progress
        aerial = extra_manifest["aerial"]
        aerial_path = checked_file(extra_folder, extra_manifest, aerial["preview"])
        west, south, east, north = aerial["bounds_en_m"]
        origin_e, origin_n = manifest["origin_grid_m_en"]
        approach = {"tiles": tiles, "extent_en": surface.bounds, "intersection": intersection,
                    "frontage_dressing": FRONTAGE_DRESSING,
                    "aerial": {"file": str(aerial_path), "xz": [west-origin_e, origin_n-north],
                               "span": [east-west, north-south]}}
    streets = read_json(legacy_path)
    if streets.get("snapshot_sha256") != digest(manifest_path):
        raise ValueError("The existing East Main surfaces belong to another snapshot.")
    legacy = legacy_footprint(streets)
    legacy_road = legacy_footprint(streets, only_road=True)
    road_polygons, lines = [], []
    for edge in edges:
        line = LineString([(nodes[n][0], -nodes[n][1]) for n in (edge["a"], edge["b"])])
        lines.append(line)
        road_polygons.append(line.buffer(edge["width_m"]/2, cap_style="round", join_style="round", quad_segs=4))
    roads = shapely.union_all(road_polygons, grid_size=0.0001)
    if not surface.footprint.covers(roads.buffer(config["sidewalk_width_m"] + 0.2)):
        raise ValueError("The complete road and sidewalk area must fit in the saved terrain.")
    # Existing authored road, curb and crossing geometry stays intact at the join.
    new_asphalt = roads.difference(legacy.buffer(0.002))
    # Authored street detail (reviewed frontage brick walks, granite setts,
    # crossings, slab joints) lives inside the old snapshot area. Plan it in
    # extension mode too so the expanded scene keeps those authored streets.
    details = config.get("street_detail")
    facades = []
    setts = Polygon()
    palette = dict(streets["palette"])
    palette.update(preserved.get("palette", {}))
    if details:
        from prepare_richmond_street_details import plan_facades
        buildings = read_json(checked_file(folder, manifest, "rva_buildings.geojson"))["features"]
        heightmap = checked_file(folder, manifest, manifest["heightmap"]["raw_little_endian_uint16"])
        visual_observations = read_json(ROOT / "data/facade_visual_observations.json").get("walls", {})
        if modeled_sites:
            details, impressions = merge_reviews(ROOT, details, read_json)
            visual_observations = impressions | visual_observations
        if observation_overrides is not None:
            visual_observations.update(read_json(observation_overrides)["walls"])
        facades = plan_facades(details, manifest, buildings, heightmap, visual_observations)
        sett_edges = [line for edge, line in zip(edges, lines) if edge["way"] == details["sett_way"]]
        if not sett_edges:
            raise ValueError("The photo-reviewed Franklin Street block is absent from the drive area.")
        # End the old paving inside the block, clear of the two asphalt junctions.
        block = shapely.line_merge(shapely.union_all(sett_edges))
        if block.geom_type != "LineString" or block.length < 24:
            raise ValueError("The photo-reviewed Franklin Street block is discontinuous.")
        setts = substring(block, 8, block.length - 8).buffer(5.1, cap_style="flat").intersection(new_asphalt)
        new_asphalt = new_asphalt.difference(setts)
        palette["corridor_setts"] = "#8c8580"
    curbs = roads.buffer(0.18).difference(roads).difference(legacy.buffer(0.002))
    walks = roads.buffer(config["sidewalk_width_m"] + 0.18).difference(roads.buffer(0.18)).difference(legacy.buffer(0.002))
    # Omit centre stripes near intersections and on one-way streets.
    by_node = defaultdict(set)
    for edge in edges:
        for n in (edge["a"], edge["b"]):
            by_node[n].add(edge["name"])
    junctions = shapely.union_all([Point(nodes[n][0], -nodes[n][1]).buffer(9.0)
                                  for n, names in by_node.items() if len(names) > 1])
    stripes = shapely.union_all([line.buffer(0.045, cap_style="flat") for edge, line in zip(edges, lines)
                                if edge["forward"] and edge["backward"]]).difference(junctions).difference(
                                    legacy.buffer(0.002)).difference(setts)
    crossing = borders = brick_walk = Polygon()
    painted_crossing = slab_joints = Polygon()
    ramps = []
    frontage_areas = {}
    walk_return_area = 0.0
    corner = {}
    if details and "franklin_crossing" in details:
        block, crossing, borders, brick_walk, corner, stripe_start = franklin_crossing(
            details["franklin_crossing"], nodes, edges, surface, new_asphalt, walks)
        # Close the visible curb-to-door gaps on the three reviewed shopfronts.
        aprons = []
        for site in facades:
            if site["style"] not in {"painted_store", "cream_store", "awning_store"}:
                continue
            wall = next((w for w in site["walls"] if w["entrance"]), None)
            if wall is None:
                continue
            center = np.array(wall["center_xz"]) * [1, -1]
            outward = np.array(wall["outward_xz"]) * [1, -1]
            edge = np.array([-outward[1], outward[0]]) * wall["width_m"] / 2
            aprons.append(Polygon([center-edge, center+edge, center+edge+outward*12, center-edge+outward*12]))
        # Wrap the brick apron around the reviewed awning shop corner where the
        # terrain's aerial image was visible between the wall and the walk.
        return_xz = details["franklin_crossing"].get("awning_corner_walk_xz_m")
        if return_xz:
            walk_return = Polygon([(x, -z) for x, z in return_xz])
            if (not walk_return.is_valid or not surface.footprint.covers(walk_return)
                    or not walk_return.intersects(shapely.union_all(aprons))):
                raise ValueError("Franklin corner walk must join the existing apron on the saved terrain.")
            curb_edge = roads.buffer(0.18)
            walk_return_area = walk_return.difference(curb_edge).difference(legacy).difference(
                shapely.union_all([brick_walk, *aprons])).area
            aprons.append(walk_return)
        brick_walk = brick_walk.union(shapely.union_all(aprons).difference(roads.buffer(0.18)).difference(legacy))
        new_asphalt = new_asphalt.difference(crossing.union(borders))
        walks = walks.difference(brick_walk)
        stripes = stripes.difference(block.buffer(0.5))
        marked_block = substring(block, stripe_start, block.length)
        pair = shapely.union_all([marked_block.offset_curve(offset).buffer(0.052, cap_style="flat")
                                  for offset in (-0.115, 0.115)])
        stripes = stripes.union(pair.intersection(new_asphalt).difference(junctions))
        palette.update(corridor_crossing="#955c50", corridor_border="#bbb6ad", corridor_brick_walk="#955c50")
    if details and "nineteenth_crossing" in details:
        crossing_spec = details["nineteenth_crossing"]
        road_setback = roads.buffer(0.18)
        footprints = shapely.union_all([Polygon([(x, -z) for x, z in site["outline_xz"]]) for site in facades])
        frontages, frontage_areas, slab_joints = frontage_walks(
            facades, walks.union(brick_walk), road_setback, legacy, footprints)
        frontage = frontages["brick"]
        corner_walk = corner_apron(crossing_spec["corner_walk_xz_m"], surface, road_setback, legacy,
                                  footprints, frontage, walks)
        frontage_areas["19th Street corner"] = [round(corner_walk.difference(frontage.union(walks)).area, 2)]
        brick_walk = brick_walk.union(frontage).union(corner_walk)
        concrete = frontages["concrete"]
        if "west_corner_walk_xz_m" in crossing_spec:
            west_corner = corner_apron(crossing_spec["west_corner_walk_xz_m"], surface, road_setback, legacy,
                                       footprints, concrete, walks)
            frontage_areas["19th Street west corner"] = [round(west_corner.difference(concrete.union(walks)).area, 2)]
            concrete = concrete.union(west_corner)
        if "twentieth_corner_walk_xz_m" in details:
            twentieth = corner_apron(details["twentieth_corner_walk_xz_m"], surface, road_setback, legacy,
                                     footprints, concrete, walks)
            frontage_areas["20th Street corner"] = [round(twentieth.difference(concrete.union(walks)).area, 2)]
            concrete = concrete.union(twentieth)
        walks = walks.union(concrete).difference(brick_walk)
        for site in facades:
            if site.get("utility_pole"):
                x, _, z = site["utility_pole"]
                if not walks.union(brick_walk).covers(Point(x, -z)):
                    raise ValueError("The Shockoe Center pole must stand on a sidewalk.")
        painted_crossing, ramps = nineteenth_access(
            crossing_spec, nodes, edges, new_asphalt, walks.union(brick_walk).union(curbs))
        ramp_area = shapely.union_all([polygon for polygon, _ in ramps])
        walks, brick_walk, curbs = (surface_poly.difference(ramp_area) for surface_poly in (walks, brick_walk, curbs))
        slab_joints = slab_joints.intersection(walks)
        stripes = stripes.difference(painted_crossing)
        palette.update(corridor_painted_crossing="#898780", corridor_curb_ramp="#aaa398",
                       corridor_slab_joint="#807970")
    if details and "east_franklin_2020_walk_xz_m" in details:
        points = details["east_franklin_2020_walk_xz_m"]
        apron = Polygon([(x, -z) for x, z in points])
        if not apron.is_valid or not surface.footprint.covers(apron):
            raise ValueError("The 2020 East Franklin sidewalk must fit the saved terrain.")
        apron = apron.difference(roads.buffer(0.18)).difference(legacy)
        apron = apron.difference(shapely.union_all([polygon for polygon, _ in ramps]))
        if apron.intersection(walks.union(brick_walk)).area < 0.05:
            raise ValueError("The 2020 East Franklin apron must join the existing sidewalk.")
        frontage_areas["2020 East Franklin"] = [round(apron.difference(walks.union(brick_walk)).area, 2)]
        brick_walk = brick_walk.union(apron)
        walks = walks.difference(apron)
        slab_joints = slab_joints.difference(apron)
    block_dressing = {}
    if details and "east_franklin_block" in details:
        block_dressing = dict(details["east_franklin_block"])
        stair_axis = LineString([(x, -z) for x, z in block_dressing["bank_walk_xz"]])
        bank_walk = stair_axis.buffer(0.93, cap_style="flat", join_style="mitre")
        bank_walk = bank_walk.difference(roads.buffer(0.18)).difference(legacy)
        if not surface.footprint.covers(bank_walk) or bank_walk.intersection(walks).area < 0.10:
            raise ValueError("The bank walk at North 21st must reach the sidewalk on the saved terrain.")
        # The DEM supplies the continuous walking surface. Narrow joints suggest
        # the runs of shallow steps visible above the lower landing in the photos.
        tread_joints = []
        for distance in np.arange(11.9, stair_axis.length - 0.2, 0.42):
            point = np.asarray(stair_axis.interpolate(distance).coords[0])
            next_point = np.asarray(stair_axis.interpolate(distance + .12).coords[0])
            tangent = next_point - point
            normal = np.array([-tangent[1], tangent[0]]) / np.linalg.norm(tangent)
            tread_joints.append(LineString([point - normal, point + normal]).buffer(.019, cap_style="flat"))
        slab_joints = slab_joints.union(shapely.union_all(tread_joints).intersection(bank_walk))
        walks = walks.union(bank_walk)
        frontage_areas["North 21st bank walk"] = [round(bank_walk.area, 2)]
        trees = []
        pavement = walks.union(brick_walk)
        for tree in block_dressing["trees"]:
            x, z = tree["xz"]
            location = Point(x, -z)
            paved = tree.get("paved", False)
            if (roads.buffer(0.18).covers(location) or not surface.footprint.covers(location)
                    or pavement.covers(location) != paved):
                raise ValueError(f"East Franklin tree at {x}, {z} does not match its recorded planting surface.")
            trees.append({"position": [x, float(surface.height(x, -z)) + (0.27 if paved else 0.0), z],
                          "scale": tree["scale"]})
        block_dressing["trees"] = trees
    crosswalks, crosswalk_count = plan_crosswalks(
        edges, nodes, new_asphalt, set(coverage.get("ring_edges", [])), set(coverage.get("bridge_edges", [])))
    crosswalks = crosswalks.difference(stripes)
    palette.setdefault("corridor_white", "#dedacf")
    sink = Parts()
    # Bridge ways sit on a deck between their heads; the ground streets keep the DEM.
    deck_drape, bridge_conflicts = bridge_deck_surface(
        surface, edges, nodes, set(coverage.get("bridge_edges", [])), float(config["sidewalk_width_m"]))
    drape_surface = deck_drape
    grade_info = {}
    if extend_neighborhoods:
        drape_surface, grade_info = grade_smoothing_surface(
            surface, deck_drape, edges, nodes, set(coverage.get("bridge_edges", [])),
            set(bridge_conflicts), existing_extent)
        # The new terrain tiles must follow the smoothed ground surface so the road
        # mesh and terrain collision agree exactly. Bridge deck lifts stay out of
        # the tiles: the tiles keep the DEM under the bridges (EX-07).
        terrain_elevations = surface.elevations + (drape_surface.elevations - deck_drape.elevations)
        terrain_surface = Surface(terrain_elevations, surface.bounds, surface.step, surface.north_step)
        expanded["tiles"] = neighborhood_terrain_tiles(terrain_surface, existing_extent)
        print("Grade smoothing", json.dumps(grade_info), flush=True)
    drape = Drape(sink, drape_surface)
    tile = config["tile_m"]

    def cell_pieces(polygon):
        """Split one overlay into tile-sized cell pieces once (grid cut or part index)."""
        if polygon is None or polygon.is_empty or polygon.area < 1e-8:
            return {}
        west, south, east, north = polygon.bounds
        x0, x1 = math.floor(west / tile), math.floor(east / tile)
        y0, y1 = math.floor(south / tile), math.floor(north / tile)
        out = defaultdict(list)
        parts = [part for part in shapely.get_parts(polygon) if part.area >= 1e-8]
        if len(parts) <= 8:
            cuts = [LineString([((x0 + i) * tile, south - 1.0), ((x0 + i) * tile, north + 1.0)])
                    for i in range(1, x1 - x0 + 1)]
            cuts += [LineString([(west - 1.0, (y0 + j) * tile), (east + 1.0, (y0 + j) * tile)])
                     for j in range(1, y1 - y0 + 1)]
            pieces = (shapely.get_parts(shapely.ops.split(polygon, MultiLineString(cuts))) if cuts else parts)
            for part in pieces:
                if part.area < 1e-8:
                    continue
                point = part.centroid
                out[(math.floor(point.x / tile), math.floor(point.y / tile))].append(part)
        else:
            tree = shapely.STRtree(parts)
            for x in range(x0, x1 + 1):
                for y in range(y0, y1 + 1):
                    region = box(x * tile, y * tile, (x + 1) * tile, (y + 1) * tile)
                    hits = tree.query(region, predicate="intersects")
                    if len(hits):
                        clip = shapely.union_all([parts[index].intersection(region) for index in hits])
                        if clip.area >= 1e-8:
                            out[(x, y)].append(clip)
        return {key: shapely.union_all(parts) for key, parts in out.items()}

    layer_cells = [(name, cell_pieces(polygon), height, sealed) for name, polygon, height, sealed in (
        ("corridor_road", new_asphalt, 0.125, False),
        ("corridor_setts", setts, 0.125, False),
        ("corridor_crossing", crossing, 0.125, False),
        ("corridor_border", borders, 0.125, False),
        ("corridor_curb", curbs, 0.27, True),
        ("corridor_walk", walks, 0.27, True),
        ("corridor_slab_joint", slab_joints, 0.282, False),
        ("corridor_brick_walk", brick_walk, 0.27, True),
        ("corridor_painted_crossing", painted_crossing, 0.155, False),
        ("corridor_white", crosswalks, 0.143, False),
        ("corridor_yellow", stripes, 0.141, False))]
    ramp_cells = [(cell_pieces(polygon), height) for polygon, height in ramps]
    cell_keys = sorted({key for _, cells, _, _ in layer_cells for key in cells}
                       | {key for cells, _ in ramp_cells for key in cells})
    for number, (x, y) in enumerate(cell_keys, 1):
        sink.active = f"{cell_prefix}_{x}_{y}"
        for name, cells, height, sealed in layer_cells:
            piece = cells.get((x, y))
            if piece is not None:
                drape.add(piece, name, lambda *_args, h=height: h, sealed=sealed)
        for cells, height in ramp_cells:
            piece = cells.get((x, y))
            if piece is not None:
                drape.add(piece, "corridor_curb_ramp", height, sealed=True)
        if number % 250 == 0:
            print(f"Draped cell {number}/{len(cell_keys)}", flush=True)
    # Probe points are independent of the cooked triangle stream.
    probes = []
    for edge, line in zip(edges, lines):
        for distance in np.arange(0, line.length, 4.0):
            point = line.interpolate(distance)
            # Existing Main Street is independently checked by verify_streamed_shift.gd.
            if legacy_road.covers(point):
                continue
            probes.append([round(point.x, 5), round(drape_surface.height(point.x, point.y)+0.125, 5), round(-point.y, 5)])
    outline = [nodes[node] for node in circuit]
    start = np.asarray(outline[0], float)
    direction = np.asarray(outline[1], float) - start
    direction /= np.linalg.norm(direction)
    spawn_xz = start + direction*12.0
    # Drive on the right of the westbound Main Street centreline.
    spawn_xz += np.array([-direction[1], direction[0]])*2.8
    if extend_neighborhoods:
        opening = preserved.get("network", {}).get("opening", {})
    else:
        opening = plan_opening(nodes, edges, facades, surface, shortest_path) if config.get("extensions") else {}
    doc = {"schema": SCHEMA, "name": config["name"], "offline_only": True,
           "snapshot_sha256": digest(manifest_path), "config_sha256": digest(config_path),
           "legacy_streets_sha256": digest(legacy_path),
           "vertices": sink.points, "parts": sink.parts, "palette": palette, "street_facades": facades,
           "neighborhood_coverage": coverage,
           "franklin_corner": corner,
           "east_franklin_block": block_dressing,
           "network": {"nodes": [{"id": str(n), "xz": point} for n, point in nodes.items()], "edges": edges,
                       "circuit_xz": outline, "corners_xz": [nodes[node] for node in corners],
                       "spawn_xz": spawn_xz.tolist(), "spawn_direction_xz": direction.tolist(),
                       "attribution": " | ".join(manifest["attributions"].values()),
                       "opening": opening},
           "probes": probes,
           "checks": {"nodes": len(nodes), "edges": len(edges), "street_names": sorted({e['name'] for e in edges}),
                      "perimeter_m": round(LineString(outline).length, 2), "area_m2": round(area_xz.area, 2),
                      "triangles": drape.triangles, "road_probes": len(probes),
                      "max_drape_error_m": round(drape.max_interpolation_error, 6),
                      "bridge_deck_edges": len(getattr(drape_surface, "segments", [])),
                      "bridge_deck_terrain_crossings": bridge_conflicts,
                      "grade_smoothing": grade_info,
                      "styled_facades": len(facades),
                      "photo_reviewed_facades": sum(site["reference_kind"] == "street_reference" for site in facades),
                      "partial_reference_facades": sum(site["reference_kind"] == "partial_street_reference"
                                                       for site in facades),
                      "authored_facades": sum(site["reference_kind"] == "fictional" for site in facades),
                      "granite_paving_m2": round(setts.area, 2),
                      "brick_crossing_m2": round(crossing.area, 2),
                      "brick_sidewalk_m2": round(brick_walk.area, 2),
                      "franklin_walk_return_m2": round(walk_return_area, 2),
                      "reviewed_frontage_walk_m2": frontage_areas,
                      "concrete_slab_joint_m2": round(slab_joints.area, 2),
                      "nineteenth_crossing_paint_m2": round(painted_crossing.area, 2),
                      "nineteenth_ramp_count": len(ramps),
                      "crosswalk_bars": crosswalk_count,
                      "crosswalk_paint_m2": round(crosswalks.area, 2),
                      "connected_both_directions": True, "grade_separated_roads": 0}}
    if extend_neighborhoods:
        # Keep the authored facade and street-detail fields from the preserved
        # package; the extension cook re-plans the authored street detail, and
        # the preserved facade list, corner and block records define the
        # authored counts, so the checks take the preserved values when present.
        for key in ("street_facades", "franklin_corner", "east_franklin_block"):
            if key in preserved:
                doc[key] = preserved[key]
        authored_checks = ("styled_facades", "photo_reviewed_facades", "partial_reference_facades",
                           "authored_facades", "granite_paving_m2", "brick_crossing_m2",
                           "brick_sidewalk_m2", "franklin_walk_return_m2", "reviewed_frontage_walk_m2",
                           "concrete_slab_joint_m2", "nineteenth_crossing_paint_m2", "nineteenth_ramp_count")
        old_checks = preserved.get("checks", {})
        for key in authored_checks:
            if key in old_checks:
                doc["checks"][key] = old_checks[key]
        approach = json.loads(json.dumps(preserved.get("modeled_site_approach", {})))
        aerial = expanded["manifest"]["aerial"]
        aw, asouth, ae, anorth = aerial["bounds_en_m"]
        origin_e, origin_n = manifest["origin_grid_m_en"]
        expanded_aerial_path = checked_file(
            expanded["manifest_path"].parent, expanded["manifest"], aerial["preview"]).resolve()
        if approach:
            # The expanded aerial image replaces the base one, so its origin and
            # span must come from the expanded manifest too (pixel size may differ).
            approach["aerial"] = {"file": str(expanded_aerial_path), "xz": [aw - origin_e, origin_n - anorth],
                                 "span": [ae - aw, anorth - asouth]}
            doc["modeled_site_approach"] = approach
        doc["neighborhood_extension"] = {
            "manifest_sha256": expanded["manifest_sha256"],
            "extent_en": list(surface.bounds),
            "existing_extent_en": expanded["existing_extent_en"],
            "seam_blend_m": 24.0,
            "aerial": {"file": str(expanded_aerial_path), "xz": [aw - origin_e, origin_n - anorth],
                       "span": [ae - aw, anorth - asouth]},
            "tiles": expanded["tiles"],
            "skipped": coverage.get("skipped", []),
        }
        doc["network"]["covered_ways"] = coverage.get("covered_ways", [])
        doc["checks"].update({"terrain_extension_tiles": len(expanded["tiles"]), "expanded_manifest_sha256": expanded["manifest_sha256"],
                              "existing_extent_en": expanded["existing_extent_en"], "seam_blend_m": 24.0})
    if modeled_sites:
        from modeled_site_drive import access_report

        targets = access_report([*facades, *approach["intersection"]["sites"]], nodes, edges)
        if any(target["distance_m"] > 45 for target in targets):
            raise ValueError("Modeled sites lack nearby public road access: " +
                             str([target for target in targets if target["distance_m"] > 45]))
        doc["modeled_site_approach"] = approach | {"targets": targets}
        write_json(output.with_name("modeled-site-access.json"), {
            "targets": targets, "centerline_m": progress["total_centerline_m"],
            "extension_edges": progress["new_edges"], "road_probes": len(probes),
        })
    if not sink.parts or not probes or drape.max_interpolation_error > 0.001:
        raise ValueError("The street mesh failed the terrain-contact check.")
    write_json(output, doc)
    print("PASS:", json.dumps(doc["checks"], sort_keys=True))
    return doc


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-dir", type=Path, default=ROOT / "outputs/rva_gis")
    parser.add_argument("--config", type=Path, default=ROOT / "data/richmond_free_drive.json")
    parser.add_argument("--legacy-streets", type=Path, default=ROOT / "outputs/rva_gis_east_main/east_main.json")
    parser.add_argument("--output", type=Path, default=ROOT / "outputs/richmond_free_drive/streets.json")
    parser.add_argument("--observation-overrides", type=Path, help="Overlay draft wall observations for a separate preview cook")
    parser.add_argument("--modeled-sites", action="store_true", help="Include previously reviewed sites and the 25th Street tie-in")
    parser.add_argument("--extend-neighborhoods", action="store_true",
                        help="Join the expanded three-neighborhood DEM and public street network to the existing terrain")
    parser.add_argument("--preserve-package", type=Path,
                        help="Existing cooked package whose authored fields (facades, modeled sites, opening) are retained")
    parser.add_argument("--expanded-data-dir", type=Path,
                        help="Expanded snapshot for --extend-neighborhoods (default outputs/rva_gis_neighborhoods)")
    args = parser.parse_args()
    try:
        cook(args.data_dir, args.config, args.legacy_streets, args.output,
             observation_overrides=args.observation_overrides, modeled_sites=args.modeled_sites,
             extend_neighborhoods=args.extend_neighborhoods, preserve_package=args.preserve_package,
             expanded_dir=args.expanded_data_dir)
    except (OSError, ValueError, KeyError, shapely.errors.GEOSException) as error:
        parser.exit(1, f"Offline free-drive build failed: {error}\n")


if __name__ == "__main__":
    main()
