"""Deterministic Blender build for the isolated 200 North 21st revision.

    blender.exe -b -P tools/facade_pilot/blender_revision.py -- \
        --trial outputs/freebuff-facade-direct-revision/revision-profile.json \
        --out godot/station_trial/assets/facade_pilot_revision

Two editable variants are exported, never into the baseline or the direct-trial
namespace:

* ``eave``        - 0.21 m design fascia, current direct materials
* ``illustrated`` - the same geometry with original low-contrast generated
                    brick and shingle textures.

The narrow ``upper_shell_substitute`` underlay is address-scoped visual cover
for the old production wall above the revised eave.  It is not measured wall
geometry and is never written into the production scene.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import random
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blender_export as base  # noqa: E402
from revision_art import PALETTE, SHINGLES  # noqa: E402




def srgb(channel):
    channel = channel / 255.0
    return channel / 12.92 if channel <= 0.04045 else ((channel + 0.055) / 1.055) ** 2.4


def rgba(hex_value):
    value = hex_value.lstrip("#")
    return tuple(srgb(int(value[i:i + 2], 16)) for i in (0, 2, 4)) + (1.0,)


def rgba_srgb(hex_value):
    """Raw sRGB channels for a generated image tagged sRGB.

    Blender's image pixels are sampled through the image colorspace.  Storing
    scene-linear values in an sRGB-tagged image double-darkens the texture,
    which made the first illustrated pass nearly black.
    """
    value = hex_value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) / 255.0 for i in (0, 2, 4)) + (1.0,)


def _texture(name, kind):
    """A small, deterministic low-contrast texture; no source pixels."""
    height, width = 256, 512
    pixels = np.ones((height, width, 4), dtype=np.float32)
    if kind == "brick":
        rows, columns = 24, 16
        base = np.array(rgba_srgb(PALETTE["brick"])[:3], dtype=np.float32)
        # A slightly darker mortar band is still matte, but reads at 11 m.
        mortar = np.clip(np.array(rgba_srgb(PALETTE["mortar"])[:3], dtype=np.float32) * 0.90, 0.0, 1.0)
        rng = random.Random(38)
        for row in range(rows):
            y0 = int(row * height / rows)
            y1 = int((row + 1) * height / rows)
            offset = 0 if row % 2 == 0 else width // columns // 2
            for column in range(columns + 1):
                x0 = (column * width // columns + offset) % width
                x1 = ((column + 1) * width // columns + offset) % width
                variation = 0.94 + rng.random() * 0.06
                # A small mortar mix keeps the illustrated wall warmer and less
                # saturated than the direct baseline without hiding the courses.
                tint = np.clip(base * variation * 0.94 + mortar * 0.06, 0.0, 1.0)
                if x1 <= x0:
                    pixels[y0:y1, x0:width, :3] = tint
                    pixels[y0:y1, 0:x1, :3] = tint
                else:
                    pixels[y0:y1, x0:x1, :3] = tint
            # Mortar is a quiet band, not a black grid.
            pixels[y0:min(y0 + 2, height), :, :3] = mortar
            # A quiet top-edge catch keeps the course readable without a grid.
            pixels[y0:min(y0 + 1, height), :, :3] = np.clip(tint * 1.02, 0.0, 1.0)
            for x in range(0, width, width // columns):
                pixels[y0:y1, max(0, x - 1):min(width, x + 2), :3] = mortar
    elif kind == "shingle":
        rows = 16
        base = np.array(rgba_srgb(PALETTE["shingle"])[:3], dtype=np.float32)
        mid = np.array(rgba_srgb(PALETTE["shingle_mid"])[:3], dtype=np.float32)
        dark = np.array(rgba_srgb(PALETTE["shingle_dark"])[:3], dtype=np.float32)
        light = np.array(rgba_srgb(PALETTE["shingle_light"])[:3], dtype=np.float32)
        rng = random.Random(81)
        for row in range(rows):
            y0 = int(row * height / rows)
            y1 = int((row + 1) * height / rows)
            # Broad course blocks keep value variation calm across the roof.
            course = base * (0.98 + (row % 4) * 0.006)
            tabs = 28
            x = -(width // tabs) if row % 2 else 0
            while x < width:
                tab = int(width / tabs * (0.85 + rng.random() * 0.30))
                colour = course
                if rng.random() < 0.10:
                    colour = (mid if rng.random() < 0.70 else (light if rng.random() < 0.5 else dark))
                x0, x1 = max(0, x), min(width, x + tab)
                if x1 > x0:
                    pixels[y0:y1, x0:x1, :3] = colour
                    # Fine seams are intentionally only one pixel and low contrast.
                    pixels[y0:y1, x0:min(x0 + 1, width), :3] = dark * 0.96
                x += tab
            pixels[y0:min(y0 + 3, height), :, :3] = dark * 0.93
    else:
        raise ValueError(kind)
    image = bpy.data.images.new(name, width=width, height=height, alpha=True)
    image.colorspace_settings.name = "sRGB"
    image.pixels.foreach_set(pixels.ravel())
    image.pack()
    image.file_format = "PNG"
    return image


def textured_material(name, image, roughness=0.92):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    principled = nodes.get("Principled BSDF")
    principled.inputs["Base Color"].default_value = (0.5, 0.5, 0.5, 1.0)
    principled.inputs["Roughness"].default_value = roughness
    principled.inputs["Metallic"].default_value = 0.0
    texture = nodes.new("ShaderNodeTexImage")
    texture.image = image
    texture.interpolation = "Linear"
    texture.extension = "REPEAT"
    material.node_tree.links.new(texture.outputs["Color"], principled.inputs["Base Color"])
    return material


def make_materials(mode):
    mats = {
        "trim": base.make_material("revision_trim", rgba(PALETTE["trim"]), roughness=0.82),
        "trim_shadow": base.make_material("revision_trim_shadow", rgba(PALETTE["stone"]), roughness=0.90),
        "glass": base.make_material("revision_glass", rgba(PALETTE["glass"]), roughness=0.42, metal=0.0),
        "door": base.make_material("revision_door", rgba(PALETTE["door"]), roughness=0.72),
        "stone": base.make_material("revision_stone", rgba(PALETTE["stone"]), roughness=0.92),
        "iron": base.make_material("revision_iron", rgba(PALETTE["iron"]), roughness=0.66, metal=0.25),
        "shell_shadow": base.make_material("revision_shell_shadow", rgba(PALETTE["shell_shadow"]), roughness=0.98),
    }
    if mode == "illustrated":
        mats["brick"] = textured_material("revision_illustrated_brick", _texture("revision_brick", "brick"), 0.94)
        mats["shingle"] = textured_material("revision_illustrated_shingle", _texture("revision_shingle", "shingle"), 0.96)
        mats["shingle_colors"] = [mats["shingle"]]
    else:
        brick = base.make_material("revision_brick", rgba(PALETTE["brick"]), brick=True)
        # glTF drops the object-coordinate mapping; use the UVs that are already on the wall.
        for node in brick.node_tree.nodes:
            if node.type == "TEX_IMAGE":
                for link in list(brick.node_tree.links):
                    if link.to_node == node and link.to_socket.name == "Vector":
                        brick.node_tree.links.remove(link)
        mats["brick"] = brick
        mats["shingle_colors"] = [
            base.make_material("revision_shingle_%02d" % index, rgba(value), roughness=0.95)
            for index, value in enumerate(SHINGLES)
        ]
    return mats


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


def quad(name, points, material, collection, root, uvs=None):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(point) for point in points], [], [(0, 1, 2, 3)])
    mesh.validate()
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(material)
    collection.objects.link(obj)
    obj.parent = root
    if uvs:
        layer = obj.data.uv_layers.new(name="UVMap")
        for index, uv in enumerate(uvs):
            layer.data[index].uv = uv
    return obj


def build(profile, output_dir, mode):
    base.reset_scene()
    collection = bpy.data.collections.new("facade_pilot_revision_" + mode)
    bpy.context.scene.collection.children.link(collection)
    mats = make_materials(mode)
    dimensions = profile["dimensions"]
    orientation = profile["gis"]["orientation"]
    length = float(dimensions["length_m"])
    base_a, base_b = (float(value) for value in profile["gis"]["base_m"])
    roof_abs = float(profile["gis"]["roof_m"])
    eave_abs = base_a + float(dimensions["eave_m"])
    rise = roof_abs - eave_abs
    front = float(profile["revision"]["roof_front_depth_m"])
    back = float(profile["revision"]["roof_back_depth_m"])
    shell_depth = float(profile["revision"]["shell_substitute_depth_m"])
    fascia_projection = float(profile["revision"]["design_eave_projection_m"])
    angle = math.atan2(-(float(orientation["b_xz"][1]) - float(orientation["a_xz"][1])),
                       float(orientation["b_xz"][0]) - float(orientation["a_xz"][0]))
    root = base.empty("facade_root", collection)
    root["profile_wall_id"] = profile["wall_id"]
    root["revision_mode"] = mode
    root["design_eave_projection_m"] = fascia_projection

    def grade(u):
        return base_a + (base_b - base_a) * min(1.0, max(0.0, u / max(length, 1e-6)))

    # Wall slab.  Its top is the eave; the old production wall above is hidden by
    # the address-scoped underlay, not edited in the scene.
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
    wall.data.materials.append(mats["brick"])
    collection.objects.link(wall)
    wall.parent = root
    uv_layer = wall.data.uv_layers.new(name="UVMap")
    tangent = Vector((float(orientation["b_xz"][0]) - float(orientation["a_xz"][0]),
                      -(float(orientation["b_xz"][1]) - float(orientation["a_xz"][1])), 0)).normalized()
    origin = world(profile, 0, 0, 0)
    for polygon in wall.data.polygons:
        for loop_index in polygon.loop_indices:
            vertex = wall.data.vertices[wall.data.loops[loop_index].vertex_index].co
            relative = Vector(vertex) - origin
            uv_layer.data[loop_index].uv = (relative.dot(tangent) * 0.32, vertex.z * 0.45)

    def place(name, u, v, width, height, d, material, thickness=0.10):
        centre = world(profile, u + width / 2, grade(u) + v + height / 2, d)
        return add_box(name, (centre.x, centre.y, centre.z), (width, thickness, height),
                       material, collection, root, angle)

    for opening in profile["openings"]:
        name = opening["name"]
        is_door = opening["kind"] == "door"
        group = base.empty(name, collection, root)
        group["evidence"] = opening["evidence"]
        group["source_box_px"] = opening["source_box_px"]
        u, v = float(opening["u_m"]), float(opening["v_m"])
        width, height = float(opening["w_m"]), float(opening["h_m"])
        glass = place(name + "_glass", u, v, width, height, 0.012,
                      mats["door"] if is_door else mats["glass"], 0.03)
        glass.parent = group
        for suffix, uu, vv, ww, hh, d in (
            ("frame_left", u - 0.075, v - 0.06, 0.075, height + 0.12, 0.05),
            ("frame_right", u + width, v - 0.06, 0.075, height + 0.12, 0.05),
            ("frame_head", u - 0.06, v + height, width + 0.12, 0.11, 0.05),
            ("sill", u - 0.10, v - 0.14, width + 0.20, 0.09, 0.09),
        ):
            piece = place(name + "_" + suffix, uu, vv, ww, hh, d, mats["trim"], 0.09)
            piece.parent = group
        if is_door:
            transom = place(name + "_transom", u + 0.02, v + height * 0.72,
                            width - 0.04, 0.10, 0.06, mats["trim"], 0.08)
            transom.parent = group
        else:
            for suffix, uu, vv, ww, hh in (
                ("muntin_v", u + width / 2 - 0.02, v, 0.04, height),
                ("muntin_h", u, v + height / 2 - 0.02, width, 0.04),
            ):
                piece = place(name + "_" + suffix, uu, vv, ww, hh, 0.04, mats["trim"], 0.05)
                piece.parent = group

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
    plinth.data.materials.append(mats["stone"])
    collection.objects.link(plinth)
    plinth.parent = root

    # The revised eave: outer face is exactly the design projection; the roof
    # face is 0.01 m behind it so the fascia caps the edge instead of z-fighting.
    cornice = place("cornice", -0.04, dimensions["eave_m"] - 0.18, length + 0.08,
                    0.12, 0.10, mats["trim"], 0.12)
    cornice["evidence"] = "estimated"
    fascia = add_box(
        "eave_fascia",
        tuple(world(profile, length / 2, eave_abs - 0.075, fascia_projection - 0.04)),
        (length + 0.36, 0.08, 0.15), mats["trim"], collection, root, angle)
    fascia["evidence"] = "design 0.21 m; not surveyed"
    gutter = add_box(
        "gutter",
        tuple(world(profile, length / 2, eave_abs - 0.17, fascia_projection - 0.06)),
        (length + 0.40, 0.06, 0.10), mats["iron"], collection, root, angle)
    gutter["evidence"] = "observed presence; size estimated"
    for piece in (fascia, gutter):
        piece.parent = root

    # Roof face: from the modest eave to the GIS ridge.  This is the plane that
    # covers the blank old shell without moving the fascia outward.
    width = length + 0.36
    left_u = -0.18
    # Both variants use the same editable, tabbed lap-relief roof.  The
    # illustrated variant changes only the material set; its texture is mapped
    # continuously across the tabs so the geometry is not replaced by a quad.
    courses = int(profile["roof"]["courses"])
    # Geometry is deliberately independent of material assignment so both
    # variants export the same editable tabbed roof mesh.
    rng = random.Random(200)
    mat_rng = random.Random(201) if mode == "eave" else None
    shingle_vertices = []
    shingle_faces = []
    material_indices = []
    for row in range(courses):
        t0, t1 = row / courses, (row + 1) / courses
        offset = 0.03 + rng.random() * 0.16
        row_colour = mat_rng.randrange(len(mats["shingle_colors"])) if mat_rng is not None else 0
        u = left_u + offset
        while u < left_u + width:
            cell = min(0.28 + rng.random() * 0.14, left_u + width - u)
            if cell <= 0.02:
                break
            u0, u1 = u, u + cell
            d0 = front + (back - front) * t0
            d1 = front + (back - front) * t1
            relief = 0.018 + rng.random() * 0.014
            base0 = world(profile, u0, eave_abs + t0 * rise, d0)
            base1 = world(profile, u1, eave_abs + t0 * rise, d0)
            top0 = world(profile, u0, eave_abs + t0 * rise + relief, d0)
            top1 = world(profile, u1, eave_abs + t0 * rise + relief, d0)
            end_t = min(1.0, max(t0 + 0.015, t1 + (rng.random() - 0.5) * (0.16 / courses)))
            end0 = world(profile, u0, eave_abs + end_t * rise + relief, d1)
            end1 = world(profile, u1, eave_abs + end_t * rise + relief, d1)
            index = len(shingle_vertices)
            shingle_vertices += [tuple(top0), tuple(top1), tuple(end1), tuple(end0),
                                 tuple(base0), tuple(base1)]
            shingle_faces += [(index, index + 1, index + 2, index + 3),
                              (index + 4, index + 5, index + 1, index + 0)]
            if mat_rng is not None:
                tab_colour = row_colour if mat_rng.random() > 0.18 else mat_rng.randrange(len(mats["shingle_colors"]))
            else:
                tab_colour = 0
            material_indices += [tab_colour, len(mats["shingle_colors"])]
            u += cell
    shingle_mesh = bpy.data.meshes.new("shingle_roof")
    shingle_mesh.from_pydata(shingle_vertices, [], shingle_faces)
    shingle_mesh.validate()
    shingle_mesh.update()
    shingle = bpy.data.objects.new("shingle_roof", shingle_mesh)
    for material in mats["shingle_colors"] + [mats["shell_shadow"]]:
        shingle.data.materials.append(material)
    for polygon, material_index in zip(shingle.data.polygons, material_indices):
        polygon.material_index = material_index
    uv_layer = shingle.data.uv_layers.new(name="UVMap")
    for polygon in shingle.data.polygons:
        for loop_index in polygon.loop_indices:
            vertex = shingle.data.vertices[shingle.data.loops[loop_index].vertex_index].co
            relative = Vector(vertex) - origin
            u_rel = max(0.0, relative.dot(tangent) - left_u)
            uv_layer.data[loop_index].uv = (u_rel / width, (vertex.z - eave_abs) / rise)
    collection.objects.link(shingle) if shingle.name not in collection.objects else None
    shingle.parent = root
    shingle["evidence"] = "observed slope; depth unknown; illustrated material"
    shingle["courses"] = int(profile["roof"]["courses"])
    shingle["roof_base_m"] = round(eave_abs, 3)
    shingle["roof_top_m"] = round(roof_abs, 3)
    shingle["visual_recede_m"] = round(front - back, 3)
    shingle["eave_projection_m"] = fascia_projection

    # Address-scoped replacement for the old blank shell surface.  It is behind
    # the shingle plane and in front of the production wall, hidden at the eave.
    shell_points = [
        world(profile, 0.0, eave_abs + 0.005, shell_depth),
        world(profile, length, eave_abs + 0.005, shell_depth),
        world(profile, length, roof_abs - 0.005, shell_depth),
        world(profile, 0.0, roof_abs - 0.005, shell_depth),
    ]
    shell = quad("upper_shell_substitute", shell_points, mats["shell_shadow"], collection, root)
    shell["evidence"] = "visual substitute only; not measured wall or production geometry"
    shell["address_scope"] = profile["address"]
    shell["depth_m"] = shell_depth

    ridge = add_box("ridge_cap", tuple(world(profile, length / 2, roof_abs - 0.035, back - 0.02)),
                    (length + 0.30, 0.20, 0.12), mats["trim_shadow"], collection, root, angle)
    ridge["evidence"] = "estimated rear edge"
    for name, side_u in (("rake_left", left_u), ("rake_right", left_u + width)):
        rake_points = [
            world(profile, side_u, eave_abs - 0.02, front + 0.01),
            world(profile, side_u, roof_abs, back + 0.01),
            world(profile, side_u, roof_abs, back - 0.09),
            world(profile, side_u, eave_abs - 0.02, front - 0.09),
        ]
        rake = quad(name, rake_points, mats["trim"], collection, root)
        rake["evidence"] = "estimated visual edge"

    # Stoop and rails: observed presence, estimated depth/height.
    door = next(opening for opening in profile["openings"] if opening["kind"] == "door")
    stoop_u = max(0.0, min(length - 1.8, door["u_m"] - 0.35))
    stoop = place("stoop", stoop_u, 0.0, 1.85, 0.22, 0.55, mats["stone"], 0.55)
    stoop["evidence"] = "observed presence; depth estimated"
    for side in (0, 1):
        rail = place("rail_%d" % (side + 1), stoop_u + 0.10 + side * 1.45, 0.20,
                     0.06, 0.88, 0.62, mats["iron"], 0.06)
        rail["evidence"] = "observed presence; height estimated"

    bpy.context.preferences.filepaths.save_version = 0
    key = profile["wall_id"].replace("/", "_") + "_revision_" + mode
    bpy.ops.wm.save_as_mainfile(filepath=str(output_dir / (key + ".blend")))
    bpy.ops.export_scene.gltf(
        filepath=str(output_dir / (key + ".glb")), export_format="GLB",
        use_selection=False, export_apply=True, export_yup=True,
        export_materials="EXPORT", export_image_format="AUTO",
    )
    objects = sorted(obj.name for obj in collection.objects)
    variant = {
        "id": mode,
        "label": ("corrected eave only (0.21 m fascia)" if mode == "eave"
                  else "corrected eave + illustrated materials"),
        "glb": key + ".glb",
        "blend": key + ".blend",
        "json": key + ".json",
        "objects": objects,
        "eave_projection_m": fascia_projection,
        "roof_front_depth_m": front,
        "roof_back_depth_m": back,
        "shell_substitute_depth_m": shell_depth,
        "materials": ("rebuilt current-palette materials; not byte-identical direct materials" if mode == "eave"
                      else "illustrated low-contrast generated materials"),
        "roof_geometry_signature": hashlib.sha256(
            "\n".join("%.4f,%.4f,%.4f" % vertex for vertex in shingle_vertices).encode("ascii")
        ).hexdigest(),
        "roof_triangle_count": len(shingle_faces),
    }
    (output_dir / (key + ".json")).write_text(json.dumps(variant, indent=2) + "\n", encoding="utf-8")
    print("exported %s objects=%d" % (variant["glb"], len(objects)), flush=True)
    return variant


def main(argv):
    parser = argparse.ArgumentParser()
    parser.add_argument("--trial", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args(argv)
    profile = json.loads(Path(args.trial).read_text(encoding="utf-8"))
    output = Path(args.out)
    output.mkdir(parents=True, exist_ok=True)
    variants = [build(profile, output, mode) for mode in ("eave", "illustrated")]
    manifest = {
        "schema": "rva-facade-pilot/revision-assets/1",
        "address": profile["address"],
        "wall_id": profile["wall_id"],
        "current_baseline": "res://assets/facade_pilot_direct/"
                            + profile["wall_id"].replace("/", "_") + "_direct.glb",
        "current_visual_front_depth_m": profile["revision"]["current_direct_visual_front_depth_m"],
        "design_eave_projection_m": profile["revision"]["design_eave_projection_m"],
        "variants": variants,
    }
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print("wrote revision manifest", flush=True)
    return 0


if __name__ == "__main__":
    arguments = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(main(arguments))
