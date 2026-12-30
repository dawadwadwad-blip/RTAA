"""Cook the Richmond driving area using only the saved GIS snapshot.

Python, NumPy and Shapely are build tools, never game dependencies. No network
clients are imported or used. Stable OSM node IDs define intersections; paths on
bridges, tunnels, private roads and pedestrian streets are excluded.
"""

import argparse
from collections import defaultdict
import hashlib
import heapq
import json
import math
from pathlib import Path

import numpy as np
import shapely
from shapely.geometry import LineString, Point, Polygon, box, shape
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


def extend_network(features, config, original, scope):
    nodes, base_edges, corners, circuit, _ = original
    nodes = nodes.copy()
    neighborhoods, terrain, snapshot = scope
    district = shapely.union_all(list(neighborhoods.values())).buffer(6.0)
    existing = {edge["id"] for edge in base_edges}
    candidates, skipped = [], []
    for props, ids, points in road_feature_rows(features):
        tags = props["tags"]
        if tags.get("highway") not in PUBLIC_STREETS or not ground_road(tags):
            continue
        name = tags.get("name", "Unnamed public street")
        width = float(config["road_width_m"].get(name, config["default_road_width_m"]))
        margin = width / 2 + config["sidewalk_width_m"] + 0.25
        supported = terrain.buffer(-margin)
        forward, backward = ["car" in modes for modes in permitted_directions(tags)]
        for index, (a, b) in enumerate(zip(ids, ids[1:])):
            id_ = f"osm/way/{props['osm_id']}/{index}"
            line = LineString(points[index:index+2])
            if id_ in existing or a == b or line.length < 0.01 or not district.intersects(line):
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
    combined = base_edges + candidates
    connected = reachable(corners[0], combined) & reachable(corners[0], combined, reverse=True)
    added = []
    for edge in candidates:
        if edge["a"] in connected and edge["b"] in connected:
            added.append(edge)
        else:
            skipped.append({"id": edge["id"], "street": edge["name"], "reason": "no_round_trip_from_spawn"})

    def distance(edge):
        return math.dist(nodes[edge["a"]], nodes[edge["b"]])

    edges = base_edges + added
    report = {
        "baseline_edges": len(base_edges), "added_edges": len(added),
        "added_centerline_m": round(sum(map(distance, added)), 1),
        "total_centerline_m": round(sum(map(distance, edges)), 1),
        "added_edge_ids": [edge["id"] for edge in added],
        "skipped": sorted(skipped, key=lambda edge: edge["id"]),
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


def cook(folder, config_path, legacy_path, output, *, observation_overrides=None, modeled_sites=False):
    config = read_json(config_path)
    if config.get("schema") != "rva-free-drive-area/1":
        raise ValueError("Unsupported free-drive area configuration.")
    manifest_path = folder / "rva_gis_manifest.json"
    manifest = read_json(manifest_path)
    surface = read_surface(folder, manifest)
    features = read_json(checked_file(folder, manifest, "rva_roads.geojson"))["features"]
    base_network = plan_network(features, config)
    nodes, edges, corners, circuit, area_xz = base_network
    coverage = {}
    if "neighborhoods" in config:
        scope = neighborhood_scope(config_path.with_name(config["neighborhoods"]), manifest, surface)
        nodes, edges, corners, circuit, coverage = extend_network(
            features, config, (nodes, edges, corners, circuit, area_xz), scope)
    approach = {}
    if modeled_sites:
        from modeled_site_drive import FRONTAGE_DRESSING, extend_surface, intersection_sites, merge_reviews

        extra_folder = ROOT / "outputs/rva_gis_neighborhoods"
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
    details = config.get("street_detail")
    facades = []
    setts = Polygon()
    palette = dict(streets["palette"])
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
    sink = Parts()
    drape = Drape(sink, surface)
    west, south, east, north = roads.buffer(2.1).bounds
    tile = config["tile_m"]
    for y in range(math.floor(south/tile), math.floor(north/tile)+1):
        for x in range(math.floor(west/tile), math.floor(east/tile)+1):
            sink.active = f"free_drive_{x}_{y}"
            region = box(x*tile, y*tile, (x+1)*tile, (y+1)*tile)
            for name, polygon, height, sealed in (
                    ("corridor_road", new_asphalt, 0.125, False),
                    ("corridor_setts", setts, 0.125, False),
                    ("corridor_crossing", crossing, 0.125, False),
                    ("corridor_border", borders, 0.125, False),
                    ("corridor_curb", curbs, 0.27, True),
                    ("corridor_walk", walks, 0.27, True),
                    ("corridor_slab_joint", slab_joints, 0.282, False),
                    ("corridor_brick_walk", brick_walk, 0.27, True),
                    ("corridor_painted_crossing", painted_crossing, 0.155, False),
                    ("corridor_yellow", stripes, 0.141, False)):
                drape.add(polygon.intersection(region), name, lambda *_args, h=height: h, sealed=sealed)
            for polygon, height in ramps:
                drape.add(polygon.intersection(region), "corridor_curb_ramp", height, sealed=True)
    # Probe points are independent of the cooked triangle stream.
    probes = []
    for edge, line in zip(edges, lines):
        for distance in np.arange(0, line.length, 4.0):
            point = line.interpolate(distance)
            # Existing Main Street is independently checked by verify_streamed_shift.gd.
            if legacy_road.covers(point):
                continue
            probes.append([round(point.x, 5), round(surface.height(point.x, point.y)+0.125, 5), round(-point.y, 5)])
    outline = [nodes[node] for node in circuit]
    start = np.asarray(outline[0], float)
    direction = np.asarray(outline[1], float) - start
    direction /= np.linalg.norm(direction)
    spawn_xz = start + direction*12.0
    # Drive on the right of the westbound Main Street centreline.
    spawn_xz += np.array([-direction[1], direction[0]])*2.8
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
                      "connected_both_directions": True, "grade_separated_roads": 0}}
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
    args = parser.parse_args()
    try:
        cook(args.data_dir, args.config, args.legacy_streets, args.output,
             observation_overrides=args.observation_overrides, modeled_sites=args.modeled_sites)
    except (OSError, ValueError, KeyError, shapely.errors.GEOSException) as error:
        parser.exit(1, f"Offline free-drive build failed: {error}\n")


if __name__ == "__main__":
    main()
