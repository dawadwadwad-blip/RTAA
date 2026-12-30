"""Deterministic Blender build of pilot facades from the measured profiles.

Run headless:

    blender.exe -b -P tools/facade_pilot/blender_export.py -- \
        --profiles outputs/freebuff-facade-pilot/profiles.json \
        --out godot/station_trial/assets/facade_pilot

Every feature is a named, editable object (``wall``, ``window_03``, ``door``,
``cornice``, ``porch_steps`` ...) so a re-fitted profile rebuilds the same
hierarchy. Only the project's own brick material image is used; no Mapillary
pixels enter the asset.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
BRICK_TEXTURE = ROOT / "godot/station_trial/assets/shockoe_materials/Bricks097_Color.jpg"


def slug(value):
    return "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in str(value))


PALETTE = {
    "brick": (0.42, 0.19, 0.14, 1.0),
    "trim": (0.88, 0.83, 0.71, 1.0),
    "glass": (0.13, 0.17, 0.19, 1.0),
    "door_teal": (0.12, 0.24, 0.21, 1.0),
    "stone": (0.62, 0.57, 0.48, 1.0),
    "slate": (0.24, 0.25, 0.27, 1.0),
    "wood": (0.55, 0.48, 0.38, 1.0),
}


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def tinted_brick():
    """Bake the concept-art brick tint into a texture copy.

    glTF drops a MixRGB node, so the tint has to live in the pixels to reach the
    GLB; this keeps the project texture and the palette aligned in the export.
    """
    target = ROOT / "outputs/freebuff-facade-pilot/materials/Bricks097_Color_pilot.png"
    if target.exists():
        return target
    target.parent.mkdir(parents=True, exist_ok=True)
    source = bpy.data.images.load(str(BRICK_TEXTURE), check_existing=True)
    width, height = source.size
    pixels = np.array(source.pixels[:], dtype=np.float32).reshape(height, width, 4)
    pixels[..., 0] = np.clip(pixels[..., 0] * 0.95, 0.0, 1.0)
    pixels[..., 1] = np.clip(pixels[..., 1] * 0.66, 0.0, 1.0)
    pixels[..., 2] = np.clip(pixels[..., 2] * 0.56, 0.0, 1.0)
    baked = bpy.data.images.new("pilot_brick_tint", width, height, alpha=True)
    baked.pixels = pixels.ravel().tolist()
    baked.filepath_raw = str(target)
    baked.file_format = "PNG"
    baked.save()
    return target


def make_material(name, colour, roughness=0.75, brick=False, metal=0.0):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    principled = material.node_tree.nodes.get("Principled BSDF")
    principled.inputs["Base Color"].default_value = colour
    principled.inputs["Roughness"].default_value = roughness
    principled.inputs["Metallic"].default_value = metal
    if brick and BRICK_TEXTURE.exists():
        nodes = material.node_tree.nodes
        image = bpy.data.images.load(str(tinted_brick()), check_existing=True)
        texture = nodes.new("ShaderNodeTexImage")
        texture.image = image
        mapping = nodes.new("ShaderNodeMapping")
        coordinates = nodes.new("ShaderNodeTexCoord")
        mapping.inputs["Scale"].default_value = (0.62, 0.62, 0.62)
        material.node_tree.links.new(coordinates.outputs["Object"], mapping.inputs["Vector"])
        material.node_tree.links.new(mapping.outputs["Vector"], texture.inputs["Vector"])
        material.node_tree.links.new(texture.outputs["Color"], principled.inputs["Base Color"])
    return material


def box(name, centre, size, material, collection, parent, angle):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=centre)
    obj = bpy.context.active_object
    obj.name = name
    obj.rotation_euler[2] = angle
    obj.scale = (size[0], size[1], size[2])
    obj.data.materials.append(material)
    for existing in list(obj.users_collection):
        existing.objects.unlink(obj)
    collection.objects.link(obj)
    obj.parent = parent
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return obj


def empty(name, collection, parent=None):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_size = 0.35
    collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def build_facade(profile):
    reset_scene()
    collection = bpy.data.collections.new("facade_pilot")
    bpy.context.scene.collection.children.link(collection)
    materials = {
        "brick": make_material("pilot_brick", PALETTE["brick"], brick=True),
        "trim": make_material("pilot_trim", PALETTE["trim"], roughness=0.55),
        "glass": make_material("pilot_glass", PALETTE["glass"], roughness=0.15, metal=0.15),
        "door": make_material("pilot_door", PALETTE["door_teal"], roughness=0.45),
        "stone": make_material("pilot_stone", PALETTE["stone"], roughness=0.8),
        "slate": make_material("pilot_slate", PALETTE["slate"], roughness=0.6),
        "wood": make_material("pilot_wood", PALETTE["wood"], roughness=0.65),
    }
    wall_class = profile["features"]["materials"][0]["class"]
    wall_material = materials["brick"] if wall_class == "brick" else materials["wood"]

    dimensions = profile["dimensions"]
    orientation = profile["orientation"]
    ax, az = (float(v) for v in orientation["a_xz"])
    bx, bz = (float(v) for v in orientation["b_xz"])
    outward_xz = orientation["outward_xz"]
    length = float(dimensions["length_m"])
    base_a, base_b = (float(value) for value in dimensions["base_m"])
    roof = float(dimensions["roof_m"])
    eave = float(dimensions.get("wall_height_m") or (roof - min(base_a, base_b)))
    base_mid = (base_a + base_b) * 0.5
    eave_abs = base_mid + eave

    # Area frame (x east, z south, y up) -> Blender (x east, y north, z up).
    def world(u, elevation, depth):
        return Vector((
            ax + (bx - ax) / length * u + outward_xz[0] * depth,
            -(az + (bz - az) / length * u) - outward_xz[1] * depth,
            elevation,
        ))

    angle = math.atan2(-(bz - az), bx - ax)
    root = empty("facade_root", collection)
    root["profile_wall_id"] = profile["wall_id"]
    root["evidence_class"] = profile["evidence_class"]

    # Wall slab, bottom edge following the surveyed grade along the frontage.
    steps = max(2, int(round(length)))
    vertices = []
    for index in range(steps + 1):
        u = length * index / steps
        grade = base_a + (base_b - base_a) * index / steps
        for depth, elevation in ((0.0, grade), (0.0, eave_abs), (-0.34, grade), (-0.34, eave_abs)):
            point = world(u, elevation, depth)
            vertices.append((point.x, point.y, point.z))
    faces = []
    for index in range(steps):
        here, nxt = index * 4, (index + 1) * 4
        faces += [
            (here + 0, here + 1, nxt + 1, nxt + 0),
            (here + 2, here + 3, nxt + 3, nxt + 2),
            (here + 1, here + 3, nxt + 3, nxt + 1),
            (here + 0, here + 2, nxt + 2, nxt + 0),
        ]
    faces.append((0, 2, 3, 1))
    last = steps * 4
    faces.append((last + 1, last + 3, last + 2, last + 0))
    mesh = bpy.data.meshes.new("wall")
    mesh.from_pydata(vertices, [], faces)
    mesh.validate()
    mesh.update()
    wall = bpy.data.objects.new("wall", mesh)
    wall.data.materials.append(wall_material)
    collection.objects.link(wall)
    wall.parent = root

    def grade(u):
        # Profile openings are measured up from the wall base, so the local
        # height has to ride on the surveyed grade at that station.
        return base_a + (base_b - base_a) * min(1.0, max(0.0, u / max(length, 1e-6)))

    def place(name, u, v, width, height, depth, material, thickness=0.10):
        centre = world(u + width / 2, grade(u) + v + height / 2, depth)
        return box(name, (centre.x, centre.y, centre.z), (width, thickness, height), material, collection, root, angle)

    features = []
    index = 0
    for opening in profile["features"]["openings"]:
        index += 1
        is_door = opening["kind"] == "door"
        name = ("door_%02d" if is_door else "window_%02d") % index
        group = empty(name, collection, root)
        group["evidence"] = opening["evidence"]
        group["detected"] = "no" if opening.get("generated") else "yes"
        u, v = float(opening["u_m"]), float(opening["v_m"])
        width, height = float(opening["w_m"]), float(opening["h_m"])
        glass = place(name + "_glass", u, v, width, height, 0.012,
                      materials["door"] if is_door else materials["glass"], 0.03)
        glass.parent = group
        for suffix, uu, vv, ww, hh, depth in (
            ("frame_left", u - 0.075, v - 0.06, 0.075, height + 0.12, 0.05),
            ("frame_right", u + width, v - 0.06, 0.075, height + 0.12, 0.05),
            ("frame_head", u - 0.06, v + height, width + 0.12, 0.11, 0.05),
            ("sill", u - 0.10, v - 0.14, width + 0.20, 0.09, 0.09),
        ):
            piece = place(name + "_" + suffix, uu, vv, ww, hh, depth, materials["trim"], 0.09)
            piece.parent = group
        features.append({"name": name, "kind": opening["kind"], "evidence": opening["evidence"],
                         "generated": bool(opening.get("generated")), "u_m": u, "v_m": v,
                         "w_m": width, "h_m": height})

    plinth_a = grade(0.0) - 0.45
    plinth_b = grade(length) - 0.45
    plinth_steps = max(2, int(round(length)))
    plinth_vertices = []
    for index in range(plinth_steps + 1):
        u = length * index / plinth_steps
        low = plinth_a + (plinth_b - plinth_a) * index / plinth_steps
        for depth, elevation in ((0.09, low), (0.09, grade(u) + 0.16), (-0.15, low), (-0.15, grade(u) + 0.16)):
            point = world(u, elevation, depth)
            plinth_vertices.append((point.x, point.y, point.z))
    plinth_faces = []
    for index in range(plinth_steps):
        here, nxt = index * 4, (index + 1) * 4
        plinth_faces += [
            (here + 0, here + 1, nxt + 1, nxt + 0),
            (here + 2, here + 3, nxt + 3, nxt + 2),
            (here + 0, here + 2, nxt + 2, nxt + 0),
        ]
    plinth_mesh = bpy.data.meshes.new("plinth")
    plinth_mesh.from_pydata(plinth_vertices, [], plinth_faces)
    plinth_mesh.validate()
    plinth_mesh.update()
    plinth = bpy.data.objects.new("plinth", plinth_mesh)
    plinth.data.materials.append(materials["stone"])
    collection.objects.link(plinth)
    plinth.parent = root

    for band in profile["features"]["materials"][1:]:
        v0, v1 = (float(value) for value in band["band_m"])
        colour = band["hex"].lstrip("#")
        rgba = tuple(int(colour[index:index + 2], 16) / 255.0 for index in (0, 2, 4)) + (1.0,)
        overlay_material = make_material("pilot_band_" + str(len(band["band_m"])), rgba, roughness=0.8)
        overlay = place("wall_band_%02d" % (len(features) + 1), 0.0, v0, length,
                        max(0.1, v1 - v0), 0.012, overlay_material, 0.02)
        overlay["evidence"] = band["evidence"]

    cornice = profile["features"]["cornice"]
    cornice_object = place("cornice", -0.06, eave - cornice["height_m"],
                           length + 0.12, cornice["height_m"], 0.10, materials["trim"], 0.16)
    cornice_object["evidence"] = cornice["evidence"]

    # The GIS height gives the top of the building; pitch beyond 1.6 m is not
    # supported by a single elevation, so the ridge is capped and set back.
    ridge = max(eave_abs, min(roof, eave_abs + 1.6))
    roof_height = ridge - eave_abs
    roof_vertices = []
    for u in (-0.2, length + 0.2):
        for depth, elevation in ((-1.5, eave_abs - 0.08), (0.16, eave_abs - 0.08),
                                 (-0.7, ridge)):
            point = world(u, elevation, depth)
            roof_vertices.append((point.x, point.y, point.z))
    roof_faces = [
        (0, 1, 4, 3),
        (3, 4, 5, 2),
        (0, 2, 5, 1),
        (0, 3, 2),
        (1, 5, 4),
    ]
    roof_mesh = bpy.data.meshes.new("roof")
    roof_mesh.from_pydata(roof_vertices, [], roof_faces)
    roof_mesh.validate()
    roof_mesh.update()
    roof_object = bpy.data.objects.new("roof_cap", roof_mesh)
    roof_object.data.materials.append(materials["slate"])
    collection.objects.link(roof_object)
    roof_object.parent = root
    roof_object["evidence"] = profile["features"]["roof_change"]["evidence"]

    if profile["features"]["porch"]["present"]:
        door_u = float(profile["features"]["door"]["u_m"])
        width = max(1.5, min(2.3, length * 0.2))
        left = max(0.0, min(length - width, door_u - width / 2))
        for name, uu, vv, ww, hh, depth, material in (
            ("porch_steps", left, 0.0, width, 0.42, 0.62, "stone"),
            ("porch_landing", left, 0.42, width, 0.12, 0.75, "stone"),
            ("porch_column_left", left + 0.07, 0.54, 0.12, 2.25, 0.72, "trim"),
            ("porch_column_right", left + width - 0.19, 0.54, 0.12, 2.25, 0.72, "trim"),
            ("porch_canopy", left - 0.05, 2.79, width + 0.10, 0.14, 0.85, "trim"),
        ):
            piece = place(name, uu, vv, ww, hh, depth, materials[material], 0.85 if "canopy" in name else 0.4)
            piece["evidence"] = "estimated"

    if profile["features"]["chimneys"]["present"]:
        chimney_centre = world(length * 0.74 + 0.39, ridge + 0.675, -0.7)
        chimney = box("chimney", (chimney_centre.x, chimney_centre.y, chimney_centre.z),
                      (0.78, 0.78, 1.35), materials["brick"], collection, root, angle)
        chimney["evidence"] = "estimated"

    return {
        "root": root.name,
        "objects": sorted(obj.name for obj in collection.objects),
        "openings": features,
        "materials": sorted(materials),
    }


def export(profile, output_dir):
    key = slug(profile["wall_id"])
    build = build_facade(profile)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(output_dir / (key + ".blend")))
    bpy.ops.export_scene.gltf(
        filepath=str(output_dir / (key + ".glb")),
        export_format="GLB",
        use_selection=False,
        export_apply=True,
        export_yup=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
    )
    manifest = {
        "schema": "rva-facade-pilot/asset/1",
        "wall_id": profile["wall_id"],
        "address": profile["address"],
        "side": profile["side"],
        "evidence_class": profile["evidence_class"],
        "glb": key + ".glb",
        "blend": key + ".blend",
        "objects": build["objects"],
        "openings": build["openings"],
        "placement": {
            "frame": "area x east, z south, y up; geometry is authored in world metres",
            "origin_area": [profile["orientation"]["a_xz"][0], profile["orientation"]["a_xz"][1]],
            "tangent_xz": [profile["orientation"]["b_xz"][0] - profile["orientation"]["a_xz"][0],
                           profile["orientation"]["b_xz"][1] - profile["orientation"]["a_xz"][1]],
            "outward_xz": profile["orientation"]["outward_xz"],
            "length_m": profile["dimensions"]["length_m"],
            "base_m": profile["dimensions"]["base_m"],
            "roof_m": profile["dimensions"]["roof_m"],
        },
        "dimensions": profile["dimensions"],
        "counts": profile["counts"],
        "notes": [
            "Object names follow the profile feature so a re-fit rebuilds the same hierarchy.",
            "Only the project brick image is textured; Mapillary pixels stay in review evidence.",
            "The GLB is authored at world origin with no scene transform, so Godot places it as exported.",
        ],
    }
    (output_dir / (key + ".json")).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def main(argv):
    parser = argparse.ArgumentParser()
    parser.add_argument("--profiles", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--only", nargs="*", default=None)
    args = parser.parse_args(argv)
    profiles = json.loads(Path(args.profiles).read_text(encoding="utf-8"))["profiles"]
    output = Path(args.out)
    output.mkdir(parents=True, exist_ok=True)
    written = []
    for profile in profiles:
        key = slug(profile["wall_id"])
        if args.only and key not in args.only:
            continue
        manifest = export(profile, output)
        written.append(manifest)
        print("exported " + manifest["glb"] + " objects=" + str(len(manifest["objects"])), flush=True)
    (output / "manifest.json").write_text(
        json.dumps({"schema": "rva-facade-pilot/assets/1", "assets": written}, indent=2) + "\n",
        encoding="utf-8",
    )
    return 0


if __name__ == "__main__":
    arguments = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(arguments))
