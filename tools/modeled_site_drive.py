"""Combine the locally reviewed building sites with the existing Free Drive cook."""

import math
from pathlib import Path

import numpy as np
from shapely.geometry import LineString, Point, box

from build_pilot_mesh_preview import Surface

REVIEW = Path("outputs/realism-review")
INTERSECTION = REVIEW / "25th-jefferson"
INTERSECTION_SCENE = "res://assets/rva_gis/pilot/richmond_25th_jefferson_models.scn"
FRONTAGE_DRESSING = "res://assets/rva_gis/pilot/richmond_1821_dressing_preview.scn"
REVIEW_BATCHES = (
    "facade-secondary-qa-30", "facade-next20-accuracy", "facade-architectural-detail",
    "facade-corridor-next20", "facade-streets-next20", "facade-upscaled-redo-30",
    "facade-foliage-infill", "1821-east-main-proportion-fit",
)


def review_inputs(root):
    paths = [
        root / INTERSECTION / "package.json",
        root / INTERSECTION / "cook.gd",
        root / "godot/station_trial" / INTERSECTION_SCENE.removeprefix("res://"),
        root / "godot/station_trial" / FRONTAGE_DRESSING.removeprefix("res://"),
    ]
    return paths + sorted(path for batch in REVIEW_BATCHES
                          for name in ("preview-config.json", "preview-observations.json", "review.json")
                          if (path := root / REVIEW / batch / name).is_file())


def merge_reviews(root, details, read):
    sites = {site["id"]: site.copy() for site in details["facades"]}
    authored = set(sites)
    observations = {}
    for batch in REVIEW_BATCHES:
        folder = root / REVIEW / batch
        config = folder / "preview-config.json"
        if config.is_file():
            for site in read(config)["street_detail"]["facades"]:
                key = site["id"]
                if key in authored and not (batch == "1821-east-main-proportion-fit" and key == "osm/way/207696507"):
                    continue
                previous = sites.get(key, {})
                sites[key] = previous | site | {"walls": sorted(set(previous.get("walls", [])) | set(site["walls"]))}
        source = folder / "preview-observations.json"
        if source.is_file():
            reviewed = {}
            for key, value in read(source)["walls"].items():
                if value.get("status") == "reviewed" and value.get("wall_identity") == "confirmed":
                    reviewed[key] = value
            observations.update(reviewed)
            # Some older batches saved the observations and identity cards without a cook config.
            cards = folder / "review.json"
            if cards.is_file():
                rows = read(cards)
                if isinstance(rows, list):
                    for row in rows:
                        key = row.get("building_id")
                        if key and row.get("wall_id") in reviewed and key not in sites:
                            sites[key] = {"id": key, "name": row.get("address") or key,
                                          "style": "reviewed_store", "walls": [row["edge"]],
                                          "reference_kind": "partial_street_reference"}
    for key, value in observations.items():
        site_id, _, edge = key.partition("/ring/0/edge/")
        if site_id in sites and edge.isdecimal() and int(edge) not in sites[site_id]["walls"]:
            sites[site_id]["walls"] = sorted([*sites[site_id]["walls"], int(edge)])
    return details | {"facades": list(sites.values())}, observations


def extend_surface(original, expanded, east_limit):
    """Keep every existing terrain vertex and blend the new DEM along its edge."""
    west, south, east, north = original.bounds
    step_e, step_n = original.spacing
    columns = math.ceil((east_limit-east)/step_e)
    new_east = east + columns*step_e
    if columns <= 0 or not expanded.footprint.covers(box(east, south, new_east, north)):
        raise ValueError("Expanded terrain does not cover the required east-side tie-in.")
    rows = original.elevations.shape[0]
    extra = np.empty((rows, columns))
    for row in range(rows):
        northing = north-row*step_n
        correction = original.elevations[row, -1] - expanded.height(east, northing)
        for col in range(columns):
            offset = (col+1)*step_e
            extra[row, col] = expanded.height(east+offset, northing) + correction*max(0, 1-offset/24.0)
    strip = np.concatenate((original.elevations[:, -1:], extra), axis=1)
    stitched = Surface(np.concatenate((original.elevations, extra), axis=1),
                       (west, south, new_east, north), step_e, step_n)
    return stitched, terrain_tiles(strip, east, north, step_e, step_n)


def terrain_tiles(strip, east, north, step_e, step_n):
    rows, cols = strip.shape
    size = 63
    return [
        {"xz": [east+col*step_e, -north+row*step_n],
         "spacing": [step_e, step_n],
         "heights": strip[row:min(row+size+1, rows), col:min(col+size+1, cols)].round(5).tolist()}
        for row in range(0, rows-1, size)
        for col in range(0, cols-1, size)
    ]


def intersection_sites(root, manifest, read):
    doc = read(root / INTERSECTION / "package.json")
    east, north = manifest["origin_grid_m_en"]
    shift = [doc["origin_en"][0]-east, doc["datum_m"]-manifest["origin_elevation_m"],
             north-doc["origin_en"][1]]
    sites = [{"id": site["id"], "name": site["name"],
              "outline_xz": [[x+shift[0], z+shift[2]] for x,z in site["outline_xz"]]}
             for site in doc["sites"]]
    return {"scene": INTERSECTION_SCENE, "shift": shift, "sites": sites}


def access_report(sites, nodes, edges):
    """The production graph is already checked for a round trip to every node."""
    links = [(edge, LineString([nodes[edge["a"]], nodes[edge["b"]]])) for edge in edges]
    result = []
    for site in sites:
        front = [Point(wall["center_xz"]) for wall in site.get("walls", [])]
        if not front:
            front = [Point(xz) for xz in site["outline_xz"]]
        distances = [(line.distance(point), edge["id"], edge, line, point)
                     for edge, line in links for point in front]
        distance, _, edge, line, point = min(distances, key=lambda row: row[:2])
        target = line.interpolate(line.project(point))
        result.append({"id": site["id"], "name": site["name"], "street": edge["name"],
                       "edge": edge["id"], "endpoints": [edge["a"], edge["b"]],
                       "xz": [round(target.x,5), round(target.y,5)],
                       "distance_m": round(distance,2)})
    return result
