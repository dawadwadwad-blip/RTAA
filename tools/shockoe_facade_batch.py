"""Prepare and run small, offline façade review batches for Shockoe Bottom."""

import argparse
from contextlib import redirect_stdout
import json
from pathlib import Path
import re
import subprocess
import sys
from zipfile import ZIP_DEFLATED, ZipFile

from PIL import Image, ImageDraw, ImageOps

from tools import build_richmond_facades as builder
from tools.facade_pilot import common
from tools.facade_identity_review import camera_positions, cards, incomplete_secondary_checks, rank_views, visual_review
from tools.prepare_facade_review import compile_edits, make_draft
from tools.project_active_corridor_evidence import draw_guides


ROOT = common.ROOT
BASE = ROOT / "outputs/whole-neighborhood-facades/block-review/corridor-followup"
BATCHES = BASE / "worker-batches"
MANIFEST = ROOT / "outputs/rva_gis/rva_gis_manifest.json"
EVIDENCE = BASE / "projected-evidence/index.json"
HEX = re.compile(r"#[0-9a-fA-F]{6}")


def relative(path):
    return path.relative_to(ROOT).as_posix()


def finished_views(snapshot):
    """Recover completed worker decisions from their own verified receipts."""
    done = {}
    for result_path in BATCHES.glob("*/result.json"):
        result = common.read(result_path)
        if result.get("status") not in {"held", "preview_ready"}:
            continue
        folder = result_path.parent
        edits_path = folder / "edits.json"
        if not edits_path.is_file() or result.get("edits_sha256") != common.sha(edits_path):
            continue
        packet = common.read(folder / "packet.json")
        if packet["snapshot"] != snapshot:
            continue
        for wall_id, edit in common.read(edits_path)["walls"].items():
            if edit["status"] in {"confirmed", "hold"}:
                views = frozenset((view["image_id"], view["sha256"]) for view in packet["walls"][wall_id]["source_views"])
                done.setdefault(wall_id, set()).add(views)
    return done


def write_sheet(folder, image_rows, above):
    cell_height = 234
    images = []
    for draft, sources in image_rows:
        strip = []
        for path, source in sources:
            with Image.open(path) as picture:
                picture = picture.convert("RGB")
                draw_guides(picture, draft, above=above)
                strip.append((ImageOps.contain(picture, (478, cell_height - 29)), source))
        images.append((draft, strip))
    cell_width = max(330, max(crop.width + 12 for _, strip in images for crop, _ in strip))
    sheet = Image.new("RGB", (2 * cell_width, len(image_rows) * cell_height), "#20252a")
    draw = ImageDraw.Draw(sheet)
    for row, (draft, strip) in enumerate(images):
        for col, (crop, source) in enumerate(strip):
            x, y = col * cell_width + 6, row * cell_height
            label = draft["address"] or draft["building_id"]
            draw.text((x, y + 6), f"{row + 1}. {label} | {source['image_id']}", fill="white")
            sheet.paste(crop, (x, y + 24))
    sheet.save(folder / "review.jpg", quality=92)


def prepare(args):
    snapshot, buildings, blocks, _, _, _ = builder.design("shockoe_bottom")
    rows, _ = builder.inventory(buildings.values(), blocks, set(), check_sightlines=True)
    ledger = common.read(BASE / "active-corridor-wall-review.json")
    evidence = common.read(args.evidence)
    if any(doc["active_manifest_sha256"] != snapshot for doc in (ledger, evidence)):
        raise ValueError("Refresh the corridor review and projected evidence for the active GIS snapshot.")
    by_id = {row["wall_id"]: row for row in rows}
    covered = builder.load_visual_observations()
    reviews = {row["wall_id"]: row for row in ledger["walls"]}
    projections = {row["wall_id"]: row["views"] for row in evidence["walls"] if row["views"]}
    metadata = common.read(BASE.parent.parent / "mapillary-cache/metadata.json")
    cameras = camera_positions(common.read(MANIFEST), metadata)
    for wid in projections.keys() & by_id.keys():
        projections[wid] = rank_views(by_id[wid], projections[wid], cameras,
                                      covered.get(wid, {}).get("image_ids", []))

    selected = set(args.wall_id)
    if len(selected) > args.limit:
        raise ValueError("Explicit wall selection exceeds --limit.")
    if selected - by_id.keys() or selected - projections.keys():
        raise ValueError("Each selected wall needs active GIS geometry and projected Mapillary views.")
    if args.fit_roof and not selected:
        raise ValueError("--fit-roof requires explicit --wall-id values.")
    done = finished_views(snapshot) if not selected else {}
    for wid in done.keys() & projections.keys():
        if args.street and by_id.get(wid, {}).get("street", "").casefold() != args.street.casefold():
            continue
        current = frozenset((view["image_id"], common.sha(args.evidence.parent / Path(view["image"]).name))
                            for view in projections[wid][:2])
        if current in done[wid]:
            del projections[wid]
    choices = [row for row in rows if row["wall_id"] in projections and (
        row["wall_id"] in selected if selected else
        reviews.get(row["wall_id"], {}).get("builder_status") == "procedural"
        and covered.get(row["wall_id"], {}).get("status") != "reviewed"
        and (not args.street or row["street"].casefold() == args.street.casefold()))]
    # Prioritize the block with the most usable candidates and keep the packet small.
    if choices and not selected:
        counts = {}
        for row in choices:
            counts.setdefault(row["block"], []).append(row)
        # Favor corroborating views before block density. Actual identity is a visual decision.
        block = max(sorted(counts), key=lambda item: (
            sum(len(projections[r["wall_id"]]) >= 2 for r in counts[item]), len(counts[item])))
        choices = [row for row in choices if row["block"] == block]
    choices = sorted(choices, key=lambda row: (row["station_m"], row["wall_id"]))[:args.limit]
    if not choices:
        raise ValueError("No candidate walls with cached projections in that scope.")

    original_roofs = {row["wall_id"]: row["roof_m"] for row in choices}
    fits = builder.fit_survey_roofs(snapshot, buildings, choices, args.fit_roof) if args.fit_roof else []
    fitted = {fit["record"]["building_id"]: fit["record"]["roof_m"] for fit in fits}
    limits = common.read(builder.CONFIG)["quality"]
    packet = {"schema": "rva-facade-block-review/1", "snapshot": snapshot, "area": "shockoe_bottom",
              "roof_buildings": sorted(fitted), "source_index": relative(args.evidence.resolve()),
              "source_above_roof_fraction": evidence.get("above_roof_fraction", .12), "walls": {}}
    image_rows = []
    for line, row in enumerate(choices, 1):
        wall_id = row["wall_id"]
        draft = make_draft(builder.make_profile(row, buildings[row["building_id"]], None, limits))
        views = []
        for source in projections[wall_id][:2]:
            name = source["image"]
            if Path(name).name != name:
                raise ValueError("Projection filenames must be local to their evidence index.")
            path = args.evidence.parent / name
            views.append((path, {"image_id": source["image_id"], "sha256": common.sha(path),
                                 "attribution": f"Mapillary / {source['creator']}"}))
        guide = {**draft, "roof_m": original_roofs[wall_id]}
        image_rows.append((guide, views))
        primary = views[0][1]
        packet["walls"][wall_id] = {
            **draft, "image_id": primary["image_id"], "attribution": primary["attribution"],
            "source_views": [entry for _, entry in views],
            "review_row": line,
            "prior_review": reviews.get(wall_id, {}).get("next_action"),
            "source_outline_roof_m": round(original_roofs[wall_id], 3),
        }
    packet["packet_id"] = builder.key(packet)[:12]
    folder = BATCHES / packet["packet_id"]
    folder.mkdir(parents=True, exist_ok=True)
    common.write(folder / "packet.json", packet)
    write_sheet(folder, image_rows, packet["source_above_roof_fraction"])
    reference_files = []
    identity_cards = cards(folder, packet, reference_files=reference_files)
    if not (folder / "edits.json").exists():
        common.write(folder / "edits.json", {"packet_id": packet["packet_id"], "walls": {
            wid: {"status": "pending", "keep": [], "add": [], "notes": []}
            for wid in packet["walls"]
        }})
    task = [
        "# Shockoe façade review", "",
        "Triage with review.jpg. Open the full identity card for each candidate before confirming it.",
        "Compare adjacent buildings, corners and both wall ends. A and B mark estimated GIS endpoint bearings.",
        "Start from the widest verified street photo and check the second angle before modeling.",
        "Use detail-reference-*.jpg for close inspection of trim and glazing. Measure from measurement-source-* and corroborate ambiguous edges with another view.",
        "In edits.json notes, list distinctive features in street order, with locations and source image IDs.",
        "Include visible roof, bay and entry shape, sash divisions, trim, steps, railings and material courses where readable.",
        "Use the surrounding buildings and both views to verify the wall and its edges. The green outline is approximate.",
        "Set status to confirmed only when the pictured wall and its openings match the GIS wall.",
        "Otherwise set status to hold and put the specific obstruction, seam, or roof issue in notes.",
        "Use at least one note explaining visible evidence on a confirmed wall.",
        "Keep a named draft opening only when it is visible. Add only visible openings using the shape below.",
        "Coordinates start at A on the left and at grade. Values are fractions of wall width and fitted height.",
        "Set complete_layout to true only when the entire wall is visible. Hidden areas can use the existing fallback.",
        "Set fill_unobserved_openings to false to leave hidden areas blank when the fallback adds unsupported windows.",
        "Use the photos for visible form, proportions and detail. GIS provides wall position and grade. LiDAR checks scale and roof heights.",
        "Use the fitted height in packet.json as the editing scale. If the photos show a conflicting roof or story profile, record the mismatch and hold for a shell correction.",
        "For a confirmed wall, image_id can select either packet view. For a hold, leave the opening lists empty.",
        "The optional finish_hex and accent_hex fields take six-digit colors. Report complex roof changes in notes.",
        "", '`{"kind":"window","bounds_fraction":{"left":0.22,"bottom":0.58,"width":0.12,"height":0.18}}`',
        "", "## Walls", "",
    ]
    task.extend(f"- Row {wall['review_row']} / {wall['address'] or wall['building_id']} / `{wid}` / "
                f"{wall.get('prior_review') or 'Check wall identity and visible openings.'}"
                for wid, wall in packet["walls"].items())
    task.extend(["", "Run the batch on the owner machine after editing.", "",
                 f"`python -m tools.shockoe_facade_batch run {relative(folder)}`", ""])
    common.write_text(folder / "TASK.md", "\n".join(task))
    bundle = folder / "worker-packet.zip"
    with ZipFile(bundle, "w", ZIP_DEFLATED) as archive:
        evidence = [*identity_cards.values(), *reference_files]
        for name in ("TASK.md", "packet.json", "review.jpg", "edits.json", *(p.name for p in evidence)):
            archive.write(folder / name, arcname=name)
    return {"batch": relative(folder), "walls": len(choices), "review": relative(folder / "review.jpg"),
            "task": relative(folder / "TASK.md"), "worker_zip": relative(bundle)}


def normalize_review(packet, edits):
    if edits.get("packet_id") != packet["packet_id"] or set(edits["walls"]) != set(packet["walls"]):
        raise ValueError("Keep the packet ID and the exact set of wall IDs from edits.json.")
    passed = {}
    counts = dict(confirmed=0, hold=0, pending=0)
    for wid, edit in edits["walls"].items():
        status = edit["status"]
        if status not in counts:
            raise ValueError(f"Use confirmed, hold, or pending for {wid}.")
        counts[status] += 1
        if status == "pending":
            continue
        if not isinstance(edit["notes"], list) or not any(isinstance(n, str) and n.strip() for n in edit["notes"]):
            raise ValueError(f"Add a short evidence or hold note for {wid}.")
        if status == "hold":
            continue
        wall = packet["walls"][wid]
        sources = {view["image_id"]: view for view in wall["source_views"]}
        image_id = edit.get("image_id", wall["image_id"])
        if image_id not in sources:
            raise ValueError(f"Select an image ID from the packet for {wid}.")
        if any(key in edit and not HEX.fullmatch(str(edit[key])) for key in ("finish_hex", "accent_hex")):
            raise ValueError(f"Use a six-digit hex color for {wid}.")
        if edit.get("family", wall["family"]) not in {"rowhouse", "frame", "storefront", "warehouse", "large"}:
            raise ValueError(f"Use a façade family from the existing builder for {wid}.")
        if set(edit["keep"]) - wall["openings"].keys():
            raise ValueError(f"Unknown draft opening for {wid}.")
        passed[wid] = sources[image_id]
    return passed, counts


def read_packet(folder):
    if folder.parent != BATCHES:
        raise ValueError(f"Select a generated batch directly under {relative(BATCHES)}.")
    packet = common.read(folder / "packet.json")
    packet_id = packet["packet_id"]
    if packet_id != folder.name or packet_id != builder.key({k: v for k, v in packet.items() if k != "packet_id"})[:12]:
        raise ValueError("Batch packet was changed. Edit only edits.json.")
    if packet["snapshot"] != common.sha(MANIFEST):
        raise ValueError("GIS snapshot changed. Refresh the corridor evidence and prepare a new packet.")
    return packet


def run(args):
    folder = args.folder.resolve()
    packet = read_packet(folder)
    edits = common.read(folder / "edits.json")
    confirmed, counts = normalize_review(packet, edits)
    summary = {"batch": relative(folder), "edits_sha256": common.sha(folder / "edits.json"),
               "decisions": counts, "visual_review_required": bool(confirmed),
               "holds": {wid: edit["notes"] for wid, edit in edits["walls"].items() if edit["status"] == "hold"}}
    if not confirmed:
        return summary | {"status": "awaiting_review" if counts["pending"] else "held"}
    log_path = folder / "build.log"
    with log_path.open("w", encoding="utf-8") as log, redirect_stdout(log):
        compiled = compile_edits(folder / "packet.json", folder / "edits.json")
        observations = common.read(compiled)
        fitted = set(packet["roof_buildings"])
        roof_buildings = set()
        for wid, source in confirmed.items():
            observation = observations["walls"][wid]
            observation.update(image_ids=[source["image_id"]], attribution=source["attribution"])
            if "accent_hex" in edits["walls"][wid]:
                observation["accent_hex"] = edits["walls"][wid]["accent_hex"]
            wall = packet["walls"][wid]
            if wall["building_id"] in fitted:
                observation["roof_fit_m"] = wall["roof_m"]
                roof_buildings.add(wall["building_id"])
        common.write(compiled, observations)
        command = ["--area", "shockoe_bottom", "--look", "sketch", "--observations", str(compiled)]
        for wid in confirmed:
            command.extend(("--wall-id", wid))
        for building in sorted(roof_buildings):
            command.extend(("--fit-roof", building))
        plan = builder.main([*command, "--plan-only"])
        result = common.read(plan / "summary.json")
        if result["photo_guided_frontages"] != len(confirmed):
            raise ValueError(f"The planner accepted only {result['photo_guided_frontages']} of {len(confirmed)} "
                             f"confirmed walls. See {relative(plan / 'review-queue.json')}.")
        output = plan if args.plan_only else builder.main([*command, "--render"])
    summary |= {"status": "planned", "build_log": relative(log_path), "preview": relative(output),
                "photo_guided_walls": result["photo_guided_frontages"],
                "photo_guided_openings": result["photo_guided_openings"]}
    if args.plan_only:
        return summary
    rendered = common.read(output / "renders/report.json")
    if not rendered["passed"] or len(rendered["renders"]) != 2 * len(confirmed):
        raise ValueError("Godot did not produce a before and after view for every confirmed wall.")
    gate = subprocess.run([sys.executable, "tools/quality_gate.py", "--profile", "local", "--gate", "assets"],
                          cwd=ROOT, capture_output=True, text=True, timeout=60)
    common.write_text(folder / "assets.log", gate.stdout + gate.stderr)
    if gate.returncode:
        raise ValueError(f"Local asset gate failed. See {relative(folder / 'assets.log')}.")
    return summary | {"status": "preview_ready", "godot_views": len(rendered["renders"]),
                      "asset_gate": json.loads(gate.stdout)["report"],
                      "comparison": relative(output / "comparison.jpg")}


def record_run(folder, *, plan_only=False):
    result = run(argparse.Namespace(folder=folder, plan_only=plan_only))
    common.write(folder / "result.json", result)
    if result["status"] == "preview_ready":
        result["visual_review"] = visual_review(folder)
        common.write(folder / "result.json", result)
    return result


def advance(folder, *, retry=False):
    """Resume a prepared packet and return the next action for each outstanding wall."""
    folder = folder.resolve()
    packet = read_packet(folder)
    edits_path = folder / "edits.json"
    edited_hash = common.sha(edits_path)
    edits = common.read(edits_path)
    confirmed, counts = normalize_review(packet, edits)
    result_path = folder / "result.json"
    result = common.read(result_path) if result_path.is_file() else {}
    same_edits = result.get("edits_sha256") == edited_hash
    action = "reused"
    if not confirmed:
        action = "review_only"
        if not same_edits or result.get("status") not in {"held", "awaiting_review"}:
            result = record_run(folder)
    elif same_edits and result.get("status") == "preview_ready" and not retry:
        # Refresh against the actual render and reference fingerprints before presenting any export.
        try:
            visual_review(folder)
        except (KeyError, ValueError, TypeError, OSError) as error:
            result = {"status": "failed", "edits_sha256": edited_hash, "error": str(error)}
            common.write(result_path, result)
            action = "review_refresh_failed"
    elif not (same_edits and result.get("status") == "failed" and not retry):
        action = "rendered"
        try:
            result = record_run(folder)
        except (KeyError, ValueError, TypeError, OSError, subprocess.SubprocessError) as error:
            result = {"status": "failed", "edits_sha256": edited_hash, "error": str(error)}
            common.write(result_path, result)
            action = "render_failed"

    review = {}
    approved = {}
    if result["status"] == "preview_ready":
        review = common.read(folder / "visual-review.json")
        approved = common.read(folder / "approved-observations.json")["walls"]
    walls = {}
    for wid, edit in edits["walls"].items():
        entry = review.get(wid, {})
        pending_checks = incomplete_secondary_checks(entry)
        if edit["status"] == "pending":
            stage = "source_review"
            next_action = "Check the identity card, wall endpoints and visible openings."
        elif edit["status"] == "hold":
            stage = "evidence_repair"
            next_action = "Resolve the recorded obstruction or geometry issue before modeling this wall."
        elif result["status"] == "failed":
            stage = "build_repair"
            next_action = "Fix the recorded build error, then advance with --retry if the edits did not change."
        elif entry.get("identity") == "fail":
            stage = "alignment_repair"
            next_action = "Recheck the source viewpoint and GIS wall seam before transferring openings."
        elif entry.get("resemblance") == "fail":
            stage = "model_repair"
            next_action = "Fix the mismatch recorded in the visual review. Fit the main roof before rebuilding openings if the silhouette differs."
        elif wid in approved:
            stage = "ready_for_promotion"
            next_action = "Use this wall's refreshed approved observation in the integration review."
        elif entry.get("identity") == "pass" and entry.get("resemblance") == "pass" and pending_checks:
            stage = "secondary_visual_review"
            missing = ", ".join(pending_checks)
            next_action = f"Resolve and document {missing} in visual-review.json."
            if "detail_connections" in pending_checks:
                next_action += " Compare each visible feature with the render and repair missing or mismatched details."
        else:
            stage = "visual_review"
            next_action = "Compare the render with the source and record the visual decisions and secondary checks."
        walls[wid] = {
            "address": packet["walls"][wid]["address"], "stage": stage, "next_action": next_action,
            "notes": edit["notes"], "identity_evidence": entry.get("identity_evidence"),
            "appearance_evidence": entry.get("appearance_evidence"),
        }
    progress = {
        "batch": relative(folder), "snapshot": packet["snapshot"], "edits_sha256": edited_hash,
        "action": action, "decisions": counts, "build_status": result["status"], "error": result.get("error"),
        "comparison": result.get("comparison"),
        "approved_observations": relative(folder / "approved-observations.json") if approved else None,
        "walls": walls,
    }
    common.write(folder / "progress.json", progress)
    return progress


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    collect = sub.add_parser("prepare")
    collect.add_argument("--wall-id", action="append", default=[])
    collect.add_argument("--street")
    collect.add_argument("--limit", type=int, choices=range(1, 5), default=3)
    collect.add_argument("--evidence", type=Path, default=EVIDENCE)
    collect.add_argument("--fit-roof", action="append", default=[])
    verify = sub.add_parser("run")
    verify.add_argument("folder", type=Path)
    verify.add_argument("--plan-only", action="store_true")
    review = sub.add_parser("review", help="Compare each finished wall with its source and export passed observations")
    review.add_argument("folder", type=Path)
    review.add_argument("--export", action="store_true", help="Fail if no wall is eligible for promotion")
    resume = sub.add_parser("advance", help="Resume one or more batches and record their next actions")
    resume.add_argument("folders", nargs="+", type=Path)
    resume.add_argument("--retry", action="store_true", help="Rebuild after a code or model fix with unchanged edits")
    args = parser.parse_args()
    if args.command == "advance":
        reports = []
        for folder in args.folders:
            try:
                reports.append(advance(folder, retry=args.retry))
            except (KeyError, ValueError, TypeError, OSError, subprocess.SubprocessError) as error:
                reports.append({"batch": str(folder), "build_status": "failed", "error": str(error)})
        print(json.dumps({"batches": reports}, ensure_ascii=True))
        if any(report["build_status"] == "failed" for report in reports):
            parser.exit(1)
        return
    try:
        if args.command == "review":
            folder = args.folder.resolve()
            if folder.parent != BATCHES:
                raise ValueError("Choose a local worker batch.")
            result = visual_review(folder, export=args.export)
        elif args.command == "prepare":
            result = prepare(args)
        else:
            result = record_run(args.folder.resolve(), plan_only=args.plan_only)
    except (KeyError, ValueError, TypeError, OSError, subprocess.SubprocessError) as error:
        if args.command == "run" and args.folder.resolve().parent == BATCHES and args.folder.is_dir():
            common.write(args.folder / "result.json", {"status": "failed", "error": str(error)})
        parser.exit(1, f"Batch needs attention: {error}\n")
    print(json.dumps(result, ensure_ascii=True))


if __name__ == "__main__":
    main()
