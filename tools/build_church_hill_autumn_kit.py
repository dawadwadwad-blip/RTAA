"""Bake the Church Hill autumn kit: slatted bench, iron lantern, street tree, porch.

Every asset is authored in metres with its feet on grade (y = 0). Colours come
from the owner concept art: warm ochre, muted brick, cream painted timber and
dark green iron. Forms stay simple and faceted so the kit reads at gameplay
distance and in silhouette. Run from the repository root:

    python tools/build_church_hill_autumn_kit.py

The review scene, its dusk-free daylight setup and its camera live here too, so
`godot/station_trial/tools/capture_church_hill_autumn_kit.gd` only has to pose
the camera and save the frames.
"""
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "godot/station_trial"
KIT = PROJECT / "assets/church_hill_autumn_kit"
KIT_RES = "res://assets/church_hill_autumn_kit"
MATERIAL_RES = KIT_RES + "/materials"
TEXTURES = {
    "masonry": "res://assets/shockoe_materials/Bricks097_Color.jpg",
    "paving": "res://assets/shockoe_materials/PavingStones005_Color.jpg",
}

MATERIALS = {
    "bark_mature": {"color": "8a7059", "roughness": 0.93},
    "leaf_ochre": {"color": "ab7740", "roughness": 0.90},
    "leaf_rust": {"color": "8a5e36", "roughness": 0.90},
    "leaf_gold": {"color": "bda257", "roughness": 0.90},
    "leaf_olive": {"color": "8a8d4e", "roughness": 0.90},
    "timber_ochre": {"color": "ad8148", "roughness": 0.80},
    "timber_cream": {"color": "ecdfc5", "roughness": 0.74},
    "iron_black": {"color": "262a2b", "roughness": 0.48, "metallic": 0.35},
    "iron_green": {"color": "2f4236", "roughness": 0.44, "metallic": 0.30},
    "brick_muted": {"color": "8a6c5e", "roughness": 0.92, "texture": "masonry"},
    "brick_wall": {"color": "8f6a56", "roughness": 0.94, "texture": "masonry"},
    "stone_warm": {"color": "b7aa96", "roughness": 0.90},
    "slate_dark": {"color": "4b4f52", "roughness": 0.82},
    "glass_lantern": {"color": "ffdfae", "roughness": 0.30, "emission": "ffc98a", "energy": 1.7},
    "glass_window": {"color": "6d7d80", "roughness": 0.35},
    "pine_door": {"color": "6f4c3c", "roughness": 0.70},
    "pavement_warm": {"color": "a89e90", "roughness": 0.96, "texture": "paving"},
    "lawn_autumn": {"color": "82804d", "roughness": 0.96},
    "asphalt_muted": {"color": "8a8781", "roughness": 0.97},
    "skin_warm": {"color": "c39a7c", "roughness": 0.75},
}
LEAF_SHADER = '''shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color = vec4(0.75, 0.45, 0.18, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.9;

void fragment() {
	// Flat face normals make the low-poly canopy read as faceted foliage.
	vec3 face_normal = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	face_normal *= dot(face_normal, VERTEX) > 0.0 ? -1.0 : 1.0;
	NORMAL = face_normal;
	ALBEDO = albedo.rgb;
	ROUGHNESS = roughness;
	SPECULAR = 0.22;
}
'''
UP = (0.0, 1.0, 0.0)
IDENT = ((1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))
MESH_TYPES = {"box": "BoxMesh", "cyl": "CylinderMesh", "blob": "SphereMesh"}


# ---------------------------------------------------------------- vector math


def add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def mul(a, value):
    return (a[0] * value, a[1] * value, a[2] * value)


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def length(a):
    return math.sqrt(dot(a, a))


def norm(a):
    return mul(a, 1.0 / length(a))


def lerp(a, b, t):
    return add(a, mul(sub(b, a), t))


def rot_x(degrees):
    r = math.radians(degrees)
    c, s = math.cos(r), math.sin(r)
    return ((1.0, 0.0, 0.0), (0.0, c, s), (0.0, -s, c))


def rot_y(degrees):
    r = math.radians(degrees)
    c, s = math.cos(r), math.sin(r)
    return ((c, 0.0, -s), (0.0, 1.0, 0.0), (s, 0.0, c))


def rot_z(degrees):
    r = math.radians(degrees)
    c, s = math.cos(r), math.sin(r)
    return ((c, s, 0.0), (-s, c, 0.0), (0.0, 0.0, 1.0))


def basis_up(direction, hint=UP):
    """Columns with local +Y along direction; roll stays predictable."""
    y = norm(direction)
    guide = hint if abs(dot(y, hint)) < 0.98 else (0.0, 0.0, 1.0)
    x = norm(cross(guide, y))
    return (x, y, cross(x, y))


def spherical(polar, azimuth):
    """Unit direction: polar away from +Y, azimuth from +X toward +Z."""
    p, a = math.radians(polar), math.radians(azimuth)
    return (math.sin(p) * math.cos(a), math.cos(p), math.sin(p) * math.sin(a))


def look_axes(position, target):
    """Columns whose local -Z points from position at target."""
    z = norm(sub(position, target))
    guide = UP if abs(dot(z, UP)) < 0.98 else (0.0, 0.0, 1.0)
    x = norm(cross(guide, z))
    return (x, cross(z, x), z)


def light_axes(travel):
    """DirectionalLight3D columns whose local -Z follows travel."""
    return look_axes((0.0, 0.0, 0.0), travel)


def place(origin, local, axes=IDENT):
    return add(origin, add(add(mul(axes[0], local[0]), mul(axes[1], local[1])), mul(axes[2], local[2])))


def scale_axes(axes, values):
    return (mul(axes[0], values[0]), mul(axes[1], values[1]), mul(axes[2], values[2]))


def linear(hex_digits):
    channels = [int(hex_digits[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in channels)


def color_text(values):
    return "Color(%s, 1)" % ", ".join(f"{v:.5f}" for v in values)


def transform_text(axes, origin):
    """Godot stores Transform3D as three basis rows followed by the origin."""
    x, y, z = axes
    values = (x[0], y[0], z[0], x[1], y[1], z[1], x[2], y[2], z[2], origin[0], origin[1], origin[2])
    return "Transform3D(%s)" % ", ".join(f"{v:.5f}" for v in values)


def mesh_text(mesh, key):
    kind, spec = mesh
    lines = [f'[sub_resource type="{MESH_TYPES[kind]}" id="{key}"]']
    if kind == "box":
        lines.append("size = Vector3(%s)" % ", ".join(f"{v:g}" for v in spec))
    elif kind == "cyl":
        height, bottom, top, segments = spec
        lines += [f"height = {height:g}", f"bottom_radius = {bottom:g}",
                  f"top_radius = {top:g}", f"radial_segments = {segments}", "rings = 0"]
    else:
        lines += ["radius = 1.0", "height = 2.0", "radial_segments = 8", "rings = 4"]
    return "\n".join(lines)


# ------------------------------------------------------------------- materials


def write_materials():
    (KIT / "materials").mkdir(parents=True, exist_ok=True)
    (KIT / "leaf_facets.gdshader").write_text(LEAF_SHADER, encoding="utf-8")
    for name, spec in MATERIALS.items():
        texture = spec.get("texture")
        values = linear(spec["color"])
        if name.startswith("leaf_"):
            lines = ['[gd_resource type="ShaderMaterial" format=3]', "",
                     f'[ext_resource type="Shader" path="{KIT_RES}/leaf_facets.gdshader" id="shader"]', "",
                     "[resource]", 'shader = ExtResource("shader")',
                     "shader_parameter/albedo = " + color_text(values),
                     f'shader_parameter/roughness = {spec["roughness"]:.2f}']
            (KIT / "materials" / f"{name}.tres").write_text("\n".join(lines) + "\n", encoding="utf-8")
            continue
        lines = ['[gd_resource type="StandardMaterial3D" format=3]', ""]
        if texture:
            lines += [f'[ext_resource type="Texture2D" path="{TEXTURES[texture]}" id="tex"]', ""]
        if texture == "masonry":
            # The same muted lift as the existing church bake keeps the brick calm.
            values = tuple(0.42 + 1.10 * v for v in values)
            scale = 0.62
        elif texture == "paving":
            values = tuple(0.36 + 1.02 * v for v in values)
            scale = 3.20
        else:
            scale = 1.0
        lines += ["[resource]", f"albedo_color = {color_text(values)}", f'roughness = {spec["roughness"]:.2f}']
        if spec.get("metallic"):
            lines.append(f'metallic = {spec["metallic"]:.2f}')
        if texture:
            lines += ['albedo_texture = ExtResource("tex")', "uv1_triplanar = true",
                      "uv1_world_triplanar = true",
                      f"uv1_scale = Vector3({scale:.2f}, {scale:.2f}, {scale:.2f})",
                      "texture_filter = 5"]
        if spec.get("emission"):
            lines += ["emission_enabled = true", f'emission = {color_text(linear(spec["emission"]))}',
                      f'emission_energy_multiplier = {spec["energy"]:.2f}']
        (KIT / "materials" / f"{name}.tres").write_text("\n".join(lines) + "\n", encoding="utf-8")


def material_file(name):
    return f"{MATERIAL_RES}/{name}.tres"


# ------------------------------------------------------------------- the scene


class Scene:
    """Collects parts and instances, then writes a readable Godot text scene."""

    def __init__(self, name, metadata):
        self.name = name
        self.metadata = metadata
        self.groups = []
        self.parts = []
        self.instances = []
        self.cameras = []
        self.parent = "."
        self.counters = {}

    def group(self, name):
        self.groups.append(name)
        self.parent = name

    def _name(self, label):
        count = self.counters.get(self.parent, 0) + 1
        self.counters[self.parent] = count
        return f"{label}_{count:02d}"

    def part(self, label, mesh, material, axes, origin):
        if material not in MATERIALS:
            raise ValueError(f"Unknown material {material}")
        self.parts.append({"label": self._name(label), "parent": self.parent, "mesh": mesh,
                           "material": material, "axes": axes, "origin": origin})

    def box(self, label, material, size, origin, axes=IDENT):
        self.part(label, ("box", tuple(round(v, 4) for v in size)), material, axes, origin)

    def cylinder(self, label, material, height, bottom, top, origin, axes=None, segments=8):
        self.part(label, ("cyl", (round(height, 4), round(bottom, 4), round(top, 4), segments)),
                  material, axes or basis_up(UP), origin)

    def blob(self, label, material, centre, radii, yaw=0.0):
        self.part(label, ("blob", ()), material, scale_axes(rot_y(yaw), radii), centre)

    def instance(self, name, scene, origin, yaw=0.0):
        self.instances.append({"name": name, "scene": scene, "axes": rot_y(yaw), "origin": origin})

    def camera(self, name, position, target, fov):
        self.cameras.append({"name": name, "axes": look_axes(position, target),
                             "origin": position, "fov": fov})

    def write(self, path, daylight=False):
        materials = sorted({part["material"] for part in self.parts})
        ext = [f'[ext_resource type="Material" path="{material_file(name)}" id="mat_{name}"]'
               for name in materials]
        scene_ids = {}
        for index, entry in enumerate(sorted({entry["scene"] for entry in self.instances})):
            scene_ids[entry] = f"scene_{index}"
            ext.append(f'[ext_resource type="PackedScene" path="{KIT_RES}/{entry}" id="scene_{index}"]')
        meshes = {}
        for part in self.parts:
            meshes.setdefault(part["mesh"], f"{part['mesh'][0]}_{len(meshes):03d}")
        sub = [mesh_text(mesh, key) for mesh, key in meshes.items()]
        if daylight:
            sub += [
                '[sub_resource type="ProceduralSkyMaterial" id="sky_material"]',
                "sky_top_color = Color(0.310, 0.478, 0.702, 1)",
                "sky_horizon_color = Color(0.882, 0.835, 0.745, 1)",
                "sky_curve = 0.14",
                "ground_bottom_color = Color(0.447, 0.424, 0.376, 1)",
                "ground_horizon_color = Color(0.855, 0.804, 0.714, 1)",
                "ground_curve = 0.03",
                "sun_angle_max = 12.0",
                "sun_curve = 0.06",
                "",
                '[sub_resource type="Sky" id="sky"]',
                'sky_material = SubResource("sky_material")',
                "",
                '[sub_resource type="Environment" id="environment"]',
                "background_mode = 2",
                'sky = SubResource("sky")',
                "ambient_light_source = 2",
                "ambient_light_color = Color(0.855, 0.839, 0.800, 1)",
                "ambient_light_energy = 0.55",
                "reflected_light_source = 2",
                "tonemap_mode = 3",
                "tonemap_exposure = 0.98",
            ]
        lines = [f"[gd_scene load_steps={len(ext) + len(sub) + 1} format=3]", ""] + ext + [""] + sub + [""]
        lines.append(f'[node name="{self.name}" type="Node3D"]')
        lines += [f"metadata/{key} = {value}" for key, value in self.metadata.items()]
        if daylight:
            lines += ["", '[node name="WorldEnvironment" type="WorldEnvironment" parent="."]',
                      'environment = SubResource("environment")',
                      "", '[node name="Sun" type="DirectionalLight3D" parent="."]',
                      f"transform = {transform_text(light_axes((0.60, -0.55, -0.58)), (0.0, 0.0, 0.0))}",
                      "light_color = Color(1.00000, 0.94900, 0.86700, 1)",
                      "light_energy = 1.45",
                      "shadow_enabled = true",
                      "directional_shadow_max_distance = 42.0",
                      "", '[node name="Fill" type="DirectionalLight3D" parent="."]',
                      f"transform = {transform_text(light_axes((-0.34, -0.30, -0.89)), (0.0, 0.0, 0.0))}",
                      "light_color = Color(0.82700, 0.86700, 0.94900, 1)",
                      "light_energy = 0.34",
                      "shadow_enabled = false"]
        for group in self.groups:
            lines += ["", f'[node name="{group}" type="Node3D" parent="."]']
        for part in self.parts:
            lines += ["", f'[node name="{part["label"]}" type="MeshInstance3D" parent="{part["parent"]}"]',
                      f'transform = {transform_text(part["axes"], part["origin"])}',
                      f'mesh = SubResource("{meshes[part["mesh"]]}")',
                      f'material_override = ExtResource("mat_{part["material"]}")']
        for entry in self.instances:
            lines += ["", f'[node name="{entry["name"]}" parent="." instance=ExtResource("{scene_ids[entry["scene"]]}")]',
                      f'transform = {transform_text(entry["axes"], entry["origin"])}']
        for camera in self.cameras:
            lines += ["", f'[node name="{camera["name"]}" type="Camera3D" parent="."]',
                      f'transform = {transform_text(camera["axes"], camera["origin"])}',
                      f'fov = {camera["fov"]:.1f}', "current = true", "near = 0.05", "far = 2000.0"]
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")


# --------------------------------------------------------------------- the bench


def bench():
    scene = Scene("SlattedParkBench", {
        "kit": '"church_hill_autumn_kit"',
        "origin": '"footprint centre on grade, +Z toward the street"',
        "size_m": "Vector3(1.84, 0.92, 0.65)",
        "seat_height_m": "0.50",
    })
    scene.group("Feet")
    for x in (-0.86, 0.86):
        for z in (0.26, -0.24):
            scene.box("Foot", "iron_black", (0.12, 0.02, 0.12), (x, 0.01, z))
    scene.group("Frame")
    for x in (-0.86, 0.86):
        scene.box("FrontLeg", "iron_black", (0.07, 0.44, 0.07), (x, 0.24, 0.26))
        scene.box("RearLeg", "iron_black", (0.07, 0.44, 0.07), (x, 0.24, -0.24))
        scene.box("SeatRail", "iron_black", (0.07, 0.08, 0.50), (x, 0.42, 0.01))
        scene.box("Stile", "iron_black", (0.07, 0.46, 0.07), (x, 0.68, -0.255), rot_x(-10))
    scene.box("Stretcher", "iron_black", (1.66, 0.05, 0.05), (0.0, 0.16, 0.01))
    scene.box("Apron", "iron_black", (1.68, 0.06, 0.04), (0.0, 0.40, 0.29))
    scene.group("Seat")
    for index in range(5):
        scene.box("SeatSlat", "timber_ochre", (1.70, 0.035, 0.088), (0.0, 0.4825, 0.215 - index * 0.098))
    scene.group("Back")
    back = basis_up((0.0, math.cos(math.radians(10)), -math.sin(math.radians(10))))
    for index in range(4):
        scene.part("BackSlat", ("box", (1.70, 0.095, 0.032)), "timber_ochre", back,
                   place((0.0, 0.46, -0.24), (0.0, 0.075 + index * 0.112, 0.0), back))
    scene.part("BackRail", ("box", (1.74, 0.05, 0.03)), "iron_black", back,
               place((0.0, 0.46, -0.24), (0.0, 0.435, 0.0), back))
    return scene


# ------------------------------------------------------------------ the lantern


def lantern():
    scene = Scene("DarkIronLantern", {
        "kit": '"church_hill_autumn_kit"',
        "origin": '"post centre on grade, +Z toward the street"',
        "size_m": "Vector3(0.55, 3.43, 0.55)",
        "lantern_head_from_m": "2.42",
    })
    scene.group("Post")
    scene.cylinder("Plinth", "iron_green", 0.32, 0.26, 0.22, (0.0, 0.16, 0.0))
    scene.cylinder("Skirt", "iron_green", 0.12, 0.22, 0.19, (0.0, 0.38, 0.0))
    scene.cylinder("Shaft", "iron_green", 1.86, 0.075, 0.058, (0.0, 1.37, 0.0))
    scene.cylinder("Collar", "iron_green", 0.10, 0.11, 0.10, (0.0, 1.30, 0.0))
    scene.cylinder("Neck", "iron_green", 0.12, 0.14, 0.12, (0.0, 2.36, 0.0))
    scene.group("Head")
    scene.cylinder("LanternBase", "iron_green", 0.05, 0.24, 0.23, (0.0, 2.445, 0.0))
    scene.cylinder("Glass", "glass_lantern", 0.48, 0.185, 0.19, (0.0, 2.71, 0.0))
    for index in range(8):
        angle = math.radians(index * 45.0)
        scene.box("Mullion", "iron_green", (0.028, 0.48, 0.028),
                  (math.sin(angle) * 0.19, 2.71, math.cos(angle) * 0.19))
    scene.cylinder("LanternRim", "iron_green", 0.05, 0.265, 0.25, (0.0, 2.975, 0.0))
    scene.group("Cap")
    scene.cylinder("Cone", "iron_green", 0.22, 0.275, 0.06, (0.0, 3.11, 0.0))
    scene.cylinder("Ring", "iron_green", 0.035, 0.075, 0.065, (0.0, 3.2375, 0.0))
    scene.blob("Finial", "iron_green", (0.0, 3.30, 0.0), (0.062, 0.062, 0.062))
    scene.cylinder("Spike", "iron_green", 0.10, 0.014, 0.004, (0.0, 3.38, 0.0))
    return scene


# ------------------------------------------------------------ the street tree
#
# One skeleton drives the trunk mesh and both canopy variants, so the two autumn
# variants share an identical branch structure and differ only in foliage.

PRIMARY = (
    # azimuth deg, base height m, polar deg from vertical, length m, radius base, tip
    (18.0, 3.30, 46.0, 2.55, 0.190, 0.100),
    (86.0, 3.55, 44.0, 2.50, 0.175, 0.092),
    (152.0, 3.30, 50.0, 2.40, 0.180, 0.095),
    (220.0, 3.60, 45.0, 2.45, 0.170, 0.090),
    (288.0, 3.40, 43.0, 2.60, 0.185, 0.098),
    (40.0, 3.95, 26.0, 2.20, 0.130, 0.068),
    (250.0, 3.95, 24.0, 2.15, 0.125, 0.066),
)


def tree_skeleton():
    """Deterministic limb table: primaries, secondaries and canopy anchors."""
    primaries, secondaries, anchors = [], [], []
    for index, (azimuth, height, polar, size, r0, r1) in enumerate(PRIMARY):
        start = (0.0, height, 0.0)
        direction = spherical(polar, azimuth)
        end = add(start, mul(direction, size))
        primaries.append({"start": start, "direction": direction, "size": size, "r0": r0, "r1": r1})
        for step in (0.58, 0.84):
            for side in (-1, 1):
                origin = lerp(start, end, step)
                radius = r0 + (r1 - r0) * step
                polar2 = min(84.0, polar + 20.0)
                direction2 = spherical(polar2, azimuth + 54.0 * side + 9.0 * index)
                size2 = 0.46 * size + 0.18
                finish = add(origin, mul(direction2, size2))
                secondaries.append({"start": origin, "direction": direction2, "size": size2,
                                    "r0": radius * 0.62, "r1": radius * 0.28})
                anchors.append(finish)
                for branch in (-1, 1):
                    twig = spherical(min(88.0, polar2 + 10.0), azimuth + 54.0 * side + 44.0 * branch)
                    tip = add(finish, mul(twig, size2 * 0.55))
                    secondaries.append({"start": finish, "direction": twig, "size": size2 * 0.55,
                                        "r0": radius * 0.24, "r1": radius * 0.10})
                    anchors.append(tip)
    return primaries, secondaries, anchors


def limb_part(scene, label, branch):
    start = branch["start"]
    end = add(start, mul(branch["direction"], branch["size"]))
    scene.part(label, ("cyl", (round(branch["size"], 4), round(branch["r0"], 4),
                               round(branch["r1"], 4), 6)),
               "bark_mature", basis_up(branch["direction"]), lerp(start, end, 0.5))


def tree_trunk():
    scene = Scene("StreetTreeTrunk", {
        "kit": '"church_hill_autumn_kit"',
        "origin": '"trunk centre on grade, +Z toward the street"',
        "note": '"trunk and limbs only; instance one canopy variant scene"',
    })
    scene.group("Trunk")
    scene.cylinder("RootFlare", "bark_mature", 0.36, 0.44, 0.30, (0.0, 0.18, 0.0))
    scene.cylinder("Taper", "bark_mature", 3.72, 0.30, 0.19, (0.0, 2.22, 0.0))
    for index in range(4):
        angle = math.radians(45.0 + index * 90.0)
        radial = (math.cos(angle), 0.0, math.sin(angle))
        ridge = norm(add(mul(radial, 0.46), (0.0, -0.30, 0.0)))
        across = norm(cross(UP, ridge))
        axes = (across, cross(ridge, across), ridge)
        # Tapered cylinders report inflated AABBs, so the root ridges are boxes
        # whose lowest corner sits exactly on grade.
        drop = abs(axes[0][1]) * 0.10 + abs(axes[1][1]) * 0.06 + abs(axes[2][1]) * 0.28
        scene.part("RootRidge", ("box", (0.20, 0.12, 0.56)), "bark_mature", axes,
                   add(mul(radial, 0.30), (0.0, drop, 0.0)))
    scene.group("Limbs")
    primaries, secondaries, _ = tree_skeleton()
    for branch in primaries:
        limb_part(scene, "Limb", branch)
    for branch in secondaries:
        limb_part(scene, "Branch", branch)
    return scene


def tree_variant(name, dominant, accent, phase):
    scene = Scene(name, {
        "kit": '"church_hill_autumn_kit"',
        "origin": '"trunk centre on grade, +Z toward the street"',
        "variant": f'"{dominant} canopy with {accent} clusters"',
        "shares": '"tree_street_mature_trunk.tscn"',
    })
    scene.instance("StreetTreeTrunk", "tree_street_mature_trunk.tscn", (0.0, 0.0, 0.0))
    scene.group("Canopy")
    _, _, anchors = tree_skeleton()
    crown = [(0.0, 7.05, 0.0), (0.55, 6.55, 0.45), (-0.50, 6.60, -0.40), (0.0, 6.15, 0.0)]
    outer = sorted(anchors, key=lambda anchor: math.hypot(anchor[0], anchor[2]),
                   reverse=True)[:14]
    rim = []
    for anchor in outer:
        radial = math.hypot(anchor[0], anchor[2])
        if radial < 0.01:
            rim.append(add(anchor, (0.0, -0.55, 0.0)))
        else:
            rim.append((anchor[0] * 1.12, anchor[1] - 0.55, anchor[2] * 1.12))
    centres = list(anchors) + crown + rim
    for index, centre in enumerate(centres):
        wobble = 0.5 + 0.5 * math.sin(1.7 * index + phase)
        if index >= len(anchors) + len(crown):
            radii = (0.44 + 0.12 * wobble, 0.42 + 0.10 * wobble, 0.42 + 0.12 * wobble)
        else:
            radii = (0.74 + 0.27 * wobble, 0.80 + 0.27 * wobble, 0.72 + 0.25 * wobble)
        drift = (0.20 * math.sin(index * 2.1 + phase), 0.09 * math.cos(index * 1.3),
                 0.20 * math.cos(index * 1.7 + phase))
        material = accent if index % 4 == 1 else dominant
        scene.blob("Canopy", material, add(centre, drift), radii, index * 37.0 + phase * 40.0)
    return scene


# ------------------------------------------------------------------- the porch

DECK_TOP = 0.50


def porch():
    scene = Scene("RowhousePorch", {
        "kit": '"church_hill_autumn_kit"',
        "origin": '"front-left corner on grade, +X along the row, +Z toward the street"',
        "size_m": "Vector3(4.20, 3.60, 3.31)",
        "tiling_x_m": "4.20",
        "deck_height_m": "0.50",
    })
    scene.group("Foundation")
    scene.box("Base", "brick_muted", (4.12, 0.42, 2.12), (2.10, 0.21, -1.10))
    scene.group("Deck")
    for index in range(6):
        scene.box("Board", "timber_cream", (4.16, 0.08, 0.33), (2.10, 0.46, -2.02 + index * 0.35))
    scene.box("Fascia", "timber_cream", (4.18, 0.16, 0.06), (2.10, 0.42, -0.03))
    scene.group("Steps")
    for height, depth, z in ((0.375, 0.32, 0.16), (0.25, 0.32, 0.48), (0.125, 0.32, 0.80)):
        scene.box("Tread", "brick_muted", (1.90, height - 0.04, depth),
                  (2.10, (height - 0.04) / 2, z))
        # Stone tread caps with a nosing make the three steps read from the street.
        scene.box("TreadCap", "stone_warm", (1.94, 0.04, depth + 0.02),
                  (2.10, height - 0.02, z + 0.01))
    for x in (1.08, 3.12):
        scene.box("Cheek", "brick_muted", (0.14, 0.50, 0.96), (x, 0.25, 0.48))
        scene.box("CheekCap", "timber_cream", (0.18, 0.06, 1.00), (x, 0.53, 0.48))
    scene.group("Posts")
    for x in (0.16, 4.04):
        for z in (-0.10, -2.10):
            scene.box("Plinth", "timber_cream", (0.18, 0.10, 0.18), (x, 0.55, z))
            scene.box("Post", "timber_cream", (0.14, 2.42, 0.14), (x, 1.81, z))
            scene.box("Cap", "timber_cream", (0.18, 0.06, 0.18), (x, 3.05, z))
    scene.box("Header", "timber_cream", (4.20, 0.14, 0.14), (2.10, 3.06, -0.10))
    scene.box("WallPlate", "timber_cream", (4.20, 0.16, 0.16), (2.10, 3.34, -2.14))
    scene.group("Rails")
    for start, finish in ((0.16, 1.15), (3.05, 4.04)):
        middle = (start + finish) / 2
        scene.box("TopRail", "timber_cream", (finish - start, 0.07, 0.06), (middle, 1.16, -0.06))
        scene.box("BottomRail", "timber_cream", (finish - start, 0.05, 0.04), (middle, 0.62, -0.06))
        count = max(2, int((finish - start) / 0.135))
        for index in range(count):
            scene.box("Baluster", "timber_cream", (0.032, 0.50, 0.032),
                      (start + (finish - start) * (index + 0.5) / count, 0.88, -0.06))
    scene.group("Roof")
    # Local +Y is the roof normal and local +Z slopes down toward the street.
    normal = norm((0.0, 2.04, 0.30))
    slope = norm((0.0, -0.30, 2.04))
    roof = (cross(normal, slope), normal, slope)
    rafter_centre = (2.10, 3.22, -1.12)
    for x in (0.55, 1.60, 2.65, 3.65):
        scene.part("Rafter", ("box", (0.07, 0.16, 2.10)), "timber_cream", roof,
                   (x, rafter_centre[1], rafter_centre[2]))
    centre = add(rafter_centre, mul(roof[1], 0.14))
    # The slab and fascia run flush with the module edges so tiled modules meet
    # along a clean party line instead of overlapping coplanar faces.
    scene.part("Slab", ("box", (4.20, 0.12, 2.46)), "slate_dark", roof, centre)
    scene.part("FrontFascia", ("box", (4.20, 0.22, 0.05)), "timber_cream", roof,
               add(centre, mul(roof[2], 1.205)))
    scene.part("Ceiling", ("box", (4.16, 0.04, 2.36)), "timber_cream", roof,
               add(rafter_centre, mul(roof[1], -0.10)))
    return scene


# ------------------------------------------------------- human scale reference


def figure():
    scene = Scene("ScaleReference1m8", {
        "kit": '"church_hill_autumn_kit"',
        "origin": '"feet centre on grade, +Z facing"',
        "height_m": "1.80",
        "note": '"human-scale reference only; not gameplay art"',
    })
    scene.group("Legs")
    for side in (-1, 1):
        scene.box("Boot", "iron_black", (0.13, 0.14, 0.29), (side * 0.12, 0.07, 0.055))
        scene.box("Trouser", "timber_ochre", (0.13, 0.78, 0.16), (side * 0.12, 0.53, 0.0))
    scene.box("Belt", "iron_black", (0.37, 0.06, 0.19), (0.0, 0.95, 0.0))
    scene.group("Torso")
    scene.box("Waist", "timber_cream", (0.31, 0.23, 0.19), (0.0, 1.095, 0.0))
    scene.box("Chest", "timber_cream", (0.38, 0.25, 0.215), (0.0, 1.325, 0.0))
    for band in (1.245, 1.345, 1.415):
        scene.box("ShirtBand", "timber_ochre", (0.385, 0.05, 0.22), (0.0, band, 0.0))
    scene.group("Arms")
    for side in (-1, 1):
        scene.box("Arm", "timber_ochre", (0.10, 0.42, 0.115), (side * 0.255, 1.215, 0.0),
                  rot_z(6.0 * side))
        scene.box("Cuff", "timber_cream", (0.105, 0.07, 0.12), (side * 0.278, 1.025, 0.0))
        scene.box("Hand", "skin_warm", (0.085, 0.085, 0.085), (side * 0.283, 0.945, 0.01))
    scene.part("Strap", ("box", (0.05, 0.54, 0.03)), "leaf_olive", rot_z(-26),
               (0.0, 1.24, 0.115))
    scene.box("Satchel", "leaf_olive", (0.22, 0.22, 0.11), (-0.26, 1.02, 0.11))
    scene.group("Head")
    scene.cylinder("Neck", "skin_warm", 0.10, 0.048, 0.048, (0.0, 1.475, 0.0))
    scene.box("Head", "skin_warm", (0.19, 0.18, 0.20), (0.0, 1.615, 0.0))
    for side in (-1, 1):
        scene.box("Eye", "iron_black", (0.032, 0.026, 0.012), (side * 0.045, 1.655, 0.101))
    scene.box("Cap", "timber_ochre", (0.205, 0.095, 0.215), (0.0, 1.7525, -0.005))
    scene.box("Brim", "timber_ochre", (0.215, 0.022, 0.11), (0.0, 1.711, 0.155))
    return scene


# ---------------------------------------------------------------- review scene


def window_unit(scene, label, x, level, front, width, height):
    """A cream-framed sash window with muntins and a sill, proud of the wall."""
    scene.box(label + "Frame", "timber_cream", (width + 0.22, height + 0.22, 0.06),
              (x, level, front - 0.02))
    scene.box(label + "Glass", "glass_window", (width, height, 0.05), (x, level, front + 0.005))
    scene.box(label + "Mullion", "timber_cream", (0.05, height, 0.04), (x, level, front + 0.03))
    scene.box(label + "Transom", "timber_cream", (width, 0.05, 0.04),
              (x, level + height * 0.14, front + 0.03))
    scene.box(label + "Sill", "timber_cream", (width + 0.34, 0.09, 0.17),
              (x, level - (height + 0.22) / 2, front + 0.015))


def row_house(scene, label, x0, x1, front, depth, height, windows):
    """One simple neighbouring rowhouse mass: wall, belt, cornice, roof openings."""
    middle = (x0 + x1) / 2
    width = x1 - x0
    scene.box(label + "Wall", "brick_muted", (width, height, depth), (middle, height / 2, front - depth / 2))
    scene.box(label + "Belt", "timber_cream", (width + 0.06, 0.12, 0.10),
              (middle, height * 0.52, front - 0.02))
    scene.box(label + "Cornice", "timber_cream", (width + 0.16, 0.24, depth + 0.16),
              (middle, height + 0.12, front - depth / 2))
    scene.box(label + "Roof", "slate_dark", (width + 0.24, 0.14, depth + 0.30),
              (middle, height + 0.31, front - depth / 2))
    for index in range(windows):
        x = x0 + width * (index + 0.5) / windows
        for level, height_window in ((1.95, 1.55), (4.35, 1.60)):
            if level > height - 1.30:
                continue
            window_unit(scene, label + "Window", x, level, front, 0.86, height_window)


def review():
    scene = Scene("ChurchHillAutumnReview", {
        "kit": '"church_hill_autumn_kit"',
        "purpose": '"daylight review of the kit beside a rowhouse front"',
        "views": f'"{KIT_RES}/review_views.json"',
        "scale_reference": '"1.80 m figure on the sidewalk"',
    })
    scene.group("Ground")
    scene.box("Lawn", "lawn_autumn", (120.0, 0.40, 31.40), (0.0, -0.1985, -18.30))
    # Stone kerb bands sit flush with their walks (adjacent, not overlapping) and
    # drop 8 cm to the street, so no grazing kerb lip aliases against the paving.
    scene.box("Sidewalk", "pavement_warm", (120.0, 0.40, 3.35), (0.0, -0.1985, -0.925))
    scene.box("Street", "asphalt_muted", (120.0, 0.32, 7.20), (0.0, -0.239, 4.50))
    scene.box("FarCurb", "stone_warm", (120.0, 0.0835, 0.22), (0.0, -0.04025, 0.86))
    scene.box("NearCurb", "stone_warm", (120.0, 0.0835, 0.22), (0.0, -0.04025, 8.14))
    scene.box("NearWalk", "pavement_warm", (120.0, 0.40, 2.85), (0.0, -0.1985, 9.675))
    scene.box("NearLawn", "lawn_autumn", (120.0, 0.40, 17.90), (0.0, -0.195, 20.05))
    scene.group("Row")
    scene.box("Wall", "brick_wall", (10.30, 7.00, 0.50), (-4.25, 3.50, -5.95))
    scene.box("Belt", "timber_cream", (10.36, 0.14, 0.08), (-4.25, 3.62, -5.66))
    scene.box("Cornice", "timber_cream", (10.50, 0.28, 0.42), (-4.25, 7.14, -5.96))
    scene.box("Frieze", "timber_cream", (10.40, 0.18, 0.06), (-4.25, 6.86, -5.68))
    scene.box("Chimney", "brick_wall", (0.72, 1.70, 0.72), (-7.20, 7.55, -6.00))
    scene.box("ChimneyCap", "stone_warm", (0.84, 0.10, 0.84), (-7.20, 8.45, -6.00))
    for x in (-6.30, -2.10):
        scene.box("DoorFrame", "timber_cream", (1.34, 2.58, 0.06), (x, 1.29, -5.665))
        scene.box("Door", "pine_door", (1.06, 2.28, 0.05), (x, 1.14, -5.638))
        for rail in (0.62, 1.66):
            scene.box("DoorRail", "timber_cream", (0.74, 0.07, 0.04), (x, rail, -5.605))
        for offset in (-1.34, 1.34):
            for level in (2.20, 5.15):
                window_unit(scene, "RowWindow", x + offset, level, -5.665, 1.10, 1.70)
    row_house(scene, "West", -15.90, -9.40, -5.70, 2.10, 6.30, 3)
    row_house(scene, "East", 0.90, 7.40, -5.70, 2.10, 5.90, 3)
    scene.group("Litter")
    leaf_materials = ("leaf_rust", "leaf_gold", "leaf_olive")
    for index in range(30):
        angle = index * 2.399
        radius = 0.55 + 0.20 * index
        x = 1.40 + math.cos(angle) * radius
        z = -0.45 + math.sin(angle) * radius * 0.55
        if not (-2.45 < z < 0.80):
            continue
        scene.box("Leaf", leaf_materials[index % 3], (0.09, 0.010, 0.055),
                  (x, 0.005, z), rot_y(index * 47.0))
    scene.group("Kit")
    scene.instance("Bench", "bench_slatted.tscn", (1.60, 0.0, -0.55))
    scene.instance("PilotReference", "scale_reference_person_1m8.tscn", (0.20, 0.0, -0.05))
    scene.instance("Lantern", "lantern_iron.tscn", (3.70, 0.0, -0.35))
    scene.instance("PorchWest", "porch_rowhouse.tscn", (-8.40, 0.0, -3.50))
    scene.instance("PorchEast", "porch_rowhouse.tscn", (-4.20, 0.0, -3.50))
    scene.instance("StreetTreeOchre", "tree_street_mature_ochre.tscn", (5.90, 0.0, -3.00))
    scene.instance("StreetTreeAmber", "tree_street_mature_amber.tscn", (-11.80, 0.0, -3.00))
    scene.camera("ReviewCamera", *REVIEW_POSE)
    return scene


REVIEW_POSE = ((-2.40, 2.60, 15.50), (-2.40, 2.80, -2.00), 60.0)

VIEWS = (
    ("kit_street_front", *REVIEW_POSE),
    ("kit_street_three_quarter", (16.00, 3.40, 16.00), (-3.00, 2.60, -3.00), 42.0),
    ("kit_porch_elevation", (-2.40, 1.75, 6.50), (-2.40, 1.95, -4.60), 56.0),
    ("kit_bench_closeup", (3.55, 1.05, 2.35), (1.20, 0.70, -0.55), 46.0),
    ("kit_figure_scale", (1.60, 0.92, 1.70), (0.20, 0.90, -0.05), 56.0),
    ("kit_lantern_closeup", (6.10, 1.80, 2.35), (3.70, 1.72, -0.35), 54.0),
    ("kit_tree_side", (10.80, 2.20, 3.40), (5.90, 4.10, -3.00), 64.0),
    ("kit_canopy_variants", (-3.20, 5.60, 18.50), (-3.20, 3.60, -3.00), 48.0),
    ("kit_ground_contact", (2.35, 0.55, 2.35), (0.90, 0.50, -0.70), 58.0),
    ("kit_bench_profile", (4.90, 0.60, -2.10), (1.50, 0.70, -0.60), 40.0),
    ("kit_lantern_profile", (7.10, 1.70, -0.35), (3.70, 1.70, -0.35), 60.0),
    ("kit_porch_profile", (5.00, 1.45, -5.30), (-0.80, 1.50, -5.30), 58.0),
)


def write_views():
    (KIT / "review_views.json").write_text(json.dumps(
        [{"name": name, "position": list(position), "target": list(target), "fov": fov}
         for name, position, target, fov in VIEWS], indent=1) + "\n", encoding="utf-8")


def build():
    KIT.mkdir(parents=True, exist_ok=True)
    write_materials()
    write_views()
    scenes = [
        ("bench_slatted.tscn", bench(), "slatted park bench"),
        ("lantern_iron.tscn", lantern(), "dark iron lantern"),
        ("tree_street_mature_trunk.tscn", tree_trunk(), "mature branching street tree, trunk and limbs"),
        ("tree_street_mature_ochre.tscn", tree_variant("StreetTreeMatureOchre", "leaf_ochre", "leaf_rust", 0.0),
         "autumn canopy variant A, warm ochre"),
        ("tree_street_mature_amber.tscn", tree_variant("StreetTreeMatureAmber", "leaf_gold", "leaf_olive", 1.9),
         "autumn canopy variant B, amber and olive"),
        ("porch_rowhouse.tscn", porch(), "modular rowhouse porch"),
        ("scale_reference_person_1m8.tscn", figure(), "1.80 m human-scale reference"),
    ]
    manifest = {"kit": "church_hill_autumn_kit", "scale": "metres",
                "origin": "feet on grade (y = 0); +Z faces the street",
                "review_scene": "church_hill_autumn_review.tscn",
                "views": "review_views.json",
                "sizes": "measured_size_m is filled from the kit gate (kit-report.json)",
                "assets": []}
    for name, scene, note in scenes:
        scene.write(KIT / name)
        manifest["assets"].append({
            "scene": name, "root": scene.name, "note": note,
            "parts": len(scene.parts), "instances": len(scene.instances)})
    review().write(KIT / "church_hill_autumn_review.tscn", daylight=True)
    manifest["assets"].append({"scene": "church_hill_autumn_review.tscn", "root": "ChurchHillAutumnReview",
                               "note": "daylight review scene with two porches, two tree variants, "
                                       "bench, lantern and 1.80 m reference"})
    (KIT / "manifest.json").write_text(json.dumps(manifest, indent=1) + "\n", encoding="utf-8")
    print(f"Baked {len(scenes) + 1} scenes into {KIT}")


if __name__ == "__main__":
    build()
