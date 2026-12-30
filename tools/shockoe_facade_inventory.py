"""Derive Shockoe Bottom wall candidates from the saved, cooked GIS snapshot."""

from collections import defaultdict
import math
import os
import re

import numpy as np
import shapely
from pyproj import Transformer
from shapely.geometry import LineString, Point, Polygon, mapping, shape
from shapely.ops import transform
from shapely.strtree import STRtree

from tools.facade_pilot import common
from tools.build_rva_3d_blocks import DISTRICTS, Terrain, building_height, footprint_profile
from tools.prepare_richmond_free_drive import checked_file


# Only the Main/Franklin corridor and cross streets between them.
CORRIDOR = {"East Main Street", "East Franklin Street"}
CROSS_STREETS = {f"North {number} Street" for number in ("18th", "19th", "20th", "21st")}
GIS = common.ROOT / "outputs/rva_gis"
MESHES = common.ROOT / "godot/station_trial/assets/rva_gis/meshes/rva_chunks.json"
FREE_DRIVE = common.ROOT / "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn"
DRESSING = common.ROOT / "outputs/rva_east_main_dressing/east_main_dressing.json"
SURVEY = ("https://www.dhr.virginia.gov/wp-content/uploads/2023/03/"
          "127-8182_ShockoeValley_HD_Boundary_Increase_2025_NRHP_nomination_FINAL.pdf")
SUNRISE = "osm/way/207696513/ring/0/edge/2"
MARKET_INN = "osm/way/266954822"
OLD_STONE_HOUSE = "osm/way/365615571"


def select_blocks(blocks):
    return [block for block in blocks if (
        (os.environ.get("RVA_NORTH21_REVIEW") == "1" and block["street"] == "North 21st Street"
         and "East Grace Street" in block["cross_streets"])
        or (block["street"] in CORRIDOR and set(block["cross_streets"]) <= CROSS_STREETS)
        or (block["street"] in CROSS_STREETS and set(block["cross_streets"]) == CORRIDOR)
    )]


def dressed_frontages(snapshot):
    """Read the storefront probes for the dressing layers loaded by this scene."""
    layer_ids = set(re.findall(r"/(east_main_detail_\d+)\.scn", FREE_DRIVE.read_text(encoding="utf-8")))
    frontages = defaultdict(list)
    if not layer_ids:
        return frontages
    if not DRESSING.is_file():
        raise ValueError("The Free Drive scene uses East Main dressing. Restore its matching frontage manifest.")
    dressing = common.read(DRESSING)
    layers = {layer["id"]: layer for layer in dressing["layers"]}
    if (dressing["source_manifest_sha256"] != snapshot
            or dressing["chunks_sha256"] != common.sha(MESHES) or not layer_ids <= layers.keys()):
        raise ValueError("The East Main dressing manifest does not match the cooked Shockoe scene.")
    for layer_id in sorted(layer_ids):
        for record in layers[layer_id]["frontages"]:
            x, _, z = record["point"]
            nx, _, nz = record["normal"]
            frontages[record["osm_id"]].append((Point(x, z), nx, nz))
    return frontages


def inventory(blocks, street_package, snapshot):
    source = common.read(GIS / "rva_gis_manifest.json")
    meshes = common.read(MESHES)
    if meshes["source_manifest_sha256"] != snapshot:
        raise ValueError("Shockoe building georeferencing differs from the cooked mesh snapshot.")
    features = common.read(checked_file(GIS, source, "rva_buildings.geojson"))["features"]
    ground = source["heightmap"]
    heightmap = checked_file(GIS, source, ground["raw_little_endian_uint16"])
    codes = np.fromfile(heightmap, dtype="<u2").reshape(ground["size_px"][::-1])
    terrain = Terrain(ground, codes, np)
    project = Transformer.from_pipeline(source["source_projection"])
    anchors = {district: project.transform(*ll) for district, ll in DISTRICTS.items()}
    east, north = source["origin_grid_m_en"]
    elevation_origin = source["origin_elevation_m"]

    def xz(point):
        return [point[0] - east, north - point[1]]

    road = shapely.union_all([LineString([(x + east, north - z) for x, z in block["points"]])
                             for block in blocks])
    extent = road.buffer(40.0)
    footprints = []
    for feature in features:
        geometry = shapely.orient_polygons(transform(project.transform, shape(feature["geometry"])))
        if isinstance(geometry, Polygon) and geometry.is_valid and extent.intersects(geometry):
            footprints.append((feature, geometry))
    polygons = [polygon for _, polygon in footprints]
    tree = STRtree(polygons)
    protected = {site["id"] for site in street_package.get("street_facades", [])}
    protected.update(meshes.get("replaced_osm_ids", ()))
    protected.add(OLD_STONE_HOUSE)
    dressed = dressed_frontages(snapshot)
    buildings = {}
    skipped = []
    protected_walls = []
    for index, (feature, polygon) in enumerate(footprints):
        local = transform(lambda x, y: (x-east, north-y), polygon)
        if feature["id"] in protected or feature["properties"]["tags"].get("building") in {
                "garage", "garages", "shed", "carport", "roof"}:
            if feature["id"] in protected:
                skipped.append(feature["id"])
            buildings[feature["id"]] = {"id":feature["id"],"tags":feature["properties"]["tags"],
                                        "footprint_xz":mapping(local),"walls":[]}
            continue
        tags = feature["properties"]["tags"]
        center = polygon.representative_point().coords[0]
        district = min(anchors, key=lambda name: math.dist(center, anchors[name]))
        height, height_source = building_height(tags, district, polygon.area)
        grade, rings = footprint_profile(polygon, terrain, shapely.intersects_xy)
        roof = grade + height - elevation_origin
        walls = []
        for edge, (first, last, samples) in enumerate(rings[0]):
            a, b = xz(first), xz(last)
            width = math.dist(a, b)
            if width < 3:
                continue
            wall_id = f'{feature["id"]}/ring/0/edge/{edge}'
            nx, nz = -(b[1]-a[1])/width, (b[0]-a[0])/width
            wall = LineString([a, b])
            if any(nx * probe_nx + nz * probe_nz > .95 and wall.distance(point) < .15
                   for point, probe_nx, probe_nz in dressed.get(feature["id"], ())):
                protected_walls.append(wall_id)
                continue
            face = LineString([first, last])
            neighbors = tree.query(face, predicate="dwithin", distance=.18)
            # Exclude party walls even when they share only a section of a long edge.
            common_edge = any(other != index and face.intersection(polygons[other].buffer(.18)).length > .7
                              for other in neighbors)
            walls.append({
                "id": wall_id, "ring": 0, "edge": edge,
                "a_xz": a, "b_xz": b, "length_m": width,
                "outward_xz": [nx, nz],
                "base_m": [samples[0][1]-elevation_origin, samples[-1][1]-elevation_origin],
                "roof_m": roof, "shared": common_edge, "street_facing": True,
            })
        buildings[feature["id"]] = {"id": feature["id"], "tags": tags, "height_m": height,
                                    "height_source": height_source, "footprint_xz": mapping(local),
                                    "walls": walls}
    return buildings, sorted(skipped), sorted(protected_walls)


def design_frontage(row):
    """Apply commercial templates and a single survey-checked warehouse profile."""
    if row["building_id"] == MARKET_INN:
        return None, {"wall_id":row["wall_id"],"address":row["address"],
                      "block":row["block"],"side":row["side"],
                      "flags":["roof_shell_alignment"],"reference":SURVEY+"#page=10",
                      "action":"Model the surveyed one-story corner and roof before applying detail."}
    tags = row["tags"]
    commercial = tags.get("amenity") in {"restaurant","cafe","pub","bar","fast_food"}
    if commercial and row["primary_frontage"] and row["family"] == "rowhouse":
        row["family"] = "storefront"
        row["openings"] = shop_bays(row)
    if row["wall_id"] == SUNRISE:
        if row["address"] != "6 North 19th Street" or row["street"] != "North 19th Street":
            raise ValueError("The Sunrise survey is bound to the North 19th frontage.")
        row.update(family="warehouse",finish="#aea497",coping="#915647",
                   evidence="historic_survey",
                   reference={"url":SURVEY+"#page=11","resource":"127-0344-0333",
                              "documented":["two stories","concrete-block wall","loading openings",
                                            "pedestrian entry","flat roof with terracotta coping"],
                              "estimated":["opening count and placement","colours","window subdivisions"]})
        row["openings"] = warehouse_bays(row)
    return row, None


def opening(kind, centre, sill, width, height):
    return {"kind":kind,"u_m":centre-width/2,"v_m":sill,"w_m":width,"h_m":height,
            "evidence":"estimated","generated":True}


def shop_bays(row):
    span = row["wall_length_m"]
    door_width = min(1.10,span*.24)
    door = opening("door",span*.5,.06,door_width,2.08)
    glass = [opening("display",span*fraction,.52,span*.27,1.78) for fraction in (.22,.78)]
    return [door,*glass, *(item for item in row["openings"] if item["v_m"] >= 2.6)]


def warehouse_bays(row):
    span = row["wall_length_m"]
    windows = [opening("window",span*fraction,4.43,1.70,1.27)
               for fraction in (.12,.31,.50,.69,.88)]
    loading = [opening("loading",span*fraction,.12,3.0,2.70) for fraction in (.24,.50,.76)]
    return [*windows,*loading,opening("door",span*.90,.05,.95,2.11)]
