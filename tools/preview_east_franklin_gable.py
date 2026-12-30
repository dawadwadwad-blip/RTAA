"""Build the 2020 East Franklin façade study from the cached roof fit and street references."""

import argparse
from collections import defaultdict
import json
import math
from pathlib import Path

import numpy as np
from shapely import constrained_delaunay_triangles
from shapely.geometry import LineString, shape
from shapely.ops import split

from tools import build_richmond_facades as builder
from tools.facade_pilot import common


BUILDING_ID = "osm/way/207771791"
IMAGE_IDS = ["1634894217434965", "895594862197371"]
WALL = "#aca38f"
TRIM = "#c3b7a0"
RECESS = "#938c7b"
GLASS = "#353e42"
SASH = "#777c73"
ROOF = "#484e53"
DOOR = "#8f493d"


class Model:
    def __init__(self):
        self.surfaces = defaultdict(list)

    def face(self, color, vertices, normal):
        points = np.asarray(vertices, dtype=float)
        for i in range(1, len(points) - 1):
            triangle = points[[0, i, i + 1]]
            face_normal = np.cross(triangle[1] - triangle[0], triangle[2] - triangle[0])
            if np.linalg.norm(face_normal) < 1e-8:
                continue
            # Godot's surface triangles use clockwise winding.
            if np.dot(face_normal, normal) > 0:
                triangle = triangle[::-1]
            self.surfaces[color].append(triangle.round(6).tolist())


class Elevation:
    def __init__(self, model, a, b, outward):
        self.model = model
        self.a = np.asarray(a)
        self.length = math.dist(a, b)
        self.tangent = (np.asarray(b) - self.a) / self.length
        self.outward = np.asarray(outward)

    def point(self, x, y, depth):
        east, south = self.a + self.tangent * x + self.outward * depth
        return east, y, south

    def panel(self, color, vertices, depth=0):
        self.model.face(color, [self.point(x, y, depth) for x, y in vertices],
                        (self.outward[0], 0, self.outward[1]))

    def rect(self, color, x, y, width, height, depth):
        self.panel(color, [(x, y), (x + width, y), (x + width, y + height), (x, y + height)], depth)

    def sash(self, x, bottom, width, height, depth=0):
        self.rect(TRIM, x - .11, bottom - .10, width + .22, height + .22, depth + .032)
        self.rect(RECESS, x - .035, bottom - .02, width + .07, height + .045, depth + .039)
        self.rect(GLASS, x, bottom, width, height, depth + .045)
        self.rect(SASH, x + width * .475, bottom, width * .05, height, depth + .051)
        for level in (.24, .50, .76):
            self.rect(SASH, x, bottom + height * level, width, .033, depth + .051)
        self.rect(TRIM, x - .14, bottom - .115, width + .28, .09, depth + .079)

    def arch(self, x, bottom, width, height):
        for color, margin, depth in [(TRIM, .11, .139), (GLASS, 0, .162)]:
            points = [(x + (width / 2 + margin) * math.cos(i * math.pi / 18),
                       bottom + (height + margin) * math.sin(i * math.pi / 18))
                      for i in range(19)]
            self.panel(color, points, depth)
        self.rect(SASH, x - .02, bottom, .04, height * .97, .175)


def roof_and_walls(model, building, outline, fit):
    origin = np.asarray(fit["origin_xz"])
    along, across = np.asarray(fit["along_xz"]), np.asarray(fit["across_xz"])
    level, run, low, high = fit["height_and_slopes"]
    ridge = origin + across * fit["ridge_across_m"]

    def height(xz):
        delta = np.asarray(xz) - ridge
        cross = delta @ across
        return level + run * (delta @ along) + low * max(-cross, 0) + high * max(cross, 0)

    ridge_line = LineString([ridge - along * 100, ridge + along * 100])
    pieces = split(outline, ridge_line)
    if len(pieces.geoms) != 2 or abs(sum(p.area for p in pieces.geoms) - outline.area) > .01:
        raise ValueError("The measured ridge must split the full footprint in two.")
    for piece in pieces.geoms:
        for triangle in constrained_delaunay_triangles(piece).geoms:
            model.face(ROOF, [(x, height((x, z)), z) for x, z in list(triangle.exterior.coords)[:-1]], (0, 1, 0))

    elevations = []
    for wall in building["walls"]:
        a, b = np.asarray(wall["a_xz"]), np.asarray(wall["b_xz"])
        tangent = (b - a) / math.dist(a, b)
        outward = np.array([-tangent[1], tangent[0]])
        if outline.contains(shape({"type": "Point", "coordinates": (a + b) / 2 + outward * .1})):
            outward *= -1
        elevation = Elevation(model, a, b, outward)
        elevations.append(elevation)
        start, end = float((a - ridge) @ across), float((b - ridge) @ across)
        knots = [0, 1] if start * end >= 0 else [0, -start / (end - start), 1]
        grade_a, grade_b = wall["base_m"]
        for lo, hi in zip(knots, knots[1:]):
            elevation.panel(WALL, [(lo * elevation.length, grade_a + (grade_b - grade_a) * lo - .35),
                                   (hi * elevation.length, grade_a + (grade_b - grade_a) * hi - .35),
                                   (hi * elevation.length, height(a + (b - a) * hi)),
                                   (lo * elevation.length, height(a + (b - a) * lo))])
    return elevations, height


def dormer(side, x, roof_height):
    """Build a vertical face and intersect its gabled cap with the main roof."""
    depth = -.72
    half_width = .96

    def main_height(u, offset):
        return roof_height(side.point(u, 0, offset)[::2])

    base = main_height(x, depth) - .13
    eave = base + 2.05
    peak = eave + .86
    left, right = x - half_width, x + half_width
    side.panel(WALL, [(left, base), (right, base), (right, eave), (x, peak), (left, eave)], depth)
    side.sash(x - .46, base + .28, .92, 1.51, depth)

    def junction(u, y):
        near, far = depth, depth - 8
        if not main_height(u, near) < y <= main_height(u, far):
            raise ValueError("Dormer roof must meet the measured slope before the ridge.")
        for _ in range(24):
            middle = (near + far) / 2
            if main_height(u, middle) < y:
                near = middle
            else:
                far = middle
        return side.point(u, y, far - .01)

    apex_join = junction(x, peak)
    for edge, sign in ((left, -1), (right, 1)):
        cheek_join = junction(edge, eave)
        side.model.face(ROOF, [side.point(edge, eave, depth - .005), side.point(x, peak, depth - .005),
                               apex_join, cheek_join], (0, 1, 0))
        side.model.face(RECESS, [side.point(edge, main_height(edge, depth) - .15, depth),
                                 side.point(edge, eave, depth), cheek_join],
                        (side.tangent[0] * sign, 0, side.tangent[1] * sign))
        side.panel(TRIM, [(edge + sign * .085, eave - .05), (x, peak + .085),
                          (x, peak - .055), (edge, eave - .14)], depth + .062)


def franklin_details(front, side, roof_height, side_grade):
    width = front.length
    # The gable face uses traced proportions from the supplied corner view and cached panoramas.
    cornice_y = 30.64
    profile = [(0, 33.16), (.045 * width, 33.16), (.416 * width, 36.70),
               (.891 * width, 31.94), (width, 31.94)]
    for (a, y_a), (b, y_b) in zip(profile, profile[1:]):
        front.panel(WALL, [(a, cornice_y), (b, cornice_y), (b, y_b), (a, y_a)], .12)
        front.panel(TRIM, [(a, y_a - .14), (b, y_b - .14), (b, y_b), (a, y_a)], .16)
        # Close the narrow gap between the raised masonry face and the measured roof edge.
        front.model.face(TRIM, [front.point(a, y_a, .12), front.point(b, y_b, .12),
                                front.point(b, y_b, -.27), front.point(a, y_a, -.27)], (0, 1, 0))
        front.panel(WALL, [(a, cornice_y), (b, cornice_y), (b, y_b), (a, y_a)], -.27)
    for x, y, sign in ((*profile[0], -1), (*profile[-1], 1)):
        front.model.face(WALL, [front.point(x, cornice_y, .12), front.point(x, y, .12),
                                front.point(x, y, -.27), front.point(x, cornice_y, -.27)],
                         (front.tangent[0] * sign, 0, front.tangent[1] * sign))
    for fraction, top in ((.105, 35.04), (.632, 36.88)):
        # Rectangular masonry chimney silhouettes visible near the front roof.
        x, depth, half_width = fraction * width, -.43, .33
        p = front.point(x, 0, depth)
        bottom = roof_height([p[0], p[2]]) - .5
        base = [front.point(x + dx, bottom, depth + dz)
                for dx, dz in ((-half_width, -.32), (half_width, -.32), (half_width, .32), (-half_width, .32))]
        cap = [(a, top, b) for a, _, b in base]
        for i in range(4):
            j = (i + 1) % 4
            normal = np.cross(np.subtract(base[j], base[i]), (0, 1, 0))
            front.model.face(WALL, [base[i], base[j], cap[j], cap[i]], normal)
        cap_center = np.mean(cap, axis=0)
        overhang = [tuple(cap_center + (np.array(point) - cap_center) * 1.22) for point in cap]
        front.model.face(TRIM, overhang, (0, 1, 0))
    for x, arch_width, arch_height in [(.19, 1.27, .69), (.453, 1.94, 1.05), (.73, 1.44, .76)]:
        front.arch(x * width, 31.63, arch_width, arch_height)
    for band in (20.72, 24.29, 27.57, 30.40, 30.64):
        front.rect(RECESS, 0, band - .045, width, .085, .17)
        front.rect(TRIM, 0, band, width, .16 if band < 30 else .18, .19)
    for index, bay in enumerate((.145, .36, .605, .845)):
        center = bay * width
        for row, bottom in enumerate((17.99, 21.45, 24.76, 28.03)):
            front.rect(RECESS, center - 1.04, bottom - .23, 2.08, 2.51, .01)
            if index == 3 and row == 0:
                front.rect(TRIM, center - .72, 17.56, 1.44, 2.95, .045)
                front.rect(DOOR, center - .58, 17.56, 1.16, 2.72, .06)
                front.rect("#c19473", center - .45, 19.79, .90, .062, .07)
            else:
                front.sash(center - .62, bottom, 1.24, 1.95)
    for x in (.05, .25, .48, .73, .965):
        front.rect(TRIM, x * width - .12, 17.42, .24, 13.69, .10)
    for i in range(8):
        x = side.length * (.065 + i * .123)
        grade = side_grade[0] + (side_grade[1] - side_grade[0]) * x / side.length
        for bottom in (18.3, 21.49, 24.8, 28.0):
            if bottom > grade + .26:
                side.sash(x - .48, bottom, .96, min(1.77, 30.27 - bottom))
    eave_a = roof_height(side.point(0, 0, 0)[::2])
    eave_b = roof_height(side.point(side.length, 0, 0)[::2])
    side.panel(RECESS, [(0, eave_a - .34), (side.length, eave_b - .34),
                        (side.length, eave_b - .095), (0, eave_a - .095)], .105)
    side.panel(TRIM, [(0, eave_a - .12), (side.length, eave_b - .12),
                      (side.length, eave_b + .06), (0, eave_a + .06)], .155)
    for fraction in (.135, .345, .565, .785):
        dormer(side, fraction * side.length, roof_height)

    def grade_at(x):
        return side_grade[0] + (side_grade[1] - side_grade[0]) * x / side.length

    base_finish = "#aba99d"
    railing = "#444341"
    for fraction in (.34, .59):
        x = side.length * fraction
        bottom = grade_at(x) + .12
        side.rect(base_finish, x - .65, bottom - .055, 1.3, .47, .031)
        side.rect(GLASS, x - .54, bottom, 1.08, .32, .039)
        for bar in range(1, 7):
            side.rect(railing, x - .54 + bar * 1.08 / 7, bottom, .025, .32, .044)
    start, end = 1.7, .81 * side.length
    rail_depth = .78
    for level in (.44, .86):
        side.panel(railing, [(start, grade_at(start) + level), (end, grade_at(end) + level),
                             (end, grade_at(end) + level + .037), (start, grade_at(start) + level + .037)],
                   rail_depth)
    for x in np.linspace(start, end, 14):
        side.rect(railing, x - .023, grade_at(x) + .03, .046, .91, rail_depth + .008)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--assembly-data", type=Path,
                        help="Write the reviewed shell recipe to the given path instead of rendering")
    args = parser.parse_args()
    snapshot, buildings, blocks, *_ = builder.design("shockoe_bottom")
    building = buildings[BUILDING_ID]
    survey = builder.SHOCKOE_ROOF_SURVEY
    report = common.read(survey.with_name("gable-osm-way-207771791.json"))
    outline = shape(building["footprint_xz"])
    if (report["snapshot"] != snapshot or report["building_id"] != BUILDING_ID
            or report["footprint_signature"] != builder.fingerprint(building["footprint_xz"])
            or report["roof_survey_sha256"] != common.sha(survey) or not report["gable_improves_on_flat"]):
        raise ValueError("Refresh the measured gable fit before building the preview.")
    model = Model()
    elevations, height = roof_and_walls(model, building, outline, report["fit"])
    franklin_details(*elevations[:2], height, building["walls"][1]["base_m"])
    rows, _ = builder.inventory([building], blocks, set(), check_sightlines=True)
    front, side = sorted(rows, key=lambda row: row["wall_id"])[:2]
    prior = front["roof_m"]
    meshes = common.read(builder.shockoe_facade_inventory.MESHES)
    gis = common.read(builder.shockoe_facade_inventory.GIS / "rva_gis_manifest.json")
    project = builder.Transformer.from_pipeline(gis["source_projection"])
    east, north = gis["origin_grid_m_en"]
    center = outline.representative_point()
    district = min(builder.DISTRICTS, key=lambda name: math.dist(
        (center.x + east, north - center.y), project.transform(*builder.DISTRICTS[name])))
    size = meshes["streaming_cell_m"]
    chunk = builder.chunk_id(district, math.floor(center.x / size), math.floor(-center.y / size))
    record = dict(building_id=BUILDING_ID, prior_roof_m=prior, roof_m=30.5, area_m2=outline.area,
                  outline_xz=building["footprint_xz"]["coordinates"][0][:-1])
    replacement = {
        "cell_file": f"buildings_{chunk}.scn", "record": record, "building": {**building, "roof_m": prior},
        "surfaces": dict(model.surfaces),
    }
    if args.assembly_data:
        recipe = {"schema": "rva-street-shell/1", "snapshot": snapshot, **replacement}
        surfaces = recipe.pop("surfaces")
        header = json.dumps(recipe, indent=2).rstrip()[:-1].rstrip()
        batches = [f'    "{color}": [\n'
                   + ",\n".join("      " + json.dumps(triangle, separators=(",", ":")) for triangle in triangles)
                   + "\n    ]" for color, triangles in surfaces.items()]
        args.assembly_data.write_text(header + ',\n  "surfaces": {\n' + ",\n".join(batches) + "\n  }\n}\n",
                                      encoding="utf-8")
        return
    street = builder.camera_for(front, "street-corner")
    builder.use_source_cameras([{**front, "preview_image_id": IMAGE_IDS[0]}], [street])
    street["target_y"], street["fov"] = 26.5, 52
    oblique = builder.camera_for(side, "side-return")
    oblique["target_y"], oblique["fov"] = 27.5, 74
    roof_view = {**street, "name": "roof-and-dormers", "height_above_ground_m": 15, "target_y": 31.2}
    side_elevation = elevations[1]
    camera_x, _, camera_z = side_elevation.point(-4.0, 0, 19.5)
    target_x, _, target_z = side_elevation.point(6.0, 0, 0)
    reference_view = dict(name="side-roof-reference-angle", camera_xz=[camera_x, camera_z],
                          ground_hint=18.6, height_above_ground_m=5.5,
                          target_xz=[target_x, target_z], target_y=27.3, fov=56)
    out = builder.OUTPUT / "shockoe_bottom" / "east-franklin-2020-side-base"
    out.mkdir(parents=True, exist_ok=True)
    common.write(out / "manifest.json", {
        "schema": "rva-facade-tiles/1", "snapshot": snapshot, "look": "sketch", "tiles": [],
        "cameras": [street, oblique, roof_view, reference_view], "shell_replacement": replacement,
        "references": {"mapillary": IMAGE_IDS, "roof_report": report,
                       "street_detail_basis": "Approximate dimensions inferred from corner photographs"},
    })
    builder.run_godot(common.GODOT, out)
    builder.compare(out)
    print(out)


if __name__ == "__main__":
    main()
