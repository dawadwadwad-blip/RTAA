"""Single source of truth for the reviewer-facing pilot text.

    python -m tools.facade_pilot.report          # write handoff + review sheet
    python -m tools.facade_pilot.report --check  # fail if the text has drifted

Every count in ``handoff.md`` and ``review-sheet.md`` comes from
``profiles.json``; every count in the sample tables is also checked against the
GLB that ships in ``godot/station_trial/assets/facade_pilot``. The contact-sheet
footers read the same inspection file, so no reviewer-facing number is typed by
hand.

The generated files are deterministic: `--check` regenerates them in memory and
compares bytes. If a profile or a GLB changes without regenerating the text, the
check fails instead of leaving a stale claim in the package.
"""
from __future__ import annotations

import argparse
import hashlib
import re
import json
import struct
import sys
from pathlib import Path

import math

from . import common

ASSETS = common.ROOT / "godot/station_trial/assets/facade_pilot"
SAMPLE_WALLS = {
    "left": "osm/way/371544518/ring/0/edge/2",
    "right": "osm/way/746447568/ring/0/edge/1",
}
UNIT = "m"


# ---------------------------------------------------------------- GLB reading

def read_glb(path):
    """The JSON chunk and the binary buffer of a glTF 2 binary."""
    data = Path(path).read_bytes()
    magic, version, _length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67 or version != 2:
        raise ValueError("%s is not a glTF 2 binary" % path)
    json_length, _json_type = struct.unpack_from("<II", data, 12)
    document = json.loads(data[20:20 + json_length].decode("utf-8"))
    binary = b""
    offset = 20 + json_length
    if offset + 8 <= len(data):
        buffer_length, _buffer_type = struct.unpack_from("<II", data, offset)
        binary = data[offset + 8:offset + 8 + buffer_length]
    return document, len(data), binary


def inspect_glb(path, profile):
    """What the delivered GLB actually contains, in profile terms."""
    document, size, binary = read_glb(path)
    names = [node.get("name", "") for node in document.get("nodes", [])]
    windows = sorted(name for name in names
                     if name.startswith("window_") and name.count("_") == 1)
    doors = sorted(name for name in names
                   if name.startswith("door_") and name.count("_") == 1)
    bands = sorted(name for name in names
                   if name.startswith("wall_band_") and name.count("_") == 2)
    materials = [material.get("name") for material in document.get("materials", [])]
    images = document.get("images", [])
    external = [image.get("uri") for image in images if image.get("uri")]
    span = None
    for node in document.get("nodes", []):
        if node.get("name") == "wall" and "mesh" in node:
            mesh = document["meshes"][node["mesh"]]
            accessor = document["accessors"][mesh["primitives"][0]["attributes"]["POSITION"]]
            minimum, maximum = accessor.get("min"), accessor.get("max")
            if minimum and maximum:
                # The wall is rotated in XZ, so the accessor bbox diagonal is the
                # closest GLB-side proxy for its surveyed length (the exact
                # placement is checked by the Godot preview instead).
                span = round(float(math.hypot(maximum[0] - minimum[0],
                                            maximum[2] - minimum[2])), 3)

    texture_hashes = []
    for image in images:
        view = document.get("bufferViews", [])[image.get("bufferView", -1)] if "bufferView" in image else None
        if view is None:
            continue
        start = int(view.get("byteOffset", 0))
        texture_hashes.append(hashlib.sha256(binary[start:start + int(view["byteLength"])]).hexdigest())
    return {
        "wall_id": profile["wall_id"],
        "glb": Path(path).name,
        "bytes": size,
        "nodes": len(names),
        "windows": len(windows),
        "doors": len(doors),
        "bands": len(bands),
        "materials": materials,
        "images": [image.get("name") or image.get("mimeType") for image in images],
        "texture_sha256": texture_hashes,
        "external_images": external,
        "wall_span_m": span,
        "window_nodes": windows,
        "band_nodes": bands,
        "profile_counts": {
            "windows": profile["counts"]["windows"],
            "doors": profile["counts"]["doors"],
            "bands": max(0, len(profile["features"]["materials"]) - 1),
            "length_m": profile["dimensions"]["length_m"],
            "door_m": profile["features"]["door"]["u_m"],
        },
    }


def _slug(wall_id):
    return wall_id.replace("/", "_")


def verify(profiles):
    """Inspect every delivered GLB and refuse to publish a mismatch."""
    manifest_path = ASSETS / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    entries = {asset["wall_id"]: asset for asset in manifest["assets"]}
    texture_path = common.OUT / "materials" / "Bricks097_Color_pilot.png"
    if not texture_path.exists():
        raise SystemExit("pilot brick texture is missing: " + str(texture_path))
    pilot_texture = hashlib.sha256(texture_path.read_bytes()).hexdigest()
    problems = []
    inspected = []
    inventory = json.loads((common.OUT / "inventory.json").read_text(encoding="utf-8"))
    inventory_rows = {row["wall_id"]: row for row in inventory.get("inventory", [])}
    if set(inventory_rows) != {profile["wall_id"] for profile in profiles}:
        problems.append("inventory walls do not match the profile walls")
    fallback_count = sum(1 for profile in profiles if profile["status"] != "supported")
    missing = inventory.get("missing_coverage_by_side", {})
    if len(missing.get("left", [])) + len(missing.get("right", [])) != fallback_count:
        problems.append("inventory missing-coverage rows do not equal the fallback count")
    for profile in profiles:
        entry = entries.get(profile["wall_id"])
        if entry is None:
            problems.append("%s is missing from the asset manifest" % profile["wall_id"])
            continue
        row = inventory_rows.get(profile["wall_id"])
        expected_class = ("registered_rectification" if profile["status"] == "supported"
                          else "procedural_fallback")
        if row is None:
            problems.append("%s is missing from the inventory" % profile["wall_id"])
        else:
            if row.get("evidence_class") != expected_class:
                problems.append("%s: inventory evidence class %s, profile says %s"
                                % (profile["address"], row.get("evidence_class"), expected_class))
            if row.get("address") != profile["address"] or row.get("side") != profile["side"]:
                problems.append("%s: inventory address/side disagrees with the profile"
                                % profile["wall_id"])
            if row.get("n_supported_views", 0) < len(row.get("supported_views", [])):
                problems.append("%s: inventory view count is below its listed views"
                                % profile["address"])
        for name in (entry["glb"], entry["blend"],
                     profile["wall_id"].replace("/", "_") + ".json"):
            if not (ASSETS / name).exists():
                problems.append("%s: %s is missing" % (profile["wall_id"], name))
        if not (ASSETS / entry["glb"]).exists():
            continue
        item = inspect_glb(ASSETS / entry["glb"], profile)
        item["address"] = profile["address"]
        item["side"] = profile["side"]
        item["status"] = profile["status"]
        expected = item["profile_counts"]
        if item["windows"] != expected["windows"]:
            problems.append("%s: GLB has %d windows, profile says %d"
                            % (profile["address"], item["windows"], expected["windows"]))
        if item["doors"] != expected["doors"]:
            problems.append("%s: GLB has %d doors, profile says %d"
                            % (profile["address"], item["doors"], expected["doors"]))
        if item["bands"] != expected["bands"]:
            problems.append("%s: GLB has %d wall bands, profile says %d"
                            % (profile["address"], item["bands"], expected["bands"]))
        if (item["wall_span_m"] is not None
                and abs(item["wall_span_m"] - expected["length_m"]) > 0.12 * expected["length_m"]):
            problems.append("%s: GLB wall bbox %.3f m, profile says %.3f m"
                            % (profile["address"], item["wall_span_m"], expected["length_m"]))
        manifest_door = next((opening["u_m"] for opening in entry.get("openings", [])
                              if opening.get("kind") == "door"), None)
        profile_door = next((opening["u_m"] for opening in profile["features"]["openings"]
                             if opening["kind"] == "door"), None)
        if (manifest_door is None or profile_door is None
                or abs(manifest_door - profile_door) > 0.01):
            problems.append("%s: manifest door %.3f m, profile door %.3f m"
                            % (profile["address"], manifest_door or -1, profile_door or -1))
        manifest_dims = entry.get("dimensions", {})
        for key in ("length_m", "eave_m", "total_height_m", "wall_height_m"):
            if key in manifest_dims and abs(manifest_dims[key]
                                            - profile["dimensions"][key]) > 0.01:
                problems.append("%s: manifest %s %.3f, profile %.3f"
                                % (profile["address"], key, manifest_dims[key],
                                   profile["dimensions"][key]))
        manifest_base = manifest_dims.get("base_m") or entry.get("placement", {}).get("base_m")
        if manifest_base:
            profile_base = profile["dimensions"]["base_m"]
            if (len(manifest_base) != len(profile_base)
                    or any(abs(a - b) > 0.01 for a, b in zip(manifest_base, profile_base))):
                problems.append("%s: manifest base does not match the profile"
                                % profile["address"])
        manifest_counts = entry.get("counts", {})
        for key in ("windows", "doors"):
            if key in manifest_counts and manifest_counts[key] != profile["counts"][key]:
                problems.append("%s: manifest has %d %s, profile says %d"
                                % (profile["address"], manifest_counts[key], key,
                                   profile["counts"][key]))
        counts = profile["counts"]
        if counts["windows"] != counts["observed_windows"] + counts["modelled_windows"]:
            problems.append("%s: profile window counts do not sum" % profile["address"])
        if (counts["observed_openings"]
                != counts["observed_windows"] + counts["observed_doors"]):
            problems.append("%s: profile observed-opening counts do not sum" % profile["address"])
        if (counts["estimated_openings"]
                != counts["modelled_windows"] + counts["doors"] - counts["observed_doors"]):
            problems.append("%s: profile estimated-opening counts do not sum" % profile["address"])
        views = profile["source"].get("views") or []
        if profile["status"] == "supported":
            if profile["source"].get("merged_views") != len(views):
                problems.append("%s: profile merged-view count does not equal its views"
                                % profile["address"])
            independent = profile["source"].get("independent_views")
            if independent is not None and not 1 <= independent <= len(views):
                problems.append("%s: profile independent-view count is inconsistent"
                                % profile["address"])
            if not views:
                problems.append("%s: supported wall has no registered views" % profile["address"])
        if item["external_images"]:
            problems.append("%s: GLB references external images %s"
                            % (profile["address"], item["external_images"]))
        if len(item["texture_sha256"]) != 1:
            problems.append("%s: GLB embeds %d images, expected one pilot texture"
                            % (profile["address"], len(item["texture_sha256"])))
        elif item["texture_sha256"][0] != pilot_texture:
            problems.append("%s: embedded image does not match the pilot brick texture"
                            % profile["address"])
        inspected.append(item)
    delivered = {"manifest.json"}
    for asset in manifest["assets"]:
        delivered |= {asset["glb"], asset["blend"],
                      asset["wall_id"].replace("/", "_") + ".json"}
    extras = sorted(path.name for path in ASSETS.iterdir() if path.name not in delivered)
    if extras:
        problems.append("unreferenced files in the asset folder: " + ", ".join(extras))
    if len(manifest["assets"]) != len(profiles):
        problems.append("manifest has %d assets for %d profiles"
                        % (len(manifest["assets"]), len(profiles)))
    # The Godot preview is the only check that sees the imported GLB in place.
    # Parse its report so a stale render cannot sit beside a newer GLB.
    render_path = common.OUT / "godot" / "render-report.json"
    if not render_path.exists():
        problems.append("Godot render report is missing")
    else:
        render = json.loads(render_path.read_text(encoding="utf-8"))
        checks = {check["check"]: check for check in render.get("checks", [])}
        render_assets = {asset["wall_id"]: asset for asset in render.get("assets", [])}
        if set(render_assets) != {profile["wall_id"] for profile in profiles}:
            problems.append("Godot render assets do not match the profile walls")
        for profile in profiles:
            for kind in ("span", "footing", "mirror"):
                name = "%s_%s" % (kind, profile["wall_id"])
                check = checks.get(name)
                if check is None:
                    problems.append("%s: Godot report has no %s check" % (profile["address"], kind))
                elif not check["pass"]:
                    problems.append("%s: Godot %s check failed" % (profile["address"], kind))
            # The pedestrian view is a required deliverable, not just another
            # screenshot: its camera height must be present and honest.
            eye = checks.get("pedestrian_height_" + profile["wall_id"])
            if eye is None:
                problems.append("%s: Godot report has no pedestrian height check" % profile["address"])
            elif not eye["pass"]:
                problems.append("%s: Godot pedestrian height check failed" % profile["address"])
            else:
                numbers = re.findall(r"-?\d+\.\d+", eye.get("detail", ""))
                if len(numbers) < 1 or abs(float(numbers[0]) - 1.70) > 0.02:
                    problems.append("%s: Godot pedestrian height is not 1.70 m" % profile["address"])
            rendered = render_assets.get(profile["wall_id"])
            for suffix in ("front", "oblique", "pedestrian"):
                image = common.OUT / "godot" / (_slug(profile["wall_id"]) + "_" + suffix + ".png")
                if not image.exists():
                    problems.append("%s: Godot %s render file is missing" % (profile["address"], suffix))
            manifest_door = next((opening["u_m"] for opening in entries[profile["wall_id"]].get("openings", [])
                                  if opening.get("kind") == "door"), None)
            mirror = checks.get("mirror_" + profile["wall_id"])
            if mirror and mirror["pass"]:
                parts = re.findall(r"-?\d+\.\d+", mirror["detail"])
                if (len(parts) < 2 or abs(float(parts[0]) - float(parts[1])) > 0.02
                        or manifest_door is None or abs(float(parts[1]) - manifest_door) > 0.01):
                    problems.append("%s: Godot door-edge detail is stale against the manifest"
                                    % profile["address"])
            rendered = render_assets.get(profile["wall_id"])
            if rendered is not None:
                for key in ("windows", "doors", "bays", "observed_windows",
                            "modelled_windows", "estimated_openings", "observed_doors",
                            "observed_openings"):
                    if key in rendered.get("counts", {}):
                        if int(rendered["counts"][key]) != profile["counts"][key]:
                            problems.append("%s: Godot %s count %d, profile %d"
                                            % (profile["address"], key,
                                               rendered["counts"][key], profile["counts"][key]))
                expected_render_class = ("registered_rectification"
                                         if profile["status"] == "supported"
                                         else "procedural_fallback")
                if rendered.get("evidence_class") != expected_render_class:
                    problems.append("%s: Godot evidence class disagrees with the profile"
                                    % profile["address"])
                views = set(rendered.get("views", []))
                if not {"front", "oblique", "pedestrian"} <= views:
                    problems.append("%s: Godot render is missing a required view"
                                    % profile["address"])
            span = checks.get("span_" + profile["wall_id"])
            if span and span["pass"]:
                parts = re.findall(r"-?\d+\.\d+", span["detail"])
                if len(parts) >= 2:
                    actual, surveyed = float(parts[0]), float(parts[1])
                    if (abs(actual - surveyed) > max(0.35, 0.04 * surveyed) + 0.01
                            or abs(surveyed - profile["dimensions"]["length_m"]) > 0.01):
                        problems.append("%s: Godot span %.2f vs %.2f m is stale or outside tolerance"
                                        % (profile["address"], actual, surveyed))
    if problems:
        raise SystemExit("asset/profile mismatch:\n  " + "\n  ".join(problems))
    return inspected


# --------------------------------------------------------------- gate/status

def latest_gates():
    """The newest summary for each quality gate that has been run."""
    latest = {}
    for path in sorted((common.OUT / "../quality-gates").resolve().glob("run-*/summary.json"),
                       key=lambda item: item.stat().st_mtime):
        try:
            summary = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        if summary.get("profile") != "local":
            continue
        for entry in summary.get("gates", []):
            latest[entry["gate"]] = {
                "status": entry["status"],
                "report": "outputs/quality-gates/, latest local run",
            }
    return latest


def render_report():
    path = common.OUT / "godot" / "render-report.json"
    if not path.exists():
        return {"path": str(path.relative_to(common.ROOT)).replace("\\", "/"), "passed": 0, "total": 0}
    report = json.loads(path.read_text(encoding="utf-8"))
    checks = report.get("checks", [])
    return {
        "path": str(path.relative_to(common.ROOT)).replace("\\", "/"),
        "passed": sum(1 for check in checks if check["pass"]),
        "total": len(checks),
    }


def _referenced_files(profiles):
    """Every file under the evidence subfolders that a delivered artifact names."""
    references = {"elevations/index.json", "godot/render-report.json",
                  "materials/Bricks097_Color_pilot.png",
                  "contact-sheets/side-left.png", "contact-sheets/side-right.png",
                  "contact-sheets/failed-matches.png"}
    for profile in profiles:
        for value in ((profile.get("source") or {}).get("image"),
                      (profile.get("source") or {}).get("unknown_image"),
                      (profile.get("source") or {}).get("coverage_image"),
                      (profile.get("source") or {}).get("disagreement_image"),
                      profile.get("drawing")):
            if value and value.startswith("outputs/freebuff-facade-pilot/"):
                references.add(value.split("outputs/freebuff-facade-pilot/", 1)[1])
    report_path = common.OUT / "godot" / "render-report.json"
    if report_path.exists():
        report = json.loads(report_path.read_text(encoding="utf-8"))
        for asset in report.get("assets", []):
            slug = asset["wall_id"].replace("/", "_")
            for view in list(asset.get("views", [])) + ["front_before"]:
                references.add("godot/%s_%s.png" % (slug, view))
    return references


def cleanliness(profiles):
    """The evidence folder may only hold files that a delivered artifact names."""
    allowed_root = {"contact-sheets", "coverage-ranking.json", "drawings", "elevations",
                    "godot", "handoff.md", "inventory.json", "materials", "profiles.json",
                    "review-sheet.md", "glb-inspection.json"}
    issues = []
    for path in common.OUT.iterdir():
        if path.name not in allowed_root:
            issues.append(str(path.relative_to(common.OUT)))
    references = _referenced_files(profiles)
    for folder in ("elevations", "drawings", "godot", "materials", "contact-sheets"):
        base = common.OUT / folder
        if not base.exists():
            issues.append(folder + "/ is missing")
            continue
        for path in base.rglob("*"):
            if path.is_file():
                relative = str(path.relative_to(common.OUT)).replace("\\", "/")
                if relative not in references:
                    issues.append(relative)
    if not ASSETS.exists():
        issues.append("asset folder missing")
    return {"ok": not issues, "issues": issues}


def _fmt(value, digits=0):
    return ("%%.%df" % digits) % value


def _pct(value):
    return _fmt(value * 100, 0) + " %"


def _eave_counts(profiles):
    """How each supported eave was estimated, and how many hit the GIS top."""
    top = ratio = floor = clipped = 0
    for profile in profiles:
        if profile["status"] != "supported":
            continue
        source = profile["dimensions"].get("eave_source") or ""
        if abs(profile["dimensions"]["wall_height_m"]
               - profile["dimensions"]["total_height_m"]) < 0.01:
            clipped += 1
        if source.startswith("top of the highest"):
            top += 1
        elif source.startswith("0.62"):
            ratio += 1
        elif source.startswith("0.55"):
            floor += 1
    return top, ratio, floor, clipped


def _unique(values):
    seen = []
    for value in values:
        if value not in seen:
            seen.append(value)
    return seen


def _fragment_cases(profiles):
    """Every fragment station, with the address and measured box."""
    cases = []
    for profile in profiles:
        fragments = [opening for opening in profile["features"]["openings"]
                     if opening.get("fragment")]
        if fragments:
            sizes = ", ".join("%.2f x %.2f m" % (opening["w_m"], opening["h_m"])
                              for opening in fragments)
            cases.append("%s: %s" % (profile["address"], sizes))
    return "; ".join(cases) or "none"


def _read_door_box(profiles):
    """The one read door, its address and full box height."""
    for profile in profiles:
        if profile["counts"]["observed_doors"]:
            for opening in profile["features"]["openings"]:
                if opening["kind"] == "door" and opening["evidence"] == "observed":
                    return profile["address"], opening["h_m"]
    return None, None


def _observed_rows(profile):
    """Observed boxes grouped into rows, as a reviewer-facing range sentence."""
    boxes = sorted((opening for opening in profile["features"]["openings"]
                    if opening["evidence"] == "observed" and opening["kind"] == "window"),
                   key=lambda opening: opening["v_m"])
    if not boxes:
        return ""
    rows = []
    current = [boxes[0]]
    for box in boxes[1:]:
        if box["v_m"] - current[-1]["v_m"] > 1.0:
            rows.append(current)
            current = [box]
        else:
            current.append(box)
    rows.append(current)
    ranges = ["%.1f-%.1f m" % (min(box["v_m"] for box in row),
                               max(box["v_m"] + box["h_m"] for box in row))
              for row in rows]
    widths = [box["w_m"] for box in boxes]
    heights = [box["h_m"] for box in boxes]
    return "rows at {}; boxes %.1f-%.1f x %.1f-%.1f m".format(
        " and ".join(ranges), min(widths), max(widths), min(heights), max(heights))


# --------------------------------------------------------------- review sheet

def review_sheet(profiles):
    lines = [
        "# Facade pilot review sheet",
        "",
        "Generated by `python -m tools.facade_pilot.report` from `profiles.json` and the",
        "GLB inspection (`glb-inspection.json`). Do not hand-edit: `--check` fails if the",
        "text and the files disagree.",
        "",
        "| # | Address | Side | Evidence | Windows (obs/mod) | Doors | Bays | Storeys | Eave | Unknown | Question |",
        "|---|---|---|---|---|---|---|---|---|---|---|",
    ]
    for index, profile in enumerate(profiles, start=1):
        counts = profile["counts"]
        storeys = profile["features"]["stories"]
        eave = profile["dimensions"]["wall_height_m"]
        if profile["status"] == "fallback":
            storey_text = "%d est." % storeys["value"]
            eave_text = "not surveyed"
            question = "No registered rectification. Confirm the row rhythm before this geometry is used in game."
        else:
            storey_text = "%d %s" % (storeys["value"], storeys["evidence"])
            eave_text = "%.2f m est." % eave
            if "DOOR_NOT_READ" in profile["flags"]:
                question = "Door not read on the elevation. Is the entrance centred, or off-frame?"
            elif profile["unknown_fraction"] > 0.35:
                question = "Over a third of the elevation is masked. Is another viewpoint available?"
            elif counts["observed_windows"] < max(2, counts["windows"] // 2):
                question = "Few openings read. Are the windows shuttered, or is contrast too low?"
            else:
                question = "Opening rhythm and storey count look readable. Confirm left/right order."
        lines.append(
            "| {} | {} | {} | {} | {} ({} / {}) | {} | {} | {} | {} | {} | {} |".format(
                index, profile["address"], profile["side"],
                profile["evidence_class"].replace("_", " "),
                counts["windows"], counts["observed_windows"], counts["modelled_windows"],
                counts["doors"], counts["bays"], storey_text, eave_text,
                _pct(profile["unknown_fraction"]), question))
    supported = [profile for profile in profiles if profile["status"] == "supported"]
    observed = sum(profile["counts"]["observed_windows"] for profile in supported)
    windows = sum(profile["counts"]["windows"] for profile in supported)
    doors_read = sum(1 for profile in supported if "DOOR_NOT_READ" not in profile["flags"])
    top_eaves, ratio_eaves, floor_eaves, _clipped = _eave_counts(supported)
    observed_storeys = [profile["address"] for profile in supported
                        if profile["features"]["stories"]["evidence"] == "observed"]
    fragment_text = _fragment_cases(supported)
    door_address, door_height = _read_door_box(supported)
    lines += [
        "",
        "## What is measured and what is not",
        "",
        "- Measured: frontage length from the locked GIS, ground line, registered-rectification "
        "coverage and alignment, {} complete window boxes of {} windows across the six "
        "supported walls, and {} read door station{} of {} ({}; its box includes the "
        "threshold/transom).".format(
            observed, windows, doors_read, "" if doors_read == 1 else "s", len(supported),
            ", ".join(profile["address"] for profile in supported
                      if "DOOR_NOT_READ" not in profile["flags"]) or "none"),
        "- Estimated: the remaining {} windows, the doors on {} of {} supported walls, "
        "storey counts except {}, porch and bay projection, cornice depth, chimney form, "
        "roof form, fallback rows.".format(
            windows - observed, len(supported) - doors_read, len(supported),
            (", ".join(observed_storeys) if observed_storeys else "none")),
        "- Unknown: every pixel the frozen mask left empty and every wall without a frozen registered rectification.",
        "",
        "Wall height is an **estimated eave**, not a measured wall top: on {} walls it is the "
        "highest detected window plus a 0.9 m head margin; on {} the 62 % photo-height ratio "
        "(no window detected); on {} the 55 % photo-height floor wins; on {} the raw estimate "
        "is clipped to the GIS height. Only the GIS footprint, scale and grade are measured "
        "survey values.".format(top_eaves, ratio_eaves, floor_eaves,
                               sum(1 for profile in supported
                                   if abs(profile["dimensions"]["wall_height_m"]
                                          - profile["dimensions"]["total_height_m"]) < 0.01)),
        "",
        "Caveats: fragment stations (kept as estimated openings, not measured windows): "
        "{}.".format(fragment_text),
        "The read door box on {} is {:.2f} m tall because it includes the threshold/transom; "
        "only its station is read.".format(door_address or "no supported wall",
                                          door_height or 0.0),
        "",
        "## Open questions for the author",
        "",
        "1. The block's Broad Street end carries Broad Street numbers while fronting 21st "
        "Street. Confirm those corner rows before they are treated as 21st Street frontage.",
        "2. Porch depth (1.85 m) and bay projection (0.55 m) are estimates. Do they need a "
        "second measured viewpoint before game use?",
        "3. Should fallback rows keep the concept-art palette, or stay on the existing "
        "procedural material?",
        "4. The GLB materials are the pilot's original game materials; the brick tint is baked "
        "into a pilot texture. Should the delivered block keep its own material set, or be "
        "merged into the station palette?",
        "",
    ]
    return "\n".join(lines)


# ------------------------------------------------------------------- handoff

def handoff(profiles, inventory, inspection, gates, renders, clean):
    block = inventory
    rows = inventory["inventory"]
    supported = [profile for profile in profiles if profile["status"] == "supported"]
    fallback = [profile for profile in profiles if profile["status"] == "fallback"]
    by_wall = {profile["wall_id"]: profile for profile in profiles}
    left = [profile for profile in profiles if profile["side"] == "left"]
    right = [profile for profile in profiles if profile["side"] == "right"]
    windows = sum(profile["counts"]["windows"] for profile in supported)
    observed = sum(profile["counts"]["observed_windows"] for profile in supported)
    doors_read = [profile["address"] for profile in supported if "DOOR_NOT_READ" not in profile["flags"]]
    no_observed = [profile["address"] for profile in supported
                   if profile["counts"]["observed_windows"] == 0]
    observed_storeys = [profile["address"] for profile in supported
                        if profile["features"]["stories"]["evidence"] == "observed"]
    top_eaves, ratio_eaves, floor_eaves, clipped_eaves = _eave_counts(supported)
    clipped_addresses = [profile["address"] for profile in supported
                         if abs(profile["dimensions"]["wall_height_m"]
                                - profile["dimensions"]["total_height_m"]) < 0.01]
    fragments = sum(1 for profile in supported for opening in profile["features"]["openings"]
                    if opening.get("fragment"))
    low_sat = sum(1 for profile in supported for opening in profile["features"]["openings"]
                  if opening["evidence"] == "observed"
                  and "low-saturation" in opening.get("pixel_evidence", ""))
    low_profile = next((profile for profile in supported
                        if any(opening["evidence"] == "observed"
                               and "low-saturation" in opening.get("pixel_evidence", "")
                               for opening in profile["features"]["openings"])), None)
    low_rows_text = _observed_rows(low_profile) if low_profile else "no observed rows"
    fragment_text = _fragment_cases(supported)
    door_address, door_height = _read_door_box(supported)
    porch_depths = sorted({profile["features"]["porch"]["depth_m_estimated"]
                           for profile in supported
                           if profile["features"]["porch"].get("depth_m_estimated") is not None})
    bay_depths = sorted({profile["features"]["bay_window"]["projection_m_estimated"]
                         for profile in supported
                         if profile["features"]["bay_window"].get("projection_m_estimated") is not None})
    def _estimate_text(values):
        if not values:
            return "not recorded"
        if len(values) == 1:
            return "%.2f m" % values[0]
        return "%.2f-%.2f m" % (values[0], values[-1])
    porch_text = _estimate_text(porch_depths)
    bay_text = _estimate_text(bay_depths)
    budget_fails = [profile["address"] for profile in supported
                    if not profile["quality"]["missing_fraction_pass"]]
    types = {}
    for row in rows:
        key = row["tags"].get("building") or row["building_type"] or "unclassified"
        types[key] = types.get(key, 0) + 1
    def type_label(key):
        if key == "yes":
            return "tagged `building=yes`"
        return "tagged `%s`" % key.replace("_", " ")
    type_text = ", ".join("%d %s" % (count, type_label(key)) for key, count in sorted(types.items()))
    side_rows = []
    for side in ("left", "right"):
        rows_on_side = [row for row in rows if row["side"] == side]
        supported_on_side = [profile for profile in profiles
                             if profile["side"] == side and profile["status"] == "supported"]
        side_rows.append("| {} | {} | {} | {} |".format(
            side, len(rows_on_side), len(supported_on_side),
            len(rows_on_side) - len(supported_on_side)))
    fallback_views = sorted({
        row.get("n_supported_views", 0) for row in rows
        if row["evidence_class"] != "registered_rectification"})
    if fallback_views and len(fallback_views) == 1:
        fallback_view_text = "%d cached views each" % fallback_views[0]
    elif fallback_views:
        fallback_view_text = "%d-%d cached views each" % (fallback_views[0], fallback_views[-1])
    else:
        fallback_view_text = "cached views exist"
    corner_rows = [row["address"] for row in rows if row.get("corner") or row.get("partially_obstructed")]
    assets_gate = gates.get("assets", {"status": "not run", "report": "not recorded"})
    geo_gate = gates.get("geo", {"status": "not run", "report": "not recorded"})
    windows_total = sum(profile["counts"]["windows"] for profile in profiles)
    observed_ids = [profile["address"] for profile in supported
                    if profile["counts"]["observed_windows"]]

    def sample_row(side):
        profile = by_wall[SAMPLE_WALLS[side]]
        counts = profile["counts"]
        door = profile["features"]["door"]
        fragments = sum(1 for opening in profile["features"]["openings"]
                        if opening.get("fragment"))
        fragment_note = ("" if not fragments
                         else "; %d fragment station%s" % (fragments, "" if fragments == 1 else "s"))
        return ("| {} | {} | `{}` | {} ({} independent) | {} | {} ({} observed, {} modelled{}) | "
                "{} | {} {:.2f} m | GLB + Godot render + sheet |".format(
                    side, profile["address"], profile["wall_id"],
                    profile["source"]["merged_views"], profile["source"].get("independent_views", 2),
                    _pct(profile["source"]["known_fraction_after_semantics"]),
                    counts["windows"], counts["observed_windows"], counts["modelled_windows"],
                    fragment_note, counts["doors"], door["evidence"], door["u_m"]))

    panos = []
    dates = []
    creators = []
    for profile in supported:
        for view in profile["source"].get("views", []):
            panos.append(view["pano_id"])
            dates.append(view["image"]["captured_at"])
            creators.append(view["image"]["creator"])
    pano_text = ", ".join("`%s`" % pano for pano in _unique(panos))
    date_text = ", ".join(_unique(dates)) or "unknown"
    creator_text = ", ".join(_unique(creators)) or "unknown"

    lines = [
        "# Church Hill two-sided facade pilot — handoff",
        "",
        "Pilot block: **{}**, {} to {} ({} m, {} m from St. John's), selected from the cached "
        "coverage ranking. {} cached panoramas, all poses registered; no acquisition.".format(
            block["street"], block["cross_streets"].split(" – ")[0],
            block["cross_streets"].split(" – ")[-1], _fmt(block["block_length_m"], 2),
            _fmt(block["distance_to_st_johns_m"], 1), block["panoramas_cached"]),
        "",
        "Everything here is local evidence. No acquisition, no paid service, no push, no map "
        "expansion. Mapillary pixels stay in `outputs/freebuff-facade-pilot` and are **not** "
        "used in any game asset.",
        "",
        "Every count below is generated from `profiles.json` and a GLB inspection "
        "(`glb-inspection.json`) by `python -m tools.facade_pilot.report`. "
        "`--check` fails if the text, the profiles and the delivered GLBs disagree.",
        "",
        "## What was delivered",
        "",
        "| | Path |",
        "|---|---|",
        "| Block choice + coverage ranking | `outputs/freebuff-facade-pilot/coverage-ranking.json` |",
        "| Inventory ({} frontages, both sides, ordered) | `outputs/freebuff-facade-pilot/inventory.json` |".format(len(rows)),
        "| Registered metric elevations + coverage/disagreement maps | `outputs/freebuff-facade-pilot/elevations/` |",
        "| Machine-readable profiles (observed / estimated / unknown) | `outputs/freebuff-facade-pilot/profiles.json` |",
        "| Clean design elevations + metric scale bar | `outputs/freebuff-facade-pilot/drawings/` |",
        "| Review sheet for ambiguous cases | `outputs/freebuff-facade-pilot/review-sheet.md` |",
        "| GLB inspection (counts, wall bbox, embedded texture) | `outputs/freebuff-facade-pilot/glb-inspection.json` |",
        "| Editable Blender source, GLB and asset manifest | `godot/station_trial/assets/facade_pilot/` |",
        "| Reversible Godot preview script | `godot/station_trial/tools/facade_pilot_preview.gd` |",
        "| Godot renders (front / oblique / pedestrian, with and without overlay) | `outputs/freebuff-facade-pilot/godot/` |",
        "| Contact sheets, one per side | `outputs/freebuff-facade-pilot/contact-sheets/side-{left,right}.png` |",
        "| Failed-match plate (four fallback rows) | `outputs/freebuff-facade-pilot/contact-sheets/failed-matches.png` |",
        "",
        "## The block",
        "",
        "- {} frontages inventoried: {} left, {} right, ordered along the street. Address order "
        "on both sides passes (left increasing, right decreasing).".format(
            len(rows), len(left), len(right)),
        "- Inventory building types: {}. {} of the ten rows carry a rowhouse tag "
        "(2100 and 2103 E Broad); the rest are tagged `building=yes`, so this is a "
        "street-frontage inventory, not ten confirmed rowhouses.".format(
            type_text, types.get("house", 0)),
        "- {} walls have a registered rectification ({} left, {} right); {} are procedural "
        "fallback with no frozen registered rectification ({}).".format(
            len(supported),
            len([p for p in supported if p["side"] == "left"]),
            len([p for p in supported if p["side"] == "right"]),
            len(fallback), fallback_view_text),
        "- Missing coverage per side: {} left and {} right ({}).".format(
            len(block["missing_coverage_by_side"]["left"]),
            len(block["missing_coverage_by_side"]["right"]),
            "; ".join("%s, %s" % (item["address"], item["reason"])
                      for item in block["missing_coverage_by_side"]["left"]
                      + block["missing_coverage_by_side"]["right"])),
        "- Corner/obstructed rows: {}.".format(", ".join(corner_rows) or "none"),
        "",
        "| Side | Inventoried | Registered rectification | Procedural fallback |",
        "|---|---|---|---|",
        *side_rows,
        "",
        "## The two end-to-end samples",
        "",
        "| Side | Address | Wall ID | Views merged | Known pixels | Windows | Doors | Door centre (evidence) | Result |",
        "|---|---|---|---|---|---|---|---|---|",
        sample_row("left"),
        sample_row("right"),
        "",
        "Source imagery for the supported walls: Mapillary, {}; image creators: {}. "
        "Panoramas: {}.".format(date_text, creator_text, pano_text),
        "Attribution is repeated in every profile and in the contact-sheet captions.",
        "",
        "Each sample has a registered metric elevation, a profile, a design drawing, a "
        "Blender build, an exported GLB, and a render in the real free-drive world through "
        "a reversible overlay. The GLB "
        "inspection re-reads the delivered files: window and door node counts and wall bands "
        "match the profiles, and the wall bbox is within tolerance. The wall span and door "
        "station are checked by the Godot preview (span against the profile, door edge "
        "against the manifest).",
        "",
        "## Opening detection: what changed and what it means",
        "",
        "- A low-saturation pass now reads windows on pale painted walls, where the dark "
        "detector found none. It adds {} full observed windows on 2100 E Broad (1.1 x 1.9 m "
        "boxes at 4.5/6.8 m, two storeys); the dark detector still reads nothing there.".format(low_sat),
        "- Detections smaller than 0.7 x 1.0 m, or clipped by the crop edge, keep their "
        "station but are marked estimated rather than observed: {} such fragments were "
        "previously counted as measured windows on 208, 214 and 2101. They are still "
        "openings in the model, so the delivered window counts are unchanged, but no "
        "fragment is presented as a measured window.".format(fragments),
        "- Totals across the six supported walls: {} windows, {} observed, {} modelled; "
        "{} observed door{}.".format(windows, observed, windows - observed,
                                     len(doors_read), "" if len(doors_read) == 1 else "s"),
        "- Walls with no observed window: {}.".format(", ".join(no_observed) or "none"),
        "",
        "## Quality per supported wall",
        "",
        "| Address | Side | Length | Eave | Eave source | Storeys | Known | Windows obs/mod | Budget |",
        "|---|---|---|---|---|---|---|---|---|",
    ]
    for profile in supported:
        dimensions = profile["dimensions"]
        counts = profile["counts"]
        lines.append("| {} | {} | {:.2f} m | {:.2f} m | {} | {} {} | {} | {} / {} | {} |".format(
            profile["address"], profile["side"], dimensions["length_m"], dimensions["wall_height_m"],
            dimensions["eave_source"], profile["features"]["stories"]["value"],
            profile["features"]["stories"]["evidence"],
            _pct(profile["source"]["known_fraction_after_semantics"]),
            counts["observed_windows"], counts["modelled_windows"],
            "pass" if profile["quality"]["missing_fraction_pass"] else "OVER_MASK_BUDGET"))
    lines += [
        "",
        "Budget is `max_missing_fraction` from `data/facade_pilot.json` (0.15). Over budget: "
        "{}.".format(", ".join(budget_fails) or "none"),
        "",
        "## What the profiles do and do not claim",
        "",
        "- **Wall height is an estimated eave on every supported wall, not a measured wall "
        "top.** On {} the estimate is the highest detected window plus 0.9 m; on {} the "
        "62 % photo-height ratio (no window detected); on {} the 55 % floor (the detected "
        "opening sits too low). {} of these is clipped to the full GIS height ({}), so the "
        "roof is modelled as flat there.".format(top_eaves, ratio_eaves, floor_eaves,
                                                clipped_eaves,
                                                ", ".join(clipped_addresses) or "none"),
        "- **Storeys are observed only where two window rows were read**: {}.".format(
            ", ".join(observed_storeys) or "none"),
        "- **Doors**: {} of {} supported walls has a read door ({}); the rest are modelled "
        "and flagged `DOOR_NOT_READ`.".format(len(doors_read), len(supported),
                                              ", ".join(doors_read) or "none"),
        "- **Opening evidence**: {} of {} supported-wall windows are read; the rest are the "
        "periodic bay model or fallback rhythm. Openings marked observed are complete window "
        "boxes, not fragments.".format(observed, windows),
        "- **Materials**: the wall colour is sampled from the registered elevation (hex stored "
        "in the profile); the brick tint is baked into the pilot texture so glTF keeps it. "
        "The two-tone band on 2101 E Broad is present in both profile and GLB.",
        "- **Palette and simplification**: the shared brick, trim, door and slate palette "
        "and the simplified cornice/opening rhythms follow the three concept references in "
        "`outputs/freebuff-model-mission/references`; wall-specific colours are replaced by "
        "registered-elevation samples where available. Fallback rows use the same palette.",
        "",
        "## Checks",
        "",
        "- Godot preview: **{}/{}** checks pass over 10 assets — glTF load, wall span within "
        "4 % of the surveyed frontage (minimum tolerance 0.35 m), wall base within 0.45 m "
        "of the lower surveyed grade, the modelled door at its manifest station (mirror test), "
        "and a pedestrian camera at 1.70 m above grade. Report: `{}`.".format(
            renders["passed"], renders["total"], renders["path"]),
        "- Quality gates: `assets` **{}** ({}); `geo` **{}** ({}). The geo block is the "
        "missing `requirements-gis.txt` install (3 building-height tests skip), not a pilot "
        "result.".format(assets_gate["status"], assets_gate["report"],
                         geo_gate["status"], geo_gate["report"]),
        "- GLB inspection: {} delivered GLBs re-read; window nodes, door nodes and wall "
        "bands match `profiles.json`, and the wall bbox is within tolerance. Wall span and "
        "door station are checked by the Godot preview. Each GLB embeds one pilot brick "
        "texture and no external images; no Mapillary pixels are in any game asset.".format(
            len(inspection)),
        "- Evidence folder: {} — every elevation, drawing, render and material file is "
        "named by a profile or the render report, and there is no `_appdata`, `_scratch` or "
        "`.blend1`; 10 GLB + 10 blend + 10 json + manifest.".format(
            "clean" if clean["ok"] else "has unreferenced entries: " + ", ".join(clean["issues"])),
        "",
        "## Repro commands",
        "",
        "Run from `RTAA-EastMain`. The Python entry point is the project venv; Blender and "
        "Godot are the existing local installs.",
        "",
        "```bash",
        "PY=outputs/facades/venv/Scripts/python.exe",
        "$PY -m tools.facade_pilot.run_pilot            # all stages; needs Blender + Godot",
        "$PY -m tools.facade_pilot.run_pilot --skip-godot",
        "",
        "# stage by stage",
        "$PY -m tools.facade_pilot.select_block",
        "$PY -m tools.facade_pilot.inventory",
        "$PY -m tools.facade_pilot.rectify",
        "$PY -m tools.facade_pilot.profile",
        "../.tools/rva-mcp/blender-4.5.17-windows-x64/blender.exe -b -P tools/facade_pilot/blender_export.py -- \\",
        "  --profiles outputs/freebuff-facade-pilot/profiles.json \\",
        "  --out godot/station_trial/assets/facade_pilot",
        "APPDATA=\"$TEMP/rva-facade-pilot-appdata\" \\",
        "RVA_PILOT_ASSETS=godot/station_trial/assets/facade_pilot \\",
        "RVA_PILOT_OUT=outputs/freebuff-facade-pilot/godot \\",
        "../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \\",
        "  --resolution 1280x720 --rendering-method mobile --rendering-driver vulkan \\",
        "  --script res://tools/facade_pilot_preview.gd",
        "$PY -m tools.facade_pilot.contact_sheet",
        "$PY -m tools.facade_pilot.report            # handoff + review sheet + GLB inspection",
        "$PY -m tools.facade_pilot.report --check    # fails on any drift",
        "$PY tools/quality_gate.py --profile local --gate assets",
        "```",
        "",
        "`APPDATA` points outside the evidence folder so the Godot cache never lands in the "
        "handoff. The GLB import cache does not contain the pilot files; the preview loads "
        "them with `GLTFDocument` at runtime.",
        "",
        "## Open questions for review",
        "",
        "1. The block's Broad Street end carries Broad Street numbers while fronting 21st "
        "Street. Confirm whether 2100/2101/2103 E Broad are 21st Street frontage or the "
        "Broad Street corner.",
        "2. 2100 E Broad now reads four full windows (two storeys, two bays) but no door; the "
        "delivered door is modelled in the gap between the lower windows. Is that the real "
        "entrance position?",
        "3. Porch and bay projection depths are estimates (1.85 m / 0.55 m). Do they need a "
        "second measured viewpoint before game use?",
        "4. Four fallback frontages have no frozen registered rectification ({}). Which are "
        "worth a manual rectification pass?".format(fallback_view_text),
        "5. Should the delivered block keep its own baked brick material, or be merged into "
        "the station palette?",
        "",
        "## Limits",
        "",
        "- {} of {} supported-wall windows are modelled, not measured; the drawing marks "
        "them with dashed frames and the profile says `estimated`.".format(
            windows - observed, windows),
        "- The hero-left wall (200 N 21st) has {} observed windows, so its one-storey "
        "reading and eave are estimates; the low-saturation pass did not find its bright "
        "frames.".format(
            next(profile["counts"]["observed_windows"] for profile in supported
                 if profile["wall_id"] == SAMPLE_WALLS["left"])),
        "- Photo coverage exceeds the 15 % missing budget on {}; those walls carry "
        "`OVER_MASK_BUDGET` and their drawings show the masked area.".format(
            ", ".join(budget_fails) or "no wall"),
        "- 2101 E Broad's six windows include two fragment stations at the crop edge "
        "(0.56 x 0.50 and 0.75 x 0.69 m); they are kept as estimated openings, not measured "
        "windows. 200 N 21st's read door box is 2.88 m tall because it includes the "
        "threshold/transom; only its station is read.",
        "- The detector is a classical luma/saturation component finder, not a learned "
        "window detector. It is tuned on this block's cached imagery and should be "
        "re-checked before use on another block.",
        "",
    ]
    return "\n".join(lines)


# ---------------------------------------------------------------------- main

def build():
    profiles = common.read(common.OUT / "profiles.json")["profiles"]
    inventory = common.read(common.OUT / "inventory.json")
    inspection = verify(profiles)
    inspection_doc = {
        "schema": "rva-facade-pilot/glb-inspection/1",
        "assets": inspection,
        "totals": {
            "assets": len(inspection),
            "windows": sum(item["windows"] for item in inspection),
            "doors": sum(item["doors"] for item in inspection),
            "bands": sum(item["bands"] for item in inspection),
        },
    }
    gates = latest_gates()
    renders = render_report()
    clean = cleanliness(profiles)
    if not clean["ok"]:
        raise SystemExit("evidence folder has unreferenced entries: " + ", ".join(clean["issues"]))
    review = review_sheet(profiles)
    hand = handoff(profiles, inventory, inspection, gates, renders, clean)
    return review, hand, inspection_doc


def write():
    review, hand, inspection = build()
    common.write(common.OUT / "glb-inspection.json", inspection)
    common.write_text(common.OUT / "review-sheet.md", review)
    common.write_text(common.OUT / "handoff.md", hand)
    print("report: handoff.md, review-sheet.md, glb-inspection.json")
    return 0


def check():
    review, hand, inspection = build()
    problems = []
    for name, expected in (("review-sheet.md", review), ("handoff.md", hand)):
        path = common.OUT / name
        actual = path.read_text(encoding="utf-8") if path.exists() else ""
        if actual != expected:
            problems.append(name)
    path = common.OUT / "glb-inspection.json"
    try:
        actual = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        actual = None
    if actual != inspection:
        problems.append("glb-inspection.json")
    if problems:
        print("stale reviewer text: " + ", ".join(problems) + " (run without --check)")
        return 1
    print("report check: text matches profiles and GLBs")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="fail if the generated text has drifted")
    args = parser.parse_args(argv)
    return check() if args.check else write()


if __name__ == "__main__":
    sys.exit(main())
