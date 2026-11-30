"""Fit manually reviewed streetscape details to the saved building shells."""

import math

import numpy as np
from pyproj import Transformer
from shapely import intersects_xy
from shapely.geometry import shape
from shapely.ops import transform

from build_rva_3d_blocks import DISTRICTS, Terrain, building_height, chunk_id, footprint_profile


def plan_facades(config, manifest, buildings, heightmap):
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
        height_m, _ = building_height(feature["properties"]["tags"], district, polygon.area)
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
        if "walk_finish" in spec:
            site["walk_finish"] = spec["walk_finish"]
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
