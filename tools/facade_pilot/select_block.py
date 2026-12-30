"""Select the best two-sided Church Hill block from cached coverage alone.

Ranking uses only the locked footprint/wall inventory, the cached panorama
metadata and the registered SfM poses. No new imagery is requested: a wall with
no cached camera is recorded as missing coverage, never estimated.
"""
from __future__ import annotations

import math

import numpy as np
from shapely.geometry import LineString, Point, shape
from shapely.ops import nearest_points, transform as shapely_transform
from shapely.prepared import prep

from . import common, rectify

ST_JOHNS = "osm/way/400327565"
ROWHOUSE_TYPES = ("house", "semidetached_house", "terrace", "residential", "yes")


def _road_segments():
    """Named street centre lines in area-local metres."""
    area = common.load_area()
    local = common.area_transform()
    rows = []
    for feature in common.read(common.ROOT / "outputs/rva_gis/rva_roads.geojson")["features"]:
        tags = feature["properties"].get("tags", {})
        if tags.get("highway") in (None, "footway", "steps", "service", "path"):
            continue
        points = feature["properties"].get("centerline_local_xz_m")
        if not points and feature["geometry"]["type"] == "LineString":
            points = [list(local(lon, lat)) for lon, lat in feature["geometry"]["coordinates"]]
        if not points or len(points) < 2:
            continue
        rows.append(
            {
                "name": tags.get("name") or "unnamed",
                "highway": tags.get("highway"),
                "line": LineString(points),
                "osm_id": feature["properties"].get("osm_id"),
            }
        )
    return area, rows


def network_blocks():
    """Street-graph blocks between named intersections, from the game's own graph.

    Returns dicts with the street name, the cross streets at each end, the block
    polyline in area-local metres and the cumulative station of both ends.
    """
    network = common.read(common.ROOT / "outputs/development/cache/streets.json")["network"]
    nodes = {str(node["id"]): np.asarray(node["xz"], float) for node in network["nodes"]}
    edges = network["edges"]
    names_at = {}
    for edge in edges:
        for endpoint in (str(edge["a"]), str(edge["b"])):
            names_at.setdefault(endpoint, set()).add(edge["name"])
    junctions = {node for node, names in names_at.items() if len(names) > 1}
    by_name = {}
    for edge in edges:
        by_name.setdefault(edge["name"], []).append(edge)
    blocks = []
    for name, group in sorted(by_name.items()):
        adjacency = {}
        for edge in group:
            a, b = str(edge["a"]), str(edge["b"])
            adjacency.setdefault(a, []).append(b)
            adjacency.setdefault(b, []).append(a)
        # Walk the chain from an endpoint that is not a through-node in this street.
        starts = [node for node, peers in adjacency.items() if len(peers) == 1]
        start = sorted(starts)[0] if starts else sorted(adjacency)[0]
        chain = [start]
        used = set()
        current = start
        while True:
            options = [
                peer for peer in adjacency.get(current, [])
                if (current, peer) not in used and (peer, current) not in used
            ]
            if not options:
                break
            nxt = sorted(options)[0]
            used.add((current, nxt))
            used.add((nxt, current))
            chain.append(nxt)
            current = nxt
            if current == start and len(chain) > 2:
                break
        points = [nodes[node] for node in chain if node in nodes]
        if len(points) < 2:
            continue
        stations = [0.0]
        for first, second in zip(points, points[1:]):
            stations.append(stations[-1] + float(np.linalg.norm(second - first)))
        marks = [index for index, node in enumerate(chain) if node in junctions]
        if chain[0] in junctions and 0 not in marks:
            marks.insert(0, 0)
        if chain[-1] in junctions and len(chain) - 1 not in marks:
            marks.append(len(chain) - 1)
        for first, second in zip(marks, marks[1:]):
            if second - first < 1:
                continue
            length = stations[second] - stations[first]
            if length < 20.0:
                continue
            blocks.append(
                {
                    "street": name,
                    "cross_streets": [sorted(names_at.get(chain[first], {name}) - {name})[0] or "junction",
                                      sorted(names_at.get(chain[second], {name}) - {name})[0] or "junction"],
                    "points": [points[index].tolist() for index in range(first, second + 1)],
                    "station_m": [round(stations[first], 3), round(stations[second], 3)],
                    "block_length_m": round(length, 2),
                    "start_node": chain[first],
                    "end_node": chain[second],
                }
            )
    return blocks


def _st_johns_local(local):
    for feature in common.read(common.ROOT / "outputs/rva_gis/rva_buildings.geojson")["features"]:
        if feature["id"] == ST_JOHNS:
            polygon = shapely_transform(local, shape(feature["geometry"]))
            return polygon.representative_point()
    return None


def _nearest_street(mid, roads, limit=45.0):
    best = None
    for road in roads:
        point = nearest_points(Point(mid), road["line"])[1]
        distance = float(Point(mid).distance(point))
        if distance <= limit and (best is None or distance < best[0]):
            best = (distance, road, np.asarray(point.coords[0]))
    return best


def wall_coverage(wall, building_id, panos, poses, footprints, limit=6, max_distance=85.0):
    """Cheap candidate filter, then sight-line tests on the strongest six views."""
    local = common.area_transform()
    a, b = np.asarray(wall["a_xz"], float), np.asarray(wall["b_xz"], float)
    mid = (a + b) / 2
    outward = np.asarray(wall["outward_xz"], float)
    candidates = []
    for pano_id, pano in panos.items():
        pose = poses.get(pano_id)
        if not pose:
            continue
        enu = np.asarray(pose["C"], float)
        # Vendor ENU is translated per building; use the pano GPS as an
        # origin-free check here and keep the precise pose for rectification.
        geometry = pano.get("computed_geometry") or pano.get("geometry")
        if not geometry:
            continue
        camera = local(*geometry["coordinates"][:2])
        delta = camera - mid
        distance = float(np.linalg.norm(delta))
        if not 4.0 < distance < max_distance:
            continue
        frontality = float(delta @ outward / distance)
        if frontality < 0.15:
            continue
        length = common.wall_length(wall)
        width_deg = math.degrees(
            math.atan2(abs((a - camera)[0] * (b - camera)[1] - (a - camera)[1] * (b - camera)[0]),
                       float((a - camera) @ (b - camera)))
        )
        candidates.append(
            {
                "pano_id": pano_id,
                "distance_m": distance,
                "frontality": frontality,
                "span_px": (pano.get("width") or 11000) * width_deg / 360.0,
                "width_deg": width_deg,
                "camera": camera,
            }
        )
    candidates.sort(key=lambda row: -(row["frontality"] ** 2) * row["span_px"] / max(row["distance_m"], 1))
    supported = []
    for candidate in candidates[:limit]:
        # Approximate pose: camera at 2.5 m above the wall's mid grade.
        view = _proxy_view(candidate, wall, poses[candidate["pano_id"]])
        fraction = rectify.visibility_fraction(view, wall, footprints, building_id)
        if fraction > 0.0:
            supported.append(
                {
                    "pano_id": candidate["pano_id"],
                    "distance_m": round(candidate["distance_m"], 2),
                    "frontality": round(candidate["frontality"], 4),
                    "visibility": fraction,
                    "span_px": round(candidate["span_px"], 1),
                }
            )
    supported.sort(key=lambda row: -(row["frontality"] ** 2) * row["visibility"])
    return supported


class _Proxy:
    def __init__(self, frame):
        self.frame = frame


def _proxy_view(candidate, wall, pose):
    camera = np.array([candidate["camera"][0], candidate["camera"][1],
                       float(np.mean(wall["base_m"])) + 2.5])
    return _Proxy(camera)


def analyse(ppm=common.DEFAULT_PPM):
    area = common.load_area()
    local = common.area_transform()
    buildings = common.load_buildings()
    panos = common.load_panoramas()
    poses = common.load_poses()
    footprints = rectify.load_footprints_metric()
    _, roads = _road_segments()
    church = _st_johns_local(local)
    rows = []
    for building in buildings:
        for wall in building["walls"]:
            if wall.get("ring", 0) != 0 or not wall.get("street_facing") or wall.get("shared"):
                continue
            if common.wall_length(wall) < 3.0:
                continue
            mid = (np.asarray(wall["a_xz"]) + np.asarray(wall["b_xz"])) / 2
            street = _nearest_street(mid, roads)
            if street is None:
                continue
            distance, road, road_point = street
            direction = np.asarray(road["line"].coords[-1]) - np.asarray(road["line"].coords[0])
            offset = mid - np.asarray(road["line"].coords[0])
            side = float(direction[0] * offset[1] - direction[1] * offset[0])
            coverage = wall_coverage(wall, building["id"], panos, poses, footprints)
            rows.append(
                {
                    "building_id": building["id"],
                    "wall_id": wall["id"],
                    "address": _address(building),
                    "building_type": building["tags"].get("building"),
                    "height_m": round(float(building["height_m"]), 2),
                    "roof_m": round(float(building["roof_m"]), 2),
                    "length_m": round(common.wall_length(wall), 2),
                    "street": road["name"],
                    "street_distance_m": round(distance, 2),
                    "road_point_xz": [round(float(road_point[0]), 2), round(float(road_point[1]), 2)],
                    "side": "south_east" if side < 0 else "north_west",
                    "mid_xz": [round(float(mid[0]), 2), round(float(mid[1]), 2)],
                    "supported_views": coverage,
                    "n_supported": len(coverage),
                    "best_span_px": coverage[0]["span_px"] if coverage else 0.0,
                    "street_facing_verified": bool(
                        np.dot(np.asarray(wall["outward_xz"]), road_point - mid) > 0
                    ),
                }
            )
    streets = {}
    for row in rows:
        streets.setdefault(row["street"], []).append(row)
    ranking = []
    for name, walls in streets.items():
        group = {"walls": walls}
        sides = {}
        for row in group["walls"]:
            entry = sides.setdefault(row["side"], {"walls": 0, "supported": 0, "span_px": 0.0})
            entry["walls"] += 1
            if row["n_supported"]:
                entry["supported"] += 1
                entry["span_px"] += row["best_span_px"]
        if len(sides) < 2:
            continue
        two_sided = sum(entry["supported"] for entry in sides.values())
        center = np.mean([row["mid_xz"] for row in group["walls"]], axis=0)
        ranking.append(
            {
                "street": name,
                "sides": sides,
                "supported_walls": two_sided,
                "walls": len(group["walls"]),
                "both_sides_supported": all(entry["supported"] for entry in sides.values()),
                "centroid_xz": [round(float(v), 2) for v in center],
                "distance_to_st_johns_m": round(float(church.distance(Point(center))) if church else 0.0, 1),
            }
        )
    ranking.sort(
        key=lambda row: (row["both_sides_supported"], row["supported_walls"],
                         -row["distance_to_st_johns_m"]),
        reverse=True,
    )
    common.write(common.OUT / "coverage-ranking.json",
                 {"schema": "rva-facade-pilot/coverage/1", "walls": rows, "streets": ranking,
                  "panoramas_cached": len(panos), "poses_registered": len(poses)})
    return ranking, rows, church


def _address(building):
    tags = building["tags"]
    number = tags.get("addr:housenumber")
    street = tags.get("addr:street")
    if number and street:
        return f"{number} {street}"
    name = tags.get("name")
    return name or "unaddressed"


if __name__ == "__main__":
    ranking, rows, church = analyse()
    for entry in ranking:
        print(entry["street"], entry["supported_walls"], "/", entry["walls"],
              "both sides:", entry["both_sides_supported"],
              "st johns", entry["distance_to_st_johns_m"], entry["sides"])
