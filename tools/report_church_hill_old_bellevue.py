"""Compare the Old Bellevue stepped roof fit with its survey and Godot renders."""

import argparse

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from build_facades import capture
from church_hill_old_bellevue import BUILDING_ID, EVIDENCE, section
from church_hill_roof_residuals import DEST as AUDIT, INVENTORY, PLAN
from church_hill_school_roof import wall_frame
from facade_area import OUT, ROOT
from facade_batch_delivery import sheet
from report_church_hill_school_roof import paired_frames
from world_pipeline_core import read, write

DEST = EVIDENCE.parent
VIEWS = ROOT / "data/church_hill_old_bellevue_views.json"


def profile(record, building, survey):
    config = read(ROOT / "data/church_hill_roof_reviews.json")["old_bellevue_roof_review"]
    origin, basis = wall_frame(building, config["axis_edge"])
    points = np.asarray(survey["points_xzy"])
    x, z = ((points[:, :2] - origin) @ basis).T
    outline = (np.asarray(building["footprint_xz"]["coordinates"][0]) - origin) @ basis
    support = record["support"]
    join = support["service_join_z_m"]
    cuts = support["cuts_m"]
    heights = np.asarray(support["roof_levels_m"])
    station = max(cuts[:2]) + 2
    selected = abs(x - station) <= .9
    depth = np.linspace(z[selected].min(), z[selected].max(), 400)
    fitted = heights[section(np.c_[np.full(len(depth), station), depth], cuts, join)]

    fig, (plan, cross) = plt.subplots(1, 2, figsize=(12, 4.7), layout="constrained")
    plan.plot(*outline.T, color="#333a3e", linewidth=1.25)
    dots = plan.scatter(x, z, c=points[:, 2], cmap="viridis", s=8, vmin=44, vmax=51)
    for face in record["segmented_roof"]["roof_triangles_xyz"]:
        ring = np.asarray(face)[[0, 1, 2, 0]][:, [0, 2]]
        plan.plot(*((ring - origin) @ basis).T, color="#973b35", linewidth=.45, alpha=.65)
    plan.axvline(station, color="#333a3e", linewidth=.8, linestyle=":")
    plan.set(xlabel="Station along mapped wall (m)", ylabel="Depth (m)", title="Mapped roof outline and LiDAR cells")
    plan.set_aspect("equal")
    fig.colorbar(dots, ax=plan, shrink=.7, label="Elevation in game (m)")
    cross.scatter(z[selected], points[selected, 2], s=13, color="#647f93", label="LiDAR cells")
    cross.step(depth, fitted, where="mid", color="#963832", label="Fitted levels")
    cross.axhline(record["prior_roof_m"], color="#555b61", ls="--", label="Original shell")
    cross.set(xlabel="Depth across the footprint (m)", ylabel="Elevation in game (m)",
              title=f"Cross-section at station {station:.1f} m")
    cross.grid(alpha=.18)
    cross.legend(frameon=False)
    fig.suptitle("Old Bellevue School · three measured roof levels")
    fig.savefig(DEST / "fitted-profile.png", dpi=135)
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", action="store_true", help="Refresh the current Hybrid render")
    args = parser.parse_args()
    record, = [row for row in read(PLAN)["replacements"] if row["building_id"] == BUILDING_ID]
    building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
    audit, = [row for row in read(AUDIT / "audit.json")["buildings"] if row["building_id"] == BUILDING_ID]
    survey = read(EVIDENCE)
    profile(record, building, survey)
    if args.capture:
        capture("hybrid", "old-bellevue-roof/after", VIEWS)
    pairs, deltas = paired_frames(DEST / "before", DEST / "after", VIEWS)
    sheet(pairs, DEST / "godot-comparison.jpg")
    entry, = [row for row in read(OUT / "ten-building-batch/ledger.json") if row["building_id"] == BUILDING_ID]
    source = {item["source_id"]: ROOT / item["crop"] for item in entry["candidates"]}
    if not all(source[key].is_file() for key in record["source_ids"]):
        raise ValueError("Missing cached Old Bellevue photograph")
    photos = read(OUT / "lab/cache/panos.json")["panos"]
    credits = {str(photo["id"]): photo["creator"]["username"] for photo in photos
               if str(photo["id"]) in record["source_ids"]}
    crops = [(f"Mapillary · {credits[key]} · canopy and frontage", source[key]) for key in record["source_ids"]]
    sheet([crops, pairs[0], pairs[2]], DEST / "source-and-godot.jpg")
    write(DEST / "review.json", {"building_id": BUILDING_ID, "baseline": audit["baseline"],
                                 "hybrid": audit["playable"], "fit": record["support"],
                                 "area_m2": record["area_m2"], "source_ids": record["source_ids"], "credits": credits,
                                 "excluded_cells": survey["excluded_edge_cells"], "render_deltas": deltas})
    print(f"Compared {len(pairs)} Godot cameras and {audit['playable']['cells']} roof cells")


if __name__ == "__main__":
    main()
