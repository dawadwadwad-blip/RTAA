"""Fit manually reviewed streetscape details to the saved building shells."""

import math

import numpy as np
from pyproj import Transformer
from shapely import intersects_xy
from shapely.geometry import LineString, Polygon, shape
from shapely.ops import split, transform, triangulate

from build_rva_3d_blocks import DISTRICTS, Terrain, building_height, chunk_id, footprint_profile


def upper_frontage_shell(outline, edge, prior_top, fitted_top):
    """Close the upper volume at the mapped corner where the lower annex starts."""
    a, b = np.array(outline[edge]), np.array(outline[(edge + 1) % len(outline)])
    polygon = Polygon(outline)
    tangent = (b - a) / np.linalg.norm(b - a)
    reach = polygon.length
    across = np.array([-tangent[1], tangent[0]]) * reach
    parts = split(polygon, LineString([b - across, b + across])).geoms
    face = LineString([a, b])
    matches = [part for part in parts if part.buffer(.001).covers(face)]
    if len(matches) != 1 or len(parts) < 2:
        raise ValueError("Could not separate the taller frontage from the adjoining annex")
    volume = matches[0]
    roof_faces = [triangle for triangle in triangulate(volume) if volume.covers(triangle)]
    if not math.isclose(sum(triangle.area for triangle in roof_faces), volume.area, abs_tol=.005):
        raise ValueError("The fitted upper roof does not cover its footprint")

    def raised(point, height):
        return [point[0], height, point[1]]

    roof = [[raised(point, fitted_top) for point in list(triangle.exterior.coords)[:3]]
            for triangle in roof_faces]
    walls = []
    ring = list(volume.exterior.coords)
    for start, end in zip(ring, ring[1:]):
        low_a, low_b = raised(start, prior_top - .008), raised(end, prior_top - .008)
        high_a, high_b = raised(start, fitted_top), raised(end, fitted_top)
        walls.extend([[low_a, high_b, low_b], [low_a, high_a, high_b]])
    return {"prior_roof_m": prior_top, "roof_m": fitted_top, "reference_edge": edge,
            "surfaces": {"#a3a39b": walls, "#53555a": roof}}


def shed_frontage_shell(outline, edge, prior_top, fitted_top, *, flat=False):
    """Extend a surveyed frontage over its original footprint."""
    polygon = Polygon(outline)
    start, end = np.array(outline[edge]), np.array(outline[(edge + 1) % len(outline)])
    tangent = (end - start) / np.linalg.norm(end - start)
    inward = np.array([-tangent[1], tangent[0]])
    if np.dot(np.array(polygon.centroid.coords[0]) - start, inward) < 0:
        inward = -inward
    distances = (np.array(outline) - start) @ inward
    depth = float(distances.max())
    if depth <= 0 or distances.min() < -0.01:
        raise ValueError("The shed roof needs a frontage on the outside of the footprint")
    triangles = [triangle for triangle in triangulate(polygon) if polygon.covers(triangle)]
    if not math.isclose(sum(triangle.area for triangle in triangles), polygon.area, abs_tol=.005):
        raise ValueError("The shed roof triangles do not cover its footprint")

    def upper(point):
        ratio = float(np.clip(np.dot(np.array(point) - start, inward) / depth, 0.0, 1.0))
        return [point[0], fitted_top if flat else fitted_top + ratio * (prior_top - fitted_top), point[1]]

    roof = [[upper(point) for point in list(triangle.exterior.coords)[:3]] for triangle in triangles]
    walls = []
    for a, b in zip(outline, outline[1:] + outline[:1]):
        base_a = [a[0], prior_top - .008, a[1]]
        base_b = [b[0], prior_top - .008, b[1]]
        walls.extend([[base_a, upper(b), base_b], [base_a, upper(a), upper(b)]])
    return {"roof_m": fitted_top, "surfaces": {"#784a40": walls, "#53555a": roof}}


def plan_facades(config, manifest, buildings, heightmap, visual_observations=None):
    visual_observations = visual_observations or {}
    project = Transformer.from_pipeline(manifest["source_projection"])
    grid = manifest["heightmap"]
    width, height = grid["size_px"]
    terrain = Terrain(grid, np.fromfile(heightmap, dtype="<u2").reshape(height, width), np)
    origin_e, origin_n = manifest["origin_grid_m_en"]
    origin_y = manifest["origin_elevation_m"]
    anchors = {name: project.transform(*point) for name, point in DISTRICTS.items()}
    indexed = {row["id"]: row for row in buildings}
    result = []
    for spec in config["facades"]:
        feature = indexed[spec["id"]]
        polygon = transform(project.transform, shape(feature["geometry"]))
        if polygon.geom_type != "Polygon" or not polygon.is_valid:
            raise ValueError(f"Reviewed feature no longer has a valid polygon: {spec['id']}")
        edges = list(polygon.exterior.coords)
        center = polygon.representative_point().coords[0]
        district = min(anchors, key=lambda name: math.dist(center, anchors[name]))
        # The saved building bundle uses this grid and neighborhood assignment.
        cell = chunk_id(district, math.floor((center[0] - origin_e) / 504),
                        math.floor((center[1] - origin_n) / 504))
        grade, _ = footprint_profile(polygon, terrain, intersects_xy)
        height_m, height_source = building_height(feature["properties"]["tags"], district, polygon.area)
        top = float(grade + height_m - origin_y)
        walls = []
        for index in spec["walls"]:
            a, b = np.array(edges[index]), np.array(edges[index + 1])
            tangent = (b - a) / np.linalg.norm(b - a)
            outward = np.array([tangent[1], -tangent[0]]) * (1 if polygon.exterior.is_ccw else -1)
            midpoint = (a + b) / 2
            base = float(terrain.sample(*terrain.pixels(*midpoint)) - origin_y)
            width_m = float(np.linalg.norm(b - a))
            wall = {"center_xz": [midpoint[0] - origin_e, origin_n - midpoint[1]],
                    "outward_xz": [outward[0], -outward[1]],
                    "base_m": base, "top_m": top, "width_m": width_m,
                    "ground_left_m": float(terrain.sample(*terrain.pixels(*a)) - origin_y),
                    "ground_right_m": float(terrain.sample(*terrain.pixels(*b)) - origin_y),
                    "entrance": index == spec.get("entrance_wall"),
                    "side_entry": index == spec.get("side_entry_wall"),
                    "walk_depth_m": spec.get("walk_depths_m", {}).get(str(index), 0),
                    "downspouts": spec.get("downspouts", {}).get(str(index), [])}
            wall_style = spec.get("wall_styles", {}).get(str(index))
            if wall_style:
                wall["style"] = wall_style
            cladding = spec.get("wall_cladding_depth_m", {}).get(str(index))
            if cladding is not None:
                wall["cladding_depth_m"] = float(cladding)
            observation_id = f"{spec['id']}/ring/0/edge/{index}"
            observation = visual_observations.get(observation_id, {})
            if observation.get("status") == "reviewed" and observation.get("wall_identity") == "confirmed":
                wall["visual_observation"] = observation
            if wall["entrance"] and spec["style"] == "awning_store":
                local_x = width_m * 0.38
                facade_right = np.array([-outward[1], outward[0]])
                # The outer lip of the recessed entry meets the raised brick walk.
                threshold = midpoint + facade_right * local_x + outward * 0.43
                walk_y = float(terrain.sample(*terrain.pixels(*threshold)) - origin_y) + 0.27
                wall["awning_entry"] = {"x_m": local_x, "walk_y_m": walk_y}
            if str(index) in spec.get("panel_counts", {}):
                wall["panel_count"] = spec["panel_counts"][str(index)]
            walls.append(wall)
        site = {"id": spec["id"], "name": spec["name"], "style": spec["style"],
                "reference_kind": spec.get("reference_kind", "street_reference"),
                "chunk": cell, "walls": walls, "roof_m": top,
                "outline_xz": [[x - origin_e, origin_n - y] for x, y in edges[:-1]]}
        if "photo_shed_front_height_m" in spec or "photo_flat_front_height_m" in spec:
            flat = "photo_flat_front_height_m" in spec
            reference_edge = spec["photo_height_wall"]
            front = walls[spec["walls"].index(reference_edge)]
            height = float(spec["photo_flat_front_height_m" if flat else "photo_shed_front_height_m"])
            fitted_top = front["base_m"] + height
            if not 1.0 <= fitted_top - top <= 6.0:
                raise ValueError(f"Photo shed height is outside the supported adjustment for {spec['id']}")
            site["upper_shell"] = shed_frontage_shell(site["outline_xz"], reference_edge, top, fitted_top, flat=flat)
            for wall in walls if flat else [front]:
                wall["top_m"] = fitted_top
        elif "photo_roof_height_m" in spec:
            reference_edge = spec.get("photo_height_wall")
            if reference_edge is None:
                front_grade = min(wall["base_m"] for wall in walls)
            else:
                front_grade = walls[spec["walls"].index(reference_edge)]["base_m"]
            fitted_top = front_grade + float(spec["photo_roof_height_m"])
            photo_stories = spec.get("photo_story_count")
            if fitted_top > top:
                existing_stories = float(feature["properties"]["tags"]["building:levels"]) if height_source == "osm_levels" else 0
                if (height_source != "osm_levels" or not isinstance(photo_stories, int)
                        or photo_stories <= existing_stories or reference_edge is None):
                    raise ValueError(f"A photo height increase needs evidence of missing stories for {spec['id']}")
            if not 1.0 <= abs(top - fitted_top) <= 12.0:
                raise ValueError(f"Photo height is outside the supported shell adjustment for {spec['id']}")
            if fitted_top > top:
                site["upper_shell"] = upper_frontage_shell(site["outline_xz"], reference_edge, top, fitted_top)
                walls[spec["walls"].index(reference_edge)]["top_m"] = fitted_top
            else:
                site["roof_fit"] = {
                    "cell_file": f"buildings_{cell}.scn",
                    "record": {"building_id": spec["id"], "prior_roof_m": top, "roof_m": fitted_top,
                               "area_m2": polygon.area, "outline_xz": site["outline_xz"],
                               "evidence": "photo_frontage_proportion_estimate"},
                    "building": {"roof_m": top,
                                 "footprint_xz": {"coordinates": [site["outline_xz"] + site["outline_xz"][:1]]},
                                 "walls": [{"base_m": [wall["ground_left_m"], wall["ground_right_m"]]} for wall in walls]},
                }
        if "walk_finish" in spec:
            site["walk_finish"] = spec["walk_finish"]
        if "stories" in spec:
            site["stories"] = int(spec["stories"])
        if spec.get("painted_brick"):
            site["painted_brick"] = True
        if spec.get("roof_cornice"):
            site["roof_cornice"] = True
        if "utility_pole_xz_m" in spec:
            x, z = spec["utility_pole_xz_m"]
            site["utility_pole"] = [x, terrain.sample(*terrain.pixels(x + origin_e, origin_n - z))
                                    - origin_y + 0.27, z]
        result.append(site)
    return result
