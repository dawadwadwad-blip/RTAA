"""Compare the East Grace roof fit with its LiDAR and saved Godot cameras."""

import argparse

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from build_facades import capture
from church_hill_grace_roof import BUILDING_ID, EVIDENCE, envelope
from church_hill_roof_residuals import DEST as AUDIT, INVENTORY, PLAN
from church_hill_school_roof import wall_frame
from facade_area import OUT, ROOT
from facade_batch_delivery import sheet
from report_church_hill_school_roof import paired_frames
from world_pipeline_core import read, write

DEST = EVIDENCE.parent
VIEWS = ROOT / "data/church_hill_grace_roof_views.json"


def profile(record, building, survey):
    config = read(ROOT / "data/church_hill_roof_reviews.json")["grace_roof_review"]
    origin, basis = wall_frame(building, config["axis_edge"])
    points = np.asarray(survey["points_xzy"])
    x, z = ((points[:, :2] - origin) @ basis).T
    support = record["support"]
    selected = abs(x - 20) <= 1.4
    depth = np.linspace(z[selected].min(), z[selected].max(), 400)
    fitted = envelope(np.c_[np.full(len(depth), 20), depth], support["planes"])
    fig, (plan, section) = plt.subplots(1, 2, figsize=(13, 5.0), layout="constrained")
    outline = (np.asarray(building["footprint_xz"]["coordinates"][0]) - origin) @ basis
    plan.plot(*outline.T, color="#333a3e", lw=1.2)
    dots = plan.scatter(x, z, c=points[:, 2], cmap="viridis", s=8, vmin=51, vmax=61)
    for face in record["roof_triangles_xyz"]:
        ring = np.asarray(face)[[0, 1, 2, 0]][:, [0, 2]]
        plan.plot(*((ring - origin) @ basis).T, color="#973b35", lw=.55, alpha=.65)
    plan.axvline(20, color="#3b444b", lw=.65, linestyle=":")
    plan.set(xlabel="Station along mapped wall (m)", ylabel="Depth (m)", title="Fitted triangles on registered returns")
    plan.set_aspect("equal")
    fig.colorbar(dots, ax=plan, shrink=.68, label="Elevation in game (m)")
    section.scatter(z[selected], points[selected, 2], s=14, color="#647f93", alpha=.65, label="LiDAR cells")
    section.plot(depth, fitted, color="#963832", label="Fitted pitch")
    section.axhline(record["prior_roof_m"], color="#555b61", ls="--", label="Original shell")
    section.set(xlabel="Depth across the main block (m)", ylabel="Elevation in game (m)", title="Cross-section at station 20 m")
    section.grid(alpha=.18)
    section.legend(frameon=False, loc="lower center")
    fig.suptitle("2209 East Grace Street · main roof fit")
    fig.savefig(DEST / "fitted-profile.png", dpi=135)
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", action="store_true", help="Refresh the current Hybrid render")
    args = parser.parse_args()
    record, = [row for row in read(PLAN)["raised_roofs"] if row["building_id"] == BUILDING_ID]
    building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
    audit, = [row for row in read(AUDIT / "audit.json")["buildings"] if row["building_id"] == BUILDING_ID]
    profile(record, building, read(EVIDENCE))
    if args.capture:
        capture("hybrid", "grace-roof/after", VIEWS)
    pairs, deltas = paired_frames(DEST / "before", DEST / "after", VIEWS)
    sheet(pairs, DEST / "godot-comparison.jpg")
    row, = [row for row in read(OUT / "ten-building-batch/ledger.json") if row["building_id"] == BUILDING_ID]
    source = {entry["source_id"]: ROOT / entry["crop"] for entry in row["candidates"]}
    if not all(source[key].is_file() for key in record["source_ids"]):
        raise ValueError("Missing cached East Grace photograph")
    sheet([[('Cached source · boundary and canopy', source[key]) for key in record["source_ids"]], pairs[0], pairs[1]],
          DEST / "source-and-godot.jpg")
    write(DEST / "review.json", {"building_id": BUILDING_ID, "baseline": audit["baseline"], "hybrid": audit["playable"],
                                 "fit": record["support"], "area_m2": record["area_m2"],
                                 "retained_area_m2": record["retained_area_m2"], "render_deltas": deltas})
    print(f"Compared {len(pairs)} Godot cameras and {audit['playable']['cells']} roof cells")


if __name__ == "__main__":
    main()
