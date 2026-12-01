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
    if count == 1:
        return [round(width_m, 6)], ["single_bay_frontage"]
    if count == 2:
        half = width_m / 2
        warnings = [] if minimum <= half <= maximum else ["end_bay_out_of_band"]
        return [round(half, 6), round(half, 6)], warnings
    end_total = width_m - (count - 2) * target
    widths = [target] * count
    widths[0] = round(end_total / 2, 6)
    widths[-1] = round(width_m - sum(widths[:-1]), 6)
    warnings = [] if end_total / 2 <= maximum else ["end_bay_out_of_band"]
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


OPENING_STATUSES = ("reviewed", "inferred", "unknown")


def opening_summary(plan, evidence):
    """Classify each bay without turning uncertainty into a reviewed opening."""
    evidence = evidence or []
    if not isinstance(evidence, list):
        raise ValueError("openings must be a list of bay observations.")
    by_bay = {}
    for row in evidence:
        if not isinstance(row, dict):
            raise ValueError("Each opening observation must be an object.")
        bay = row.get("bay")
        status = row.get("status")
        if not isinstance(bay, int) or isinstance(bay, bool) or bay < 0 or bay >= len(plan["bays"]):
            raise ValueError("Opening observation names an unknown bay.")
        if bay in by_bay:
            raise ValueError("A bay can only have one opening observation.")
        if status not in OPENING_STATUSES:
            raise ValueError("Opening status must be reviewed, inferred or unknown.")
        count = row.get("count", 0)
        if not isinstance(count, int) or isinstance(count, bool) or count < 0:
            raise ValueError("Opening count must be a non-negative integer.")
        if status == "unknown" and count != 0:
            raise ValueError("An unknown opening observation cannot assert a count.")
        if status != "unknown" and count == 0:
            raise ValueError("A reviewed or inferred observation needs a positive count.")
        by_bay[bay] = {"bay": bay, "status": status, "count": count}
    reviewed, inferred, unknown = [], [], []
    for bay in plan["bays"]:
        row = by_bay.get(bay["index"])
        if row is None:
            inferred.append({"bay": bay["index"], "status": "inferred",
                             "count": bay["window_count"], "source": "procedural"})
        elif row["status"] == "reviewed":
            reviewed.append({**row, "source": "reviewed"})
        elif row["status"] == "inferred":
            inferred.append({**row, "source": "inferred"})
        else:
            unknown.append({**row, "source": "unknown"})
    if len(reviewed) == len(plan["bays"]):
        status = "reviewed"
    elif reviewed:
        status = "partial"
    elif unknown:
        status = "unknown"
    else:
        status = "inferred"
    return {"status": status, "reviewed": reviewed, "inferred": inferred, "unknown": unknown}


def layout_row(frontages, rules, district):
    """Lay out adjacent frontages with shared party walls and explicit grades.

    Grades are required so a row records its elevation steps instead of
    pretending every building shares one ground level. Opening evidence is
    optional; bays without reviewed evidence stay procedural inferences.
    """
    if not isinstance(frontages, list) or not frontages:
        raise ValueError("A façade row needs at least one frontage.")
    plans, warnings = [], []
    party_walls, grade_steps = [], []
    offset = 0.0
    for index, frontage in enumerate(frontages):
        if not isinstance(frontage, dict):
            raise ValueError("Each frontage must be an object.")
        building_id = frontage.get("building_id")
        width = frontage.get("width_m")
        grade = frontage.get("grade_m")
        if not isinstance(building_id, str) or not building_id:
            raise ValueError("Each frontage needs a non-empty building_id.")
        if not number(width) or width <= 0:
            raise ValueError(f"{building_id}: width_m must be a positive number.")
        if not number(grade):
            raise ValueError(f"{building_id}: grade_m is required for a stepped row.")
        plan = layout(width, rules, building_id, district,
                      shared_left=index > 0, shared_right=index < len(frontages) - 1)
        plan["grade_m"] = round(float(grade), 6)
        plan["entrance_elevation_m"] = round(float(grade), 6)
        plan["openings"] = opening_summary(plan, frontage.get("openings", []))
        if plan["openings"]["unknown"]:
            warnings.append(f"{building_id}: uncertain_openings")
        warnings.extend(f"{building_id}: {warning}" for warning in plan["warnings"])
        if index:
            previous = frontages[index - 1]
            party_walls.append({"left": previous["building_id"], "right": building_id,
                                "offset_m": round(offset, 6)})
            grade_steps.append({"from": previous["building_id"], "to": building_id,
                                "step_m": round(float(grade) - float(previous["grade_m"]), 6)})
        offset += width
        plans.append(plan)
    return {
        "schema_version": 1,
        "district": district,
        "buildings": plans,
        "total_width_m": round(offset, 6),
        "party_walls": party_walls,
        "grade_steps": grade_steps,
        "relief_m": round(max(plan["grade_m"] for plan in plans)
                          - min(plan["grade_m"] for plan in plans), 6),
        "warnings": warnings,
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
    openings = plan.get("openings")
    if openings is not None:
        if not isinstance(openings, dict) or openings.get("status") not in (
                "reviewed", "partial", "inferred", "unknown"):
            problems.append("openings must carry a known status")
        else:
            rows = [row for group in ("reviewed", "inferred", "unknown")
                    for row in openings.get(group, [])]
            if any(not isinstance(row, dict) or not isinstance(row.get("bay"), int)
                   for row in rows):
                problems.append("opening rows must name a bay")
            elif sorted(row["bay"] for row in rows) != list(range(len(bays))):
                problems.append("openings must classify every bay exactly once")
            if any(not isinstance(row, dict) or row.get("status") != "reviewed"
                   or row.get("source") != "reviewed"
                   for row in openings.get("reviewed", [])):
                problems.append("reviewed openings need reviewed evidence")
            if any(not isinstance(row, dict) or row.get("status") != "unknown"
                   or row.get("count") != 0
                   for row in openings.get("unknown", [])):
                problems.append("unknown openings cannot assert a count")
    return problems


def validate_row(row, rules):
    """Re-check a generated row, including party walls and grade steps."""
    problems = []
    buildings = row.get("buildings")
    if not isinstance(buildings, list) or not buildings:
        return ["a row needs at least one building"]
    total = 0.0
    for index, plan in enumerate(buildings):
        if not isinstance(plan, dict):
            problems.append(f"building {index} is not a plan object")
            continue
        total += plan.get("width_m", 0.0)
        if not number(plan.get("grade_m")):
            problems.append(f"building {index} has no finite grade")
        problems.extend(validate_layout(plan, plan.get("width_m", 0.0), rules))
        bays = plan.get("bays")
        if not isinstance(bays, list) or not bays:
            continue
        first, last = bays[0], bays[-1]
        if index > 0 and (not first["party_wall"] or first["side_windows"]):
            problems.append(f"building {index} does not treat its left edge as a party wall")
        if index < len(buildings) - 1 and (not last["party_wall"] or last["side_windows"]):
            problems.append(f"building {index} does not treat its right edge as a party wall")
    if abs(total - row.get("total_width_m", -1.0)) > 1e-6:
        problems.append("row total width does not match the buildings")
    expected_offsets = []
    running = 0.0
    for plan in buildings[:-1]:
        running += plan["width_m"]
        expected_offsets.append(round(running, 6))
    if [wall.get("offset_m") for wall in row.get("party_walls", [])] != expected_offsets:
        problems.append("party-wall offsets do not match the frontages")
    expected_steps = [round(buildings[i]["grade_m"] - buildings[i - 1]["grade_m"], 6)
                      for i in range(1, len(buildings))]
    if [step.get("step_m") for step in row.get("grade_steps", [])] != expected_steps:
        problems.append("grade steps do not match the adjacent grades")
    return problems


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
