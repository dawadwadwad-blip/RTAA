"""Render and summarize the fitted Bellevue School roof against the saved baseline."""

import argparse
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from build_facades import capture
from church_hill_roof_residuals import DEST, INVENTORY, PLAN
from church_hill_school_roof import BUILDING_ID, EVIDENCE, roof_height, wall_frame
from facade_area import OUT, ROOT
from facade_batch_delivery import sheet
from world_pipeline_core import read, write

REPORT = OUT / "school-roof"
VIEWS = ROOT / "data/church_hill_school_roof_views.json"


def plot_profile(record, building):
    review = read(ROOT / "data/church_hill_roof_reviews.json")["school_roof_review"]
    survey = read(EVIDENCE)
    support = record["support"]
    origin, basis = wall_frame(building, review["axis_edge"])
    samples = np.asarray(survey["points_xzy"])
    plan = (samples[:, :2] - origin) @ basis
    depth = np.mean(support["bounds_m"][2:])
    selected = abs(plan[:, 1] - depth) <= 1.5
    x = np.linspace(plan[selected, 0].min(), plan[selected, 0].max(), 1000)
    model = roof_height(np.c_[x, np.full(len(x), depth)], record["prior_roof_m"], support["flat_m"],
                        support["pitches"], support["ridge_m"], support["bounds_m"], support["pockets_m"])
    fig, ax = plt.subplots(figsize=(10, 4), layout="constrained")
    ax.scatter(plan[selected, 0], samples[selected, 2], s=11, alpha=.65, color="#537681", label="0.5 m LiDAR cells")
    ax.plot(x, model, c="#b94129", lw=2.2, label="Hybrid roof cross-section")
    ax.axhline(record["prior_roof_m"], color="#55555f", ls="--", label="Original flat shell")
    ax.set(xlabel="Station along school wall axis (m)", ylabel="Elevation in game (m)",
           title="Bellevue School · central roof cross-section")
    ax.legend(loc="lower center", ncols=3, frameon=False)
    ax.grid(alpha=.20)
    fig.savefig(REPORT / "fitted-profile.png", dpi=145)
    plt.close(fig)


def paired_frames(before: Path, after: Path, views_path=VIEWS):
    original = {row["view"]: row for row in read(before / "render-report.json")}
    updated = {row["view"]: row for row in read(after / "render-report.json")}
    expected = read(views_path)
    deltas = []
    rows = []
    for view in expected:
        name = view["name"]
        prior, current = original[name], updated[name]
        if any(prior[key] != current[key] for key in ("position", "target", "adapter", "light_from")):
            raise ValueError("Unmatched saved view " + name)
        first, second = before / (name + ".png"), after / (name + ".png")
        if not first.is_file() or not second.is_file():
            raise ValueError("Missing comparison image for " + name)
        rows.append([(name + " | previous Hybrid", first), ("Fitted roof", second)])
        deltas.append({"view": name, **{key + "_delta": current[key] - prior[key]
                                      for key in ("draw_calls", "primitives", "video_memory_bytes")}})
    return rows, deltas


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", action="store_true", help="Render the current game from the saved cameras")
    args = parser.parse_args()
    plan = read(PLAN)
    record, = [row for row in plan["raised_roofs"] if row["building_id"] == BUILDING_ID]
    building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
    audit, = [row for row in read(DEST / "audit.json")["buildings"] if row["building_id"] == BUILDING_ID]
    plot_profile(record, building)
    if args.capture:
        capture("hybrid", "school-roof/after-final", VIEWS)
    pairs, deltas = paired_frames(REPORT / "before", REPORT / "after-final")
    sheet(pairs, REPORT / "godot-comparison.jpg")
    ledger, = [row for row in read(OUT / "ten-building-batch/ledger.json") if row["building_id"] == BUILDING_ID]
    crops = {row["source_id"]: ROOT / row["crop"] for row in ledger["candidates"]}
    if any(not crops[key].is_file() for key in record["source_ids"]):
        raise ValueError("Missing source photographs for the school review")
    sheet([[("Cached school imagery · partly obscured", crops[key]) for key in record["source_ids"]],
           pairs[1], pairs[2]], REPORT / "source-and-godot.jpg")
    write(REPORT / "review.json", {"building_id": BUILDING_ID, "baseline": audit["baseline"],
                                   "hybrid": audit["playable"], "fit": record["support"],
                                   "source_ids": record["source_ids"], "projected_area_m2": record["area_m2"],
                                   "retained_area_m2": record["retained_area_m2"], "render_deltas": deltas})
    print(f"Checked {len(pairs)} saved Bellevue School views and {audit['playable']['cells']} interior cells")


if __name__ == "__main__":
    main()
