#!/usr/bin/env python3
"""Merge bounded spatial-slice partials from verify_street_completion.gd.

Each partial runs all four geometry checks on one strip of sorted 126 m buckets.
Counters merge by addition; examples merge in slice order; road elevation
continuity is recomputed from the per-edge centreline samples collected by all
slices. The output keeps the runtime-validation.json schema used by
tools/street_completion_report.py.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path


def _num(value, digits):
    if value is None or not math.isfinite(float(value)):
        return None
    return round(float(value), digits)


def _extend_cap(target, source, cap):
    for item in source or []:
        if len(target) >= cap:
            break
        target.append(item)


def _sum_dict(dst, src):
    for key, value in (src or {}).items():
        if isinstance(value, dict):
            row = dst.setdefault(key, {})
            for k, v in value.items():
                if isinstance(v, (int, float)) and not isinstance(v, bool):
                    row[k] = row.get(k, 0) + v
        elif isinstance(value, (int, float)) and not isinstance(value, bool):
            dst[key] = dst.get(key, 0) + value


def merge_streets(parts, inputs):
    out = {
        "edges": len(inputs.get("edges", [])),
        "stations": 0, "rays": 0, "missing_road_collision": 0,
        "road_reference_over_support": 0, "road_reference_by_street": {},
        "road_without_terrain": 0, "buried_road": 0, "floating_road": 0,
        "mismatch_examples": [], "max_road_terrain_gap_m": 0.0,
        "bridge_deck_probes": 0, "bridge_deck_examples": [],
        "road_step": 0, "road_step_examples": [], "max_grade": 0.0,
        "missing_examples": [], "road_reference_examples": [],
        "road_without_terrain_examples": [], "by_neighborhood": {},
    }
    centers = {}
    for part in parts:
        row = part.get("street_checks") or {}
        for key in ("stations", "rays", "missing_road_collision",
                    "road_reference_over_support", "road_without_terrain",
                    "buried_road", "floating_road", "bridge_deck_probes"):
            out[key] += int(row.get(key, 0) or 0)
        _sum_dict(out["road_reference_by_street"], row.get("road_reference_by_street"))
        _sum_dict(out["by_neighborhood"], row.get("by_neighborhood"))
        out["max_road_terrain_gap_m"] = max(
            out["max_road_terrain_gap_m"], float(row.get("max_road_terrain_gap_m", 0.0) or 0.0))
        _extend_cap(out["missing_examples"], row.get("missing_examples"), 40)
        _extend_cap(out["road_reference_examples"], row.get("road_reference_examples"), 40)
        _extend_cap(out["road_without_terrain_examples"], row.get("road_without_terrain_examples"), 40)
        _extend_cap(out["mismatch_examples"], row.get("mismatch_examples"), 30)
        _extend_cap(out["bridge_deck_examples"], row.get("bridge_deck_examples"), 20)
        for edge_id, samples in (row.get("centerline_samples") or {}).items():
            centers.setdefault(edge_id, []).extend(samples)
    max_grade = 0.0
    steps = 0
    step_examples = []
    for edge in inputs.get("edges", []):
        samples = centers.get(edge.get("id"), [])
        if len(samples) < 2:
            continue
        samples.sort(key=lambda item: item[0])
        for index in range(len(samples) - 1):
            a = samples[index]
            b = samples[index + 1]
            d0, d1 = float(a[0]), float(b[0])
            y0, y1 = float(a[3]), float(b[3])
            delta = y1 - y0
            grade = abs(delta) / max(d1 - d0, 0.01)
            max_grade = max(max_grade, grade)
            if abs(delta) > 1.0 or grade > 0.36:
                steps += 1
                if len(step_examples) < 30:
                    step_examples.append({
                        "street": edge.get("name", ""), "edge": edge.get("id", ""),
                        "xz": [round(float(a[1]), 1), round(float(a[2]), 1)],
                        "delta_m": _num(delta, 3), "grade": _num(grade, 3)})
    out["road_step"] = steps
    out["road_step_examples"] = step_examples
    out["max_grade"] = _num(max_grade, 3) or 0.0
    out["max_road_terrain_gap_m"] = _num(out["max_road_terrain_gap_m"], 3) or 0.0
    return out


def merge_junctions(parts):
    out = {"junctions": 0, "rays": 0, "missing": 0, "examples": [], "by_neighborhood": {}}
    for part in parts:
        row = part.get("junction_checks") or {}
        for key in ("junctions", "rays", "missing"):
            out[key] += int(row.get(key, 0) or 0)
        _extend_cap(out["examples"], row.get("examples"), 40)
        _sum_dict(out["by_neighborhood"], row.get("by_neighborhood"))
    return out


def merge_terrain(parts):
    out = {"samples": 0, "missing": 0, "examples": [], "by_neighborhood": {},
           "min_y": None, "max_y": None}
    for part in parts:
        row = part.get("terrain_checks") or {}
        out["samples"] += int(row.get("samples", 0) or 0)
        out["missing"] += int(row.get("missing", 0) or 0)
        _extend_cap(out["examples"], row.get("examples"), 40)
        _sum_dict(out["by_neighborhood"], row.get("by_neighborhood"))
        hits = int(row.get("samples", 0) or 0) - int(row.get("missing", 0) or 0)
        if hits > 0:
            low = float(row.get("min_y", 0.0))
            high = float(row.get("max_y", 0.0))
            out["min_y"] = low if out["min_y"] is None else min(out["min_y"], low)
            out["max_y"] = high if out["max_y"] is None else max(out["max_y"], high)
    out["min_y"] = _num(out["min_y"], 2) or 0.0
    out["max_y"] = _num(out["max_y"], 2) or 0.0
    return out


def merge_seams(parts):
    out = {"samples": 0, "missing": 0, "missing_examples": [], "over_limit": 0,
           "examples": [], "max_delta_m": 0.0, "max_deviation_m": 0.0}
    for part in parts:
        row = part.get("seam_checks") or {}
        for key in ("samples", "missing", "over_limit"):
            out[key] += int(row.get(key, 0) or 0)
        _extend_cap(out["missing_examples"], row.get("missing_examples"), 30)
        _extend_cap(out["examples"], row.get("examples"), 30)
        out["max_delta_m"] = max(out["max_delta_m"], float(row.get("max_delta_m", 0.0) or 0.0))
        out["max_deviation_m"] = max(out["max_deviation_m"],
                                     float(row.get("max_deviation_m", 0.0) or 0.0))
    out["max_delta_m"] = _num(out["max_delta_m"], 3) or 0.0
    out["max_deviation_m"] = _num(out["max_deviation_m"], 3) or 0.0
    return out


def merge(parts, inputs, part_paths=None):
    parts = sorted(parts, key=lambda p: int((p.get("slice") or {}).get("index", 1)))
    first = parts[0]
    streets = merge_streets(parts, inputs)
    junctions = merge_junctions(parts)
    terrain = merge_terrain(parts)
    seams = merge_seams(parts)
    acceptance = {
        "street_coverage_100pct": int(streets["missing_road_collision"]) == 0,
        "unintended_terrain_holes_zero": int(terrain["missing"]) == 0,
        "streets_missing_collision_zero": int(streets["missing_road_collision"]) == 0,
        "unintended_disconnected_junctions_zero": int(junctions["missing"]) == 0,
        "road_without_terrain_zero": int(streets["road_without_terrain"]) == 0,
        "road_terrain_mismatch_zero": int(streets["buried_road"]) + int(streets["floating_road"]) == 0,
        "road_elevation_steps_zero": int(streets["road_step"]) == 0,
        "chunk_seam_gaps_zero": int(seams["missing"]) + int(seams["over_limit"]) == 0,
    }
    errors = []
    for part in parts:
        for message in part.get("errors") or []:
            if message not in errors:
                errors.append(message)
    passed = all(acceptance.values()) and not errors
    out = {
        "schema": first.get("schema"),
        "scene": first.get("scene"),
        "inputs": first.get("inputs"),
        "source_manifest_sha256": first.get("source_manifest_sha256"),
        "has_neighborhood_extension": first.get("has_neighborhood_extension"),
        "gis_extent_xz": first.get("gis_extent_xz"),
        "terrain_extent_xz": first.get("terrain_extent_xz"),
        "errors": errors,
        "only": "geometry",
        "acceptance": acceptance,
        "street_checks": streets,
        "junction_checks": junctions,
        "terrain_checks": terrain,
        "seam_checks": seams,
        "passed": passed,
        "exit_code": 0 if passed else 1,
        "slices": {
            "count": int((first.get("slice") or {}).get("count", len(parts))),
            "merged": True,
            "parts": part_paths or [],
        },
    }
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inputs", type=Path, required=True,
                        help="validation-inputs.json used by every slice")
    parser.add_argument("--output", type=Path, required=True, help="merged runtime-validation.json")
    parser.add_argument("--expect", type=int, default=0, help="expected slice count")
    parser.add_argument("parts", nargs="+", type=Path, help="partial slice JSON files")
    args = parser.parse_args()
    inputs = json.loads(args.inputs.read_text(encoding="utf-8"))
    parts = [json.loads(path.read_text(encoding="utf-8")) for path in args.parts]
    counts = {int((p.get("slice") or {}).get("count", 1)) for p in parts}
    if len(counts) != 1:
        raise SystemExit(f"partials disagree on slice count: {sorted(counts)}")
    count = counts.pop()
    if args.expect and count != args.expect:
        raise SystemExit(f"partial slice count {count} != expected {args.expect}")
    indices = sorted(int((p.get("slice") or {}).get("index", 1)) for p in parts)
    if indices != list(range(1, count + 1)):
        raise SystemExit(f"missing or duplicate slices: got {indices}, expected 1..{count}")
    for key in ("source_manifest_sha256", "scene", "inputs"):
        values = {p.get(key) for p in parts}
        if len(values) != 1:
            raise SystemExit(f"partials disagree on {key}: {sorted(map(str, values))}")
    merged = merge(parts, inputs, [str(path) for path in args.parts])
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(merged, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "output": str(args.output),
        "slices": count,
        "passed": merged["passed"],
        "exit_code": merged["exit_code"],
        "acceptance": merged["acceptance"],
        "streets": {k: merged["street_checks"][k] for k in (
            "edges", "stations", "rays", "missing_road_collision",
            "road_reference_over_support", "road_without_terrain",
            "buried_road", "floating_road", "road_step", "max_grade",
            "max_road_terrain_gap_m")},
        "junctions": {k: merged["junction_checks"][k] for k in ("junctions", "rays", "missing")},
        "terrain": {k: merged["terrain_checks"][k] for k in ("samples", "missing", "min_y", "max_y")},
        "seams": {k: merged["seam_checks"][k] for k in (
            "samples", "missing", "over_limit", "max_delta_m", "max_deviation_m")},
    }, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
