"""Choose one two-sided Church Hill block from the existing street graph.

Candidate blocks are the segments between consecutive named-street
intersections on each street (the same graph the game already drives), not
arbitrary distance windows. A block scores on *supported* rowhome frontage: a
wall only counts when a cached, registered panorama has an unblocked sight line
to it, counted separately per side so a one-sided street cannot win.

Ties go to the block closest to St. John's Church. The chosen inventory keeps
every previous coverage verdict, so missing coverage stays visible.
"""
from __future__ import annotations

import hashlib
import json

import numpy as np
from shapely.geometry import LineString, Point, MultiPoint

from . import common, rectify, select_block

MIN_PER_SIDE = 2
ROWHOUSE = ("house", "semidetached_house", "terrace", "residential", "yes")


def _rowhouse(building_type):
    return building_type in ROWHOUSE


def _enu(point):
    return np.array([float(point[0]), -float(point[1])])


def _named_lines():
    """Longest centre line per street name, in area-local coordinates."""
    _, roads = select_block._road_segments()
    lines = {}
    for road in roads:
        coords = np.asarray(road["line"].coords, float)
        if len(coords) < 2:
            continue
        length = float(np.sum(np.linalg.norm(np.diff(coords, axis=0), axis=1)))
        if road["name"] not in lines or length > lines[road["name"]][0]:
            lines[road["name"]] = (length, coords)
    return {name: coords for name, (length, coords) in lines.items()}


def _intersection_stations(line, others):
    """Station of every named-street crossing along one street."""
    stations = []
    for name, other in others.items():
        try:
            intersection = line.intersection(other)
        except Exception:
            continue
        if intersection.is_empty:
            continue
        points = []
        if isinstance(intersection, Point):
            points = [intersection]
        elif isinstance(intersection, MultiPoint):
            points = list(intersection.geoms)
        elif intersection.geom_type == "LineString":
            points = [Point(intersection.coords[0]), Point(intersection.coords[-1])]
        for point in points:
            stations.append((float(line.project(point)), name, point))
    stations.sort()
    # Merge crossings within 2 m (dual carriageways, duplicated centre lines).
    merged = []
    for station, name, point in stations:
        if merged and abs(station - merged[-1][0]) < 2.0:
            if name not in merged[-1][1]:
                merged[-1][1].append(name)
            continue
        merged.append([station, [name], point])
    return merged


def _supported(row):
    return row["n_supported"] > 0


def analyse():
    rows = common.read(common.OUT / "coverage-ranking.json")["walls"]
    church = select_block._st_johns_local(common.area_transform())
    blocks = []
    for block in select_block.network_blocks():
        line = LineString(block["points"])
        direction = _direction(line)
        street_rows = [row for row in rows if row["street"] == block["street"]]
        assigned = {}
        for row in street_rows:
            station = float(line.project(Point(row["mid_xz"])))
            if not -2.0 <= station <= block["block_length_m"] + 2.0:
                continue
            if float(line.distance(Point(row["mid_xz"]))) > 35.0:
                continue
            assigned.setdefault(row["building_id"], []).append((station, row))
        if not assigned:
            continue
        counts = {"left": 0, "right": 0}
        metres = {"left": 0.0, "right": 0.0}
        for key, group in assigned.items():
            building_type = group[0][1]["building_type"]
            if not _rowhouse(building_type):
                continue
            if not any(_supported(row) for _, row in group):
                continue
            station, row = max(group, key=lambda item: item[1]["length_m"])
            side = _side(row, direction)
            counts[side] += 1
            metres[side] += row["length_m"]
        if counts["left"] < MIN_PER_SIDE or counts["right"] < MIN_PER_SIDE:
            continue
        center = line.interpolate(block["block_length_m"] / 2)
        blocks.append(
            {
                "street": block["street"],
                "cross_streets": " – ".join(block["cross_streets"]),
                "block_polyline": block["points"],
                "station_m": block["station_m"],
                "block_length_m": block["block_length_m"],
                "center_xz": [round(center.x, 2), round(center.y, 2)],
                "supported_counts": counts,
                "supported_frontage_m": {k: round(v, 2) for k, v in metres.items()},
                "building_ids": sorted(assigned),
                "distance_to_st_johns_m": round(float(church.distance(center)) if church else 0.0, 1),
            }
        )
    if not blocks:
        raise SystemExit("No two-sided supported street-graph block was found.")
    for block in blocks:
        counts = block["supported_counts"]
        block["score"] = round(
            min(counts["left"], counts["right"]) * 100.0
            + (counts["left"] + counts["right"]) * 10.0
            + sum(block["supported_frontage_m"].values()), 3)
    blocks.sort(key=lambda b: (-b["score"], b["distance_to_st_johns_m"], b["street"]))
    return blocks


def _direction(line):
    coords = np.asarray(line.coords, float)
    direction = _enu(coords[-1]) - _enu(coords[0])
    return direction / np.linalg.norm(direction)


def _side(row, direction):
    offset = _enu(row["mid_xz"]) - _enu(row["road_point_xz"])
    cross = direction[0] * offset[1] - direction[1] * offset[0]
    return "left" if cross > 0 else "right"


def _wall(building, wall_id):
    for wall in building["walls"]:
        if wall["id"] == wall_id:
            return wall
    raise KeyError(wall_id)


def _corner(building, key, street_rows, street, station=None, block=None):
    """A corner row must be a corner building *and* sit at a block end."""
    street_walls = [w for w in building["walls"] if w.get("street_facing") and not w.get("shared")]
    names = {row["street"] for row in street_rows if row["building_id"] == key}
    if not (len(street_walls) >= 2 or len(names) >= 2):
        return False
    if station is None or block is None:
        return True
    return min(abs(station - block[0]), abs(station - block[1])) <= 14.0


def build(limit=12):
    blocks = analyse()
    best = blocks[0]
    street = best["street"]
    rows = common.read(common.OUT / "coverage-ranking.json")["walls"]
    buildings = {b["id"]: b for b in common.load_buildings()}
    line = LineString(best["block_polyline"])
    direction = _direction(line)
    station = lambda point: float(line.project(Point(point)))  # noqa: E731
    selected = []
    for key in best["building_ids"]:
        group = [row for row in rows if row["building_id"] == key and row["street"] == street]
        if not group:
            continue
        building = buildings[key]
        # Prefer a wall that already has a registered rectification: that is the
        # difference between measured evidence and a procedural fallback.
        def wall_rank(row):
            candidate = _wall(building, row["wall_id"])
            frozen = rectify.frozen_identity(key, candidate)
            textured = frozen is not None and frozen.texture.exists()
            # The wall must face the street this block runs along. A corner
            # building's side wall can otherwise win on length alone.
            to_street = np.array([row["road_point_xz"][0] - row["mid_xz"][0],
                                  row["road_point_xz"][1] - row["mid_xz"][1]])
            norm = float(np.linalg.norm(to_street))
            outward = np.asarray(candidate["outward_xz"], float)
            facing = float(np.dot(outward, to_street / norm)) if norm > 1e-6 else -1.0
            return (facing > 0.35, textured, row["n_supported"] > 0, facing, row["length_m"])

        front = max(group, key=wall_rank)
        wall = _wall(building, front["wall_id"])
        frozen = rectify.frozen_identity(key, wall)
        rectified = frozen is not None and frozen.texture.exists()
        supported = max(row["n_supported"] for row in group)
        usable = max((row["supported_views"][0]["visibility"] if row["supported_views"] else 0.0) for row in group)
        wall_station = round(station(front["mid_xz"]), 2)
        corner = _corner(building, key, rows, street, wall_station, (0.0, best["block_length_m"]))
        selected.append(
            {
                "building_id": key,
                "wall_id": front["wall_id"],
                "address": front["address"],
                "tags": {k: building["tags"][k] for k in
                         ("building", "addr:housenumber", "addr:street", "name", "building:material")
                         if k in building["tags"]},
                "building_type": front["building_type"],
                "height_m": front["height_m"],
                "roof_m": front["roof_m"],
                "footprint_hash": hashlib.sha256(
                    json.dumps(building["footprint_xz"], sort_keys=True).encode()
                ).hexdigest()[:16],
                "street": street,
                "address_street_matches_block": (
                    building["tags"].get("addr:street") == street
                    if building["tags"].get("addr:street") else None
                ),
                "side": _side(front, direction),
                "station_m": wall_station,
                "street_distance_m": front["street_distance_m"],
                "road_point_xz": front["road_point_xz"],
                "wall_a_xz": [round(float(v), 3) for v in wall["a_xz"]],
                "wall_b_xz": [round(float(v), 3) for v in wall["b_xz"]],
                "outward_xz": [round(float(v), 4) for v in wall["outward_xz"]],
                "base_m": [round(float(v), 3) for v in wall["base_m"]],
                "wall_length_m": round(common.wall_length(wall), 3),
                "street_facing_verified": front["street_facing_verified"],
                "supported_views": front["supported_views"][:3],
                "n_supported_views": supported,
                "usable_fraction": round(float(usable), 3),
                "residential_estimate": (
                    "likely_rowhouse" if front["building_type"] in ("house", "semidetached_house", "terrace")
                    else "unclassified_row_building"
                ),
                "roles": {
                    "corner": corner,
                    "obstructed": supported == 0,
                    "partially_obstructed": 0 < supported < 3 or usable < 0.85,
                    "sample": False,
                },
                # Visibility and rectification are different facts: a wall can be
                # seen from the street and still have no frozen registered texture.
                "corner": corner,
                "obstructed": supported == 0,
                "partially_obstructed": 0 < supported < 3 or usable < 0.85,
                "all_street_walls": [row["wall_id"] for row in group],
                "coverage_status": "rectified" if rectified else ("views_unrectified" if supported else "no_view"),
                "rectified_wall": frozen.key if rectified else None,
                "evidence_class": (
                    "registered_rectification" if rectified
                    else ("procedural_fallback" if supported else "unsupported")
                ),
            }
        )
    selected.sort(key=lambda row: (row["station_m"]))
    rowhomes = [row for row in selected if _rowhouse(row["building_type"])]
    # Keep supported rows first, but never lose a corner or an obstructed example.
    kept = sorted(rowhomes, key=lambda row: (row["n_supported_views"] == 0, row["station_m"]))[:limit]
    for role in ("corner", "obstructed"):
        if not any(row["roles"][role] for row in kept):
            additions = [row for row in selected if row["roles"][role] and row not in kept]
            if additions:
                kept.append(sorted(additions, key=lambda row: (-row["n_supported_views"], row["station_m"]))[0])
    kept = kept[:limit]
    kept.sort(key=lambda row: row["station_m"])
    for index, row in enumerate(kept):
        row["ordinal"] = index + 1
    # One hero sample per side: strongest usable coverage, addressed frontage first.
    samples = []
    for side in ("left", "right"):
        options = [row for row in kept if row["side"] == side and row["n_supported_views"]]
        if options:
            samples.append(sorted(options, key=lambda row: (
                row["rectified_wall"] is None,
                row["tags"].get("addr:housenumber") is None,
                -row["usable_fraction"], -row["n_supported_views"], row["station_m"]))[0])
    for row in samples:
        row["roles"]["sample"] = True
    per_side_order = {}
    for side in ("left", "right"):
        numbers = []
        for row in sorted((r for r in kept if r["side"] == side), key=lambda r: r["station_m"]):
            try:
                numbers.append(int(row["tags"].get("addr:housenumber", "")))
            except ValueError:
                numbers.append(None)
        pairs = [(a, b) for a, b in zip(numbers, numbers[1:]) if a is not None and b is not None]
        increasing = all(b >= a for a, b in pairs) if pairs else None
        decreasing = all(b <= a for a, b in pairs) if pairs else None
        direction = "increasing" if increasing else ("decreasing" if decreasing else None)
        per_side_order[side] = {"numbers": numbers, "direction": direction,
                                "verdict": "pass" if direction else ("unaddressed" if not pairs else "review")}
    monotonic = all(entry["verdict"] != "review" for entry in per_side_order.values())
    sides = {side: [row["building_id"] for row in kept if row["side"] == side] for side in ("left", "right")}
    result = {
        "schema": "rva-facade-pilot/block/1",
        "street": street,
        "cross_streets": best["cross_streets"],
        "block_station_m": best["station_m"],
        "block_polyline": best["block_polyline"],
        "block_length_m": best["block_length_m"],
        "block_center_xz": best["center_xz"],
        "score": best["score"],
        "score_definition": "min(left,right) supported rowhomes * 100 + supported rowhomes * 10 + supported frontage metres",
        "distance_to_st_johns_m": best["distance_to_st_johns_m"],
        "supported_counts": best["supported_counts"],
        "supported_frontage_m": best["supported_frontage_m"],
        "sides": sides,
        "missing_coverage_by_side": {
            side: [
                {
                    "wall_id": row["wall_id"],
                    "address": row["address"],
                    "building_id": row["building_id"],
                    "supported_views": row["n_supported_views"],
                    "reason": ("no frozen registered rectification" if row["n_supported_views"]
                               else "no unblocked cached view"),
                    "evidence_class": row["evidence_class"],
                }
                for row in kept if row["side"] == side and row["rectified_wall"] is None
            ]
            for side in ("left", "right")
        },
        "missing_coverage_summary": {
            side: {
                "rows_without_rectification": sum(
                    1 for row in kept if row["side"] == side and row["rectified_wall"] is None),
                "rows_in_inventory": sum(1 for row in kept if row["side"] == side),
            }
            for side in ("left", "right")
        },
        "orientation_convention": "left/right measured looking along the OSM centre-line direction (increasing station), in ENU; outward_xz is the wall normal in the area frame (x east, z south)",
        "address_order": {
            "per_side": per_side_order,
            "verdict": "pass" if monotonic else "review",
            "note": "Street numbers are checked per side because a two-sided block reads in opposite directions from a single walking axis.",
        },
        "inventory": kept,
        "excluded_from_inventory": [row for row in selected if row not in kept],
        "block_candidates": blocks,
        "panoramas_cached": common.read(common.OUT / "coverage-ranking.json")["panoramas_cached"],
        "coverage_source": "cached Mapillary panoramas only (no acquisition)",
    }
    common.write(common.OUT / "inventory.json", result)
    return result


if __name__ == "__main__":
    result = build()
    print(result["street"], result["cross_streets"], result["score"],
          result["distance_to_st_johns_m"], "m from St John's")
    print("address order:", result["address_order"]["verdict"],
          {side: entry["direction"] for side, entry in result["address_order"]["per_side"].items()})
    for row in result["inventory"]:
        print(row["ordinal"], row["side"], row["building_id"], row["address"],
              row["n_supported_views"], row["usable_fraction"], row["roles"])
