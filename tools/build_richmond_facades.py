"""Build and audit tiled facade detail for the existing playable Richmond slice."""

import argparse
from collections import Counter, defaultdict
import hashlib
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile
import time

from PIL import Image, ImageDraw
from pyproj import Transformer
from shapely.geometry import LineString, Point, shape
from shapely.strtree import STRtree

from tools.facade_pilot import common, profile, select_block
from tools import shockoe_facade_inventory
from tools.build_rva_3d_blocks import DISTRICTS, chunk_id
from tools.blender_sketch_facades import BRICK_STUDY_WALL
from tools.world_pipeline_core import fingerprint

OUTPUT = common.ROOT / "outputs/richmond_facade_workflow"
STREETS = common.ROOT / "outputs/development/cache/streets.json"
CONFIG = common.ROOT / "data/facade_pilot.json"
VISUAL_OBSERVATIONS = common.ROOT / "data/facade_visual_observations.json"
SHOCKOE_ROOF_SURVEY = common.ROOT / "outputs/whole-neighborhood-facades/block-review/corridor-followup/shockoe-roof-survey.json"
if os.environ.get("RVA_NORTH21_REVIEW") == "1":
    SHOCKOE_ROOF_SURVEY = common.ROOT / "outputs/n21/shockoe-roof-survey.json"
PROJECT = common.ROOT / "godot/station_trial"
EXPORTER = Path(__file__).with_name("blender_facade_tiles.py")
DRAWN_LOOKS = {"sketch","ink_wash","clear_line","grungy","cartoon"}
STREET_LOOKS = {"ink_wash","clear_line","grungy","cartoon"}
TILE_M = 126
MAX_STREET_DISTANCE_M = 35
MIN_WALL_WIDTH_M = 3
# These buildings have dedicated landmark art in the existing world.
LANDMARKS = {"osm/way/400327565"}


def key(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, allow_nan=False).encode()).hexdigest()


def inventory(buildings, blocks, street_filter, check_sightlines=False):
    """Assign each outward wall to one reachable block, including corner returns."""
    lines = [LineString(block["points"]) for block in blocks]
    tree = STRtree(lines)
    rows = []
    excluded = Counter()
    buildings = list(buildings)
    footprints = [shape(building["footprint_xz"]) for building in buildings]
    context = STRtree(footprints) if check_sightlines else None
    for building_index, building in enumerate(buildings):
        tags = building["tags"]
        footprint = footprints[building_index]
        center = footprint.representative_point()
        tile = f"{math.floor(center.x/TILE_M)}_{math.floor(center.y/TILE_M)}"
        for wall in building["walls"]:
            if wall["ring"] != 0 or not wall["street_facing"] or wall["shared"] or wall["length_m"] < MIN_WALL_WIDTH_M:
                continue
            if building["id"] in LANDMARKS or tags.get("building") in {"church", "cathedral"}:
                excluded["landmark"] += 1
                continue
            midpoint = Point([(a+b)/2 for a,b in zip(wall["a_xz"],wall["b_xz"])])
            candidates = []
            for index in tree.query(midpoint, predicate="dwithin", distance=MAX_STREET_DISTANCE_M):
                line = lines[index]
                station = line.project(midpoint)
                foot = line.interpolate(station)
                dx, dz = foot.x-midpoint.x, foot.y-midpoint.y
                distance = math.hypot(dx,dz)
                if distance < .2 or (dx*wall["outward_xz"][0]+dz*wall["outward_xz"][1])/distance < .30:
                    continue
                sightline = LineString([midpoint,foot])
                if sightline.intersection(footprint).length > .2:
                    continue
                if context is not None and any(
                        other != building_index and sightline.intersection(footprints[other]).length > .35
                        for other in context.query(sightline,predicate="intersects")):
                    continue
                candidates.append((distance, int(index), station, foot))
            if not candidates:
                excluded["no_facing_playable_block"] += 1
                continue
            distance, index, station, foot = min(candidates)
            block = blocks[index]
            before = lines[index].interpolate(max(0,station-.5))
            after = lines[index].interpolate(min(lines[index].length,station+.5))
            cross = (after.x-before.x)*(midpoint.y-foot.y)-(after.y-before.y)*(midpoint.x-foot.x)
            side = "left" if cross < 0 else "right"
            address = " ".join(filter(None,(tags.get("addr:housenumber"),tags.get("addr:street"))))
            rows.append({
                "building_id": building["id"], "wall_id": wall["id"],
                "address": address, "tags": tags, "tile": tile,
                "block": f'{block["street"]}/{block["start_node"]}/{block["end_node"]}',
                "street": block["street"], "cross_streets": block["cross_streets"],
                "side": side, "station_m": round(station,3), "road_distance_m": round(distance,3),
                "road_xz": [foot.x,foot.y],
                "wall_a_xz": wall["a_xz"], "wall_b_xz": wall["b_xz"],
                "outward_xz": wall["outward_xz"], "wall_length_m": wall["length_m"],
                "base_m": wall["base_m"], "roof_m": wall["roof_m"],
            })
    by_building = defaultdict(list)
    for row in rows:
        by_building[row["building_id"]].append(row)
    for frontages in by_building.values():
        primary = min(frontages,key=lambda row:(
            row["tags"].get("addr:street") != row["street"], row["road_distance_m"],
            -row["wall_length_m"],row["wall_id"]))
        for row in frontages:
            row["primary_frontage"] = row is primary
    selected = [row for row in rows if not street_filter or row["street"].casefold() in street_filter]
    if len(selected) != len(rows):
        excluded["street_filter"] = len(rows)-len(selected)
    return sorted(selected,key=lambda row:(row["block"],row["side"],row["station_m"],row["wall_id"])),dict(excluded)


def family(tags, length):
    use = tags.get("building")
    if use in {"retail","commercial","shop"} or "shop" in tags:
        return "storefront"
    if use in {"industrial","warehouse","factory"}:
        return "warehouse"
    if use in {"school","office","apartments","hotel"} or length >= 20:
        return "large"
    if tags.get("building:material") in {"wood","weatherboard","clapboard","vinyl"}:
        return "frame"
    return "rowhouse"


def valid_opening(opening, row):
    u, v, w, h = (opening[k] for k in ("u_m","v_m","w_m","h_m"))
    if not all(math.isfinite(x) for x in (u,v,w,h)) or min(u,v) < 0 or min(w,h) <= 0:
        return False
    if u+w > row["wall_length_m"]:
        return False
    fraction = (u+w*.5)/row["wall_length_m"]
    base_a, base_b = row["base_m"]
    grade = base_a+(base_b-base_a)*fraction
    return v+h <= row["roof_m"]-grade-.16


def make_profile(row, building, source, limits, visual_observations=None):
    fallback = profile.profile_fallback(row,building)
    kind = family(row["tags"],row["wall_length_m"])
    openings = [item for item in fallback["features"]["openings"] if valid_opening(item,row)]
    if not row["primary_frontage"]:
        # A corner return can gain a door from photo evidence below.
        openings = [item for item in openings if item["kind"] != "door"]
    if kind in {"storefront","warehouse"}:
        for item in openings:
            if item["kind"] == "window" and item["v_m"] < 2.5:
                expand = .35
                item["u_m"] -= expand/2
                item["w_m"] += expand
        openings = [item for item in openings if valid_opening(item,row)]
    # Palette choices are stable per building, including both faces of a corner.
    index = int(key(row["building_id"])[:8],16)
    colours = {
        "rowhouse": ["#ad6d58","#956451","#be816a","#ad7967"],
        "frame": ["#c7baa1","#8f9b91","#c9b492","#9ca7aa"],
        "storefront": ["#ab7460","#bd8a72","#9b7767"],
        "warehouse": ["#a47462","#987664","#b08a70"],
        "large": ["#b08770","#afa394","#a67e6a"],
    }[kind]
    colour = colours[index % len(colours)]
    accepted = []
    approximate_openings = []
    visual_details = {}
    flags = []
    source_views = []
    visual_observation = (visual_observations or {}).get(row["wall_id"])
    if source is None and visual_observation:
        support_height = visual_observation.get("roof_fit_m")
        if support_height is not None and not math.isclose(support_height, row["roof_m"], abs_tol=.015):
            flags.append("visual_observation_requires_lidar_roof_fit")
            visual_observation = None
    if source is None and visual_observation:
        if visual_observation.get("status") == "reviewed" and visual_observation.get("wall_identity") == "confirmed":
            families = {"rowhouse", "frame", "storefront", "warehouse", "large"}
            if visual_observation.get("family") in families:
                kind = visual_observation["family"]
            if visual_observation.get("window_head") == "flat":
                visual_details["window_head"] = "flat"
            if visual_observation.get("cornice") == "plain":
                visual_details["cornice"] = "plain"
            if visual_observation.get("wall_surface") in {"plain", "painted"}:
                visual_details["wall_surface"] = visual_observation["wall_surface"]
            for name in ("balcony", "relief_arches", "parapet_steps"):
                if name in visual_observation:
                    visual_details[name] = visual_observation[name]
            if visual_observation.get("finish_hex"):
                finish_hex = visual_observation["finish_hex"]
                if len(finish_hex) == 7 and finish_hex.startswith("#"):
                    try:
                        int(finish_hex[1:], 16)
                        colour = finish_hex
                    except ValueError:
                        flags.append("invalid_observation_finish")
                else:
                    flags.append("invalid_observation_finish")
            accent_hex = visual_observation.get("accent_hex")
            if accent_hex:
                if isinstance(accent_hex, str) and len(accent_hex) == 7 and accent_hex.startswith("#"):
                    try:
                        int(accent_hex[1:], 16)
                        visual_details["accent_hex"] = accent_hex.lower()
                    except ValueError:
                        flags.append("invalid_observation_accent")
                else:
                    flags.append("invalid_observation_accent")
            if visual_observation.get("cornice_tone") == "accent" and "accent_hex" in visual_details:
                visual_details["coping"] = visual_details["accent_hex"]
            if visual_observation.get("preview_from_source") is True and visual_observation.get("image_ids"):
                visual_details["preview_image_id"] = visual_observation["image_ids"][0]
            observed = []
            wall_height = max(.1, row["roof_m"] - sum(row["base_m"]) / 2)
            for feature in visual_observation.get("openings", []):
                opening_kind = feature.get("kind")
                bounds = feature.get("bounds_fraction", {})
                if opening_kind not in {"window", "door", "display"} or not all(
                    key in bounds for key in ("left", "bottom", "width", "height")
                ):
                    continue
                item = {
                    "kind": opening_kind,
                    "u_m": round(float(bounds["left"]) * row["wall_length_m"], 3),
                    "v_m": round(float(bounds["bottom"]) * wall_height, 3),
                    "w_m": round(float(bounds["width"]) * row["wall_length_m"], 3),
                    "h_m": round(float(bounds["height"]) * wall_height, 3),
                    "evidence": "estimated",
                    "dimension_status": "inferred_from_image_fraction",
                    "generated": False,
                }
                if feature.get("head") == "round_arch" and opening_kind in {"door", "window", "display"}:
                    item["head"] = "round_arch"
                if feature.get("pattern") == "industrial_grid" and opening_kind == "window":
                    item["pattern"] = "industrial_grid"
                if feature.get("pattern") == "shop_glazing" and opening_kind == "display":
                    item["pattern"] = "shop_glazing"
                if valid_opening(item, row):
                    observed.append(item)
            approximate_openings = observed
            if len(observed) < len(visual_observation.get("openings", [])):
                flags.append("visual_openings_held_for_review")
            elif observed and visual_observation.get("replace_procedural_openings") is True:
                openings = []
            elif observed and visual_observation.get("preserve_procedural_below_observations") is True:
                first_sill = min(item["v_m"] for item in observed)
                openings = [item for item in openings if item["v_m"] + item["h_m"] <= first_sill]
            source_views = [{"pano_id": image_id, "attribution": visual_observation.get("attribution", "Mapillary")}
                            for image_id in visual_observation.get("image_ids", [])]
            flags.extend(visual_observation.get("review_flags", []))
        else:
            flags.append("visual_observation_not_reviewed")
    if source and source["evidence_class"] == "registered_rectification":
        orientation = source["orientation"]
        quality = source["quality"]
        record = source["source"]
        source_views = [{"pano_id":view["pano_id"],"attribution":view["image"]["attribution"]}
                        for view in record.get("views",[])]
        plane = record.get("plane") or {}
        plane_aligned = (abs(plane.get("offset_vs_osm_m",math.inf)) <= limits["max_plane_offset_m"]
                         and abs(plane.get("angle_vs_osm_deg",math.inf)) <= limits["max_plane_angle_deg"])
        same_wall = source["building_id"] == row["building_id"] and all(
            math.dist(orientation[k],row[name]) < .05 for k,name in
            (("a_xz","wall_a_xz"),("b_xz","wall_b_xz"),("outward_xz","outward_xz"))
        )
        observed = [item for item in source["features"]["openings"] if item["evidence"] == "observed"]
        registered = same_wall and source_views and plane_aligned
        if registered and quality.get("missing_fraction_pass") and quality.get("effective_ppm_pass"):
            accepted = [item for item in observed if valid_opening(item,row)]
        if not registered:
            flags.append("wall_alignment")
        if not quality.get("missing_fraction_pass"):
            flags.append("photo_occlusion")
        if not quality.get("effective_ppm_pass"):
            flags.append("photo_resolution")
        if not accepted:
            flags.append("no_usable_observed_openings")
        if len(accepted) < len(observed):
            flags.append("observations_held_for_review")
        eave = source["dimensions"].get("wall_height_m")
        if eave is not None and abs(eave-building["height_m"]) > limits["max_height_difference_m"]:
            flags.append("roof_shell_alignment")
    photo_openings = accepted or approximate_openings
    if photo_openings:
        def overlaps(candidate, measured):
            return all(candidate[p] < measured[p]+measured[s] and measured[p] < candidate[p]+candidate[s]
                       for p,s in (("u_m","w_m"),("v_m","h_m")))
        observed_door = any(item["kind"] == "door" for item in photo_openings)
        openings = [item for item in openings if not (observed_door and item["kind"] == "door")
                    and not any(overlaps(item,other) for other in photo_openings)] + photo_openings
    if not openings:
        flags.append("no_fitting_openings")
    evidence = "photo_informed" if accepted else "photo_guided_estimate" if approximate_openings else "procedural"
    return {**row,**visual_details,"family":kind,"finish":colour,"openings":openings,
            "evidence":evidence,"observed_openings":len(accepted),"flags":flags,"source_views":source_views,
            **({"photo_guided_openings":len(approximate_openings)} if approximate_openings else {})}


def load_visual_observations(path=VISUAL_OBSERVATIONS):
    """Load reviewed approximate observations keyed to exact GIS wall IDs."""
    if not path.is_file():
        if path != VISUAL_OBSERVATIONS:
            raise FileNotFoundError(path)
        return {}
    document = common.read(path)
    if document.get("schema") != "rva-facade-visual-observations/1":
        raise ValueError("Unsupported visual façade observation schema")
    return document.get("walls", {})


def design(area="church_hill"):
    snapshot = common.sha(common.ROOT/"outputs/rva_gis/rva_gis_manifest.json")
    street_package = common.read(STREETS)
    if snapshot != street_package["snapshot_sha256"]:
        raise ValueError("The GIS, façade inventory and playable street graph must use the same snapshot.")
    blocks = select_block.network_blocks()
    protected = []
    protected_walls = []
    if area == "shockoe_bottom":
        blocks = shockoe_facade_inventory.select_blocks(blocks)
        if not blocks:
            raise ValueError("The playable street graph has no Shockoe corridor blocks.")
        buildings,protected,protected_walls = shockoe_facade_inventory.inventory(blocks,street_package,snapshot)
    else:
        if snapshot != common.load_area()["source_manifest_sha256"]:
            raise ValueError("The Church Hill inventory belongs to a different GIS snapshot.")
        buildings = {row["id"]:row for row in common.load_buildings()}
    if not blocks:
        raise ValueError("The playable street graph has no blocks.")
    reference = common.OUT/"profiles.json"
    sources = {row["wall_id"]:row for row in common.read(reference)["profiles"]} if reference.is_file() else {}
    return snapshot,buildings,blocks,sources,protected,protected_walls


def file_valid(path, expected):
    return path.is_file() and common.sha(path) == expected


def bake(groups, snapshot, blender, out, look):
    generator_sources = [EXPORTER,Path(__file__)]
    if look in DRAWN_LOOKS:
        generator_sources.append(EXPORTER.with_name("blender_sketch_facades.py"))
    generator = {path.name:common.sha(path) for path in generator_sources}
    version = subprocess.check_output([str(blender),"--version"],text=True,timeout=30).splitlines()[0]
    entries, pending = [], []
    for tile, rows in sorted(groups.items()):
        digest = key([snapshot,generator,version,look,rows])
        target = out/"tiles"/digest/"detail.glb"
        receipt = target.with_suffix(".json")
        entry = {"id":tile,"fingerprint":digest,"asset":target.relative_to(out).as_posix(),
                 "frontages":len(rows),"building_ids":sorted({row["building_id"] for row in rows})}
        points = [row[key] for row in rows for key in ("wall_a_xz","wall_b_xz")]
        entry["bounds_xz"] = [min(x for x,_ in points),min(z for _,z in points),
                              max(x for x,_ in points),max(z for _,z in points)]
        previous = common.read(receipt) if receipt.is_file() else {}
        if previous.get("sha256") and file_valid(target,previous["sha256"]):
            entry.update(previous,cache_hit=True)
        else:
            pending.append((target,entry,rows))
        entries.append(entry)
    if pending:
        with tempfile.TemporaryDirectory(prefix="blender-",dir=out) as temp:
            stage = Path(temp)
            plan = stage/"tiles.json"
            common.write(plan,[{"id":entry["id"],"rows":rows,"look":look} for _,entry,rows in pending])
            command = [str(blender), "--background", "--factory-startup", "--python-exit-code","1",
                       "--python",str(EXPORTER),"--",str(plan),str(stage)]
            with (out/"blender.log").open("w",encoding="utf-8") as log:
                log.write(subprocess.list2cmdline(command)+"\n")
                log.flush()
                subprocess.run(command,check=True,stdout=log,stderr=subprocess.STDOUT,timeout=1200)
            for target,entry,rows in pending:
                glb = stage/(entry["id"]+".glb")
                receipt = common.read(glb.with_suffix(".json"))
                if not file_valid(glb,receipt["sha256"]):
                    raise ValueError("Invalid GLB for tile "+entry["id"])
                target.parent.mkdir(parents=True,exist_ok=True)
                common.replace(glb,target)
                common.write(target.with_suffix(".json"),receipt)
                entry.update(receipt,cache_hit=False)
    return entries


def compare(out):
    report = common.read(out/"renders/report.json")
    images = report["renders"]
    sheet = Image.new("RGB",(1280,386*(len(images)//2)),"#222120")
    label = ImageDraw.Draw(sheet)
    for index, entry in enumerate(images):
        file = entry["file"]
        left,top = 640*(index%2),386*(index//2)
        with Image.open(out/"renders"/file) as picture:
            sheet.paste(picture.resize((640,360),Image.Resampling.LANCZOS),(left,top+26))
        label.text((left+10,top+7),file.removesuffix(".png").replace("-"," ").title(),fill="white")
    sheet.save(out/"comparison.jpg",quality=91)


def run_godot(godot,out,play=False):
    with tempfile.TemporaryDirectory(prefix="godot-profile-",dir=out) as temp:
        env = {**os.environ,"APPDATA":temp,"XDG_DATA_HOME":temp,"XDG_CONFIG_HOME":temp,
               "RVA_FACADE_TILE_OUTPUT":str(out),"RVA_FACADE_TILE_PLAY":"1" if play else "0"}
        with (out/("play.log" if play else "godot.log")).open("w",encoding="utf-8") as log:
            subprocess.run([str(godot),"--path",str(PROJECT),"--resolution","1280x720",
                            "--rendering-method","gl_compatibility","--script",
                            "res://tools/preview_richmond_facade_tiles.gd"],check=True,
                           timeout=None if play else 150,stdout=log,stderr=subprocess.STDOUT,env=env)


def camera_for(sample,name):
    center = [(a+b)/2 for a,b in zip(sample["wall_a_xz"],sample["wall_b_xz"])]
    grade = sum(sample["base_m"])/2
    return {"name":name,"ground_hint":grade,"camera_xz":sample["road_xz"],"target_xz":center,
            "target_y":grade+(sample["roof_m"]-grade)*.42}


def use_source_cameras(profiles, cameras):
    if not any(row.get("preview_image_id") for row in profiles):
        return
    source = common.read(shockoe_facade_inventory.GIS / "rva_gis_manifest.json")
    project = Transformer.from_pipeline(source["source_projection"])
    east, north = source["origin_grid_m_en"]
    data = common.read(SHOCKOE_ROOF_SURVEY.parents[2] / "mapillary-cache/metadata.json")
    panos = {str(pano["id"]): pano for pano in data["panos"]}
    for row, camera in zip(profiles, cameras):
        pano = panos.get(row.get("preview_image_id"), {})
        geometry = pano.get("computed_geometry") or pano.get("geometry") or {}
        ll = geometry.get("coordinates")
        if not ll:
            continue
        easting, northing = project.transform(*ll[:2])
        position = [easting - east, north - northing]
        offset = [value - target for value, target in zip(position, camera["target_xz"])]
        distance = math.hypot(*offset)
        if 6 <= distance <= 40 and sum(a * b for a, b in zip(offset, row["outward_xz"])) >= .5 * distance:
            grade = camera["ground_hint"]
            camera.update(camera_xz=position, target_y=(grade + row["roof_m"]) / 2,
                          source_image_id=row["preview_image_id"], fov=79.0)


def fit_survey_roofs(snapshot, buildings, rows, requested):
    """Bind explicitly selected LiDAR roof bands to the cooked visual shells."""
    survey = common.read(SHOCKOE_ROOF_SURVEY)
    if survey.get("schema") != "rva-shockoe-roof-survey/1" or survey["active_manifest_sha256"] != snapshot:
        raise ValueError("Rebuild the Shockoe roof survey for the current Free Drive snapshot.")
    candidates = {row["building_id"]: row for row in survey["buildings"]}
    meshes = common.read(shockoe_facade_inventory.MESHES)
    chunks = {chunk["id"] for chunk in meshes["chunks"]}
    source = common.read(shockoe_facade_inventory.GIS / "rva_gis_manifest.json")
    project = Transformer.from_pipeline(source["source_projection"])
    east, north = source["origin_grid_m_en"]
    anchors = {district: project.transform(*lonlat) for district, lonlat in DISTRICTS.items()}
    cell_m = meshes["streaming_cell_m"]
    fits = []
    for building_id in sorted(set(requested)):
        frontages = [row for row in rows if row["building_id"] == building_id]
        measured = candidates.get(building_id)
        if not frontages or not measured or measured["gate"] != "passes_single_band":
            raise ValueError(f"No eligible, consistent roof band for selected frontages: {building_id}")
        building = buildings[building_id]
        outline = building["footprint_xz"]
        prior = frontages[0]["roof_m"]
        if (fingerprint(outline) != measured["footprint_signature"]
                or not math.isclose(prior, measured["baseline_roof_m"], abs_tol=.001)):
            raise ValueError(f"Roof survey does not match the current geometry: {building_id}")
        roof = measured["registered_median_roof_m"]
        if not 1.0 <= abs(roof - prior) <= 12.0:
            raise ValueError(f"Roof change is outside the supported range: {building_id}")
        polygon = shape(outline)
        centre = polygon.representative_point()
        district = min(anchors, key=lambda name: math.dist((centre.x + east, north - centre.y), anchors[name]))
        chunk = chunk_id(district, math.floor(centre.x / cell_m), math.floor(-centre.y / cell_m))
        if chunk not in chunks:
            raise ValueError(f"Roof fit is missing its cooked cell: {building_id}")
        record = {"building_id": building_id, "prior_roof_m": prior, "roof_m": roof,
                  "outline_xz": outline["coordinates"][0][:-1], "area_m2": polygon.area,
                  "evidence": "registered_lidar_single_band",
                  "allow_raise": roof > prior}
        fits.append({"record": record, "cell_file": f"buildings_{chunk}.scn",
                     "building": {**building, "roof_m": prior}})
        building["height_m"] += roof - prior
        for row in frontages:
            row["roof_m"] = roof
    return fits


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--area",choices=("church_hill","shockoe_bottom"),default="church_hill")
    parser.add_argument("--street", action="append", default=[], help="Filter output by playable street name")
    parser.add_argument("--wall-id", action="append", default=[], help="Build and capture only the selected GIS wall IDs")
    parser.add_argument("--observations", type=Path, help="Use a separate reviewed observation file for a wall preview")
    parser.add_argument("--fit-roof", action="append", default=[],
                        help="Fit a selected Shockoe building visual shell to its audited LiDAR roof band.")
    parser.add_argument("--plan-only",action="store_true",help="Inventory and profiles without Blender")
    parser.add_argument("--procedural",action="store_true",help="Use only procedural details")
    parser.add_argument("--look",choices=("classic","illustrated","sketch","ink_wash","clear_line","grungy","cartoon"),
                        default="classic",
                        help="Select the façade and street presentation")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--render",action="store_true",help="Capture fixed before/after views in Godot")
    mode.add_argument("--play",action="store_true",help="Launch Free Drive with the optional façade stream")
    parser.add_argument("--blender",type=Path,default=common.BLENDER)
    parser.add_argument("--godot",type=Path,default=common.GODOT)
    args = parser.parse_args(argv)
    if args.observations and (args.procedural or not args.wall_id):
        parser.error("--observations requires --wall-id and is incompatible with --procedural")
    if args.fit_roof and (args.area != "shockoe_bottom" or not args.wall_id):
        parser.error("--fit-roof requires the Shockoe Bottom area and explicit wall IDs.")
    if args.plan_only and (args.render or args.play):
        parser.error("Godot needs baked tiles")
    started = time.perf_counter()
    snapshot,buildings,blocks,sources,protected,protected_walls = design(args.area)
    rows,excluded = inventory(buildings.values(),blocks,{name.casefold() for name in args.street},
                              check_sightlines=args.area == "shockoe_bottom")
    if args.wall_id:
        selected = set(args.wall_id)
        missing = selected - {row["wall_id"] for row in rows}
        if missing:
            parser.error("Walls outside the eligible inventory: " + ", ".join(sorted(missing)))
        rows = [row for row in rows if row["wall_id"] in selected]
    if not rows:
        parser.error("No eligible frontages on the requested playable streets.")
    roof_fits = fit_survey_roofs(snapshot, buildings, rows, args.fit_roof) if args.fit_roof else []
    out = OUTPUT
    if args.area != "church_hill":
        out /= args.area
    if args.look != "classic":
        out /= args.look
    if args.street or args.procedural:
        out /= "selection-"+key([sorted(name.casefold() for name in args.street),args.procedural])[:12]
    if args.wall_id:
        out /= "walls-"+key(sorted(set(args.wall_id)))[:12]
    if args.observations:
        out /= "observations-"+common.sha(args.observations)[:12]
    if roof_fits:
        out /= "lidar-roofs-"+key([item["record"] for item in roof_fits])[:12]
    if args.plan_only:
        out /= "plan"
    out.mkdir(parents=True,exist_ok=True)
    groups = defaultdict(list)
    sides = defaultdict(Counter)
    reviews = []
    profiles = []
    limits = common.read(CONFIG)["quality"]
    visual_observations = {} if args.procedural else load_visual_observations(args.observations or VISUAL_OBSERVATIONS)
    for row in rows:
        source = None if args.procedural else sources.get(row["wall_id"])
        # The old 214 profile has no usable openings. Use the two-angle review
        # only for the explicitly selected, survey-fitted North 21st packet.
        if (os.environ.get("RVA_NORTH21_REVIEW") == "1" and args.observations
                and row["wall_id"] in visual_observations and row["building_id"] in args.fit_roof
                and source and not source.get("openings")):
            source = None
        detail = make_profile(row,buildings[row["building_id"]],source,limits,visual_observations)
        if args.area == "shockoe_bottom":
            detail, hold = shockoe_facade_inventory.design_frontage(detail)
            if hold:
                reviews.append(hold)
                excluded["held_for_roof_shell_review"] = excluded.get("held_for_roof_shell_review",0)+1
                continue
            if args.procedural and detail["evidence"] == "historic_survey":
                detail = make_profile(row,buildings[row["building_id"]],None,limits,visual_observations)
            if not all(valid_opening(item,row) for item in detail["openings"]):
                raise ValueError("Shockoe frontage contains an out-of-bounds opening: "+row["wall_id"])
        profiles.append(detail)
        groups[row["tile"]].append(detail)
        sides[row["block"]][row["side"]] += 1
        if detail["flags"]:
            reviews.append({name:detail[name] for name in ("wall_id","address","block","side","flags")})
    common.write(out/"profiles.json",profiles)
    common.write(out/"review-queue.json",reviews)
    if not profiles:
        parser.error(f"No frontages passed review. See {out / 'review-queue.json'}")
    planning = time.perf_counter()-started
    geometry_look = "grungy" if args.look == "cartoon" else args.look
    tiles = [] if args.plan_only else bake(groups,snapshot,args.blender,out,geometry_look)
    baking = time.perf_counter()-started-planning
    # One repeatable camera per side on the block with the most frontages.
    active_block = max(sides,key=lambda block:(min(sides[block].values()) if len(sides[block])==2 else 0,
                                               sum(sides[block].values()),block))
    cameras = []
    street_art = {}
    for side in ("left","right"):
        candidates = [row for row in profiles if row["block"] == active_block and row["side"] == side]
        if candidates:
            sample = min(candidates,key=lambda row:(abs(row["road_distance_m"]-12),
                                                   -row["wall_length_m"],row["wall_id"]))
            cameras.append(camera_for(sample,side))
    if args.area == "shockoe_bottom":
        sunrise = next((row for row in profiles if row["wall_id"] == shockoe_facade_inventory.SUNRISE),None)
        if sunrise:
            cameras.append({**camera_for(sunrise,"sunrise-warehouse"),"fov":85.0})
            if args.look != "classic":
                block = next(block for block in blocks
                             if f'{block["street"]}/{block["start_node"]}/{block["end_node"]}' == sunrise["block"])
                road = LineString(block["points"])
                station = road.project(Point(sunrise["road_xz"]))
                offset = 12 if road.length-station > station else -12
                eye = road.interpolate(max(0,min(road.length,station+offset)))
                cameras.append({**camera_for(sunrise,"sunrise-corner"),
                                "camera_xz":[eye.x,eye.y],"fov":75.0})
        main_street = [row for row in profiles if row["street"] == "East Main Street"
                       and row["primary_frontage"]]
        if main_street:
            sample = min(main_street,key=lambda row:(row["family"] != "storefront",
                                                     abs(row["road_distance_m"]-12),row["wall_id"]))
            cameras.append(camera_for(sample,"east-main"))
        if args.look in DRAWN_LOOKS:
            study = next((row for row in profiles if row["wall_id"] == BRICK_STUDY_WALL),None)
            if study:
                a,b = study["wall_a_xz"],study["wall_b_xz"]
                dx,dz = [(last-first)/study["wall_length_m"] for first,last in zip(a,b)]
                nx,nz = study["outward_xz"]
                target = [a[0]+3.55*dx,a[1]+3.55*dz]
                cameras.append({**camera_for(study,"brick-study"),
                                "camera_xz":[target[0]+3.4*nx-2.1*dx,target[1]+3.4*nz-2.1*dz],
                                "target_xz":target,"target_y":sum(study["base_m"])/2+1.58,"fov":60.0})
                if args.look in STREET_LOOKS:
                    target = [a[0]+5.2*dx,a[1]+5.2*dz]
                    grade = sum(study["base_m"])/2
                    street_art["sign"] = [target[0]+.275*nx,grade+3.22,target[1]+.275*nz,nx,nz]
                    cameras.append({**camera_for(study,"franklin-corner-study"),
                                    "camera_xz":[target[0]+9.1*nx+8.8*dx,target[1]+9.1*nz+8.8*dz],
                                    "target_xz":[target[0]-2.6*dx,target[1]-2.6*dz],
                                    "target_y":grade+3.12,"fov":64.0})
    if args.look in {"grungy","cartoon"} and street_art and not args.plan_only:
        from tools.grunge_street_art import build_posters
        street_art["posters"] = build_posters(out, profiles)
    if args.look == "cartoon" and street_art:
        parked = common.read(STREETS)["franklin_corner"]["parked_sedan"]
        x,y,z = parked["position"]
        tx,_,tz = parked["forward"]
        nx,nz = -tz,tx
        if (study["road_xz"][0]-x)*nx+(study["road_xz"][1]-z)*nz < 0:
            nx,nz = -nx,-nz
        for label,along,lateral in (("prius-front",5.0,3.85),("prius-side",0,7.9),("prius-rear",-5.0,3.85)):
            cameras.append({"name":label,"camera_xz":[x+along*tx+lateral*nx,z+along*tz+lateral*nz],
                            "ground_hint":y,"target_xz":[x,z],"target_y":y+.75,"fov":47.0})
    if args.wall_id:
        cameras = [camera_for(row, "wall-"+key(row["wall_id"])[:8]) for row in profiles]
        use_source_cameras(profiles, cameras)
        for row, camera in zip(profiles, cameras):
            if row["wall_length_m"] >= 30:
                distance = max(1.0, math.dist(camera["camera_xz"], camera["target_xz"]))
                vertical_fov = math.degrees(2 * math.atan(row["wall_length_m"] / (2 * distance * (16 / 9))))
                camera["fov"] = min(110.0, max(65.0, vertical_fov + 15.0))
    manifest = {"schema":"rva-facade-tiles/1","snapshot":snapshot,"look":args.look,
                "tiles":tiles,"cameras":cameras,"street_art":street_art}
    if roof_fits:
        manifest["roof_fits"] = roof_fits
    common.write(out/"manifest.json",manifest)
    render_seconds = None
    if args.render:
        begin_render = time.perf_counter()
        run_godot(args.godot,out)
        compare(out)
        render_seconds = round(time.perf_counter()-begin_render,3)
    flagged = Counter(flag for row in reviews for flag in row["flags"])
    summary = {"area":args.area,"look":args.look,"frontages":len(profiles),
               "buildings":len({row["building_id"] for row in profiles}),
               "protected_authored_buildings":protected,
               "protected_dressed_walls":protected_walls,
               "blocks":dict(sides),"exclusions":excluded,"preview_block":active_block,
               "photo_upgraded_frontages":sum(row["observed_openings"]>0 for row in profiles),
               "survey_informed_frontages":sum(row["evidence"]=="historic_survey" for row in profiles),
               "photo_observed_openings":sum(row["observed_openings"] for row in profiles),
               "photo_guided_frontages":sum(row.get("photo_guided_openings",0)>0 for row in profiles),
               "photo_guided_openings":sum(row.get("photo_guided_openings",0) for row in profiles),
               "review_queue_size":len(reviews),"review_flags":dict(flagged),"review_minutes":None,
               "frontages_without_registered_reference":sum(not row["source_views"] or
                                                            row.get("photo_guided_openings",0)>0 for row in profiles),
               "tiles_built":sum(not row["cache_hit"] for row in tiles),
               "tiles_reused":sum(row["cache_hit"] for row in tiles),
               "asset_bytes":sum(row["bytes"] for row in tiles),
               "planning_seconds":round(planning,3),"bake_seconds":round(baking,3),
               "render_seconds":render_seconds}
    common.write(out/"summary.json",summary)
    print(out)
    print(json.dumps(summary))
    if args.play:
        run_godot(args.godot,out,play=True)
    return out


if __name__ == "__main__":
    main()
