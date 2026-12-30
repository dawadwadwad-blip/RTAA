"""Summarize focused façade evidence before anyone starts fitting a model.

This is a metadata preflight, not an image-matching or visual-quality verdict.
It uses the cached evidence index and deliberately keeps identity review manual.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path


def triage(index: dict) -> dict:
    walls = []
    for key, wall in index.get("walls", {}).items():
        views = wall.get("views", [])
        available = [view for view in views if view.get("cached_image")]
        baselines = [
            float(view["camera_distance_from_first_view_m"])
            for view in views
            if view.get("camera_distance_from_first_view_m") is not None
        ]
        separated_candidate = any(distance >= 0.5 for distance in baselines)
        best = wall.get("candidate_evidence", {}).get("best", {})
        errors = wall.get("render_errors", [])
        if not available or errors:
            disposition = "hold_missing_or_failed_image"
            next_step = "Repair cached-image availability or crop rendering before visual review."
        elif not separated_candidate:
            disposition = "single_view_geometry_only"
            next_step = (
                "Use one clearest view for visible feature order and material; do not average "
                "duplicate frames or claim metric opening accuracy. Seek a separated viewpoint "
                "before photo-fit or direct texturing."
            )
        else:
            disposition = "multi_view_candidate_needs_identity_review"
            next_step = (
                "Review the contact sheet and footprint edges; only proceed to fitting if the "
                "same building wall is unambiguous across views."
            )
        walls.append({
            "wall_key": key,
            "building_id": wall.get("building_id"),
            "wall_id": wall.get("wall_id"),
            "match_status": wall.get("match_status", "unknown"),
            "view_count": len(views),
            "available_view_count": len(available),
            "separated_from_first_view_candidate": separated_candidate,
            "camera_baselines_m": baselines,
            "image_ids": [view.get("image_id") for view in views],
            "quality_scores": [view.get("quality_score") for view in views],
            "captured_at": [view.get("captured_at") for view in views],
            "best_frontality": best.get("frontality"),
            "best_estimated_pixels_per_m": best.get("estimated_pixels_per_m"),
            "disposition": disposition,
            "automated_scope": "metadata only; does not verify building identity or visual fit",
            "next_step": next_step,
        })
    return {
        "schema": "rva-facade-evidence-triage/1",
        "source_index_schema": index.get("schema"),
        "source": index.get("source"),
        "wall_count": len(walls),
        "walls": walls,
        "acceptance_note": (
            "A candidate is not production-ready until a person confirms wall identity, "
            "footprint alignment, obstructions, and rendered placement."
        ),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("index", type=Path, help="focused evidence index.json")
    parser.add_argument("--output", type=Path, help="JSON report path (default: beside index)")
    args = parser.parse_args()
    index = json.loads(args.index.read_text(encoding="utf-8"))
    report = triage(index)
    output = args.output or args.index.with_name("triage.json")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(output)
    print(json.dumps({
        "walls": report["wall_count"],
        "dispositions": {
            label: sum(wall["disposition"] == label for wall in report["walls"])
            for label in sorted({wall["disposition"] for wall in report["walls"]})
        },
        "visual_identity_verified": False,
    }))


if __name__ == "__main__":
    main()
