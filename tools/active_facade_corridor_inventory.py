"""Create an active-scene, street-by-street Mapillary evidence packet."""

from collections import defaultdict
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.facade_pilot import common, select_block
import tools.build_richmond_facades as facade_builder
import tools.shockoe_facade_inventory as shockoe


OUT = ROOT / "outputs/whole-neighborhood-facades/block-review/corridor-followup"
MATCHES = ROOT / "outputs/whole-neighborhood-facades/mapillary-matches.json"
OBSERVATIONS = ROOT / "data/facade_visual_observations.json"


def candidate_wall_id(wall_id: str) -> str:
    return wall_id.replace("/ring/", "/part/0/ring/", 1)


def verified_cache_ids(image_ids: list[str]) -> list[str]:
    return list(verified_cache_images(image_ids))


def verified_cache_images(image_ids: list[str]) -> dict[str, Path]:
    folders = (ROOT / "outputs/whole-neighborhood-facades/mapillary-cache/panos",
               ROOT / "outputs/facades/church_hill/lab/cache/panos")
    verified = {}
    for image_id in image_ids:
        if not image_id.isascii() or not image_id.isdigit():
            continue
        for folder in folders:
            image = folder / f"{image_id}.jpg"
            sidecar = image.with_suffix(image.suffix + ".sha256")
            if image.is_file() and sidecar.is_file():
                digest = hashlib.sha256(image.read_bytes()).hexdigest()
                if digest.lower() == sidecar.read_text(encoding="utf-8").strip().lower():
                    verified[image_id] = image
                    break
    return verified


def main() -> None:
    blocks = shockoe.select_blocks(select_block.network_blocks())
    streets = common.read(ROOT / "outputs/development/cache/streets.json")
    manifest = ROOT / "outputs/rva_gis/rva_gis_manifest.json"
    snapshot = common.sha(manifest)
    buildings, _, _ = shockoe.inventory(blocks, streets, snapshot)
    rows, _ = facade_builder.inventory(buildings.values(), blocks, set(), check_sightlines=True)
    match_data = common.read(MATCHES)
    matches = {row["wall_id"]: row for row in match_data["matches"]}
    observations = common.read(OBSERVATIONS).get("walls", {})

    counts = defaultdict(lambda: {"walls": 0, "buildings": set(), "geometric_candidates": 0,
                                  "cached_candidate_walls": 0, "photo_guided_profiles": 0})
    packet_walls = []
    wall_rows = []
    for row in sorted(rows, key=lambda item: (item["street"], item["block"], item["station_m"], item["building_id"])):
        key = candidate_wall_id(row["wall_id"])
        match = matches.get(key)
        candidates = []
        if match:
            candidates = [match.get("best"), *match.get("alternates", [])]
            candidates = [candidate for candidate in candidates if candidate and candidate.get("image_id")]
        candidate_ids = [candidate["image_id"] for candidate in candidates]
        cached_ids = verified_cache_ids(candidate_ids)
        profile = observations.get(row["wall_id"]) or observations.get(key)
        reviewed = bool(profile and profile.get("status") == "reviewed"
                        and profile.get("wall_identity") == "confirmed")
        counts[row["street"]]["walls"] += 1
        counts[row["street"]]["buildings"].add(row["building_id"])
        counts[row["street"]]["geometric_candidates"] += bool(match and candidates)
        counts[row["street"]]["cached_candidate_walls"] += bool(cached_ids)
        counts[row["street"]]["photo_guided_profiles"] += reviewed
        packet_walls.append({"building_id": match.get("building_id", row["building_id"]) if match else row["building_id"], "wall_id": key,
                             "address": row.get("address", ""),
                             "matched_image_ids": candidate_ids})
        wall_rows.append({
            "building_id": row["building_id"], "wall_id": row["wall_id"],
            "candidate_wall_id": key, "address": row.get("address", ""),
            "street": row["street"], "block": row["block"],
            "wall_length_m": round(row["wall_length_m"], 3),
            "base_m": [round(value, 3) for value in row["base_m"]],
            "roof_m": round(row["roof_m"], 3),
            "wall_a_xz": [round(value, 3) for value in row["wall_a_xz"]],
            "wall_b_xz": [round(value, 3) for value in row["wall_b_xz"]],
            "outward_xz": [round(value, 6) for value in row["outward_xz"]],
            "candidate_status": "geometric_candidate_needs_visual_identity_review" if match else "no_geometric_candidate",
            "candidate_image_ids": candidate_ids,
            "cached_candidate_image_ids": cached_ids,
            "photo_guided_profile_present": reviewed,
            "required_preview_roof_m": profile.get("roof_fit_m") if reviewed else None,
            "identity_verified": reviewed,
        })

    inventory = {
        "schema": "rva-active-scene-facade-corridor-inventory/1",
        "generated": datetime.now(timezone.utc).date().isoformat(),
        "scope": "All street-facing wall segments in the Shockoe corridor present in the active playable scene GIS snapshot.",
        "active_scene": "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn",
        "active_manifest": "outputs/rva_gis/rva_gis_manifest.json",
        "active_manifest_sha256": snapshot,
        "candidate_source": "outputs/whole-neighborhood-facades/mapillary-matches.json",
        "candidate_warning": "Camera geometry suggests a possible view only. Candidate identity and façade match require visual review.",
        "walls": len(rows), "buildings": len({row["building_id"] for row in rows}),
        "geometric_candidate_walls": sum(item["geometric_candidates"] for item in counts.values()),
        "walls_with_cached_candidate_images": sum(item["cached_candidate_walls"] for item in counts.values()),
        "walls_with_existing_photo_guided_profiles": sum(item["photo_guided_profiles"] for item in counts.values()),
        "photo_guided_profiles_requiring_roof_fit": sum(row["required_preview_roof_m"] is not None for row in wall_rows),
        "streets": [{"street": street, "walls": values["walls"],
                     "buildings": len(values["buildings"]),
                     "geometric_candidate_walls": values["geometric_candidates"],
                     "cached_candidate_walls": values["cached_candidate_walls"],
                     "existing_photo_guided_profiles": values["photo_guided_profiles"]}
                    for street, values in sorted(counts.items())],
        "wall_records": wall_rows,
    }
    OUT.mkdir(parents=True, exist_ok=True)
    common.write(OUT / "active-corridor-coverage.json", inventory)
    common.write(OUT / "active-corridor-evidence-packet.json", {"walls": packet_walls})
    print(json.dumps({key: value for key, value in inventory.items() if key not in {"wall_records"}}, indent=2))


if __name__ == "__main__":
    main()
