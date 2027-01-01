"""Build Gordon Dright's articulated glTF (dright_inventor_npc.glb) using Wilson's
exact turnaround-projection pipeline (Day-One-Alpha/tools/ren/build.py derivative).

Projects the approved 1344x756 white-on-white flannel lab coat turnaround sheet
(turnaround.jpg) directly onto smooth-normal front/rear lofted meshes with exact
Wilson-compatible joint hierarchy and Idle / Present / Talk animations.

Requires numpy (available in .tools/rva-gis-python/Scripts/python.exe).
"""
from pathlib import Path
import json
import struct
import numpy as np

HERE = Path(__file__).resolve().parent
TURNAROUND = HERE / "turnaround.jpg"
OUT = HERE / "dright_inventor_npc.glb"

# Measured exact bounds from approved 1344x756 concept sheet:
IMG_W = 1344.0
IMG_H = 756.0
FX = 207.0   # FRONT centerline X
BX = 695.5   # BACK centerline X
Y_TOP = 73.0
Y_BOT = 700.0
TARGET_HEIGHT = 1.78
SCALE = np.array([1.0, -1.0, 1.0]) * (TARGET_HEIGHT / (Y_BOT - Y_TOP))

doc = dict(
    asset=dict(version="2.0", generator="build_inventor_glb.py (Wilson pipeline)"),
    scene=0,
    scenes=[dict(nodes=[0])],
    nodes=[],
    meshes=[],
    materials=[],
    animations=[],
    bufferViews=[],
    accessors=[],
)
data = bytearray()
origins = []
parts = {}


def append(items, value):
    items.append(value)
    return len(items) - 1


def view(raw):
    start = len(data)
    data.extend(raw)
    data.extend(bytes(-len(data) % 4))
    return append(doc["bufferViews"], dict(buffer=0, byteOffset=start, byteLength=len(raw)))


def accessor(values, kind):
    a = np.array(values, dtype="<u2" if kind == "indices" else "<f4").reshape(len(values), -1)
    return append(
        doc["accessors"],
        dict(
            bufferView=view(a.tobytes()),
            count=len(a),
            type={1: "SCALAR", 2: "VEC2", 3: "VEC3", 4: "VEC4"}[a.shape[1]],
            componentType=5123 if kind == "indices" else 5126,
            min=a.min(0).tolist(),
            max=a.max(0).tolist(),
        ),
    )


# Embed approved turnaround texture
doc["images"] = [dict(name="InventorPalette", mimeType="image/jpeg", bufferView=view(TURNAROUND.read_bytes()))]
doc["textures"] = [dict(source=0)]

# Match Wilson's exact material & shading model (11 materials: Artwork + 10 accents)
COLORS = dict(
    ink="281f20",
    gold="e0a81e",
    teal="1f6e78",
    steel="abb3bc",
    clicker="2c2f34",
    led="47e69e",
    skin="cf9f82",
    hair="4c3829",
    tortoise="42291a",
    leather="4c3021",
)
for name in ["Artwork", *COLORS]:
    pbr = dict(metallicFactor=0.0, roughnessFactor=0.86)
    if name == "Artwork":
        pbr["baseColorTexture"] = dict(index=0)
    else:
        pbr["baseColorFactor"] = [(c / 255.0) ** 2.2 for c in bytes.fromhex(COLORS[name])] + [1.0]
    mat = dict(name=name, pbrMetallicRoughness=pbr, doubleSided=True)
    if name == "led":
        mat["emissiveFactor"] = [0.28, 0.90, 0.62]
    append(doc["materials"], mat)


def joint(name, parent, xyz):
    origins.append(np.array(xyz, dtype=float))
    offset = origins[-1] - (origins[parent] if parent is not None else np.array([0.0, Y_BOT, 0.0]))
    i = append(doc["nodes"], dict(name=name, translation=(offset * SCALE).tolist()))
    if parent is not None:
        doc["nodes"][parent].setdefault("children", []).append(i)
    return i


def surface(node, rows, uv, color="Artwork"):
    vertices, coords, triangles = parts.setdefault((node, color), ([], [], []))
    for r, row in enumerate(rows):
        for c, v in enumerate(row):
            i = len(vertices)
            vertices.append((np.array(v, dtype=float) - origins[node]) * SCALE)
            coords.append(uv[r][c] if uv else [0.0, 0.0])
            if r and c:
                a = i - len(row)
                triangles.extend([a - 1, i - 1, i, a - 1, i, a])


def loft(node, sections, color="Artwork", power=0.80, cols=21):
    """Cross sections from crown to sole. Front (+Z) and rear (-Z) panels have
    independent UVs projected straight from the FRONT and BACK turnaround columns."""
    for face in [1, -1]:
        rows, uv = [], []
        for y, x, w, depth, z, *mapping in sections:
            fx, bx, ty, tw = mapping or [FX + x, BX - x, y, w]
            row, tex = [], []
            for t in np.linspace(-np.pi / 2.0, np.pi / 2.0, cols):
                u = np.sign(t) * (abs(np.sin(t)) ** power)
                row.append([x + face * w * u, y, z + face * depth * (np.cos(t) ** power)])
                tx = (fx if face == 1 else bx) + max(0.0, tw - 1.5) * u
                tex.append([tx, ty])
            rows.append(row)
            uv.append(tex)
        surface(node, rows, uv, color)


def loft_head(node, sections, color="Artwork", cols=25):
    """Asymmetric sculpted head loft: separate front depth (df) and rear depth (db)
    plus per-row superellipse power so the cranium/occiput, temples, brow, jaw, and
    chin read as a real 3D skull rather than a flat round pancake."""
    for face in [1, -1]:
        rows, uv = [], []
        for y, x, w, df, db, z, p, *mapping in sections:
            fx, bx, ty, tw = mapping or [FX + x, BX - x, y, w]
            depth = df if face == 1 else db
            row, tex = [], []
            for t in np.linspace(-np.pi / 2.0, np.pi / 2.0, cols):
                u = np.sign(t) * (abs(np.sin(t)) ** p)
                c = np.cos(t) ** p
                # Subtle cranial taper at temples & slight cheek/jaw sculpting on front face
                sculpt_z = 0.0
                if face == 1 and w > 8:
                    # Slight midline ridge along face plane so front isn't flat
                    sculpt_z = 2.8 * (np.cos(t) ** 2.2)
                row.append([x + face * w * u, y, z + face * (depth * c + sculpt_z)])
                tx = (fx if face == 1 else bx) + max(0.0, tw - 1.5) * u
                tex.append([tx, ty])
            rows.append(row)
            uv.append(tex)
        surface(node, rows, uv, color)


def rod(node, a, b, radius, color, sides=8):
    axis = np.subtract(b, a).astype(float)
    axis /= np.linalg.norm(axis)
    u = np.cross(axis, [0, 1, 0] if abs(axis[1]) < 0.9 else [1, 0, 0])
    u *= radius / np.linalg.norm(u)
    v = np.cross(axis, u)
    ring = [u * np.cos(t) + v * np.sin(t) for t in np.linspace(0, -2 * np.pi, sides + 1)]
    surface(node, [[p + k * d for d in ring] for p, k in [(a, 0), (a, 1), (b, 1), (b, 0)]], None, color)


def tube_chain(node, points, radii, color, sides=7):
    """Smooth multi-segment tube with rounded fingertip cap (used for articulated digits)."""
    rings = []
    n = len(points)
    for idx, (pt, r) in enumerate(zip(points, radii)):
        p = np.array(pt, dtype=float)
        if idx == 0:
            axis = np.array(points[1], dtype=float) - p
        elif idx == n - 1:
            axis = p - np.array(points[idx - 1], dtype=float)
        else:
            axis = np.array(points[idx + 1], dtype=float) - np.array(points[idx - 1], dtype=float)
        norm = np.linalg.norm(axis)
        axis = axis / norm if norm > 1e-6 else np.array([0.0, 1.0, 0.0])
        ref = np.array([1.0, 0.0, 0.0]) if abs(axis[0]) < 0.85 else np.array([0.0, 0.0, 1.0])
        u = np.cross(axis, ref)
        u *= r / max(np.linalg.norm(u), 1e-6)
        v = np.cross(axis, u)
        v *= r / max(np.linalg.norm(v), 1e-6)
        rings.append([p + u * np.cos(t) + v * np.sin(t) for t in np.linspace(0, 2 * np.pi, sides + 1)])
    # Blunt hemispherical fingertip cap on the final joint
    last_p = np.array(points[-1], dtype=float)
    last_dir = last_p - np.array(points[-2], dtype=float)
    last_dir /= max(np.linalg.norm(last_dir), 1e-6)
    tip_r = radii[-1]
    cap_p = last_p + last_dir * (tip_r * 0.72)
    rings.append([cap_p] * (sides + 1))
    surface(node, rings, None, color)


def block(node, x, y, z, w, h, d, color):
    loft(node, [(y + dy, x, w * k, d * k, z) for dy, k in [(-h, 0), (-h, 1), (h, 1), (h, 0)]], color=color, power=0.18, cols=9)


def build_hand(node, s, holding_prop=False):
    """Articulated hand: distinct flattened palm + 4 multi-segment rounded digits +
    opposable 2-segment thumb. Zero claws."""
    # Palm: seated right into wrist cuff (y=386), slightly wider across knuckles (z) than thick (x)
    palm_cx = s * 116.0
    palm_rows = [
        (385, palm_cx, 6.2, 8.5, 11.0),
        (392, palm_cx, 6.0, 11.0, 12.0),
        (400, palm_cx, 5.4, 12.2, 12.5),
        (406, palm_cx, 4.6, 11.6, 12.5),
        (407, palm_cx, 0.0, 0.0, 12.5),
    ]
    loft(node, palm_rows, color="skin", power=0.45, cols=19)

    # 4 fingers along the knuckle arch: (z_offset, len1, len2, len3, base_r)
    # Pinky -> Ring -> Middle -> Index (from -Z back to +Z front)
    finger_specs = [
        (2.6,  7.5, 5.2, 4.2, 2.05),  # Pinky
        (8.6,  9.5, 6.8, 5.0, 2.35),  # Ring
        (15.0, 10.6, 7.6, 5.4, 2.45), # Middle
        (21.2, 9.8, 6.9, 5.0, 2.35),  # Index
    ]
    # Natural relaxed curl (slightly tighter grip on left hand holding PrototypeClicker)
    curl_x = -s * (5.2 if holding_prop else 2.6)
    for fz, l1, l2, l3, br in finger_specs:
        p0 = [palm_cx + s * 0.4, 403.5, fz]
        p1 = [palm_cx + curl_x * 0.35, 403.5 + l1, fz + (fz - 12.0) * 0.06]
        p2 = [palm_cx + curl_x * 0.95, 403.5 + l1 + l2 * 0.92, fz + (fz - 12.0) * 0.09]
        p3 = [palm_cx + curl_x * 1.45, 403.5 + l1 + l2 * 0.92 + l3 * 0.78, fz + (fz - 12.0) * 0.10]
        tube_chain(node, [p0, p1, p2, p3], [br, br * 0.88, br * 0.78, br * 0.68], "skin", sides=12)

    # Opposable thumb emerging from front/inner base of palm
    t_in = -s * (6.2 if holding_prop else 4.2)
    t0 = [palm_cx - s * 1.5, 391.5, 20.5]
    t1 = [palm_cx + t_in * 0.55, 397.5, 25.0]
    t2 = [palm_cx + t_in * 1.15, 403.0, 27.2]
    t3 = [palm_cx + t_in * 1.45, 407.5, 26.8]
    tube_chain(node, [t0, t1, t2, t3], [2.9, 2.55, 2.25, 1.95], "skin", sides=12)


# --- Wilson-compatible joint hierarchy ---
root = joint("DrightInventorRig", None, [0, Y_BOT, 0])
hips = joint("Pelvis", root, [0, 385, 0])
torso = joint("Shirt", hips, [0, 342, 0])
head = joint("Head", torso, [0, 174, 0])

# Full below-knee white-on-white flannel lab coat skirt + jeans pelvis
# Tailored flatter front/back panels (power=0.52) so it hangs like fabric, not a balloon!
loft(hips, [
    (340, 0, 68, 35, 0),
    (368, 0, 72, 37, 0),
    (405, 0, 76, 38, -2),
    (445, 0, 79, 40, -2),
    (488, 0, 82, 42, -2),
    (526, 0, 81, 41, -2),
    (544, 0, 70, 36, -2),
    (546, 0, 0, 0, -2),
], power=0.52, cols=27)

# Upper torso: lean mid-40s build, flatter chest/back planes, structured shoulders (power=0.52)
loft(torso, [
    (168, 0, 19, 20, 0),
    (184, 0, 33, 25, 0),
    (196, 0, 56, 28, 0),
    (214, 0, 71, 33, 0),
    (242, 0, 66, 36, 0),
    (276, 0, 65, 36, 0),
    (312, 0, 66, 35, 0),
    (342, 0, 68, 35, 0),
    (358, 0, 58, 30, 0),
    (360, 0, 0, 0, 0),
], power=0.52, cols=27)

# Head: asymmetric sculpted cranium/face (deeper front-to-back than wide, fuller occiput,
# flatter temples, distinct angled jawline & chin, solid neck column)
loft_head(head, [
    (73,  0,  0,  0,  0, -4, 0.72, FX, BX, 76, 0),
    (82,  0, 18, 22, 26, -4, 0.66),
    (95,  0, 30, 32, 40, -3, 0.60),
    (112, 0, 36, 37, 45, -2, 0.56),
    (128, 0, 37, 40, 45, -1, 0.54),
    (142, 0, 32, 40, 42,  0, 0.56),
    (155, 0, 26, 38, 35,  2, 0.58),
    (165, 0, 20, 34, 24,  5, 0.58),
    (173, 0, 14, 28, 17,  7, 0.58),
    (181, 0, 18, 19, 20,  2, 0.68),
    (188, 0, 18, 19, 20,  1, 0.68),
    (190, 0,  0,  0,  0,  1, 0.68),
], cols=35)

# Sculpted eccentric nose bridge + tip projecting cleanly forward from face plane
loft(head, [
    (118, 0, 2.2, 2.5, 37.5),
    (128, 0, 3.8, 5.5, 39.5),
    (138, 0, 5.8, 8.2, 41.5),
    (144, 0, 6.6, 6.4, 42.0),
    (148, 0, 2.2, 2.2, 40.0),
], power=0.62, cols=19)

# Ears + thin subtle glasses temple arms wrapping neatly to ears on side/3-4 views
for s in [-1, 1]:
    loft(head, [
        (124, s * 33, 2, 2, -2),
        (130, s * 35, 3.6, 6.8, -2),
        (140, s * 34, 3.6, 6.0, -2),
        (148, s * 32, 2, 3, -2),
    ], color="skin", power=0.65, cols=13)
    rod(head, [s * 24, 128, 37], [s * 34, 128, -4], 0.85, "tortoise")

# Limbs (legs + arms + articulated hands with real digits holding PrototypeClicker)
limbs = []
for s, suffix in [(-1, "R"), (1, "L")]:
    thigh = joint("Thigh" + suffix, hips, [s * 42, 385, 0])
    calf = joint("Shin" + suffix, thigh, [s * 46, 536, 2])
    foot = joint("Shoe" + suffix, calf, [s * 50, 646, 0])

    # Leaner thighs/calves (power=0.62) tucked cleanly under the tailored coat skirt
    loft(thigh, [
        (378, s * 40, 22, 24, 0),
        (415, s * 42, 25, 27, 0),
        (470, s * 44, 22, 24, 0),
        (522, s * 46, 19, 21, 2),
        (540, s * 46, 16, 18, 2),
        (542, s * 46, 0, 0, 2),
    ], power=0.62, cols=27)
    loft(calf, [
        (518, s * 46, 0, 0, 0),
        (536, s * 46, 19, 21, 0),
        (572, s * 46, 21, 23, -2),
        (606, s * 47, 19, 20, 0),
        (634, s * 48, 20, 21, 1),
        (648, s * 49, 18, 19, 0),
        (652, s * 49, 0, 0, 0),
    ], power=0.62, cols=27)
    shoe_rows = [
        (640, s * 49, 16, 18, 0),
        (656, s * 50, 19, 26, 3),
        (672, s * 53, 21, 38, 14),
        (686, s * 56, 23, 44, 19),
        (698, s * 56, 23, 44, 19),
        (700, s * 56, 0, 0, 19),
    ]
    loft(foot, [
        (y, x, w, d, z, FX + s * 56, BX - s * 56, min(y, 694), min(w, 18))
        for y, x, w, d, z in shoe_rows
    ], power=0.58, cols=25)

    # Arms matching exact A-pose geometry from approved concept sheet (leaner sleeves)
    arm = joint("Sleeve" + suffix, torso, [s * 66, 214, 0])
    elbow = joint("Forearm" + suffix, arm, [s * 96, 306, 0])

    def sleeve(node, rows):
        loft(node, [
            (y, s * x, w, d, z, FX + s * ref, BX - s * ref, ty, max(4, w - 3))
            for y, x, w, d, z, ref, ty in rows
        ], power=0.62, cols=25)

    sleeve(arm, [
        (194, 62, 3, 4, 0, 62, 198),
        (206, 68, 14, 18, 0, 68, 208),
        (228, 76, 20, 22, 0, 76, 228),
        (264, 86, 20, 21, 0, 86, 264),
        (298, 95, 18, 18, 0, 95, 298),
        (316, 98, 12, 13, 0, 98, 314),
        (318, 98, 0, 0, 0, 98, 314),
    ])
    sleeve(elbow, [
        (292, 95, 0, 0, 0, 95, 294),
        (304, 97, 16, 17, 0, 97, 304),
        (332, 105, 14, 15, 4, 105, 332),
        (366, 114, 11, 12, 8, 114, 366),
        (386, 116, 8.5, 9.5, 11, 116, 386),
        (390, 116, 0, 0, 11, 116, 390),
    ])

    # Articulated hand with distinct palm + 4 multi-segment rounded digits + thumb
    build_hand(elbow, s, holding_prop=(suffix == "L"))

    limbs.append((s, thigh, calf, foot, arm, elbow))

# Handheld solar remote / PrototypeClicker prop seated naturally inside left hand grip
clicker = joint("PrototypeClicker", limbs[1][-1], [110, 404, 18])
block(clicker, 110, 404, 18, 6.2, 11.5, 3.6, "clicker")
block(clicker, 110, 399, 21.8, 4.8, 4.4, 0.9, "teal")
block(clicker, 110, 408, 21.8, 2.6, 2.2, 1.0, "gold")
block(clicker, 112.5, 391, 18, 1.4, 2.2, 1.4, "led")

# --- Build glTF primitives with smooth averaged vertex normals ---
for (node, color), (verts, uv, indices) in parts.items():
    n = doc["nodes"][node]
    if "mesh" not in n:
        n["mesh"] = append(doc["meshes"], dict(name=n["name"], primitives=[]))
    xyz = np.array(verts, dtype=float)
    normals = np.zeros_like(xyz)
    tri = np.reshape(indices, (-1, 3))
    a, b, c = xyz[tri].transpose(1, 0, 2)
    cross = np.cross(b - a, c - a)
    for ids in tri.T:
        np.add.at(normals, ids, cross)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    normals[~normals.any(axis=1)] = [0, 1, 0]
    attrs = dict(POSITION=accessor(xyz, "pos"), NORMAL=accessor(normals, "normal"))
    if color == "Artwork":
        attrs["TEXCOORD_0"] = accessor(np.array(uv, dtype=float) / [IMG_W, IMG_H], "uv")
    doc["meshes"][n["mesh"]]["primitives"].append(
        dict(
            attributes=attrs,
            indices=accessor(indices, "indices"),
            material=["Artwork", *COLORS].index(color),
        )
    )


def quat_from_deg(x=0.0, y=0.0, z=0.0):
    # Matches Godot Basis.from_euler(YXZ-approx) for small/moderate rotations
    a, b, c = np.radians([x, y, z]) / 2.0
    i, j, k = np.sin([a, b, c])
    u, v, w = np.cos([a, b, c])
    return [i * v * w - u * j * k, u * j * w + i * v * k, u * v * k - i * j * w, u * v * w + i * j * k]


def add_anim(name, length, key_times, tracks_fn):
    anim = dict(name=name, channels=[], samplers=[])
    doc["animations"].append(anim)
    times_acc = accessor(key_times, "time")

    def track(node, samples, path="rotation"):
        out_acc = accessor(samples, path)
        idx = append(anim["samplers"], dict(input=times_acc, output=out_acc))
        anim["channels"].append(dict(sampler=idx, target=dict(node=node, path=path)))

    tracks_fn(track)


pelvis_y = (Y_BOT - 385.0) * abs(SCALE[1])

# Idle (3.2s loop)
add_anim("Idle", 3.2, [0.0, 0.8, 1.6, 2.4, 3.2], lambda tr: (
    tr(hips, [[0, pelvis_y, 0], [0, pelvis_y - 0.008, 0], [0, pelvis_y, 0], [0, pelvis_y - 0.006, 0], [0, pelvis_y, 0]], "translation"),
    tr(hips, [quat_from_deg(0, 0, 0), quat_from_deg(0, 2.5, 0), quat_from_deg(0, 0, 0), quat_from_deg(0, -2.5, 0), quat_from_deg(0, 0, 0)]),
    tr(torso, [quat_from_deg(1.5, 0, 0), quat_from_deg(3.0, -2.0, 0.8), quat_from_deg(1.5, 0, 0), quat_from_deg(2.8, 2.0, -0.8), quat_from_deg(1.5, 0, 0)]),
    tr(head, [quat_from_deg(-1.5, 0, 0), quat_from_deg(-3.0, 5.0, -1.5), quat_from_deg(-1.0, 0, 1.0), quat_from_deg(-2.5, -5.0, 1.5), quat_from_deg(-1.5, 0, 0)]),
    tr(limbs[0][4], [quat_from_deg(-4, 0, 6), quat_from_deg(-8, 0, 8), quat_from_deg(-4, 0, 6), quat_from_deg(-2, 0, 5), quat_from_deg(-4, 0, 6)]),
    tr(limbs[0][5], [quat_from_deg(-18, 0, 0), quat_from_deg(-22, 0, 0), quat_from_deg(-18, 0, 0), quat_from_deg(-14, 0, 0), quat_from_deg(-18, 0, 0)]),
    tr(limbs[1][4], [quat_from_deg(-14, 0, -9), quat_from_deg(-18, 0, -11), quat_from_deg(-14, 0, -9), quat_from_deg(-12, 0, -8), quat_from_deg(-14, 0, -9)]),
    tr(limbs[1][5], [quat_from_deg(-42, 0, 0), quat_from_deg(-46, 0, 0), quat_from_deg(-42, 0, 0), quat_from_deg(-38, 0, 0), quat_from_deg(-42, 0, 0)]),
))

# Present (2.4s loop — enthusiastic right arm gesture!)
add_anim("Present", 2.4, [0.0, 0.55, 1.2, 1.85, 2.4], lambda tr: (
    tr(hips, [[0, pelvis_y - 0.015, 0], [0, pelvis_y + 0.004, 0.015], [0, pelvis_y - 0.008, 0.018], [0, pelvis_y + 0.002, 0.010], [0, pelvis_y - 0.015, 0]], "translation"),
    tr(hips, [quat_from_deg(0, -10, 0), quat_from_deg(-2, -16, -2), quat_from_deg(-1, -12, 0), quat_from_deg(-2, -15, 2), quat_from_deg(0, -10, 0)]),
    tr(torso, [quat_from_deg(-4, 6, 0), quat_from_deg(-9, 14, -3), quat_from_deg(-7, 10, 0), quat_from_deg(-8, 13, 2), quat_from_deg(-4, 6, 0)]),
    tr(head, [quat_from_deg(3, 6, -4), quat_from_deg(-5, -2, -7), quat_from_deg(-2, 4, -5), quat_from_deg(-4, -1, 3), quat_from_deg(3, 6, -4)]),
    tr(limbs[0][4], [quat_from_deg(-68, 18, 34), quat_from_deg(-106, 26, 46), quat_from_deg(-96, 22, 42), quat_from_deg(-102, 24, 48), quat_from_deg(-68, 18, 34)]),
    tr(limbs[0][5], [quat_from_deg(-34, 0, 10), quat_from_deg(-16, 0, 6), quat_from_deg(-22, 0, 8), quat_from_deg(-14, 0, 4), quat_from_deg(-34, 0, 10)]),
    tr(limbs[1][4], [quat_from_deg(-46, -10, -22), quat_from_deg(-68, -16, -28), quat_from_deg(-62, -14, -26), quat_from_deg(-66, -15, -28), quat_from_deg(-46, -10, -22)]),
    tr(limbs[1][5], [quat_from_deg(-64, 0, 0), quat_from_deg(-44, 0, 0), quat_from_deg(-48, 0, 0), quat_from_deg(-42, 0, 0), quat_from_deg(-64, 0, 0)]),
    tr(limbs[0][1], [quat_from_deg(-4, 0, 3), quat_from_deg(-8, 0, 4), quat_from_deg(-6, 0, 3), quat_from_deg(-7, 0, 4), quat_from_deg(-4, 0, 3)]),
    tr(limbs[1][1], [quat_from_deg(4, 0, -3), quat_from_deg(7, 0, -4), quat_from_deg(5, 0, -3), quat_from_deg(6, 0, -4), quat_from_deg(4, 0, -3)]),
))

# Talk (2.0s loop)
add_anim("Talk", 2.0, [0.0, 0.45, 1.0, 1.5, 2.0], lambda tr: (
    tr(hips, [[0, pelvis_y, 0], [0, pelvis_y - 0.008, 0.006], [0, pelvis_y - 0.002, 0], [0, pelvis_y - 0.010, 0.004], [0, pelvis_y, 0]], "translation"),
    tr(torso, [quat_from_deg(2, -4, 0), quat_from_deg(4, 5, -2), quat_from_deg(1, -3, 1.5), quat_from_deg(5, 4, -1), quat_from_deg(2, -4, 0)]),
    tr(head, [quat_from_deg(-2, 4, 2), quat_from_deg(-6, -4, -3), quat_from_deg(2, 5, 3), quat_from_deg(-4, -3, -2), quat_from_deg(-2, 4, 2)]),
    tr(limbs[0][4], [quat_from_deg(-28, 6, 14), quat_from_deg(-52, 12, 22), quat_from_deg(-34, 8, 16), quat_from_deg(-58, 14, 24), quat_from_deg(-28, 6, 14)]),
    tr(limbs[0][5], [quat_from_deg(-56, 0, 0), quat_from_deg(-38, 0, 0), quat_from_deg(-62, 0, 0), quat_from_deg(-42, 0, 0), quat_from_deg(-56, 0, 0)]),
    tr(limbs[1][4], [quat_from_deg(-22, 0, -12), quat_from_deg(-36, -6, -16), quat_from_deg(-28, -2, -14), quat_from_deg(-32, -4, -15), quat_from_deg(-22, 0, -12)]),
    tr(limbs[1][5], [quat_from_deg(-62, 0, 0), quat_from_deg(-48, 0, 0), quat_from_deg(-58, 0, 0), quat_from_deg(-50, 0, 0), quat_from_deg(-62, 0, 0)]),
))

doc["buffers"] = [dict(byteLength=len(data))]
header = json.dumps(doc, separators=(",", ":")).encode()
header += b" " * (-len(header) % 4)
OUT.write_bytes(
    struct.pack("<4sIII4s", b"glTF", 2, 28 + len(header) + len(data), len(header), b"JSON")
    + header
    + struct.pack("<I4s", len(data), b"BIN\0")
    + data
)

# Print exact summary stats
acc = doc["accessors"]
tris = sum(acc[p["indices"]]["count"] // 3 for m in doc["meshes"] for p in m["primitives"])
verts = sum(acc[p["attributes"]["POSITION"]]["count"] for m in doc["meshes"] for p in m["primitives"])
print(f"Built {OUT.name}: {OUT.stat().st_size} bytes | {len(doc['nodes'])} nodes | {len(doc['meshes'])} meshes | {len(doc['materials'])} materials | {tris} tris | {verts} verts | anims={[a['name'] for a in doc['animations']]}")
