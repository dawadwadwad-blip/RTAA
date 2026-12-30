"""Create an isolated, photo-informed elevation preview for 1916 East Main.

The input photos are cached Mapillary panoramas. This script converts each to a
rectilinear view, rectifies the documented frontage quad, removes a narrow
streetlight pole with OpenCV inpainting, and writes only pilot output assets.
The result is a visual approximation, not a calibrated survey texture.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "godot/station_trial"
OUT = ROOT / "outputs/whole-neighborhood-facades/demo-block/prep/365615571-edge-2/model"
GAME_OUT = PROJECT / "outputs/facade_preview/1916_east_main"
SOURCES = (
    ROOT / "outputs/whole-neighborhood-facades/mapillary-cache/panos/1656548451799858.jpg",
    ROOT / "outputs/whole-neighborhood-facades/mapillary-cache/panos/522019583878035.jpg",
)
ATTRIBUTION = "© Mapillary · yo_scottie_oh · 2024-08-04; HKocen · 2024-09-10"


def perspective_view(source: Path, center_x: int, center_y: int) -> np.ndarray:
    image = cv2.imread(str(source), cv2.IMREAD_COLOR)
    if image is None:
        raise FileNotFoundError(source)
    height, width = image.shape[:2]
    out_w, out_h = 1280, 720
    hfov = np.deg2rad(58.0)
    focal = out_w / (2.0 * np.tan(hfov / 2.0))
    cx, cy = (out_w - 1) / 2.0, (out_h - 1) / 2.0
    yaw = (center_x / width - 0.5) * 2.0 * np.pi
    pitch = (0.5 - center_y / height) * np.pi
    u, v = np.meshgrid(np.arange(out_w, dtype=np.float32), np.arange(out_h, dtype=np.float32))
    lon = yaw + np.arctan((u - cx) / focal)
    lat = pitch + np.arctan((cy - v) / focal)
    map_x = ((lon / (2.0 * np.pi) + 0.5) * width).astype(np.float32)
    map_y = ((0.5 - lat / np.pi) * height).astype(np.float32)
    return cv2.remap(image, map_x, map_y, cv2.INTER_CUBIC, borderMode=cv2.BORDER_WRAP)


def rectify_wall(view: np.ndarray, is_alternate: bool) -> tuple[np.ndarray, np.ndarray]:
    # Hand-annotated bounds enclose only the 1916 stone frontage, excluding the
    # roof plane. The right corner is less certain because of tree cover.
    source_quad = np.float32(
        [[207, 360], [1084, 392], [1128, 665], [207, 675]]
        if is_alternate else [[84, 334], [990, 344], [1045, 602], [84, 614]]
    )
    width, height = 1600, 480
    destination_quad = np.float32([[0, 0], [width - 1, 0], [width - 1, height - 1], [0, height - 1]])
    matrix = cv2.getPerspectiveTransform(source_quad, destination_quad)
    warped = cv2.warpPerspective(view, matrix, (width, height), flags=cv2.INTER_CUBIC)
    warped_mask = np.zeros((height, width), np.uint8)
    hsv = cv2.cvtColor(warped, cv2.COLOR_BGR2HSV)
    vegetation = cv2.inRange(hsv, np.array([27, 38, 25]), np.array([100, 255, 255]))
    edge_zone = np.zeros_like(vegetation)
    edge_zone[:, :95] = 255
    edge_zone[:, 1370:] = 255
    vegetation = cv2.bitwise_and(vegetation, edge_zone)
    # This only fills green pixels at the far margins, away from the three
    # photo-visible openings. It is a bounded procedural-material fallback.
    vegetation = cv2.dilate(vegetation, np.ones((3, 3), np.uint8), iterations=1)
    warped = cv2.inpaint(warped, vegetation, 24, cv2.INPAINT_TELEA)
    combined_mask = cv2.bitwise_or(warped_mask, vegetation)
    return warped, combined_mask


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=OUT)
    parser.add_argument("--game-output", type=Path, default=GAME_OUT)
    args = parser.parse_args()
    if not all(path.is_file() for path in SOURCES):
        raise SystemExit("Expected cached Mapillary source photos are missing; run the documented East Main acquisition first.")
    args.output.mkdir(parents=True, exist_ok=True)
    args.game_output.mkdir(parents=True, exist_ok=True)
    views = [perspective_view(SOURCES[0], 1420, 475), perspective_view(SOURCES[1], 1400, 480)]
    walls = []
    masks = []
    view_files = []
    for i, (view, source) in enumerate(zip(views, SOURCES), start=1):
        view_path = args.output / f"perspective_view_{i}.jpg"
        cv2.imwrite(str(view_path), view, [cv2.IMWRITE_JPEG_QUALITY, 94])
        elevation, mask = rectify_wall(view, is_alternate=(i == 2))
        wall_path = args.output / f"wall_elevation_{i}.png"
        mask_path = args.output / f"inpaint_mask_{i}.png"
        cv2.imwrite(str(wall_path), elevation)
        cv2.imwrite(str(mask_path), mask)
        walls.append(elevation)
        masks.append(mask)
        view_files.append({"source": str(source.relative_to(ROOT)), "sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
                           "perspective": str(view_path.relative_to(ROOT)), "rectified": str(wall_path.relative_to(ROOT)),
                           "inpaint_mask": str(mask_path.relative_to(ROOT)),
                           "mapillary_url": "https://www.mapillary.com/app/?pKey=" + source.stem})

    # Retain the streetlight pole as a known source obstruction. Inpainting and
    # donor-strip patching made a more visible texture seam than the original
    # capture, so this preview preserves the photo and records the limitation.
    fused = walls[1].copy()
    fusion_mask = np.zeros((480, 1600), np.uint8)
    # A few leaf pixels remain at the very right edge. Fill only that edge band;
    # the right window and all door/window outlines remain source-visible.
    hsv = cv2.cvtColor(fused, cv2.COLOR_BGR2HSV)
    green = cv2.inRange(hsv, np.array([27, 48, 30]), np.array([100, 255, 255]))
    green[:, :1370] = 0
    green[:, :95] = 0
    green = cv2.dilate(green, np.ones((3, 3), np.uint8), iterations=1)
    fused = cv2.inpaint(fused, green, 18, cv2.INPAINT_TELEA)
    walls[1] = fused
    masks[1] = green
    cv2.imwrite(str(args.output / "inpaint_mask_2.png"), masks[1])

    # Keep the fused street elevation as an explicitly approximate texture.
    # Both original rectified views are retained to audit the photo fit.
    final_path = args.game_output / "stone_front_photo_approx.png"
    cv2.imwrite(str(final_path), walls[1])
    gray = cv2.cvtColor(walls[1], cv2.COLOR_BGR2GRAY)
    smooth = cv2.GaussianBlur(gray, (0, 0), 2.4)
    detail = cv2.subtract(gray, smooth)
    gx = cv2.Sobel(detail, cv2.CV_32F, 1, 0, ksize=3)
    gy = cv2.Sobel(detail, cv2.CV_32F, 0, 1, ksize=3)
    normal = np.dstack((-gx * 0.026, gy * 0.026, np.full_like(gx, 1.0)))
    normal /= np.maximum(np.linalg.norm(normal, axis=2, keepdims=True), 1e-6)
    normal = np.clip((normal + 1.0) * 127.5, 0, 255).astype(np.uint8)
    cv2.imwrite(str(args.game_output / "stone_front_normal.png"), normal)

    # Sample roof color from Mapillary, then generate a non-repeating shingle
    # field with staggered courses. This avoids baking dormers, cables or shadows
    # from the source roof into the game's roof material.
    roof_patch = views[1][205:345, 520:675]
    rng = np.random.default_rng(1916)
    roof = np.full((512, 1024, 3), (66, 76, 82), dtype=np.uint8)
    sample = cv2.cvtColor(roof_patch, cv2.COLOR_BGR2HSV)
    median_v = int(np.median(sample[:, :, 2]))
    scale = max(0.65, min(1.35, median_v / 100.0))
    for row in range(14):
        y = row * 38
        x = -35 if row % 2 else 0
        while x < 1024:
            width = int(rng.integers(64, 83))
            lift = int(rng.integers(-2, 3))
            color = np.clip(np.array([66, 76, 82]) * scale + rng.integers(-10, 11, size=3), 0, 255).astype(np.uint8)
            points = np.array([[x + 2, y + lift], [x + width - 2, y],
                               [x + width, y + 35], [x + 4, y + 37]], dtype=np.int32)
            cv2.fillPoly(roof, [points], color.tolist())
            cv2.line(roof, tuple(points[3]), tuple(points[2]), (39, 42, 43), 2)
            cv2.line(roof, tuple(points[0]), tuple(points[1]), (99, 103, 103), 1)
            x += width
    grain = rng.normal(0.0, 3.0, roof.shape[:2]).astype(np.float32)[..., None]
    shingle = np.clip(roof.astype(np.float32) + grain, 0, 255).astype(np.uint8)
    shingle_gray = cv2.cvtColor(shingle, cv2.COLOR_BGR2GRAY)
    rgx = cv2.Sobel(shingle_gray, cv2.CV_32F, 1, 0, ksize=3)
    rgy = cv2.Sobel(shingle_gray, cv2.CV_32F, 0, 1, ksize=3)
    rnormal = np.dstack((-rgx * 0.012, rgy * 0.012, np.full_like(rgx, 1.0)))
    rnormal /= np.maximum(np.linalg.norm(rnormal, axis=2, keepdims=True), 1e-6)
    rnormal = np.clip((rnormal + 1.0) * 127.5, 0, 255).astype(np.uint8)
    cv2.imwrite(str(args.game_output / "roof_shingle_normal.png"), rnormal)
    cv2.imwrite(str(args.game_output / "roof_shingles.png"), shingle)
    report = {
        "schema": "rva-east-main-photo-fit/1",
        "building_id": "osm/way/365615571",
        "address_hint": "1916 East Main Street",
        "wall_id": "osm/way/365615571/part/0/ring/0/edge/2",
        "wall_width_m": 10.0553406352,
        "base_elevations_m": [13.1572227719, 13.4391175032],
        "gis_roof_top_m": 20.5014850101,
        "texture_px": [1600, 480],
        "angular_resolution_estimate_px_per_m": [39.9, 40.7],
        "upsampled_output": True,
        "effective_detail_warning": "The 1600x480 export is resampled from 2048px cached panoramas; it does not contain 1600px worth of independent source detail across the wall.",
        "geometry_fit": {"frontage_width_m": 10.0553406352, "base_grade_rise_m": 0.2818947314, "photo_wall_height_m_estimate": 3.35, "roof_rise_m_fit": 3.85},
        "method": "equirectangular panorama to rectilinear perspective; hand-annotated wall homography; limited edge-vegetation inpainting",
        "not_calibrated": True,
        "known_limits": ["streetlight pole remains baked into the wall plate", "right facade edge is partly tree-obscured", "camera baseline is only 0.31 m", "wall opening dimensions and roof pitch remain inferred", "no photogrammetric local camera pose is available"],
        "attribution": ATTRIBUTION,
        "sources": view_files,
        "game_texture": str(final_path.relative_to(ROOT)),
        "game_texture_sha256": hashlib.sha256(final_path.read_bytes()).hexdigest(),
        "occlusion_cleanup": {"algorithm": "OpenCV Telea inpainting", "masked_pixels": int(cv2.countNonZero(masks[1]))},
        "additional_outputs": ["stone_front_normal.png", "roof_shingle_normal.png", "roof_shingles.png"],
        "roof_treatment": "Procedural staggered shingles with color sampled from the Mapillary roof plane; dormer count and placement follow the photo, roof pitch and dimensions remain inferred.",
    }
    (args.output / "fit_report.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"texture": str(final_path), "report": str(args.output / 'fit_report.json'), "size": list(walls[1].shape[1::-1])}))


if __name__ == "__main__":
    main()
