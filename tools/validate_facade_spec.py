"""Validate RVA FacadeSpec files and check that updates preserve locked facts."""

import argparse
import json
import math
from pathlib import Path
import re
import sys

SCHEMA = Path(__file__).resolve().parents[1] / "schema/facade.schema.json"
# Only the vocabulary used by this contract is supported by the offline checker.
KEYWORDS = {
    "$schema", "$id", "$defs", "title", "description", "$ref", "anyOf", "type",
    "const", "enum", "minLength", "pattern", "minimum", "maximum", "exclusiveMinimum",
    "required", "properties", "additionalProperties", "propertyNames", "minProperties",
    "items", "minItems", "uniqueItems",
}
FACT_FIELDS = ("frame", "ground", "roof", "finish", "foundation")
FACT_MAPS = ("openings", "porches", "stairs", "cornices", "bays")
TOLERANCE_M = 0.01


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate JSON property {key!r}")
        result[key] = value
    return result


def read_json(path):
    def reject_constant(value):
        raise ValueError(f"Invalid JSON constant {value}")
    return json.loads(path.read_text(encoding="utf-8-sig"),
                      object_pairs_hook=unique_object, parse_constant=reject_constant)


def finite(value):
    try:
        return math.isfinite(value)
    except OverflowError:
        return False


def matches_type(value, type_name):
    if type_name == "number":
        return type(value) in (int, float) and finite(value)
    return type(value) is {
        "null": type(None), "string": str, "object": dict, "array": list, "integer": int,
    }[type_name]


def structural_errors(value, rule, root, at=""):
    """Apply the draft's JSON Schema keywords. Fail if the draft adds an unsupported rule."""
    unsupported = set(rule) - KEYWORDS
    if unsupported:
        raise ValueError(f"Unsupported schema keywords at {at or '/'}: {sorted(unsupported)}")
    if "$ref" in rule:
        name = rule["$ref"].removeprefix("#/$defs/")
        yield from structural_errors(value, root["$defs"][name], root, at)
        return
    if "anyOf" in rule:
        alternatives = [list(structural_errors(value, sub, root, at)) for sub in rule["anyOf"]]
        if all(alternatives):
            yield from min(alternatives, key=lambda errors: (
                errors[0].endswith("expected null"), len(errors)))
        return
    kinds = rule.get("type")
    if isinstance(kinds, str):
        kinds = [kinds]
    if kinds and not any(matches_type(value, kind) for kind in kinds):
        yield f"{at or '/'}: expected {' or '.join(kinds)}"
        return

    def error(message):
        return f"{at or '/'}: {message}"

    if "const" in rule and value != rule["const"]:
        yield error(f"expected {rule['const']!r}")
    if "enum" in rule and value not in rule["enum"]:
        yield error(f"expected one of {rule['enum']}")
    if isinstance(value, str):
        if len(value) < rule.get("minLength", 0) or (
                "pattern" in rule and re.search(rule["pattern"], value) is None):
            yield error("string does not match required length or format")
    elif type(value) in (int, float):
        if not finite(value):
            yield error("expected a finite number")
        for keyword, valid in (
            ("minimum", lambda bound: value >= bound),
            ("maximum", lambda bound: value <= bound),
            ("exclusiveMinimum", lambda bound: value > bound),
        ):
            if keyword in rule and not valid(rule[keyword]):
                yield error(f"{keyword} is {rule[keyword]}")
    elif isinstance(value, list):
        if len(value) < rule.get("minItems", 0):
            yield error(f"needs at least {rule['minItems']} entries")
        if rule.get("uniqueItems") and any(item in value[:i] for i, item in enumerate(value)):
            yield error("entries must be unique")
        if "items" in rule:
            for index, item in enumerate(value):
                yield from structural_errors(item, rule["items"], root, f"{at}/{index}")
    elif isinstance(value, dict):
        for missing in sorted(set(rule.get("required", [])) - value.keys()):
            yield error(f"missing {missing!r}")
        if len(value) < rule.get("minProperties", 0):
            yield error(f"needs at least {rule['minProperties']} entries")
        for key, item in value.items():
            child = f"{at}/{key}"
            if "propertyNames" in rule:
                yield from structural_errors(key, rule["propertyNames"], root, child)
            sub = rule.get("properties", {}).get(key, rule.get("additionalProperties", {}))
            if sub is False:
                yield f"{child}: unexpected property"
            elif isinstance(sub, dict):
                yield from structural_errors(item, sub, root, child)


def fact_nodes(spec):
    facts = {f"/{name}": spec[name] for name in FACT_FIELDS}
    for name in FACT_MAPS:
        facts.update((f"/{name}/{key}", fact) for key, fact in spec[name].items())
    return facts


def semantic_errors(spec, prior=None):
    facts = fact_nodes(spec)
    for lock in spec["locked_fields"]:
        if lock not in facts:
            yield f"/locked_fields: {lock!r} must point to an entire fact"
    if prior is not None:
        old_facts = fact_nodes(prior)
        for lock in prior["locked_fields"]:
            if lock not in spec["locked_fields"] or facts.get(lock) != old_facts[lock]:
                yield f"{lock}: locked fact or lock changed relative to the prior spec"

    for at, fact in facts.items():
        if fact["value"] is None:
            if fact["source"] != "unknown" or fact["conf"] != 0:
                yield f"{at}: null values require unknown provenance and zero confidence"
        elif fact["source"] == "unknown" or not fact["evidence"]:
            yield f"{at}: populated values need a provenance kind and evidence"
        for record in fact["evidence"]:
            if record["source_id"] not in spec["sources"]:
                yield f"{at}: unknown evidence source {record['source_id']!r}"
    for name, source in spec["sources"].items():
        for license_id in source["license_refs"]:
            if license_id not in spec["licenses"]:
                yield f"/sources/{name}: unknown rights record {license_id!r}"

    frame = spec["frame"]["value"]
    if frame is None:
        yield "/frame: this draft requires a registered facade frame"
        return
    right = (frame["right_x"], frame["right_z"])
    outward = (frame["outward_x"], frame["outward_z"])
    if (not math.isclose(math.hypot(*right), 1, abs_tol=1e-4)
            or not math.isclose(math.hypot(*outward), 1, abs_tol=1e-4)
            or not all(math.isclose(component, expected, abs_tol=1e-4)
                       for component, expected in zip(right, (outward[1], -outward[0])))):
        yield "/frame: use unit outward and street-facing right vectors with right = (outward_z, -outward_x)"
    width = frame["span_m"]
    foundation = spec["foundation"]["value"]
    if foundation:
        breaks = foundation["step_breaks_u_m"]
        if (breaks != sorted(breaks) or any(not 0 < mark < width for mark in breaks)
                or (foundation["mode"] == "follow_grade") != (not breaks)):
            yield "/foundation: use increasing interior step positions only for stepped bases"
    roof = spec["roof"]["value"]
    for name, samples in (("ground", spec["ground"]["value"]), ("roof", roof["upper_edge"] if roof else None)):
        if samples is None:
            continue
        u = [sample["u_m"] for sample in samples]
        if (u[0] != 0 or not math.isclose(u[-1], width, abs_tol=0.0001)
                or any(right <= left for left, right in zip(u, u[1:]))):
            yield f"/{name}: profile samples must increase from zero to the full facade span"
    for name in FACT_MAPS:
        for key, fact in spec[name].items():
            item = fact["value"]
            if item is None:
                continue
            at = f"/{name}/{key}"
            left = item["center_u_m"] - item["width_m"] / 2 if name == "stairs" else item["left_u_m"]
            if left < -TOLERANCE_M or left + item["width_m"] > width + TOLERANCE_M:
                yield f"{at}: component extends beyond the facade span"
            if name == "bays" and item["top_z_m"] <= item["bottom_z_m"]:
                yield f"{at}: bay top must be above the bottom"
            if name != "stairs":
                continue
            porch = spec["porches"].get(item["porch_id"], {}).get("value")
            door = spec["openings"].get(item["door_id"], {}).get("value")
            if porch is None or door is None or door["kind"] != "door":
                yield f"{at}: reference a known porch and door"
            if porch is not None:
                if not math.isclose(item["upper_z_m"], porch["deck_z_m"], abs_tol=TOLERANCE_M):
                    yield f"{at}: upper landing must meet the porch deck"
                if not math.isclose(item["porch_edge_outward_m"], porch["depth_m"], abs_tol=TOLERANCE_M):
                    yield f"{at}: stair starts at the porch's front edge"
            if item["lower_z_m"] >= item["upper_z_m"]:
                yield f"{at}: upper landing must be above the measured stair toe"


def validate(spec, schema, prior=None):
    errors = list(structural_errors(spec, schema, schema))
    return errors or list(semantic_errors(spec, prior))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("spec", type=Path, nargs="+")
    parser.add_argument("--against", type=Path, help="Validate one proposed edit against this prior spec")
    args = parser.parse_args()
    if args.against and len(args.spec) != 1:
        parser.error("--against requires exactly one candidate spec")
    schema = read_json(SCHEMA)
    prior = None
    if args.against:
        try:
            prior = read_json(args.against)
            errors = validate(prior, schema)
        except (OSError, ValueError) as exc:
            errors = [str(exc)]
        if errors:
            parser.error("Invalid prior spec: " + "; ".join(errors))
    results = []
    for path in args.spec:
        try:
            spec = read_json(path)
            errors = validate(spec, schema, prior)
            if prior and not errors and any(spec[key] != prior[key] for key in ("facade_id", "building_id")):
                errors.append("/: changed facade identity relative to the prior spec")
        except (OSError, ValueError) as exc:
            errors = [str(exc)]
        results.append({"path": str(path), "valid": not errors, "errors": errors})
    print(json.dumps({"specs": results}, indent=2))
    return int(any(not result["valid"] for result in results))


if __name__ == "__main__":
    sys.exit(main())
