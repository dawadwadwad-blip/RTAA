"""Rebuild the Church Hill rollout report from the frozen sample and reviews."""

import argparse
from collections import Counter
from pathlib import Path

from world_pipeline_core import read, write
from facade_area import OUT, sha


def index(rows):
    by_id = {row["building_id"]: row for row in rows}
    if len(by_id) != len(rows):
        raise ValueError("Duplicate building ID in study evidence")
    return by_id


def build_report(folder):
    study_path = folder / "coverage-study.json"
    digest = sha(study_path)
    frozen = index(read(study_path)["buildings"])
    development = read(folder / "development-validation/report.json")
    holdout = read(folder / "heldout-validation.json")
    relaxed = read(folder / "holdout-relaxed-screen/report.json")
    roof = read(folder / "holdout-roof-plane-compatibility.json")
    if {development["screen_sha256"], holdout["screen_sha256"], relaxed["frozen_screen_sha256"]} != {digest}:
        raise ValueError("Review records do not match the frozen coverage study")

    reviews = {"development": index(development["buildings"]), "holdout": index(holdout["buildings"])}
    for part, review in reviews.items():
        if set(review) != {bid for bid, source in frozen.items() if source["partition"] == part}:
            raise ValueError(f"Review IDs do not match the frozen {part} partition")
    counts = Counter(source["partition"] for source in frozen.values())
    if counts != {"development": 30, "holdout": 10}:
        raise ValueError(f"Unexpected frozen partition sizes: {counts}")

    exploratory = index(relaxed["rows"])
    roof_dispositions = index(roof["rows"])
    if set(reviews["holdout"]) != set(exploratory) or set(exploratory) != set(roof_dispositions):
        raise ValueError("Supplementary records do not cover the frozen holdout")

    rows = []
    for bid, source in frozen.items():
        part = source["partition"]
        review = reviews[part][bid]
        item = {
            "building_id": bid,
            "partition": part,
            "geometry_candidate": source["geometric_candidate"],
            "review_decision": review["outcome"] if part == "development" else review["decision"],
            "reason": review["reason"],
        }
        if part == "holdout":
            item["exploratory_crops"] = len(exploratory[bid]["views"])
            item["roof_disposition"] = roof_dispositions[bid]["disposition"]
        rows.append(item)

    decisions = {
        part: dict(Counter(row["review_decision"] for row in rows if row["partition"] == part))
        for part in reviews
    }
    if holdout["approved_photo_reconstructions"] != 0 or decisions["holdout"] != {"fallback": counts["holdout"]}:
        raise ValueError("Holdout outcomes changed. Review and record the rollout decision explicitly.")
    return {
        "screen_sha256": digest,
        "decisions": decisions,
        "photo_rollout": "hold",
        "qualification": (
            "Development patches are pre-existing fit cases. Held-out fallback measures source availability "
            "under the available imagery and review. Accuracy with unobstructed imagery remains unmeasured."
        ),
        "buildings": rows,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--study", type=Path, default=OUT / "playable-slice")
    args = parser.parse_args()
    report = build_report(args.study)
    write(args.study / "coverage-study-rollout.json", report)
    print(report["decisions"])


if __name__ == "__main__":
    main()
