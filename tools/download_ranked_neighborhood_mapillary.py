"""Download a ranked, byte-capped batch from the offline Mapillary match plan.

Only Mapillary image IDs and download results are written to reports; signed
CDN URLs are requested just before download and remain in memory. The 2048px
thumbnails keep the pilot cache useful without fetching full-resolution panoramas.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "outputs/whole-neighborhood-facades"
CACHE = OUT / "mapillary-cache"
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "outputs/facades/vendor/orthofacade"))
from facade_acquire import Client  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--limit", type=int, default=180, help="Maximum number of unique photos in this batch.")
    parser.add_argument("--max-bytes", type=int, default=1_500_000_000,
                        help="Hard cap over metadata, partials, and downloaded photos in this cache.")
    parser.add_argument("--plan", type=Path, default=OUT / "mapillary-download-plan.json")
    parser.add_argument("--report", type=Path, default=OUT / "mapillary-ranked-download-report.json",
                        help="Batch report path. Use a separate report for a street or block.")
    args = parser.parse_args()
    metadata_path = CACHE / "metadata.json"
    metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
    rows = {str(row["id"]): row for row in metadata.get("panos", [])}
    plan = json.loads(args.plan.read_text(encoding="utf-8"))
    photo_dir = CACHE / "panos"
    images = []
    for item in plan.get("planned_images", []):
        pid = str(item["image_id"])
        if pid not in rows:
            continue
        destination = photo_dir / f"{pid}.jpg"
        sidecar = destination.with_suffix(".jpg.sha256")
        if destination.is_file() and sidecar.is_file():
            digest = hashlib.sha256(destination.read_bytes()).hexdigest()
            if digest == sidecar.read_text(encoding="utf-8").strip():
                continue
        images.append(item)
    images = images[:max(0, args.limit)]
    client = Client(CACHE, args.max_bytes, demo=False)
    started = time.perf_counter()
    outcomes = []
    for index, item in enumerate(images, start=1):
        row = rows[str(item["image_id"])]
        destination = photo_dir / f"{item['image_id']}.jpg"
        # The service's 2048px thumbnail is adequate for the first matching pass.
        fresh = client.metadata("/" + str(item["image_id"]), {"fields": "thumb_2048_url"})
        row.update(fresh or {})
        ok = client.download(row, "thumb_2048_url", destination)
        outcomes.append({"image_id": str(item["image_id"]), "status": "cached" if ok else "failed_or_budget_limited",
                         "wall_count": int(item.get("wall_count", 0)),
                         "rank_score": float(item.get("rank_score", 0))})
        print(f"Mapillary photos {index}/{len(images)}; cached={sum(x['status']=='cached' for x in outcomes)}; "
              f"cache={client.used()/1e6:.1f} MB", flush=True)
        if not ok and client.used() >= args.max_bytes:
            break
    verified = []
    for path in photo_dir.glob("*.jpg"):
        sidecar = path.with_suffix(".jpg.sha256")
        if path.is_file() and sidecar.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == sidecar.read_text(encoding="utf-8").strip():
            verified.append(path)
    batch_downloaded = sum(x["status"] == "cached" for x in outcomes)
    report = {"schema": "rva-mapillary-ranked-download/1", "metadata_panoramas": len(rows),
              "requested_this_run": len(images), "downloaded_this_run": batch_downloaded,
              "cumulative_verified_photos": len(verified),
              "cumulative_verified_photo_bytes": sum(path.stat().st_size for path in verified),
              "new_download_bytes_this_run": client.downloaded, "cache_bytes_including_metadata": client.used(),
              "maximum_bytes": args.max_bytes, "elapsed_seconds": round(time.perf_counter() - started, 2),
              "image_size_policy": "Mapillary 2048px thumbnail", "attribution_required": True,
              "outcomes": outcomes}
    report_path = args.report
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({k: v for k, v in report.items() if k != "outcomes"} | {"report": str(report_path)}, indent=2))
    return 0 if batch_downloaded or not images else 1


if __name__ == "__main__":
    raise SystemExit(main())
