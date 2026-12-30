"""Shared paths, IO and geometry for the Church Hill facade elevation pilot.

The pilot is additive: it only reads the frozen Church Hill facade inventory,
the cached Mapillary panoramas and the existing GIS, and it writes exclusively
under ``outputs/freebuff-facade-pilot`` and the ``facade_pilot`` asset
namespace. Nothing here mutates the existing facade pipeline or world data.
"""
from __future__ import annotations

import hashlib
import json
import math
import sys
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT / "tools") not in sys.path:
    # The frozen facade helpers are flat modules in tools/; reuse them unchanged.
    sys.path.insert(0, str(ROOT / "tools"))
FACADE = ROOT / "outputs/facades/church_hill"
OUT = ROOT / "outputs/freebuff-facade-pilot"
GODOT_ASSETS = ROOT / "godot/station_trial/assets/facade_pilot"
GODOT_TOOLS = ROOT / "godot/station_trial/tools"
PILOT_TOOL_DIR = ROOT / "tools/facade_pilot"
BLENDER = ROOT.parent / ".tools/rva-mcp/blender-4.5.17-windows-x64/blender.exe"
GODOT = ROOT.parent / ".tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe"
PYTHON = ROOT / "outputs/facades/venv/Scripts/python.exe"

#: Palette sampled from the offline concept art shipped in
#: ``outputs/freebuff-model-mission/references`` (flat, warm autumn Church Hill).
PALETTE = {
    "sky": "#8fb3e0",
    "cloud": "#f7f0dd",
    "paper": "#f4efe4",
    "ink": "#2f2b2a",
    "brick_red": "#b45f4b",
    "brick_terracotta": "#c8765c",
    "brick_buff": "#d3a184",
    "clapboard": "#e6ddc9",
    "paint_cream": "#efe3cf",
    "trim_pale": "#f3e2b8",
    "slate": "#6d6f74",
    "roof_dark": "#4c4a4a",
    "glass": "#4b5a63",
    "glass_lit": "#8d9ea2",
    "door_teal": "#2f5d55",
    "door_red": "#a33b32",
    "door_ochre": "#b8843c",
    "stone": "#b9ab96",
    "grass": "#8f9a63",
    "street": "#b9b2ab",
    "sidewalk": "#cbc3b8",
    "autumn_gold": "#d9a441",
    "autumn_orange": "#c9762f",
    "unknown": "#9aa0a6",
    "observed": "#3f7f5f",
    "estimated": "#b8843c",
}

#: One metre of facade is drawn at this many pixels unless a stage overrides it.
DEFAULT_PPM = 48
#: Registered views sampled per wall; more than three adds cost, not evidence.
MAX_VIEWS = 3


def read(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def write(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    content = json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n"
    if path.exists() and path.read_text(encoding="utf-8") == content:
        return path
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(content, encoding="utf-8")
    replace(temporary, path)
    return path


def write_text(path, text):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and path.read_text(encoding="utf-8") == text:
        return path
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(text, encoding="utf-8")
    replace(temporary, path)
    return path


def replace(source, destination):
    for attempt in range(8):
        try:
            Path(source).replace(destination)
            return
        except PermissionError:
            if attempt == 7:
                raise
            time.sleep(min(2, 0.1 * 2**attempt))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def slug(value):
    return "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in str(value))


def load_area():
    return read(FACADE / "area.json")


def load_buildings():
    return read(FACADE / "buildings.json")


def load_panoramas():
    """Cached panorama metadata; only records whose JPEG is present are usable."""
    panos = read(FACADE / "lab/cache/panos.json")["panos"]
    folder = FACADE / "lab/cache/panos"
    usable = {}
    for record in panos:
        image = folder / (str(record["id"]) + ".jpg")
        if image.is_file():
            record = dict(record)
            record["image"] = image
            usable[str(record["id"])] = record
    return usable


def load_poses():
    path = FACADE / "lab/out/rva32-adapted/align/cameras.json"
    return read(path) if path.exists() else {}


def area_transform():
    """WGS84 -> area-local metres (x east, z south) using the locked GIS origin."""
    from pyproj import Transformer

    area = load_area()
    project = Transformer.from_crs(4326, area["horizontal_epsg"], always_xy=True)
    east, north = area["origin_grid_m_en"]

    def local(lon, lat):
        e, n = project.transform(lon, lat)
        return np.array([e - east, north - n])

    return local


def camera_axes(pose):
    """Camera basis in area-local coordinates: right, down, forward (x east, z south)."""
    axes = np.asarray(pose["axes"], dtype=float)
    right = np.array([axes[0][0], -axes[0][1], axes[0][2]])
    down = np.array([axes[1][0], -axes[1][1], axes[1][2]])
    forward = np.array([axes[2][0], -axes[2][1], axes[2][2]])
    return right, down, forward


def wall_points(wall, samples=64):
    """Return (s, point_xz, ground_z, top_z) samples along a wall's frontage."""
    a, b = np.asarray(wall["a_xz"], float), np.asarray(wall["b_xz"], float)
    length = float(np.linalg.norm(b - a))
    base_a, base_b = (float(value) for value in wall["base_m"])
    rows = []
    for index in range(samples + 1):
        s = length * index / samples
        point = a + (b - a) * (index / samples)
        rows.append((s, point, base_a + (base_b - base_a) * index / samples, float(wall["roof_m"])))
    return rows


def wall_length(wall):
    return float(np.linalg.norm(np.asarray(wall["b_xz"], float) - np.asarray(wall["a_xz"], float)))


def wall_base(wall, fraction):
    base_a, base_b = (float(value) for value in wall["base_m"])
    return base_a + (base_b - base_a) * float(fraction)


def hex_rgb(value):
    value = PALETTE.get(value, value).lstrip("#")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))


def metres_label(value, digits=2):
    return f"{value:.{digits}f} m"
