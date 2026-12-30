"""Cache Mapillary panorama metadata for the existing three-neighborhood extent.

This stage downloads metadata only. It never expands the polygons or downloads
photo bytes; photo acquisition is a later, ranked, byte-capped stage.
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

from pyproj import Transformer
from shapely.geometry import shape
from shapely.ops import transform, unary_union

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "outputs/whole-neighborhood-facades"
BOUNDARIES = ROOT / "data/richmond_drive_neighborhoods.geojson"
sys.path[:0] = [str(ROOT / "tools"), str(ROOT / "outputs/facades/vendor/orthofacade")]
from facade_acquire import Client, FIELDS  # noqa: E402


def get_bbox(buffer_m: float) -> list[float]:
    collection = json.loads(BOUNDARIES.read_text(encoding="utf-8-sig"))
    forward = Transformer.from_crs(4326, 26918, always_xy=True)
    inverse = Transformer.from_crs(26918, 4326, always_xy=True)
    polygons = [transform(forward.transform, shape(feature["geometry"])) for feature in collection["features"]]
    bounds = transform(inverse.transform, unary_union(polygons).buffer(buffer_m)).bounds
    return [round(float(value), 8) for value in bounds]  # W, S, E, N


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--buffer-m", type=float, default=45.0)
    parser.add_argument("--max-bytes", type=int, default=1_500_000_000,
                        help="Reserved raw imagery budget for later ranked downloads; this stage fetches metadata only.")
    parser.add_argument("--refresh", action="store_true", help="Refresh Mapillary metadata instead of reusing the saved snapshot.")
    parser.add_argument("--output", type=Path, default=OUT / "mapillary-cache/metadata.json")
    args = parser.parse_args()
    bbox = get_bbox(args.buffer_m)
    if args.output.exists() and not args.refresh:
        saved = json.loads(args.output.read_text(encoding="utf-8"))
        if saved.get("bbox_wsen") == bbox:
            print(json.dumps({"status": "reused", "output": str(args.output),
                              "panoramas": len(saved.get("panos", [])), "bbox_wsen": bbox}, indent=2))
            return 0

    cache = args.output.parent
    cache.mkdir(parents=True, exist_ok=True)
    client = Client(cache, args.max_bytes, demo=False)
    start = time.perf_counter()
    records = client.search(bbox)
    # CDN URLs are short-lived signed links. Persist metadata needed for ranking,
    # but request image URLs just before a download instead of caching them.
    unique = {}
    for row in records:
        if row.get("id") is None or not row.get("is_pano"):
            continue
        safe = dict(row)
        safe.pop("thumb_2048_url", None)
        safe.pop("thumb_original_url", None)
        if isinstance(safe.get("sfm_cluster"), dict):
            safe["sfm_cluster"] = {key: value for key, value in safe["sfm_cluster"].items() if key != "url"}
        unique[str(row["id"])] = safe
    ordered = sorted(unique.values(), key=lambda row: str(row["id"]))
    result = {
        "schema": "rva-mapillary-neighborhood-metadata/1",
        "source": "Mapillary Graph API",
        "bbox_wsen": bbox,
        "buffer_m": args.buffer_m,
        "image_count": len(ordered),
        "panos": ordered,
        "fetched_at_unix": time.time(),
        "elapsed_seconds": round(time.perf_counter() - start, 2),
        "attribution_required": True,
        "photo_bytes_downloaded": 0,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    temp = args.output.with_suffix(args.output.suffix + ".tmp")
    temp.write_text(json.dumps(result, separators=(",", ":")) + "\n", encoding="utf-8")
    temp.replace(args.output)
    print(json.dumps({"status": "passed", "output": str(args.output),
                      "panoramas": len(ordered), "bbox_wsen": bbox,
                      "elapsed_seconds": result["elapsed_seconds"],
                      "photo_bytes_downloaded": 0}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
