"""Review measured roof differences with a plan sheet and live Godot captures."""

import argparse
from collections import Counter

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
import numpy as np

from build_facades import godot
from church_hill_roof_residuals import DEST, INVENTORY
from facade_area import ROOT
from facade_batch_delivery import sheet
from world_pipeline_core import digest, read, write

CATALOG = ROOT / "godot/station_trial/assets/church_hill_facades/roof_review.json"
STYLES = {"within": ("#237c65", ".", "Within 0.60 m"), "above": ("#c74f2f", "^", "LiDAR above plan"),
          "below": ("#216ca1", "v", "LiDAR below plan"), "edge": ("#96805d", ".", "Edge kept for inspection")}


def name(building):
    tags = building["tags"]
    if tags.get("name"):
        return tags["name"]
    if tags.get("addr:housenumber"):
        return f'{tags["addr:housenumber"]} {tags.get("addr:street", "")}'.strip()
    return {"school": "School", "dormitory": "Dormitory"}.get(tags.get("building"), building["id"].split("/")[-1])


def summarize(audit, catalog, buildings):
    decisions = {row["building_id"]: row["geometry_status"] for row in catalog["buildings"]}
    counts = Counter()
    rows, patches = [], []
    for row in audit["buildings"]:
        key = row["building_id"]
        counts.update(row["cell_counts"])
        label = name(buildings[key])
        rows.append({"id": key, "label": label, "status": decisions[key], "cell_counts": row["cell_counts"],
                     "baseline": row["baseline"], "hybrid": row["playable"], "edge_residual": row["edge_residual"],
                     "group_count": len(row["patches"]), "near_mapped_neighbor": row["neighbor_mask_cells"]})
        patches.extend(dict(label=label, building_id=key, **patch) for patch in row["patches"] if patch["status"] == "review")
    patches.sort(key=lambda patch: (-patch["cells"], patch["building_id"], patch["center_xzy_m"]))
    return {"schema": "rva-roof-residual-review/1", "scope": audit["scope"], "counts": dict(counts),
            "raw_tile_bytes": sum(tile["bytes"] for tile in audit["source"]["tiles"]),
            "audit_bytes": (DEST / "audit.json").stat().st_size, "runtime_catalog_bytes": CATALOG.stat().st_size,
            "rows": rows, "largest_consistent_groups": patches[:10], "limits": audit["limits"]}


def plot(audit, buildings):
    fig, axes = plt.subplots(2, 5, figsize=(17, 8), layout="constrained")
    for ax, row in zip(axes.flat, audit["buildings"], strict=True):
        building = buildings[row["building_id"]]
        rings = building["footprint_xz"]["coordinates"]
        for key, (color, marker, _) in STYLES.items():
            values = row["groups_xzy_residual_m"][key]
            if values:
                points = np.asarray(values)
                ax.scatter(points[:, 0], points[:, 1], s=4.5, color=color, marker=marker, linewidths=0)
        for ring in rings:
            ax.plot(*np.asarray(ring).T, color="#333943", lw=.75)
        before = row["baseline"]["p90_absolute_m"]
        after = row["playable"]["p90_absolute_m"]
        comparison = f"{before:.2f} → {after:.2f} m" if before is not None and after is not None else "No interior sample"
        ax.set_title(f"{name(building)}\n{comparison}", fontsize=10, loc="left")
        ax.set_aspect("equal")
        ax.invert_yaxis()
        ax.set_xticks([])
        ax.set_yticks([])
    fig.suptitle("Church Hill roof elevations   /   90th-percentile error, original shell → current Hybrid", fontsize=15)
    legend = [Line2D([], [], ls="none", marker=marker, color=color, label=label, markersize=7)
              for color, marker, label in STYLES.values()]
    fig.legend(handles=legend, loc="outside lower center", ncols=4, frameon=False)
    fig.savefig(DEST / "ten-roof-comparison.png", dpi=130)
    plt.close(fig)


def screenshot_sheet(catalog, screenshots):
    rows = []
    for index in (1, 4, 9):
        label = catalog["buildings"][index]["label"]
        coarse = screenshots / f"building-{index}.png"
        fine = screenshots / f"residual-{index}.png"
        for path in (coarse, fine):
            if not path.is_file():
                raise ValueError("Missing roof inspector capture: " + str(path))
        rows.append([(label + " | coarse review", coarse), ("Height difference overlay", fine)])
    sheet(rows, DEST / "godot-comparison.jpg")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", action="store_true", help="Capture the Godot inspector at fixed cameras")
    args = parser.parse_args()
    audit_path = DEST / "audit.json"
    audit, catalog = read(audit_path), read(CATALOG)
    if catalog.get("residual_review", {}).get("audit_sha256") != digest(audit_path):
        raise ValueError("The roof catalog needs the current audit. Run the world build first.")
    buildings = {item["id"]: item for item in read(INVENTORY)}
    report = summarize(audit, catalog, buildings)
    write(DEST / "review.json", report)
    plot(audit, buildings)
    capture_dir = DEST / "screenshots"
    if args.capture:
        capture_dir.mkdir(exist_ok=True)
        godot(["--log-file", str(capture_dir / "engine.log"), "--resolution", "1280x720",
               "--script", "res://tools/roof_inspector.gd"], "roof-residuals/capture", True,
              {"RVA_ROOF_INSPECTOR_TEST": "1", "RVA_ROOF_INSPECTOR_CAPTURE": str(capture_dir),
               "RVA_ROOF_INSPECTOR_REPORT": str(capture_dir / "inspector.json")})
        verified = read(capture_dir / "inspector.json")
        if not verified["passed"] or verified["height_difference_buildings"] != len(audit["scope"]):
            raise ValueError("The inspector did not exercise all recorded roofs")
        screenshot_sheet(catalog, capture_dir)
    print(f"Reviewed {sum(report['counts'].values())} roof cells across {len(report['rows'])} buildings")


if __name__ == "__main__":
    main()
