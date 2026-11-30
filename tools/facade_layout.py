import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

from atomic_output import write_json

ROOT = Path(__file__).resolve().parents[1]
RULES = ROOT / "data/facades/district_rules.json"
REPORT = ROOT / "reports/facade_layout.json"

RULE_FIELDS = ("rule_version", "target_bay_width_m", "min_bay_width_m", "max_bay_width_m",
               "window_width_m", "window_height_m", "ground_floor_height_m",
               "upper_floor_height_m", "floors", "roof_forms", "supports_chamfer")


def load_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def validate_rules(catalog):
    """Structural audit of a district rule catalog. Returns problem strings."""
    problems = []
    if catalog.get("schema_version") != 1:
        problems.append("schema_version must be 1")
    districts = catalog.get("districts")
    if not isinstance(districts, dict) or not districts:
        return problems + ["districts must be a non-empty object"]
    for name, rules in districts.items():
        if not isinstance(rules, dict):
            problems.append(f"{name}: rules must be an object")
            continue
        for field in RULE_FIELDS:
            if field not in rules:
                problems.append(f"{name}: missing {field}")
        if any(field not in rules for field in RULE_FIELDS):
            continue
        low, target, high = (rules["min_bay_width_m"], rules["target_bay_width_m"],
                             rules["max_bay_width_m"])
        if not all(number(value) for value in (low, target, high)):
            problems.append(f"{name}: bay widths must be numbers")
        elif not 0 < low <= target <= high:
            problems.append(f"{name}: min_bay_width_m <= target_bay_width_m <= max_bay_width_m must hold")
        for field in ("window_width_m", "window_height_m", "ground_floor_height_m", "upper_floor_height_m"):
            if not number(rules[field]) or rules[field] <= 0:
                problems.append(f"{name}: {field} must be positive")
        floors = rules["floors"]
        if not (isinstance(floors, list) and len(floors) == 2
                and all(isinstance(item, int) for item in floors) and 1 <= floors[0] <= floors[1] <= 6):
            problems.append(f"{name}: floors must be [min, max] with 1 <= min <= max <= 6")
        roofs = rules["roof_forms"]
        if not (isinstance(roofs, list) and roofs and all(isinstance(item, str) and item for item in roofs)):
            problems.append(f"{name}: roof_forms must be a non-empty list of names")
        if not isinstance(rules["supports_chamfer"], bool):
            problems.append(f"{name}: supports_chamfer must be a boolean")
    return problems


def seed_for(district, building_id, rule_version):
    """Stable per-building seed: district + building + rule version, never time."""
    material = f"{district}|{building_id}|{rule_version}".encode("utf-8")
    return int.from_bytes(hashlib.sha256(material).digest()[:8], "big")


def fit_bays(width_m, rules):
    """Integer bay widths for a street-facing edge, remainder only in end bays.

    Returns (widths, warnings). Every interior bay is the district target width;
    the two end bays absorb the difference between that grid and the footprint.
    """
    target = float(rules["target_bay_width_m"])
    minimum = float(rules["min_bay_width_m"])
    maximum = float(rules["max_bay_width_m"])
    if not number(width_m) or width_m <= 0:
        raise ValueError("Footprint width must be a positive number of metres.")
    if width_m < minimum:
        return [round(width_m, 6)], ["narrow_frontage"]
    count = max(1, round(width_m / target))
    while count > 1 and width_m - (count - 2) * target > 2 * maximum:
        count += 1
    while count > 2 and (width_m - (count - 2) * target) / 2 < minimum:
        count -= 1
    if count == 1:
        return [round(width_m, 6)], ["single_bay_frontage"]
    if count == 2:
        half = width_m / 2
        warnings = [] if minimum <= half <= maximum else ["end_bay_out_of_band"]
        return [round(half, 6), round(half, 6)], warnings
    end_total = width_m - (count - 2) * target
    widths = [target] * count
    warnings = []
    if end_total / 2 > maximum:
        warnings.append("end_bay_out_of_band")
    widths[0] = round(end_total / 2, 6)
    widths[-1] = round(end_total / 2, 6)
    widths[-1] = round(width_m - sum(widths[:-1]), 6)
    return widths, warnings


def layout(width_m, rules, building_id, district, shared_left=False, shared_right=False,
           corner=False):
    """One deterministic façade plan for an individual building frontage."""
    widths, warnings = fit_bays(width_m, rules)
    seed = seed_for(district, building_id, rules["rule_version"])
    roofs = rules["roof_forms"]
    floors_low, floors_high = rules["floors"]
    span = floors_high - floors_low + 1

    bays = []
    last = len(widths) - 1
    for index, bay_width in enumerate(widths):
        role = "end_left" if index == 0 else "end_right" if index == last else "interior"
        if len(widths) == 1:
            role = "single"
        party_left = shared_left and index == 0
        party_right = shared_right and index == last
        windows = max(1, int(round(bay_width / rules["window_width_m"])))
        bays.append({
            "index": index,
            "role": role,
            "width_m": bay_width,
            "window_count": windows,
            "side_windows": not (party_left or party_right),
            "party_wall": party_left or party_right,
        })

    entrance = 0 if corner else (len(bays) - 1) // 2
    return {
        "schema_version": 1,
        "building_id": building_id,
        "district": district,
        "rule_version": rules["rule_version"],
        "width_m": round(width_m, 6),
        "bay_count": len(widths),
        "bays": bays,
        "floors": floors_low + seed % span,
        "floor_heights_m": {"ground": rules["ground_floor_height_m"],
                            "upper": rules["upper_floor_height_m"]},
        "roof_form": roofs[seed % len(roofs)],
        "cornice_offset_mm": 40 + seed % 260,
        "entrance_bay": entrance,
        "chamfered_entry": bool(corner and rules["supports_chamfer"]),
        "warnings": warnings,
        "provenance": {"source": "procedural", "seed": seed,
                       "inputs": {"width_m": round(width_m, 6), "district": district,
                                  "building_id": building_id,
                                  "rule_version": rules["rule_version"]}},
    }


def validate_layout(plan, width_m, rules):
    """Re-checks a generated plan against the façade rules it claims to follow."""
    problems = []
    bays = plan.get("bays")
    if not isinstance(bays, list) or not bays:
        return ["a plan needs at least one bay"]
    if plan.get("bay_count") != len(bays):
        problems.append("bay_count must match the bay list")
    total = sum(bay["width_m"] for bay in bays)
    if abs(total - width_m) > 1e-6:
        problems.append(f"bay widths sum to {total:.6f} m, not the {width_m:.6f} m frontage")
    warnings = plan.get("warnings", [])
    interior = [bay["width_m"] for bay in bays if bay["role"] == "interior"]
    if any(abs(value - rules["target_bay_width_m"]) > 1e-6 for value in interior):
        problems.append("interior bays must hold the district target width")
    if not warnings:
        for bay in bays:
            if not rules["min_bay_width_m"] - 1e-6 <= bay["width_m"] <= rules["max_bay_width_m"] + 1e-6:
                problems.append(f"bay {bay['index']} is outside the allowed width band")
    if "narrow_frontage" not in warnings and width_m >= rules["min_bay_width_m"]:
        if abs(bays[0]["width_m"] - bays[-1]["width_m"]) > 1e-6 and len(bays) > 2:
            problems.append("end bays must split the remainder evenly when neither is a party wall")
    if plan.get("provenance", {}).get("source") != "procedural":
        problems.append("provenance.source must record procedural generation")
    return problems


def make_report(catalog):
    rules = catalog["districts"]["Church Hill"]
    rows = []
    for width in (4.5, 6.0, 7.8, 9.0, 11.2, 14.5):
        plan = layout(width, rules, f"synthetic_{width}", "Church Hill")
        rows.append({"width_m": width, "bay_count": plan["bay_count"],
                     "widths": [bay["width_m"] for bay in plan["bays"]],
                     "roof_form": plan["roof_form"], "warnings": plan["warnings"]})
    return {"district": "Church Hill", "rule_version": rules["rule_version"], "samples": rows}


def main():
    parser = argparse.ArgumentParser(description="Fit façade bays to a Richmond building frontage.")
    parser.add_argument("--rules", type=Path, default=RULES)
    parser.add_argument("--district", default="Church Hill")
    parser.add_argument("--width", type=float, help="Street-facing width in metres.")
    parser.add_argument("--building-id", default="synthetic_sample")
    parser.add_argument("--shared-left", action="store_true")
    parser.add_argument("--shared-right", action="store_true")
    parser.add_argument("--corner", action="store_true")
    parser.add_argument("--report", type=Path, default=REPORT)
    args = parser.parse_args()

    if not args.rules.is_file():
        print(f"Missing façade rules: {args.rules}", file=sys.stderr)
        return 3
    catalog = load_json(args.rules)
    problems = validate_rules(catalog)
    if problems:
        for problem in problems:
            print("FAIL: " + problem)
        print(f"{len(problems)} façade rule problem(s).", file=sys.stderr)
        return 1
    if args.district not in catalog["districts"]:
        print(f"Unknown district {args.district!r}.", file=sys.stderr)
        return 1
    rules = catalog["districts"][args.district]
    try:
        plan = layout(args.width, rules, args.building_id, args.district,
                      args.shared_left, args.shared_right, args.corner)
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    failures = validate_layout(plan, args.width, rules)
    for failure in failures:
        print("FAIL: " + failure)
    if failures:
        return 1
    write_json(Path(args.report), plan)
    print(json.dumps({key: plan[key] for key in
                      ("district", "bay_count", "width_m", "roof_form", "entrance_bay", "warnings")}))
    print(f"PASS: {plan['bay_count']} bays across {plan['width_m']} m in {args.district}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
