"""Describe the Church Hill opening from the same locked GIS and street graph."""

import math
import numpy as np
from shapely.geometry import LineString


def plan_opening(nodes, edges, facades, surface, shortest_path):
    def junction(first, second, pinned=None):
        ids = [{edge[key] for edge in edges if edge["name"] == name for key in ("a", "b")}
               for name in (first, second)]
        matches = sorted(ids[0] & ids[1])
        if pinned:
            matches = [node for node in matches if node == pinned]
        if len(matches) != 1:
            raise ValueError(f"Opening requires one shared junction of {first} and {second}.")
        return matches[0]

    grace21 = junction("East Grace Street", "North 21st Street")
    broad21 = junction("East Broad Street", "North 21st Street")
    broad23 = junction("East Broad Street", "North 23rd Street")
    grace23 = junction("East Grace Street", "North 23rd Street")
    grace22 = junction("East Grace Street", "North 22nd Street")
    broad22 = junction("East Broad Street", "North 22nd Street", "5515350462")
    route = []
    for a, b, street in [(grace21, broad21, "North 21st Street"),
                         (broad21, broad23, "East Broad Street"),
                         (broad23, grace23, "North 23rd Street"),
                         (grace23, grace22, "East Grace Street")]:
        route.extend(shortest_path(nodes, edges, a, b, street)[:-1])
    route.append(grace22)
    return_route = []
    for a, b, street in [(grace22, broad22, "North 22nd Street"),
                         (broad22, broad21, "East Broad Street"),
                         (broad21, grace21, "North 21st Street")]:
        return_route.extend(shortest_path(nodes, edges, a, b, street)[:-1])
    return_route.append(grace21)
    site = next(row for row in facades if row["id"] == "osm/way/746447785")
    wall = site["walls"][0]
    center = np.array(wall["center_xz"])
    outward = np.array(wall["outward_xz"])
    tangent = np.array([-outward[1], outward[0]])
    # Fixtures are authored estimates. The footprint and road points are sourced.
    porch = center + outward * 3.5
    curb = center + outward * 9.4
    road = center + outward * 12.0
    positions = {"porch": porch, "character": porch + tangent * 3,
                 "affordable": porch - tangent * 3,
                 "crate": center + outward * 5.3 + tangent * 1.2}
    fixtures = {name: [float(point[0]), surface.height(point[0], -point[1]) + 0.27, float(point[1])]
                for name, point in positions.items()}
    franklin_corner = np.array([-305.7197, -138.1128])
    franklin_north = np.array([0.628157, -0.778087])
    franklin_east = np.array([0.778087, 0.628157])
    tour_points = {
        "church_work": porch + outward * 3.1 - tangent * 1.3,
        "register": franklin_corner + franklin_north * 6.2 + franklin_east * 5.8,
        "shockoe_work": franklin_corner + franklin_north * 28 + franklin_east * 7.5,
    }
    tour_fixtures = {name: [float(point[0]), surface.height(point[0], -point[1]) + 0.27, float(point[1])]
                     for name, point in tour_points.items()}
    hill = LineString([nodes[n] for n in shortest_path(nodes, edges, grace21, broad21, "North 21st Street")])
    samples = []
    for distance in np.linspace(0, hill.length, math.ceil(hill.length / 5) + 1):
        point = hill.interpolate(distance)
        samples.append([point.x, surface.height(point.x, -point.y) + 0.125, point.y])
    grades = [abs((b[1] - a[1]) / math.dist([a[0], a[2]], [b[0], b[2]]))
              for a, b in zip(samples, samples[1:])]
    if max(grades) > 0.18:
        raise ValueError("The proposed opening hill exceeds the supported arcade route grade.")
    return {
        "schema": "rva-pilot-opening/1", "building_id": site["id"],
        "location": "East Grace between North 22nd and North 23rd",
        "fictional_fixture": True, "porch_xz": porch.tolist(),
        "curb_xz": curb.tolist(), "parking_xz": road.tolist(),
        "parking_sign": [float(curb[0]), surface.height(curb[0], -curb[1]) + 0.27, float(curb[1])],
        "fixtures": fixtures,
        "tour_fixtures": tour_fixtures,
        "outward_xz": outward.tolist(), "tangent_xz": tangent.tolist(),
        "neighbor_xz": (porch + tangent * 3).tolist(),
        "route_nodes": route, "route_xz": [nodes[n] for n in route],
        "return_nodes": return_route, "return_xz": [nodes[n] for n in return_route],
        "hill_probes": samples, "hill_length_m": hill.length,
        "hill_rise_m": samples[-1][1] - samples[0][1],
        "max_sampled_grade": max(grades),
    }
