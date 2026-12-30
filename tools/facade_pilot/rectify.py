"""Registered elevation evidence for the Church Hill pilot.

The frozen Church Hill facade run already registered each cached panorama to
the locked wall planes and rectified it to a 32 px/m front-on texture. The pilot
reuses those registered rectifications (per view and merged) instead of
re-projecting from scratch: they are the only evidence that is already aligned
to the footprints the game uses.

This module:

* maps a wall from the game inventory to its frozen-run wall key and rectified
  views, checking that the wall length agrees;
* merges genuinely independent registered views by their recorded score and
  reports how many pixels had more than one view;
* treats every pixel the registered mask left empty as unknown rather than
  filling it with wall colour;
* re-runs the pinned semantic model on the merged elevation to catch cars,
  vegetation, sky and road that survived the frozen mask;
* exports a metric datum (pixels per metre, ground line, wall height) with the
  image so measurements downstream are traceable.

No pixels from Mapillary are copied into game assets in this pilot; the
photographic elevations stay review evidence.
"""
from __future__ import annotations

import math
from dataclasses import dataclass
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from shapely.geometry import LineString, Point, Polygon, shape
from shapely.ops import transform as shapely_transform
from shapely.prepared import prep

from . import common

RUN = "rva32-adapted"
TEXTURE = common.FACADE / "lab/out" / RUN / "texture/tex"
FACADES = common.FACADE / "lab/out" / RUN / "facades"


@dataclass
class FrozenWall:
    key: str
    building_key: str
    edge: int
    length_m: float
    height_m: float
    views: list
    unknown_share: float
    tier: str
    confidence: float
    plane: dict
    blocks: dict

    @property
    def texture(self):
        return TEXTURE / (self.key + "_tex.png")


def frozen_identity(building_id, wall):
    """Map a game wall to its frozen-run key, or ``None`` when unrectified."""
    osm_id = building_id.rsplit("/", 1)[-1]
    prefix = "r" if "/relation/" in building_id else "w"
    key = f"{prefix}{osm_id}_{wall['edge']}"
    path = FACADES / (prefix + osm_id + ".json")
    if not path.exists():
        return None
    facades = common.read(path)
    recorded = next((item for item in facades["walls"] if item["key"] == key), None)
    if recorded is None:
        return None
    length = float(recorded["length_m"])
    if abs(length - common.wall_length(wall)) > 0.05:
        return None
    return FrozenWall(
        key=key,
        building_key=prefix + osm_id,
        edge=int(recorded["idx"]),
        length_m=length,
        height_m=float(recorded.get("height_used_m") or 0.0),
        views=list(recorded.get("views") or []),
        unknown_share=float(recorded.get("unknown_share", 1.0)),
        tier=recorded.get("tier", "D"),
        confidence=float(recorded.get("confidence") or 0.0),
        plane=recorded.get("plane") or {},
        blocks=recorded.get("blocks") or {},
    )


def view_textures(frozen):
    """Registered per-view rectifications, best score first."""
    rows = []
    for path in sorted(TEXTURE.glob(frozen.key + "__*.png")):
        pano_id = path.stem.split("__", 1)[1]
        score = next(
            (float(view["score"]) for view in frozen.views if str(view["pano"]) == pano_id),
            0.0,
        )
        rows.append({"pano_id": pano_id, "path": path, "score": score})
    rows.sort(key=lambda row: (-row["score"], row["pano_id"]))
    return rows


def _load_rgba(path):
    with Image.open(path) as image:
        return np.asarray(image.convert("RGBA"), dtype=np.uint8)


def _fit_bottom_left(array, height, width):
    """Align a registered view to the merged crop: same ground line, same left edge.

    Views of one wall share the u origin but can be taller (more roof above the
    wall) or narrower. Anchor at the bottom-left, crop the surplus, pad the rest.
    """
    result = np.zeros((height, width, 4), dtype=np.uint8)
    source = array[-height:, :width]
    result[-source.shape[0]:, : source.shape[1]] = source
    return result


def merge_views(frozen, views):
    """Score-weighted merge of registered rectifications with coverage counts."""
    canonical = _load_rgba(frozen.texture)
    height, width = canonical.shape[:2]
    arrays = [(view, _fit_bottom_left(_load_rgba(view["path"]), height, width)) for view in views]
    rgb = np.zeros((height, width, 3), dtype=np.float32)
    total = np.zeros((height, width), dtype=np.float32)
    coverage = np.zeros((height, width), dtype=np.uint8)
    for view, array in arrays:
        alpha = array[:, :, 3].astype(np.float32) / 255.0
        weight = max(0.05, view["score"]) * alpha
        rgb += array[:, :, :3].astype(np.float32) * weight[:, :, None]
        total += weight
        coverage += (alpha > 0.5).astype(np.uint8)
    known = total > 1e-6
    merged = np.divide(rgb, np.maximum(total[:, :, None], 1e-6))
    merged[~known] = 0
    spread = np.zeros((height, width), dtype=np.float32)
    if len(arrays) > 1:
        for _, array in arrays:
            valid = array[:, :, 3] > 127
            difference = np.abs(array[:, :, :3].astype(np.float32) - merged).mean(axis=2)
            spread = np.maximum(spread, np.where(valid, difference, 0.0))
    return merged.astype(np.uint8), known, coverage, spread


def semantic_unknown(rgb, known):
    """Exclude cars, vegetation, sky, road and people with the pinned model."""
    from facade_semantics import mask

    invalid, _labels, _names = mask(np.ascontiguousarray(rgb))
    return known & ~invalid


def sample_grid(frozen):
    """The frozen block grid: one column per metre, one row per ~1 m of height."""
    cols = int(frozen.blocks.get("cols") or 0) or max(4, round(frozen.length_m))
    rows = int(frozen.blocks.get("rows") or 0) or max(3, round(frozen.height_m))
    return cols, rows


def build(building_id, wall, ppm=common.DEFAULT_PPM):
    """Return merged elevation arrays and its evidence record."""
    frozen = frozen_identity(building_id, wall)
    if frozen is None or not frozen.texture.exists():
        return None
    views = view_textures(frozen)
    if not views:
        return None
    rgb, known, coverage, spread = merge_views(frozen, views)
    known_semantic = semantic_unknown(rgb, known)
    native_ppm = frozen.texture_width_ppm if hasattr(frozen, "texture_width_ppm") else 32.0
    scale = ppm / native_ppm
    if abs(scale - 1.0) > 1e-6:
        size = (max(1, round(rgb.shape[1] * scale)), max(1, round(rgb.shape[0] * scale)))
        rgb = cv2.resize(rgb, size, interpolation=cv2.INTER_CUBIC)
        known = cv2.resize(known.astype(np.uint8), size, interpolation=cv2.INTER_NEAREST) > 0
        known_semantic = cv2.resize(
            known_semantic.astype(np.uint8), size, interpolation=cv2.INTER_NEAREST
        ) > 0
        coverage = cv2.resize(coverage, size, interpolation=cv2.INTER_NEAREST)
        spread = cv2.resize(spread, size, interpolation=cv2.INTER_LINEAR)
    record = {
        "building_id": building_id,
        "wall_id": wall["id"],
        "frozen_key": frozen.key,
        "run": RUN,
        "tier": frozen.tier,
        "confidence": round(frozen.confidence, 4),
        "plane": frozen.plane,
        "texture": str(frozen.texture.relative_to(common.ROOT)).replace("\\", "/"),
        "grid": {
            "width_px": int(rgb.shape[1]),
            "height_px": int(rgb.shape[0]),
            "pixels_per_metre": ppm,
            "native_pixels_per_metre": 32.0,
            "length_m": round(frozen.length_m, 3),
            "photo_height_m": round(frozen.height_m, 3),
            "base_m": [round(float(v), 3) for v in wall["base_m"]],
            "roof_m": round(float(wall["roof_m"]), 3),
            "datum": "wall ground line at row height-1; y = (height - row) / ppm above the lower wall base",
        },
        "views": [
            {
                "pano_id": view["pano_id"],
                "score": round(view["score"], 4),
                "texture": str(view["path"].relative_to(common.ROOT)).replace("\\", "/"),
                "image": _view_meta(frozen, view["pano_id"]),
            }
            for view in views
        ],
        "merged_views": len(views),
        "independent_views": len(
            {_view_meta(frozen, view["pano_id"]).get("cluster_id") for view in views
             if _view_meta(frozen, view["pano_id"]).get("cluster_id")}
        ),
        "known_fraction": round(float(known.mean()), 4),
        "known_fraction_after_semantics": round(float(known_semantic.mean()), 4),
        "unknown_fraction": round(float(1.0 - known.mean()), 4),
        "multi_view_fraction": round(float((coverage >= 2).mean()), 4),
        "disagreement_p95": round(float(np.percentile(spread[known], 95)) if known.any() else 0.0, 2),
        "pixels": (rgb, known, known_semantic, coverage, spread),
    }
    return record


_IMAGES = None


def _view_meta(frozen, pano_id):
    global _IMAGES
    if _IMAGES is None:
        _IMAGES = common.load_panoramas()
    pano = _IMAGES.get(str(pano_id), {})
    view = next((item for item in frozen.views if str(item["pano"]) == str(pano_id)), {})
    return {
        "captured_at": _iso(pano.get("captured_at")),
        "creator": (pano.get("creator") or {}).get("username", "unknown"),
        "distance_m": view.get("dist_m"),
        "incidence_deg": view.get("incidence_deg"),
        "cluster_id": view.get("cluster_id"),
        "pose_source": view.get("plane_source"),
        "attribution": "Mapillary · {} · {} · {}".format(
            (pano.get("creator") or {}).get("username", "unknown"),
            pano_id,
            _iso(pano.get("captured_at")),
        ),
    }


def _iso(milliseconds):
    if not milliseconds:
        return "unknown"
    return str(np.datetime64(int(milliseconds), "ms").astype("datetime64[D]"))


def source_crop(pano_id, frozen, wall, width=720, height=480, fov=78.0):
    """A perspective crop from the cached panorama, centred on the wall.

    The heading is computed in the frozen run's own frame, where its camera
    pose and wall plane are consistent. Used only on review contact sheets.
    """
    from facade_openfacades import module

    panos = common.load_panoramas()
    pano = panos.get(str(pano_id))
    poses = common.load_poses()
    pose = poses.get(str(pano_id))
    if pano is None or pose is None:
        return None
    recorded = next((item for item in frozen.views if str(item["pano"]) == str(pano_id)), None)
    if recorded is None:
        return None
    # Frozen wall endpoints in the frozen frame, from the facades JSON.
    facades = common.read(FACADES / (frozen.building_key + ".json"))
    wall_record = next(item for item in facades["walls"] if item["key"] == frozen.key)
    a, b = np.asarray(wall_record["a_enu"], float), np.asarray(wall_record["b_enu"], float)
    midpoint = (a + b) / 2
    camera = np.asarray(pose["C"], float)[:2]
    delta = midpoint - camera
    heading = math.degrees(math.atan2(delta[0], delta[1])) % 360.0
    height = float(np.mean(wall["base_m"])) + 3.0 - float(pose["C"][2])
    distance = max(float(np.linalg.norm(delta)), 1.0)
    pitch = math.degrees(math.atan2(height, distance))
    renderer = module(
        "fixture_perspective",
        common.ROOT / "outputs/facades/vendor/OpenFACADES/src/openfacades/detection/pano2pers.py",
    )
    compass = float(pano.get("computed_compass_angle") or pano.get("compass_angle") or 0.0)
    with Image.open(pano["image"]) as image:
        image.thumbnail((3300, 1650))
        crop = renderer.get_perspective(
            np.array(image.convert("RGB")), fov, heading - compass, pitch, width, height
        )
    return np.asarray(crop)


def load_footprints_metric():
    """All locked Church Hill footprints as prepared metric polygons (local xz)."""
    local = common.area_transform()
    polygons = []
    for feature in common.read(common.FACADE / "context_buildings.json"):
        geometry = feature["geometry"]
        if geometry["type"] != "Polygon":
            continue
        polygon = shapely_transform(local, shape(geometry))
        if polygon.is_valid and polygon.area > 1.0:
            polygon = Polygon(polygon.exterior)
            polygons.append((feature["id"], prep(polygon), polygon))
    return polygons


def visibility_fraction(view, wall, footprints, own, samples=14, heights=(0.15, 0.5, 0.85)):
    """Fraction of coarse wall cells whose sight line is not cut by another building."""
    a = np.asarray(wall["a_xz"], float)
    b = np.asarray(wall["b_xz"], float)
    base_a, base_b, roof = float(wall["base_m"][0]), float(wall["base_m"][1]), float(wall["roof_m"])
    camera = np.array([view.frame[0], view.frame[1], view.frame[2]])
    hits = 0
    total = 0
    for index in range(samples):
        s = (index + 0.5) / samples
        point = a + (b - a) * s
        ground = base_a + (base_b - base_a) * s
        for height in heights:
            target = np.array([point[0], point[1], ground + (roof - ground) * height])
            ray = LineString([(camera[0], camera[1]), (target[0], target[1])])
            blocked = False
            for key, prepared, _ in footprints:
                if key == own:
                    continue
                if not prepared.intersects(ray):
                    continue
                if _intersects_body(prepared, ray):
                    blocked = True
                    break
            total += 1
            if not blocked:
                hits += 1
    return round(hits / total, 4) if total else 0.0


def _intersects_body(prepared, ray):
    """True when a sight line crosses the footprint body rather than grazing it."""
    if prepared.contains(Point(ray.coords[0])):
        return False
    return prepared.context.intersection(ray).length > 0.25


def populate_block(block, ppm=common.DEFAULT_PPM):
    """Build every inventory elevation and write the evidence index."""
    output = common.OUT / "elevations"
    output.mkdir(parents=True, exist_ok=True)
    index = {"schema": "rva-facade-pilot/elevations/1", "run": RUN, "walls": []}
    for row in block["inventory"]:
        building_id = row["building_id"]
        wall = None
        buildings = {b["id"]: b for b in common.load_buildings()}
        for candidate in buildings[building_id]["walls"]:
            if candidate["id"] == row["wall_id"]:
                wall = candidate
        if wall is None:
            continue
        record = build(building_id, wall, ppm)
        slug = common.slug(wall["id"])
        entry = {
            "building_id": building_id,
            "wall_id": wall["id"],
            "address": row["address"],
            "side": row["side"],
            "status": "unsupported",
            "reason": "no registered rectification in the frozen run",
        }
        if record is None:
            index["walls"].append(entry)
            print(f"{wall['id']}: unsupported", flush=True)
            continue
        rgb, known, known_semantic, coverage, spread = record.pop("pixels")
        rgba = np.dstack([rgb, (known_semantic * 255).astype(np.uint8)])
        Image.fromarray(rgba, "RGBA").save(output / (slug + ".png"))
        unknown = np.where(known & ~known_semantic, 255, np.where(~known, 128, 0)).astype(np.uint8)
        Image.fromarray(unknown).save(output / (slug + "_unknown.png"))
        Image.fromarray(np.clip(coverage.astype(np.float32) / 3.0 * 255, 0, 255).astype(np.uint8)).save(
            output / (slug + "_coverage.png")
        )
        Image.fromarray(np.clip(spread * 4, 0, 255).astype(np.uint8)).save(
            output / (slug + "_disagreement.png")
        )
        entry.update(record)
        entry["status"] = "supported"
        entry["image"] = str((output / (slug + ".png")).relative_to(common.ROOT)).replace("\\", "/")
        entry["unknown_image"] = str((output / (slug + "_unknown.png")).relative_to(common.ROOT)).replace("\\", "/")
        entry["coverage_image"] = str((output / (slug + "_coverage.png")).relative_to(common.ROOT)).replace("\\", "/")
        entry["disagreement_image"] = str((output / (slug + "_disagreement.png")).relative_to(common.ROOT)).replace("\\", "/")
        index["walls"].append(entry)
        print(
            f"{wall['id']}: supported {entry['merged_views']} views "
            f"known={entry['known_fraction_after_semantics']}",
            flush=True,
        )
    common.write(output / "index.json", index)
    return index


def build_all(ppm=common.DEFAULT_PPM):
    block = common.read(common.OUT / "inventory.json")
    return populate_block(block, ppm)


if __name__ == "__main__":
    index = build_all()
    print("rectified %d walls" % len(index["walls"]))
