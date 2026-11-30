"""Render the American Tobacco Center roof review and export its plan comparison."""

import argparse

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
import numpy as np

from build_facades import godot
from church_hill_roof_residuals import DEST as AUDIT_DIR, INVENTORY, PLAN
from church_hill_tobacco_roof import BUILDING_ID, DEST, STUDY
from facade_batch_delivery import sheet
from world_pipeline_core import digest, read


def plot(study, audit, building, corner):
    ext = np.asarray(building["footprint_xz"]["coordinates"][0])
    protected_outline = np.asarray(corner["boundary_xz"] + corner["boundary_xz"][:1])
    samples = np.asarray([point[:3] for key, points in audit["groups_xzy_residual_m"].items()
                          if key != "edge" for point in points])
    fig, (survey, processed) = plt.subplots(1, 2, figsize=(13, 7.2), layout="constrained")
    dots = survey.scatter(samples[:, 0], samples[:, 1], c=samples[:, 2], cmap="viridis", s=4.5, vmin=26, vmax=45)
    fig.colorbar(dots, ax=survey, shrink=.66, label="Local elevation (m)")
    survey.set_title("Interior LiDAR medians")
    for patch in study["candidate_patches"]:
        outline = np.asarray(patch["outline_xz"])
        mid = outline.mean(axis=0)
        processed.fill(*outline.T, facecolor="#" + patch["color"], edgecolor="#39424a", alpha=.84, lw=.6)
        processed.text(*mid, str(patch["id"]), ha="center", va="center", fontsize=8, color="#19232a")
    for group in study["hold_groups"]:
        x, _, z = group["position_xyz"]
        note = "Low returns" if group["reason"] == "below_roof_envelope" else "High returns"
        processed.scatter(x, z, marker="x", color="#aa2750", linewidths=1.4, zorder=7)
        processed.annotate(note, (x, z), xytext=(6, 7), textcoords="offset points", color="#792446", fontsize=8)
    processed.set_title(f"{len(study['candidate_patches'])} review patches · {study['patch_area_m2']:.0f} m²")
    processed.legend(handles=[Line2D([], [], color="#dd6954", ls="--", label="Existing corner")], loc="upper right", frameon=False)
    for ax in (survey, processed):
        ax.plot(*ext.T, lw=.8, color="#252f34")
        ax.plot(*protected_outline.T, ls="--", lw=1.2, color="#dd6954")
        ax.set_aspect("equal")
        ax.invert_yaxis()
        ax.set_xlabel("East in game (m)")
        ax.set_ylabel("South in game (m)")
    fig.suptitle("American Tobacco Center roof study", fontsize=16)
    fig.savefig(DEST / "patch-map.png", dpi=145)
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", action="store_true", help="Capture the same inspector camera before and after toggling patches")
    args = parser.parse_args()
    audit_path = AUDIT_DIR / "audit.json"
    study = read(STUDY)
    if study["audit_sha256"] != digest(audit_path) or study["roof_plan_sha256"] != digest(PLAN):
        raise ValueError("Run the world build before reporting on the current ATC model")
    audit, = [row for row in read(audit_path)["buildings"] if row["building_id"] == BUILDING_ID]
    building, = [row for row in read(INVENTORY) if row["id"] == BUILDING_ID]
    corner, = [row for row in read(PLAN)["additions"] if row["building_id"] == BUILDING_ID]
    plot(study, audit, building, corner)
    frames = DEST / "screenshots"
    evidence = DEST / "inspector.json"
    if args.capture:
        godot(["--resolution", "1280x720", "--log-file", str(DEST / "render-engine.log"),
               "--script", "res://tools/roof_inspector.gd"], "tobacco-roof/live-inspector", True,
              {"RVA_ROOF_INSPECTOR_TEST": "1", "RVA_ROOF_INSPECTOR_REPORT": str(evidence),
               "RVA_TOBACCO_ROOF_CAPTURE": str(frames)})
    if evidence.is_file():
        checked = read(evidence)
        paths = [frames / "current.png", frames / "proposed.png"]
        if checked["roof_patch_previews"] != len(study["candidate_patches"]) or not all(path.is_file() for path in paths):
            raise ValueError("Saved inspector frames do not match the current study")
        sheet([[('Existing Hybrid', paths[0]), ('Roof study overlay', paths[1])]], DEST / "godot-comparison.jpg")
    print(f"American Tobacco Center: {len(study['candidate_patches'])} roof patches in the offline study")


if __name__ == "__main__":
    main()
