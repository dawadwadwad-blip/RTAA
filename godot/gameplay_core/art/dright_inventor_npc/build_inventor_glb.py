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


def loft(node, sections, color="Artwork", power=0.80):
    """Cross sections from crown to sole. Front (+Z) and rear (-Z) panels have
    independent UVs projected straight from the FRONT and BACK turnaround columns."""
    for face in [1, -1]:
        rows, uv = [], []
        for y, x, w, depth, z, *mapping in sections:
            fx, bx, ty, tw = mapping or [FX + x, BX - x, y, w]
            row, tex = [], []
            for t in np.linspace(-np.pi / 2.0, np.pi / 2.0, 21):
                u = np.sign(t) * (abs(np.sin(t)) ** power)
                row.append([x + face * w * u, y, z + face * depth * (np.cos(t) ** power)])
                # Clamp slightly inward from outer silhouette edge to avoid sampling gray background
                tx = (fx if face == 1 else bx) + max(0.0, tw - 1.5) * u
                tex.append([tx, ty])
            rows.append(row)
            uv.append(tex)
        surface(node, rows, uv, color)


def rod(node, a, b, radius, color):
    axis = np.subtract(b, a).astype(float)
    axis /= np.linalg.norm(axis)
    u = np.cross(axis, [0, 1, 0] if abs(axis[1]) < 0.9 else [1, 0, 0])
    u *= radius / np.linalg.norm(u)
    v = np.cross(axis, u)
    ring = [u * np.cos(t) + v * np.sin(t) for t in np.linspace(0, -2 * np.pi, 9)]
    surface(node, [[p + k * d for d in ring] for p, k in [(a, 0), (a, 1), (b, 1), (b, 0)]], None, color)


def block(node, x, y, z, w, h, d, color):
    loft(node, [(y + dy, x, w * k, d * k, z) for dy, k in [(-h, 0), (-h, 1), (h, 1), (h, 0)]], color=color, power=0.18)


# --- Wilson-compatible joint hierarchy ---
root = joint("DrightInventorRig", None, [0, Y_BOT, 0])
hips = joint("Pelvis", root, [0, 385, 0])
torso = joint("Shirt", hips, [0, 342, 0])
head = joint("Head", torso, [0, 174, 0])

# Full below-knee white-on-white flannel lab coat skirt + jeans pelvis
loft(hips, [
    (340, 0, 74, 48, 0),
    (368, 0, 78, 52, 0),
    (405, 0, 82, 54, -2),
    (445, 0, 85, 56, -2),
    (488, 0, 88, 58, -2),
    (526, 0, 86, 56, -2),
    (544, 0, 74, 48, -2),
    (546, 0, 0, 0, -2),
], power=0.78)

# Upper torso: graphic tee, open white-on-white flannel lab coat, collar, mustard lanyard,
# pocket protector & fountain pen — all projected cleanly from approved turnaround!
loft(torso, [
    (168, 0, 22, 22, 0),
    (184, 0, 36, 30, 0),
    (196, 0, 56, 34, 0),
    (214, 0, 72, 42, 0),
    (242, 0, 68, 46, 0),
    (276, 0, 68, 48, 0),
    (312, 0, 70, 48, 0),
    (342, 0, 74, 48, 0),
    (358, 0, 64, 40, 0),
    (360, 0, 0, 0, 0),
], power=0.78)

# Head: smooth contoured shape projecting the exact approved mid-40s eccentric face,
# receding messy salt-and-pepper hair, natural short beard, round tortoiseshell glasses & grin!
loft(head, [
    (73, 0, 0, 0, -4, FX, BX, 76, 0),
    (82, 0, 18, 22, -4),
    (95, 0, 31, 34, -4),
    (112, 0, 38, 39, -3),
    (128, 0, 39, 40, -3),
    (142, 0, 34, 36, -2),
    (155, 0, 28, 32, 0),
    (166, 0, 24, 27, 4),
    (175, 0, 18, 20, 10),
    (182, 0, 12, 13, 14),
    (184, 0, 0, 0, 16),
], power=0.72)

# Subtle sculpted nose volume projecting the front nose tip gently forward
loft(head, [
    (124, 0, 2, 2, 35),
    (138, 0, 6, 7, 36),
    (144, 0, 7, 5, 37),
    (147, 0, 2, 2, 37),
])

# Ears + thin subtle glasses temple arms wrapping neatly to ears on side/3-4 views
for s in [-1, 1]:
    loft(head, [
        (124, s * 33, 2, 2, -2),
        (130, s * 36, 4, 7, -2),
        (140, s * 35, 4, 6, -2),
        (148, s * 33, 2, 3, -2),
    ], color="skin")
    rod(head, [s * 24, 128, 32], [s * 35, 128, -4], 0.9, "tortoise")

# Limbs (legs + arms + articulated hands holding PrototypeClicker)
limbs = []
for s, suffix in [(-1, "R"), (1, "L")]:
    thigh = joint("Thigh" + suffix, hips, [s * 42, 385, 0])
    calf = joint("Shin" + suffix, thigh, [s * 46, 536, 2])
    foot = joint("Shoe" + suffix, calf, [s * 50, 646, 0])

    # Legs tucked under coat down to knees, then dark jeans + cuffs + worn brown boots!
    loft(thigh, [
        (378, s * 40, 24, 28, 0),
        (415, s * 42, 28, 32, 0),
        (470, s * 44, 25, 29, 0),
        (522, s * 46, 22, 24, 2),
        (540, s * 46, 18, 20, 2),
        (542, s * 46, 0, 0, 2),
    ])
    loft(calf, [
        (518, s * 46, 0, 0, 0),
        (536, s * 46, 22, 24, 0),
        (572, s * 46, 24, 26, -2),
        (606, s * 47, 22, 23, 0),
        (634, s * 48, 23, 24, 1),
        (648, s * 49, 20, 21, 0),
        (652, s * 49, 0, 0, 0),
    ])
    shoe_rows = [
        (640, s * 49, 17, 19, 0),
        (656, s * 50, 20, 27, 3),
        (672, s * 53, 23, 40, 14),
        (686, s * 56, 25, 45, 19),
        (698, s * 56, 25, 45, 19),
        (700, s * 56, 0, 0, 19),
    ]
    loft(foot, [
        (y, x, w, d, z, FX + s * 56, BX - s * 56, min(y, 694), min(w, 18))
        for y, x, w, d, z in shoe_rows
    ], power=0.65)

    # Arms matching exact A-pose geometry from approved concept sheet!
    arm = joint("Sleeve" + suffix, torso, [s * 66, 214, 0])
    elbow = joint("Forearm" + suffix, arm, [s * 96, 306, 0])

    def sleeve(node, rows):
        loft(node, [
            (y, s * x, w, d, z, FX + s * ref, BX - s * ref, ty, max(4, w - 3))
            for y, x, w, d, z, ref, ty in rows
        ])

    sleeve(arm, [
        (194, 62, 3, 4, 0, 62, 198),
        (206, 68, 16, 22, 0, 68, 208),
        (228, 76, 24, 30, 0, 76, 228),
        (264, 86, 24, 26, 0, 86, 264),
        (298, 95, 22, 22, 0, 95, 298),
        (316, 98, 14, 15, 0, 98, 314),
        (318, 98, 0, 0, 0, 98, 314),
    ])
    sleeve(elbow, [
        (292, 95, 0, 0, 0, 95, 294),
        (304, 97, 18, 19, 0, 97, 304),
        (332, 105, 16, 17, 4, 105, 332),
        (366, 114, 13, 14, 8, 114, 366),
        (392, 118, 11, 13, 12, 118, 392),
        (404, 118, 12, 15, 14, 118, 404),
        (408, 118, 0, 0, 14, 118, 408),
    ])
    # Sculpted fingers + thumb in skin tone (consistent with Wilson's construction)
    for j, length in enumerate([16, 22, 23, 19]):
        z = 4 + j * 6.5
        loft(elbow, [
            (398, s * 118, 4.0, 3.6, z),
            (406, s * 118, 4.4, 3.8, z),
            (401 + length, s * 115, 3.6, 3.2, z + 2),
            (405 + length, s * 112, 1.8, 1.8, z + 3),
            (406 + length, s * 112, 0.0, 0.0, z + 3),
        ], color="skin")
    loft(elbow, [
        (386, s * 114, 2.5, 3.2, 18),
        (396, s * 108, 4.8, 5.2, 24),
        (408, s * 105, 3.8, 3.8, 23),
        (412, s * 106, 1.2, 1.8, 22),
    ], color="skin")

    limbs.append((s, thigh, calf, foot, arm, elbow))

# Handheld solar remote / PrototypeClicker prop attached to left forearm
clicker = joint("PrototypeClicker", limbs[1][-1], [116, 396, 22])
block(clicker, 116, 396, 22, 7, 13, 4, "clicker")
block(clicker, 116, 391, 26, 5.5, 5, 1, "teal")
block(clicker, 116, 401, 26, 3, 2.5, 1.2, "gold")
block(clicker, 119, 381, 22, 1.6, 2.5, 1.6, "led")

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
