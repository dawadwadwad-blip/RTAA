"""Validate façade reference evidence before the building generator adds detail.

Reads the existing Church Hill building specs, the address/site registry, the
reference imagery inventory, and the optional review ledger. Each building gets
one deterministic decision: custom architectural details are allowed only when
an address-matched, unobscured, in-inventory photograph supports the building.
Buildings with missing or conflicting addresses, or with no reliable photo, must
emit a plain footprint shell and are listed by block in the missing-photo
report. Obscured photos, address conflicts and unsupported façade details are
reported for review. A photo-validated building with an unsupported roofline
keeps its supported façade detail, but its roof falls back to flat until
reviewed. Authored models and reviewed camera edits are preserved.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
from pathlib import Path
import re
import sys

from atomic_output import write_text

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = "rva-facade-reference-validation/1"
MISSING_SCHEMA = "rva-missing-facade-photos/1"

DEFAULT_SPECS = ROOT / "data/church_hill_pilot_v3.json"
DEFAULT_REGISTRY = ROOT / "outputs/church-hill-all/sites.json"
DEFAULT_IMAGERY = ROOT / "outputs/whole-neighborhood-facades/mapillary-matches.json"
DEFAULT_METADATA = ROOT / "outputs/whole-neighborhood-facades/mapillary-cache/metadata.json"
DEFAULT_QUEUE = ROOT / "outputs/church-hill-all/index.csv"
DEFAULT_PROFILES = ROOT / "outputs/whole-neighborhood-facades/profiles.json"
DEFAULT_EDITS = ROOT / "data/church_hill_camera_edits.json"
DEFAULT_OUTPUT = ROOT / "outputs/facade-reference-validation/validation.json"
DEFAULT_MISSING = ROOT / "outputs/facade-reference-validation/missing-photos.json"

THRESHOLDS = {
    "min_quality": 0.4,
    "min_frontality": 0.35,
    "max_distance_m": 75.0,
    "min_estimated_pixels_per_m": 4.0,
    "min_clear_samples": 2,
    "max_incidence_deg": 70.0,
}

FLAG_ORDER = (
    "address_mismatch",
    "missing_address",
    "photo_obscured",
    "missing_reference_photo",
    "unsupported_roofline",
    "unsupported_facade_detail",
)

FACADE_DETAIL_FIELDS = (
    "arch_class",
    "porch_type",
    "window_style",
    "cornice_style",
    "bay_count",
    "wall_color",
    "trim_color",
    "door_color",
)

ABBREVIATIONS = {
    "n": "north",
    "s": "south",
    "e": "east",
    "w": "west",
    "st": "street",
    "ave": "avenue",
    "av": "avenue",
    "blvd": "boulevard",
    "rd": "road",
    "dr": "drive",
    "ln": "lane",
    "ct": "court",
    "pl": "place",
    "ter": "terrace",
    "terr": "terrace",
    "hwy": "highway",
    "pkwy": "parkway",
    "cir": "circle",
    "sq": "square",
    "trl": "trail",
}

STREET_SUFFIXES = {
    "street",
    "avenue",
    "boulevard",
    "road",
    "drive",
    "lane",
    "court",
    "place",
    "terrace",
    "highway",
    "parkway",
    "circle",
    "square",
    "trail",
}

OBSCURED_WORDS = ("obscur", "occlu", "ambiguous", "blocked")


def read_json(path: Path):
    return json.loads(Path(path).read_text(encoding="utf-8-sig"))


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with Path(path).open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def normalize_address(text) -> str:
    tokens = re.sub(r"[^a-z0-9]+", " ", str(text or "").lower()).split()
    return " ".join(ABBREVIATIONS.get(token, token) for token in tokens)


def parse_address(text):
    tokens = normalize_address(text).split()
    if not tokens:
        return None, ""
    number = tokens[0] if tokens[0].isdigit() else None
    street = tokens[1:] if number else tokens
    return number, " ".join(street)


def street_core(street: str) -> list[str]:
    tokens = street.split()
    while tokens and tokens[-1] in STREET_SUFFIXES:
        tokens.pop()
    return tokens


def addresses_match(left, right) -> bool:
    lnum, lstreet = parse_address(left)
    rnum, rstreet = parse_address(right)
    if not lnum or not rnum or lnum != rnum:
        return False
    lcore, rcore = street_core(lstreet), street_core(rstreet)
    if not lcore or not rcore:
        return False
    shorter, longer = (lcore, rcore) if len(lcore) <= len(rcore) else (rcore, lcore)
    return longer[: len(shorter)] == shorter


def has_address_number(text) -> bool:
    return parse_address(text)[0] is not None


def address_conflict(label, registry_address) -> bool:
    if not (has_address_number(label) and has_address_number(registry_address)):
        return False
    return not addresses_match(label, registry_address)


def building_key(spec) -> str:
    return str(spec.get("id") or f"osm/way/{spec.get('osm_id')}")


def find_registry_site(spec, site_by_id, site_by_pilot):
    for prefix in ("osm/way/", "osm/relation/"):
        site = site_by_id.get(prefix + str(spec.get("osm_id")))
        if site:
            return site
    return site_by_pilot.get(str(spec.get("id")))


def load_metadata_ids(path):
    if not path or not Path(path).is_file():
        return None
    document = read_json(path)
    panos = document.get("panos", document if isinstance(document, list) else [])
    ids = set()
    for pano in panos:
        if isinstance(pano, dict) and pano.get("id") is not None:
            ids.add(str(pano["id"]))
    return ids


def load_queue(path):
    mapping = {}
    if not path or not Path(path).is_file():
        return mapping
    with Path(path).open(encoding="utf-8-sig", newline="") as handle:
        for row in csv.DictReader(handle):
            key = row.get("id") or row.get("osm")
            if key:
                mapping[key] = row
    return mapping


def load_profiles(path):
    if not path or not Path(path).is_file():
        return {}
    rows = read_json(path)
    grouped = {}
    for row in rows if isinstance(rows, list) else []:
        grouped.setdefault(str(row.get("building_id", "")), []).append(row)
    return grouped


def profile_block(rows):
    if not rows:
        return None
    primary = next((row for row in rows if row.get("primary_frontage")), rows[0])
    return primary.get("block") or None


def fallback_block(spec, canonical_address):
    street = (spec.get("front_road_name") or spec.get("addr_street_norm")
              or parse_address(canonical_address)[1] or "unassigned")
    street = street.strip() or "unassigned"
    try:
        cx = int(float(spec.get("world_cx", 0)) // 64)
        cz = int(float(spec.get("world_cz", 0)) // 64)
    except (TypeError, ValueError):
        cx = cz = 0
    return f"{street} / chunk {cx},{cz}"


def requested_facade_details(spec):
    details = {}
    for field in FACADE_DETAIL_FIELDS:
        value = spec.get(field)
        if value in (None, ""):
            continue
        if field == "porch_type" and str(value).lower() == "none":
            continue
        if field == "bay_count":
            try:
                if int(value) <= 2:
                    continue
            except (TypeError, ValueError):
                pass
        details[field] = value
    return details


def requested_roof_details(spec):
    shape = str(spec.get("roof_shape") or "").strip().lower()
    style = str(spec.get("roof_style") or "").strip().lower()
    custom = shape not in ("", "flat")
    return custom, shape, style


def collect_support(records):
    supported_features = set()
    supported_roofs = set()
    has_explicit_features = False
    has_explicit_roofs = False
    roof_evidence = False
    for record in records:
        if not isinstance(record, dict):
            continue
        if isinstance(record.get("supported_features"), list):
            has_explicit_features = True
            supported_features.update(str(value).lower() for value in record["supported_features"])
        if isinstance(record.get("supported_roof_shapes"), list):
            has_explicit_roofs = True
            supported_roofs.update(str(value).lower() for value in record["supported_roof_shapes"])
        if record.get("roof_evidence"):
            roof_evidence = True
    return {
        "has_explicit_features": has_explicit_features,
        "supported_features": supported_features,
        "has_explicit_roofs": has_explicit_roofs,
        "supported_roof_shapes": supported_roofs,
        "roof_evidence": roof_evidence,
    }


def threshold_value(imagery_doc, name):
    thresholds = imagery_doc.get("thresholds", {}) if isinstance(imagery_doc, dict) else {}
    value = thresholds.get(name) if isinstance(thresholds, dict) else None
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return float(value)
    return float(THRESHOLDS[name])


def evaluate_site_view(view, site_address, thresholds):
    issues = []
    photo_id = view.get("pano_id") or view.get("filename") or ""
    obscured = False
    clear_samples = view.get("clear_samples")
    if isinstance(clear_samples, (int, float)) and clear_samples < thresholds["min_clear_samples"]:
        obscured = True
        issues.append("photo_obscured")
    distance = view.get("distance_m")
    if isinstance(distance, (int, float)) and distance > thresholds["max_distance_m"]:
        issues.append("too_far")
    incidence = view.get("incidence_deg")
    if isinstance(incidence, (int, float)) and incidence > thresholds["max_incidence_deg"]:
        issues.append("high_incidence")
    return {
        "source": "site_view",
        "photo_id": str(photo_id),
        "filename": view.get("filename"),
        "address": site_address,
        "address_matched": has_address_number(site_address),
        "obscured": obscured,
        "issues": issues,
        "clear_samples": clear_samples,
        "distance_m": distance,
        "incidence_deg": incidence,
        "in_inventory": None,
    }


def evaluate_mapillary_candidate(match, best, canonical_address, metadata_ids, thresholds):
    issues = []
    address = match.get("address") or ""
    address_matched = addresses_match(canonical_address, address)
    if address and not address_matched:
        issues.append("address_mismatch")
    photo_id = str(best.get("image_id") or "")
    in_inventory = None if metadata_ids is None else photo_id in metadata_ids
    if in_inventory is False:
        issues.append("photo_not_in_inventory")
    status = str(match.get("match_status") or "").lower()
    obscured = any(word in status for word in OBSCURED_WORDS)
    if obscured:
        issues.append("photo_obscured")
    quality = best.get("quality_score")
    if isinstance(quality, (int, float)) and quality < thresholds["min_quality"]:
        issues.append("low_quality")
    frontality = best.get("frontality")
    if isinstance(frontality, (int, float)) and frontality < thresholds["min_frontality"]:
        issues.append("low_frontality")
    distance = best.get("distance_m")
    if isinstance(distance, (int, float)) and distance > thresholds["max_distance_m"]:
        issues.append("too_far")
    ppm = best.get("estimated_pixels_per_m")
    if isinstance(ppm, (int, float)) and ppm < thresholds["min_estimated_pixels_per_m"]:
        issues.append("low_resolution")
    if not address_matched and not address:
        issues.append("missing_address")
    return {
        "source": "mapillary_match",
        "photo_id": photo_id,
        "filename": None,
        "address": address,
        "address_matched": address_matched,
        "obscured": obscured,
        "issues": issues,
        "quality_score": quality,
        "frontality": frontality,
        "distance_m": distance,
        "estimated_pixels_per_m": ppm,
        "in_inventory": in_inventory,
        "match_status": match.get("match_status"),
        "wall_id": match.get("wall_id"),
    }


def validate(specs_doc, registry_doc, imagery_doc, *, metadata_ids=None, queue=None,
             profiles=None, authored_edits=None, thresholds=None):
    """Return (validation_document, missing_photos_document). Pure and deterministic."""
    thresholds = dict(THRESHOLDS) | (thresholds or {})
    buildings = specs_doc.get("buildings") if isinstance(specs_doc, dict) else specs_doc
    if not isinstance(buildings, list) or not buildings:
        raise ValueError("Building specs must contain a non-empty buildings list")
    sites = registry_doc.get("sites") if isinstance(registry_doc, dict) else registry_doc
    if not isinstance(sites, list):
        raise ValueError("Address registry must be a list of site records")
    matches = imagery_doc.get("matches", []) if isinstance(imagery_doc, dict) else []
    if not isinstance(matches, list):
        raise ValueError("Reference imagery inventory must contain a matches list")

    site_by_id = {str(site.get("id")): site for site in sites if site.get("id")}
    site_by_pilot = {str(site.get("pilot")): site for site in sites if site.get("pilot")}
    matches_by_building = {}
    for match in matches:
        matches_by_building.setdefault(str(match.get("building_id", "")), []).append(match)
    queue = queue or {}
    profiles = profiles or {}
    authored_ids = set(authored_edits.keys()) if isinstance(authored_edits, dict) else set()

    decisions = {}
    report_rows = []
    missing_by_block = {}
    review_queue = []
    flag_counts = {}

    for spec in sorted(buildings, key=building_key):
        if not isinstance(spec, dict):
            raise ValueError("Building spec entries must be objects")
        bid = building_key(spec)
        osm_id = spec.get("osm_id")
        site = find_registry_site(spec, site_by_id, site_by_pilot)
        registry_address = str((site or {}).get("address") or "").strip()
        label = str(spec.get("label") or "").strip()
        if registry_address:
            canonical_address = registry_address
        elif has_address_number(label):
            canonical_address = label
        else:
            canonical_address = ""
        authored = bool(
            bid in authored_ids
            or spec.get("authored") is True
            or spec.get("authored_preserved") is True
            or spec.get("protected") is True
        )

        flags = []
        detail_notes = []
        if address_conflict(label, registry_address):
            flags.append("address_mismatch")
            detail_notes.append(f"label {label!r} conflicts with registry address {registry_address!r}")
        if not authored and not has_address_number(canonical_address):
            flags.append("missing_address")

        # Queue status and profile flags from the existing review ledger.
        queue_row = queue.get(str((site or {}).get("id"))) if site else None
        if queue_row is None:
            queue_for_osm = queue.get(f"osm/way/{osm_id}") or queue.get(f"osm/relation/{osm_id}")
            queue_row = queue_for_osm
        queue_obscured = bool(
            queue_row and "obscur" in str(queue_row.get("status") or "").lower()
        )
        profile_rows = profiles.get(f"osm/way/{osm_id}", []) + profiles.get(f"osm/relation/{osm_id}", [])
        profile_flags = sorted({
            str(flag) for row in profile_rows for flag in row.get("flags", [])
            if any(word in str(flag).lower() for word in ("occlusion", "obscur", "ambiguous"))
        })
        profile_obscured = bool(profile_flags)

        candidates = []
        if site:
            for view in site.get("views", []) or []:
                candidates.append(evaluate_site_view(view, registry_address, thresholds))
        for match in matches_by_building.get(
            f"osm/way/{osm_id}", matches_by_building.get(f"osm/relation/{osm_id}", [])
        ):
            best = match.get("best") if isinstance(match, dict) else None
            if isinstance(best, dict):
                candidates.append(evaluate_mapillary_candidate(
                    match, best, canonical_address, metadata_ids, thresholds,
                ))

        if queue_obscured or profile_obscured:
            for candidate in candidates:
                candidate["obscured"] = True
                if "photo_obscured" not in candidate["issues"]:
                    candidate["issues"].append("photo_obscured")
        if any("address_mismatch" in candidate["issues"] for candidate in candidates):
            if "address_mismatch" not in flags:
                flags.append("address_mismatch")

        blocked_by_address = "address_mismatch" in flags or (
            not authored and "missing_address" in flags
        )
        reliable_views = [
            candidate for candidate in candidates
            if candidate["address_matched"]
            and not candidate["issues"]
            and not candidate["obscured"]
            and not blocked_by_address
        ]
        if authored:
            detail_mode = "authored_preserved"
            custom_details_allowed = True
        elif reliable_views:
            detail_mode = "reference_validated"
            custom_details_allowed = True
        else:
            detail_mode = "plain_shell"
            custom_details_allowed = False

        if not authored and "photo_obscured" not in flags:
            if queue_obscured or any("photo_obscured" in candidate["issues"] for candidate in candidates):
                flags.append("photo_obscured")

        support = collect_support(
            [site or {}] + matches_by_building.get(
                f"osm/way/{osm_id}", matches_by_building.get(f"osm/relation/{osm_id}", [])
            )
        )

        facade_details = requested_facade_details(spec)
        custom_roof, roof_shape, roof_style = requested_roof_details(spec)
        unsupported_details = []
        roof_shape_override = None
        # Unsupported-detail review applies to buildings that would actually
        # emit custom detail. Plain-shell buildings suppress those fields and
        # are listed in the missing-photo report instead.
        if custom_details_allowed and not authored:
            roof_supported = not custom_roof or (
                (support["has_explicit_roofs"] and roof_shape in support["supported_roof_shapes"])
                or (support["roof_evidence"] and not support["has_explicit_roofs"])
            )
            if not roof_supported:
                flags.append("unsupported_roofline")
                unsupported_details.append({
                    "kind": "roofline",
                    "fields": {"roof_shape": spec.get("roof_shape"), "roof_style": spec.get("roof_style")},
                    "reason": "no explicit roofline evidence in the reference record",
                })
                # Keep the photo-supported façade; do not emit an unsupported roof.
                roof_shape_override = "flat"
            if facade_details and support["has_explicit_features"]:
                supported = support["supported_features"]
                missing = []
                for field, value in sorted(facade_details.items()):
                    token = str(value).lower()
                    if token not in supported and f"{field}:{token}" not in supported:
                        missing.append(field)
                if missing:
                    flags.append("unsupported_facade_detail")
                    unsupported_details.append({
                        "kind": "facade",
                        "fields": {field: facade_details[field] for field in missing},
                        "reason": "requested detail is not listed in supported_features",
                    })
        if not custom_details_allowed:
            flags.append("missing_reference_photo")

        suppressed = []
        if detail_mode == "plain_shell":
            suppressed = (["roof_shape", "roof_style"] if custom_roof else []) + sorted(facade_details)
        elif roof_shape_override:
            suppressed = ["roof_shape", "roof_style"]

        flags = [flag for flag in FLAG_ORDER if flag in set(flags)]
        for flag in flags:
            flag_counts[flag] = flag_counts.get(flag, 0) + 1

        block = (
            (site or {}).get("block")
            or profile_block(profile_rows)
            or fallback_block(spec, canonical_address)
        )

        row = {
            "building_id": bid,
            "osm_id": osm_id,
            "label": label,
            "address": canonical_address,
            "block": block,
            "detail_mode": detail_mode,
            "custom_details_allowed": custom_details_allowed,
            "authored_preserved": authored,
            "reliable_photo_ids": sorted({view["photo_id"] for view in reliable_views if view["photo_id"]}),
            "candidate_views": candidates,
            "review_flags": flags,
            "review_notes": detail_notes,
            "unsupported_details": unsupported_details,
            "suppressed_details": suppressed,
            "roof_shape_override": roof_shape_override,
        }
        report_rows.append(row)
        decisions[bid] = {
            "detail_mode": detail_mode,
            "custom_details_allowed": custom_details_allowed,
            "authored_preserved": authored,
            "roof_shape_override": roof_shape_override,
        }
        if flags:
            review_queue.append({
                "building_id": bid,
                "address": canonical_address,
                "block": block,
                "flags": flags,
                "notes": detail_notes,
            })
        if detail_mode == "plain_shell":
            reasons = [reason for reason in (
                "address_mismatch", "missing_address", "photo_obscured",
            ) if reason in flags]
            if not candidates:
                reasons.append("no_registered_photo")
            elif not any(not view["issues"] for view in candidates):
                reasons.append("no_usable_photo")
            if not reasons:
                reasons.append("no_reliable_address_matched_photo")
            missing_by_block.setdefault(block, []).append({
                "building_id": bid,
                "osm_id": osm_id,
                "address": canonical_address,
                "reasons": reasons,
            })

    for block in missing_by_block:
        missing_by_block[block].sort(key=lambda item: (item["address"], item["building_id"]))

    summary = {
        "buildings": len(report_rows),
        "reference_validated": sum(row["detail_mode"] == "reference_validated" for row in report_rows),
        "plain_shell": sum(row["detail_mode"] == "plain_shell" for row in report_rows),
        "authored_preserved": sum(row["detail_mode"] == "authored_preserved" for row in report_rows),
        "review_buildings": len(review_queue),
        "review_required": bool(review_queue),
        "missing_photo_buildings": sum(len(rows) for rows in missing_by_block.values()),
        "blocks_with_missing_photos": len(missing_by_block),
        "flag_counts": {flag: flag_counts[flag] for flag in FLAG_ORDER if flag in flag_counts},
    }
    validation = {
        "schema": SCHEMA,
        "summary": summary,
        "decisions": {key: decisions[key] for key in sorted(decisions)},
        "buildings": report_rows,
        "review_queue": sorted(review_queue, key=lambda item: item["building_id"]),
        "missing_photos_by_block": {block: missing_by_block[block] for block in sorted(missing_by_block)},
    }
    missing = {
        "schema": MISSING_SCHEMA,
        "grouped_by": "block",
        "total_buildings": summary["missing_photo_buildings"],
        "blocks": {block: missing_by_block[block] for block in sorted(missing_by_block)},
    }
    return validation, missing


def missing_markdown(missing_doc):
    lines = [
        "# Missing façade reference photos by block",
        "",
        f"Buildings without reliable address-matched imagery: {missing_doc['total_buildings']}",
        "",
    ]
    for block, rows in missing_doc["blocks"].items():
        lines.append(f"## {block}")
        lines.append("")
        for row in rows:
            address = row["address"] or "(no address)"
            reasons = ", ".join(row["reasons"])
            lines.append(f"- {row['building_id']} — {address} — {reasons}")
        lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def input_record(path):
    path = Path(path)
    if not path.is_file():
        return None
    try:
        name = path.relative_to(ROOT).as_posix()
    except ValueError:
        name = path.name
    return {"path": name, "sha256": sha256_file(path)}


def run(paths, output=None, missing_output=None):
    output = Path(output or DEFAULT_OUTPUT)
    missing_output = Path(missing_output or DEFAULT_MISSING)
    specs = read_json(paths["specs"])
    registry = read_json(paths["registry"])
    imagery = read_json(paths["imagery"])
    metadata_ids = load_metadata_ids(paths.get("metadata"))
    queue = load_queue(paths.get("queue"))
    profiles = load_profiles(paths.get("profiles"))
    edits_path = paths.get("authored_edits")
    authored_edits = read_json(edits_path) if edits_path and Path(edits_path).is_file() else {}
    thresholds = dict(THRESHOLDS)
    for name in ("min_quality", "min_frontality", "max_distance_m", "min_estimated_pixels_per_m"):
        thresholds[name] = threshold_value(imagery, name)
    validation, missing = validate(
        specs, registry, imagery,
        metadata_ids=metadata_ids,
        queue=queue,
        profiles=profiles,
        authored_edits=authored_edits,
        thresholds=thresholds,
    )
    validation["inputs"] = {
        name: input_record(paths[name])
        for name in ("specs", "registry", "imagery", "metadata", "queue", "profiles", "authored_edits")
        if paths.get(name)
    }
    write_text(output, json.dumps(validation, indent=2, sort_keys=True) + "\n")
    write_text(missing_output, json.dumps(missing, indent=2, sort_keys=True) + "\n")
    markdown_path = missing_output.with_suffix(".md")
    write_text(markdown_path, missing_markdown(missing))
    return validation, missing, output, missing_output, markdown_path


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--specs", type=Path, default=DEFAULT_SPECS)
    parser.add_argument("--registry", type=Path, default=DEFAULT_REGISTRY)
    parser.add_argument("--imagery", type=Path, default=DEFAULT_IMAGERY)
    parser.add_argument("--metadata", type=Path, default=DEFAULT_METADATA)
    parser.add_argument("--queue", type=Path, default=DEFAULT_QUEUE)
    parser.add_argument("--profiles", type=Path, default=DEFAULT_PROFILES)
    parser.add_argument("--authored-edits", type=Path, default=DEFAULT_EDITS)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--missing-photos", type=Path, default=DEFAULT_MISSING)
    return parser.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    paths = {
        "specs": args.specs,
        "registry": args.registry,
        "imagery": args.imagery,
        "metadata": args.metadata,
        "queue": args.queue,
        "profiles": args.profiles,
        "authored_edits": args.authored_edits,
    }
    missing_files = [
        name for name in ("specs", "registry", "imagery")
        if not Path(paths[name]).is_file()
    ]
    if missing_files:
        print("Missing required reference inputs: " + ", ".join(missing_files), file=sys.stderr)
        return 1
    try:
        validation, missing, output, missing_json, missing_md = run(
            paths, args.output, args.missing_photos,
        )
    except (OSError, ValueError, KeyError, TypeError, json.JSONDecodeError) as error:
        print(f"Facade reference validation failed: {error}", file=sys.stderr)
        return 1
    summary = validation["summary"]
    print(json.dumps({
        "report": str(output),
        "missing_photos": str(missing_json),
        "missing_photos_markdown": str(missing_md),
        "summary": summary,
    }, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
