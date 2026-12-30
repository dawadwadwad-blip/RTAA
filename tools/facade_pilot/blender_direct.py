"""Build the isolated direct-photo trial asset for 200 North 21st Street.

Run headless after ``direct_trial build``:

    blender.exe -b -P tools/facade_pilot/blender_direct.py -- \
        --trial outputs/freebuff-facade-direct-trial/direct-profile.json \
        --out godot/station_trial/assets/facade_pilot_direct

The wall, openings and trim come from the direct trial profile.  The visible
street-facing shingle slope is its own mesh, built from staggered, slightly
offset tabs with four original shingle colours.  No Mapillary pixels enter the
asset and nothing is written into the baseline ``facade_pilot`` namespace.
"""
from __future__ import annotations

import argparse
import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blender_export as base  # noqa: E402


def world(profile, u, elevation, depth):
    length = float(profile["dimensions"]["length_m"])
    ax, az = (float(value) for value in profile["gis"]["orientation"]["a_xz"])
    bx, bz = (float(value) for value in profile["gis"]["orientation"]["b_xz"])
    outward = profile["gis"]["orientation"]["outward_xz"]
    return Vector((
        ax + (bx - ax) / length * u + outward[0] * depth,
        -(az + (bz - az) / length * u) - outward[1] * depth,
        elevation,
    ))


def add_box(name, location, size, material, collection, parent, angle):
    return base.box(name, location, size, material, collection, parent, angle)


def build(profile, output_dir):
    base.reset_scene()
    collection = bpy.data.collections.new("facade_pilot_direct")
    bpy.context.scene.collection.children.link(collection)
    materials = {
        "brick": base.make_material("pilot_brick", base.PALETTE["brick"], brick=True),
        "trim": base.make_material("pilot_trim", base.PALETTE["trim"], roughness=0.55),
        "glass": base.make_material("pilot_glass", base.PALETTE["glass"], roughness=0.15, metal=0.15),
        "door": base.make_material("pilot_door", (0.035, 0.048, 0.043, 1.0), roughness=0.38),
        "stone": base.make_material("pilot_stone", base.PALETTE["stone"], roughness=0.8),
        "slate": base.make_material("pilot_slate", base.PALETTE["slate"], roughness=0.6),
        "metal": base.make_material("pilot_iron", (0.10, 0.11, 0.10, 1.0), roughness=0.35, metal=0.6),
        "wood": base.make_material("pilot_wood", base.PALETTE["wood"], roughness=0.65),
    }
    def srgb_to_linear(channel):
        channel = channel / 255.0
        return channel / 12.92 if channel <= 0.04045 else ((channel + 0.055) / 1.055) ** 2.4

    # The reusable builder originally assumed brick.  East Broad has a painted
    # clapboard frontage too, so honour the profile's observed model material
    # rather than forcing every house into the brick palette.
    wall_spec = profile.get("model_material") or {}
    if not wall_spec:
        # Fall back to the wall band actually sampled from the rectification so
        # the model does not silently default every new wall to cream.
        first = ((profile.get("features") or {}).get("materials") or [{}])[0]
        wall_spec = {"class": first.get("class") or "painted",
                     "hex": first.get("hex")}
    if wall_spec.get("class") == "brick":
        wall_material = materials["brick"]
    else:
        hex_value = str(wall_spec.get("hex") or "#c9c4b8").lstrip("#")
        rgba = tuple(srgb_to_linear(int(hex_value[i:i + 2], 16)) for i in (0, 2, 4)) + (1.0,)
        wall_material = base.make_material("pilot_painted", rgba, roughness=0.82)
    brick_material = materials["brick"]
    for node in brick_material.node_tree.nodes:
        if node.type == "TEX_IMAGE":
            for link in list(brick_material.node_tree.links):
                if link.to_node == node and link.to_socket.name == "Vector":
                    brick_material.node_tree.links.remove(link)
    shingle_materials = []
    for index, value in enumerate(profile["roof"]["shingle_colors"]):
        value = value.lstrip("#")
        rgba = tuple(srgb_to_linear(int(value[i:i + 2], 16)) for i in (0, 2, 4)) + (1.0,)
        shingle_materials.append(base.make_material("pilot_shingle_%02d" % (index + 1), rgba, roughness=0.92))
    shadow_material = base.make_material("pilot_shingle_shadow", (0.035, 0.030, 0.026, 1.0), roughness=0.95)

    dimensions = profile["dimensions"]
    orientation = profile["gis"]["orientation"]
    length = float(dimensions["length_m"])
    base_a, base_b = (float(value) for value in profile["gis"]["base_m"])
    roof_abs = float(profile["gis"]["roof_m"])
    eave_abs = base_a + float(dimensions["eave_m"])
    rise = roof_abs - eave_abs
    front_depth = float(profile["roof"].get("visual_front_depth_m", 0.34))
    back_depth = float(profile["roof"].get("visual_back_depth_m", 0.06))
    angle = math.atan2(-(float(orientation["b_xz"][1]) - float(orientation["a_xz"][1])),
                       float(orientation["b_xz"][0]) - float(orientation["a_xz"][0]))
    root = base.empty("facade_root", collection)
    root["profile_wall_id"] = profile["wall_id"]
    root["trial"] = "direct_photo_to_elevation"

    def grade(u):
        return base_a + (base_b - base_a) * min(1.0, max(0.0, u / max(length, 1e-6)))

    # Wall slab; the top is the estimated eave, with no wall above it.
    steps = max(2, int(round(length)))
    vertices = []
    for index in range(steps + 1):
        u = length * index / steps
        for d, elevation in ((0.0, grade(u)), (0.0, eave_abs), (-0.34, grade(u)), (-0.34, eave_abs)):
            point = world(profile, u, elevation, d)
            vertices.append((point.x, point.y, point.z))
    faces = []
    for index in range(steps):
        here, nxt = index * 4, (index + 1) * 4
        faces += [(here + 0, here + 1, nxt + 1, nxt + 0),
                  (here + 2, here + 3, nxt + 3, nxt + 2),
                  (here + 1, here + 3, nxt + 3, nxt + 1),
                  (here + 0, here + 2, nxt + 2, nxt + 0)]
    faces += [(0, 2, 3, 1), (steps * 4 + 1, steps * 4 + 3, steps * 4 + 2, steps * 4 + 0)]
    mesh = bpy.data.meshes.new("wall")
    mesh.from_pydata(vertices, [], faces)
    mesh.validate()
    mesh.update()
    wall = bpy.data.objects.new("wall", mesh)
    wall.data.materials.append(wall_material)
    uv_layer = wall.data.uv_layers.new(name="UVMap")
    tangent = Vector((float(orientation["b_xz"][0]) - float(orientation["a_xz"][0]),
                      -(float(orientation["b_xz"][1]) - float(orientation["a_xz"][1])), 0)).normalized()
    origin = world(profile, 0, 0, 0)
    for polygon in wall.data.polygons:
        for loop_index in polygon.loop_indices:
            vertex = wall.data.vertices[wall.data.loops[loop_index].vertex_index].co
            relative = Vector(vertex) - origin
            uv_layer.data[loop_index].uv = (relative.dot(tangent) * 0.5, vertex.z * 0.5)
    collection.objects.link(wall)
    wall.parent = root

    def place(name, u, v, width, height, d, material, thickness=0.10):
        centre = world(profile, u + width / 2, grade(u) + v + height / 2, d)
        return add_box(name, (centre.x, centre.y, centre.z), (width, thickness, height),
                       material, collection, root, angle)

    # A two-tone frontage (2108: red brick lower, white clapboard upper) needs a
    # second editable wall band; the base slab carries the lower material.
    tone = profile.get("two_tone") or {}
    if tone.get("upper") and tone.get("split_m") is not None:
        split = float(tone["split_m"])
        upper = tone["upper"]
        value = str(upper.get("hex") or "#ddd9cf").lstrip("#")
        rgba = tuple(srgb_to_linear(int(value[i:i + 2], 16)) for i in (0, 2, 4)) + (1.0,)
        upper_material = base.make_material("pilot_upper_painted", rgba, roughness=0.82)
        # Sit the band behind the glass plane (openings are placed at d=0.012)
        # so the upper-storey window is not painted over.
        band = place("wall_upper_band", 0.0, split, length,
                     max(0.05, float(dimensions["eave_m"]) - split), 0.002,
                     upper_material, 0.004)
        band["evidence"] = upper.get("evidence", "estimated")
        band.parent = root

    for opening in profile["openings"]:
        name = opening["name"]
        is_door = opening["kind"] == "door"
        group = base.empty(name, collection, root)
        group["evidence"] = opening["evidence"]
        group["source_box_px"] = opening["source_box_px"]
        u, v = float(opening["u_m"]), float(opening["v_m"])
        width, height = float(opening["w_m"]), float(opening["h_m"])
        glass = place(name + "_glass", u, v, width, height, 0.012,
                      materials["door"] if is_door else materials["glass"], 0.03)
        glass.parent = group
        for suffix, uu, vv, ww, hh, d in (
            ("frame_left", u - 0.075, v - 0.06, 0.075, height + 0.12, 0.05),
            ("frame_right", u + width, v - 0.06, 0.075, height + 0.12, 0.05),
            ("frame_head", u - 0.06, v + height, width + 0.12, 0.11, 0.05),
            ("sill", u - 0.10, v - 0.14, width + 0.20, 0.09, 0.09),
        ):
            piece = place(name + "_" + suffix, uu, vv, ww, hh, d, materials["trim"], 0.09)
            piece.parent = group
        if is_door:
            transom = place(name + "_transom", u + 0.02, v + height * 0.72,
                            width - 0.04, 0.10, 0.06, materials["trim"], 0.08)
            transom.parent = group
        else:
            for suffix, uu, vv, ww, hh in (
                ("muntin_v", u + width / 2 - 0.02, v, 0.04, height),
                ("muntin_h", u, v + height / 2 - 0.02, width, 0.04),
            ):
                piece = place(name + "_" + suffix, uu, vv, ww, hh, 0.04, materials["trim"], 0.05)
                piece.parent = group

    # Projecting porch: a deck, a shallow roof, posts, railing and steps, all
    # separate editable meshes.  Depth is the documented estimate; the front
    # elevation cannot measure it.
    porch = (profile.get("features") or {}).get("porch") or {}
    if porch.get("present"):
        depth = float(porch.get("depth_m_estimated") or 1.85)
        door = next((opening for opening in profile["openings"]
                     if opening["kind"] == "door"), None)
        door_u = float(door["u_m"]) if door else length * 0.5
        full_width = bool(porch.get("full_width"))
        porch_width = (length - 0.5) if full_width else max(1.6, min(2.4, length * 0.3))
        porch_u = 0.25 if full_width else max(0.0, min(length - porch_width, door_u - porch_width * 0.5))
        deck = place("porch_deck", porch_u, 0.04, porch_width, 0.18, depth * 0.55,
                     materials["wood"], depth * 0.95)
        deck.parent = root
        # The source porches are raised; a solid inferred base closes the
        # visible underside gap.  It is a simplified skirt, not a measured
        # lattice or masonry detail.
        foundation = place("porch_foundation", porch_u, 0.0, porch_width, 0.22,
                          depth * 0.55, materials["stone"], depth * 0.90)
        foundation["evidence"] = "estimated support base"
        foundation.parent = root
        porch_roof = place("porch_roof", porch_u - 0.08, 2.92, porch_width + 0.16, 0.13,
                           depth * 0.62, materials["slate"], depth * 1.05)
        porch_roof.parent = root
        fascia = place("porch_fascia", porch_u - 0.08, 2.80, porch_width + 0.16, 0.16,
                       depth * 1.08, materials["trim"], 0.10)
        fascia.parent = root
        for index in range(3 if full_width else 2):
            column_u = porch_u + 0.10 + index * (porch_width - 0.28) / max(1, (2 if full_width else 1))
            post = place("porch_post_%02d" % (index + 1), column_u, 0.20, 0.13, 2.60,
                         depth * 0.94, materials["trim"], 0.13)
            post.parent = root
        rail = place("porch_rail", porch_u + 0.12, 0.86, porch_width - 0.30, 0.08,
                     depth * 0.96, materials["trim"], 0.07)
        rail.parent = root
        for step_index, (step_v, step_h, step_d) in enumerate(((0.0, 0.12, 0.18),
                                                               (0.12, 0.12, 0.40))):
            step = place("porch_step_%02d" % (step_index + 1), door_u - 0.70,
                         step_v, 1.40, step_h, depth * 0.98 + step_d,
                         materials["stone"], 0.80)
            step["evidence"] = "estimated"
            step.parent = root

    # Plinth.
    plinth_vertices = []
    for index in range(steps + 1):
        u = length * index / steps
        low = grade(u) - 0.45
        for d, elevation in ((0.09, low), (0.09, grade(u) + 0.16), (-0.15, low), (-0.15, grade(u) + 0.16)):
            point = world(profile, u, elevation, d)
            plinth_vertices.append((point.x, point.y, point.z))
    plinth_faces = []
    for index in range(steps):
        here, nxt = index * 4, (index + 1) * 4
        plinth_faces += [(here + 0, here + 1, nxt + 1, nxt + 0),
                         (here + 2, here + 3, nxt + 3, nxt + 2),
                         (here + 0, here + 2, nxt + 2, nxt + 0)]
    plinth_mesh = bpy.data.meshes.new("plinth")
    plinth_mesh.from_pydata(plinth_vertices, [], plinth_faces)
    plinth_mesh.validate()
    plinth_mesh.update()
    plinth = bpy.data.objects.new("plinth", plinth_mesh)
    plinth.data.materials.append(materials["stone"])
    collection.objects.link(plinth)
    plinth.parent = root

    # Documented eave: shallow cornice, pale fascia and dark gutter.  The roof
    # base sits exactly on this trim rather than floating above a blank wall.
    cornice = place("cornice", -0.04, dimensions["eave_m"] - 0.18, length + 0.08,
                    0.12, 0.10, materials["trim"], 0.12)
    cornice["evidence"] = "estimated"
    for name, elevation, d, size, material in (
        ("eave_fascia", eave_abs - 0.08, front_depth - 0.03, (length + 0.36, 0.10, 0.17), materials["trim"]),
        ("gutter", eave_abs - 0.20, front_depth - 0.02, (length + 0.40, 0.10, 0.10), materials["slate"]),
    ):
        centre = world(profile, length / 2, elevation, d)
        piece = add_box(name, (centre.x, centre.y, centre.z), size, material, collection, root, angle)
        piece["evidence"] = "observed" if name == "gutter" else "estimated"

    # Street-facing shingle slope: a separate editable mesh with staggered
    # courses, slight relief and four original colours.  No pixel texture.
    width = length + 0.36
    left_u = -0.18
    courses = int(profile["roof"]["courses"])
    rng = random.Random(200)
    # Dark backing behind the tabs keeps the existing production wall from
    # showing through small gaps between hand-cut shingles.
    backing_vertices = [
        tuple(world(profile, left_u, eave_abs - 0.01, front_depth - 0.01)),
        tuple(world(profile, left_u + width, eave_abs - 0.01, front_depth - 0.01)),
        tuple(world(profile, left_u + width, roof_abs, back_depth - 0.01)),
        tuple(world(profile, left_u, roof_abs, back_depth - 0.01)),
    ]
    backing_mesh = bpy.data.meshes.new("roof_backing")
    backing_mesh.from_pydata(backing_vertices, [], [(0, 1, 2, 3)])
    backing_mesh.validate()
    backing_mesh.update()
    backing = bpy.data.objects.new("roof_backing", backing_mesh)
    backing.data.materials.append(shadow_material)
    collection.objects.link(backing)
    backing.parent = root
    shingle_vertices = []
    shingle_faces = []
    material_indices = []
    for row in range(courses):
        t0, t1 = row / courses, (row + 1) / courses
        offset = 0.03 + rng.random() * 0.16
        row_colour = rng.randrange(len(shingle_materials))
        u = left_u + offset
        while u < left_u + width:
            cell = min(0.28 + rng.random() * 0.14, left_u + width - u)
            if cell <= 0.02:
                break
            u0, u1 = u, u + cell
            d0 = front_depth + (back_depth - front_depth) * t0
            d1 = front_depth + (back_depth - front_depth) * t1
            relief = 0.020 + rng.random() * 0.018
            base0 = world(profile, u0, eave_abs + t0 * rise, d0)
            base1 = world(profile, u1, eave_abs + t0 * rise, d0)
            top0 = world(profile, u0, eave_abs + t0 * rise + relief, d0)
            top1 = world(profile, u1, eave_abs + t0 * rise + relief, d0)
            end_t = min(1.0, max(t0 + 0.01, t1 + (rng.random() - 0.5) * (0.18 / courses)))
            end0 = world(profile, u0, eave_abs + end_t * rise + relief, d1)
            end1 = world(profile, u1, eave_abs + end_t * rise + relief, d1)
            index = len(shingle_vertices)
            shingle_vertices += [tuple(top0), tuple(top1), tuple(end1), tuple(end0),
                                 tuple(base0), tuple(base1)]
            shingle_faces += [(index, index + 1, index + 2, index + 3),
                              (index + 4, index + 5, index + 1, index + 0)]
            tab_colour = (row_colour if rng.random() > 0.18
                          else rng.randrange(len(shingle_materials)))
            material_indices += [tab_colour, len(shingle_materials)]
            u += cell
    shingle_mesh = bpy.data.meshes.new("shingle_roof")
    shingle_mesh.from_pydata(shingle_vertices, [], shingle_faces)
    shingle_mesh.validate()
    shingle_mesh.update()
    shingle = bpy.data.objects.new("shingle_roof", shingle_mesh)
    for material in shingle_materials + [shadow_material]:
        shingle.data.materials.append(material)
    for polygon, material_index in zip(shingle.data.polygons, material_indices):
        polygon.material_index = material_index
    collection.objects.link(shingle)
    shingle.parent = root
    shingle["evidence"] = "observed slope; depth unknown; visual recede documented"
    shingle["courses"] = courses
    shingle["roof_base_m"] = round(eave_abs, 3)
    shingle["roof_top_m"] = round(roof_abs, 3)
    shingle["visual_recede_m"] = round(front_depth - back_depth, 3)

    ridge = add_box("ridge_cap", tuple(world(profile, length / 2, roof_abs - 0.035, back_depth - 0.02)),
                    (length + 0.30, 0.20, 0.12), materials["slate"], collection, root, angle)
    ridge["evidence"] = "estimated rear edge"
    # Sloped rake boards give the roof a visible edge/depth in the oblique view.
    for name, side_u in (("rake_left", left_u), ("rake_right", left_u + width)):
        rake_vertices = [
            tuple(world(profile, side_u, eave_abs - 0.02, front_depth + 0.01)),
            tuple(world(profile, side_u, roof_abs, back_depth + 0.01)),
            tuple(world(profile, side_u, roof_abs, back_depth - 0.09)),
            tuple(world(profile, side_u, eave_abs - 0.02, front_depth - 0.09)),
        ]
        rake_mesh = bpy.data.meshes.new(name)
        rake_mesh.from_pydata(rake_vertices, [], [(0, 1, 2, 3)])
        rake_mesh.validate()
        rake_mesh.update()
        rake = bpy.data.objects.new(name, rake_mesh)
        rake.data.materials.append(materials["wood"])
        collection.objects.link(rake)
        rake.parent = root
        rake["evidence"] = "estimated visual edge"

    # A modest stoop and two rails are visible in the source; depth is estimated.
    door = next(opening for opening in profile["openings"] if opening["kind"] == "door")
    stoop_u = max(0.0, min(length - 1.8, door["u_m"] - 0.35))
    stoop = place("stoop", stoop_u, 0.0, 1.85, 0.22, 0.55, materials["stone"], 0.55)
    stoop["evidence"] = "observed presence; depth estimated"
    for side in (0, 1):
        rail = place("rail_%d" % (side + 1), stoop_u + 0.10 + side * 1.45, 0.20,
                     0.06, 0.88, 0.62, materials["metal"], 0.06)
        rail["evidence"] = "observed presence; height estimated"

    bpy.context.preferences.filepaths.save_version = 0
    key = profile["wall_id"].replace("/", "_") + "_direct"
    bpy.ops.wm.save_as_mainfile(filepath=str(output_dir / (key + ".blend")))
    bpy.ops.export_scene.gltf(
        filepath=str(output_dir / (key + ".glb")), export_format="GLB",
        use_selection=False, export_apply=True, export_yup=True,
        export_materials="EXPORT", export_image_format="AUTO",
    )
    manifest = {
        "schema": "rva-facade-pilot/direct-asset/1",
        "wall_id": profile["wall_id"],
        "address": profile["address"],
        "side": profile["side"],
        "trial": "direct_photo_to_elevation",
        "glb": key + ".glb",
        "blend": key + ".blend",
        "objects": sorted(obj.name for obj in collection.objects),
        "openings": profile["openings"],
        "placement": {
            "frame": "area x east, z south, y up; geometry authored in world metres",
            "origin_area": profile["gis"]["orientation"]["a_xz"],
            "tangent_xz": [profile["gis"]["orientation"]["b_xz"][0] - profile["gis"]["orientation"]["a_xz"][0],
                           profile["gis"]["orientation"]["b_xz"][1] - profile["gis"]["orientation"]["a_xz"][1]],
            "outward_xz": profile["gis"]["orientation"]["outward_xz"],
            "length_m": length,
            "base_m": profile["gis"]["base_m"],
            "roof_m": roof_abs,
            "eave_m": round(eave_abs, 3),
        },
        "dimensions": profile["dimensions"],
        "counts": {
            "windows": sum(1 for opening in profile["openings"] if opening["kind"] == "window"),
            "doors": sum(1 for opening in profile["openings"] if opening["kind"] == "door"),
            "bays": len((profile.get("features") or {}).get("bays") or []),
            "observed_windows": sum(1 for opening in profile["openings"]
                                   if opening["kind"] == "window" and opening.get("evidence") == "observed"),
            "modelled_windows": sum(1 for opening in profile["openings"] if opening["kind"] == "window"),
            "observed_doors": sum(1 for opening in profile["openings"]
                                 if opening["kind"] == "door" and opening.get("evidence") == "observed"),
            "modelled_doors": sum(1 for opening in profile["openings"] if opening["kind"] == "door"),
            "observed_openings": sum(1 for opening in profile["openings"]
                                    if opening.get("evidence") == "observed"),
            "estimated_openings": sum(1 for opening in profile["openings"]
                                     if opening.get("evidence") == "estimated"),
        },
        "roof": profile["roof"],
        "baseline_glb": "godot/station_trial/assets/facade_pilot/osm_way_371544518_ring_0_edge_2.glb",
        "notes": [
            "Direct photo-to-elevation trial; no rectified panel, masks or multi-view fusion.",
            "Shingle roof is a separate editable mesh with staggered, offset tabs.",
            "Exact opening sizes are estimated; roof depth, chimney and rear roof are unknown and not guessed.",
            "No Mapillary pixels in the asset; brick texture is the original game texture.",
        ],
    }
    (output_dir / (key + ".json")).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    (output_dir / "manifest.json").write_text(json.dumps({
        "schema": "rva-facade-pilot/direct-assets/1",
        "assets": [manifest],
    }, indent=2) + "\n", encoding="utf-8")
    print("exported " + manifest["glb"] + " objects=" + str(len(manifest["objects"])), flush=True)
    return manifest


def main(argv):
    parser = argparse.ArgumentParser()
    parser.add_argument("--trial", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args(argv)
    profile = json.loads(Path(args.trial).read_text(encoding="utf-8"))
    output = Path(args.out)
    output.mkdir(parents=True, exist_ok=True)
    build(profile, output)
    return 0


if __name__ == "__main__":
    arguments = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(arguments))