"""Derive bounded frontage infill from the actual cooked pavement boundaries."""
import math

import numpy as np
from shapely.geometry import LineString, Point, Polygon, shape, mapping
from shapely.ops import transform, unary_union
from shapely import get_parts


def pavement_geometry(streets, predicate):
    points = streets["vertices"]
    triangles = []
    for part in streets["parts"].values():
        for material, faces in part.items():
            if not predicate(material):
                continue
            for face in faces:
                polygon = Polygon([(points[i][0], points[i][2]) for i in face])
                if polygon.is_valid and polygon.area > 1e-7:
                    triangles.append(polygon)
    return unary_union(triangles)


def frontage_polygon(wall, walks, forbidden, max_depth):
    a, b, normal = map(np.asarray, (wall["a_xz"], wall["b_xz"], wall["outward_xz"]))
    count = max(2, math.ceil(wall["length_m"]/.75))
    samples = []
    for u in np.linspace(0, 1, count+1):
        at = a+(b-a)*u
        ray = LineString([at, at+normal*max_depth])
        hit = ray.intersection(walks)
        if hit.is_empty:
            samples.append(None)
            continue
        # The nearest supported edge is the shared walk/apron boundary.
        from shapely.ops import nearest_points
        point = nearest_points(Point(at), hit)[1]
        distance = Point(at).distance(point)
        samples.append((at, at+normal*(distance+.015)))
    strips = []
    for left, right in zip(samples, samples[1:]):
        if left is None or right is None:
            continue
        polygon = Polygon([left[0], right[0], right[1], left[1]])
        if polygon.is_valid and polygon.area > .005:
            strips.append(polygon)
    proposed = unary_union(strips).difference(forbidden).difference(walks)
    # Do not retain islands created by clipping around neighboring footprints.
    pieces = [p for p in get_parts(proposed) if p.area > .02 and p.distance(walks) < .025
              and p.distance(LineString([a,b])) < .025]
    return unary_union(pieces)


def plan_frontages(registry, buildings, streets, config, surface):
    from prepare_richmond_free_drive import Parts
    from station_approach import Drape
    walks = pavement_geometry(streets, lambda m: "walk" in m and "joint" not in m)
    roads = pavement_geometry(streets, lambda m: "road" in m or "asphalt" in m or "curb" in m)
    footprints = unary_union([shape(b["footprint_xz"]) for b in buildings])
    occupied, plans = walks, []
    sink = Parts()
    drape = Drape(sink, surface)
    for fid, frontage in sorted(registry["frontages"].items()):
        bid = frontage["building_id"]
        if bid not in registry["scope_building_ids"]:
            continue
        wall = registry["walls"][frontage["wall_id"]]
        commercial = any(word in frontage["street_name"] for word in ("Main", "Broad"))
        profile_name = "commercial" if commercial else "residential"
        profile = config["street_profiles"][profile_name]
        polygon = frontage_polygon(wall, walks, roads.union(footprints), profile["max_apron_depth_m"])
        polygon = polygon.difference(occupied)
        status = "generated_inferred_infill" if polygon.area > .02 else "existing_pavement_or_no_supported_connection"
        plans.append(dict(frontage, profile=profile_name, status=status, finish=profile["finish"],
                          inferred_area_m2=round(polygon.area, 4), polygon_xz=mapping(polygon),
                          entrance_connection="unknown_until_entrance_is_reviewed",
                          boundary_source="existing cooked walk triangles; original road and curb retained",
                          placement_status="inferred", walk_clearance_m=.27,
                          foundation_edge_xz=[wall["a_xz"],wall["b_xz"]]))
        if polygon.area <= .02:
            continue
        if polygon.intersection(roads).area > .0001 or polygon.intersection(footprints).area > .0001:
            raise ValueError("Frontage overlaps protected geometry: " + fid)
        occupied = occupied.union(polygon)
        sink.active = fid
        # Reuse the existing cell/diagonal terrain draper to avoid planar gaps
        # across Church Hill's grade changes. No new height sampler is invented.
        drape.add(transform(lambda x,z:(x,-z), polygon), profile["finish"], lambda x,n:.27, sealed=True)
    return dict(schema="rva-world-frontages/1", plans=plans, vertices=sink.points, parts=sink.parts,
                inferred=True, no_collision_changes=True, added_area_m2=round(sum(p["inferred_area_m2"] for p in plans), 4),
                max_terrain_interpolation_error_m=drape.max_interpolation_error,
                triangles=drape.triangles, visual_only=True,
                placement_policy="Bounded infill only; entrances, planting and ramps require reviewed evidence")
