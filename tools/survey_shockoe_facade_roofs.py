"""Audit roof elevations for current Shockoe frontages using existing NOAA tiles."""

import sys
from pathlib import Path

from shapely import union_all
from shapely.geometry import shape

from tools.build_richmond_facades import design, inventory, SHOCKOE_ROOF_SURVEY
from tools.facade_pilot import common
from tools.prepare_richmond_free_drive import read_surface

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_church_hill_roof_evidence import DEST, decode, inspect_building


def main():
    snapshot, buildings, blocks, *_ = design("shockoe_bottom")
    walls, _ = inventory(buildings.values(), blocks, set(), check_sightlines=True)
    by_building = {row["building_id"]: row for row in walls}
    footprints = {name: shape(building["footprint_xz"]) for name, building in buildings.items()}
    context = union_all(list(footprints.values()))
    extent = union_all([footprints[building_id] for building_id in by_building]).buffer(8)
    lock = common.read(DEST / "source-lock.json")
    paths = []
    for tile in lock["tiles"]:
        path = DEST / "noaa" / tile["file"]
        if common.sha(path) != tile["sha256"]:
            raise ValueError(f"NOAA roof data changed: {path}")
        paths.append(path)
    folder = common.ROOT / "outputs/rva_gis"
    manifest = common.read(folder / "rva_gis_manifest.json")
    surface = read_surface(folder, manifest)
    points, headers = decode(paths, extent.bounds, manifest["origin_grid_m_en"])
    records = []
    for name in sorted(by_building):
        building = {**buildings[name], "roof_m": by_building[name]["roof_m"]}
        report = inspect_building(building, footprints[name], points[6], points[2], context, surface)
        report["address"] = by_building[name]["address"]
        records.append(report)
    destination = SHOCKOE_ROOF_SURVEY
    common.write(destination, {"schema": "rva-shockoe-roof-survey/1", "active_manifest_sha256": snapshot,
                               "source": lock, "tile_headers": headers, "buildings": records})
    print(f"Audited {len(records)} buildings. {sum(row['gate'] == 'passes_single_band' for row in records)} "
          f"have a consistent roof band. {destination}")


if __name__ == "__main__":
    main()
