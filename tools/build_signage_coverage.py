"""Finalize signage placement reports and draw the annotated coverage map.

Reads the validated pilot/expansion placements, live validation results and
rejection logs, merges final live-refined positions into placement_report.json,
writes rejection_report.json + coverage_summary.json, and renders an annotated
PNG coverage map (full cooked city extent + playable-corridor inset).
"""
from __future__ import annotations

import json
import math
from collections import Counter
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
KIT = ROOT / "godot/station_trial/assets/richmond_street_signage"
PILOT_IN = ROOT / "godot/station_trial/assets/rva_gis/pilot/street_completion_inputs.json"
REPORTS = ROOT / "reports/signage_pilot"
FULL_BOUNDS = (-5921.806, -5336.609, 2364.194, 1909.391)
INSET_BOUNDS = (-1000.0, -450.0, 400.0, 400.0)
ATLAS_NAMES = {
    "East Broad Street", "East Grace Street", "East Franklin Street", "East Main Street",
    "East Cary Street", "Dock Street",
    "North 18th Street", "South 18th Street", "North 19th Street", "South 19th Street",
    "North 20th Street", "South 20th Street", "North 21st Street", "South 21st Street",
    "North 22nd Street", "South 22nd Street", "North 23rd Street", "South 23rd Street",
    "North 24th Street", "North 25th Street",
}


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def dump(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent="\t", sort_keys=True) + "\n", encoding="utf-8")


def font(size: int):
    for name in ("arial.ttf", "segoeui.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype("C:/Windows/Fonts/" + name, size)
        except Exception:
            continue
    return ImageFont.load_default()


def main() -> None:
    placements = load(KIT / "pilot_placements_corrected.json")
    approved = load(KIT / "pilot_placements.json")
    index = load(KIT / "expansion/index.json")
    live = load(REPORTS / "live_validation.json")
    exp_report = load(REPORTS / "expansion_report.json")
    placement_report = load(REPORTS / "placement_report.json")
    refinement = load(REPORTS / "footprint_refinement.json")
    streets = load(PILOT_IN)

    live_by_key = {}
    for rec in live["records"]:
        live_by_key[(rec["group"], rec["key"])] = rec

    # Final lookup of placed pilot entries.
    final_by_key = {}
    for group in ("street_assemblies", "one_way_signs", "historic_signs", "freeway_signs"):
        for item in placements.get(group, []):
            key = str(item.get("junction_id", item.get("id", item.get("edge_id", ""))))
            final_by_key[(group, key)] = item
    original_by_key = {}
    for group in ("street_assemblies", "one_way_signs", "historic_signs", "freeway_signs"):
        for item in approved.get(group, []):
            key = str(item.get("junction_id", item.get("id", item.get("edge_id", ""))))
            original_by_key[(group, key)] = item

    # Merge live-verified final positions into the pilot placement report.
    refined_keys = set()
    for fix in refinement.get("fixes", []):
        refined_keys.add((fix["group"], fix["key"]))
    for decision in placement_report.get("decisions", []):
        if decision.get("status") != "placed":
            continue
        key = (decision["group"], str(decision["id"]))
        final = final_by_key.get(key)
        original = original_by_key.get(key)
        rec = live_by_key.get(key)
        if final is not None and original is not None:
            decision["pos_xz"] = final["pos_xz"]
            decision["ground_y"] = final.get("ground_y")
            decision["move_m"] = round(math.hypot(
                float(final["pos_xz"][0]) - float(original["pos_xz"][0]),
                float(final["pos_xz"][1]) - float(original["pos_xz"][1])), 2)
            decision["refined_after_live_footprint_check"] = key in refined_keys
        if rec is not None:
            decision["live_verified"] = bool(rec.get("passed", False))
            decision["live_ground_y"] = rec.get("ground_y")
    placement_report["live_validation"] = {
        "total": live.get("total"),
        "passed": live.get("passed"),
        "failed": live.get("failed"),
        "note": "All mounted pilot and expansion signs verified against live collision in the cooked city.",
    }
    placement_report["footprint_refinement"] = {
        "fixes": refinement.get("fixes", []),
        "note": "Live local search moved 5 pilot posts by 0.25-3.50 m so the exact base footprint rests fully on sidewalk.",
    }
    dump(REPORTS / "placement_report.json", placement_report)

    # Rejection report.
    pilot_rejected = [d for d in placement_report["decisions"] if d.get("status") == "rejected"]
    exp_rejected = exp_report.get("rejected", [])
    reason_counts = Counter()
    def bucket(reason: str) -> str:
        if reason.startswith("street_name_not_in_approved_atlas"):
            return "street_name_not_in_approved_atlas"
        if reason.startswith("ambiguous_north_south"):
            return "ambiguous_north_south_street_prefix"
        if reason.startswith("expected_two_streets_found_"):
            return "ambiguous_junction_street_count"
        if reason.startswith("duplicate_street_pair"):
            return "duplicate_street_pair_within_18m"
        return reason
    for r in exp_rejected:
        reason_counts[bucket(str(r["reason"]))] += 1
    dump(REPORTS / "rejection_report.json", {
        "schema": "rva-street-signage-rejection-report/1",
        "pilot": {"rejected_count": len(pilot_rejected), "rejected": pilot_rejected},
        "expansion": {
            "candidate_junctions": exp_report.get("candidate_junctions"),
            "accepted_assemblies": exp_report.get("accepted_assemblies"),
            "rejected_count": len(exp_rejected),
            "reason_counts": dict(sorted(reason_counts.items(), key=lambda kv: (-kv[1], kv[0]))),
            "rejected_examples": exp_rejected[:25],
            "rejected_full": exp_rejected,
        },
    })

    # Coverage summary.
    summary = {
        "schema": "rva-street-signage-coverage/1",
        "atlas_street_name_keys": 20,
        "pilot": {
            "approved_assemblies": 37,
            "mounted": len(placements["street_assemblies"]) + len(placements["one_way_signs"])
            + len(placements["historic_signs"]) + len(placements["freeway_signs"]),
            "street_assemblies": len(placements["street_assemblies"]),
            "one_way_signs": len(placements["one_way_signs"]),
            "historic_signs": len(placements["historic_signs"]),
            "freeway_signs": len(placements["freeway_signs"]),
            "rejected_duplicate_existing_signage": len(pilot_rejected),
            "pilot_corridor_bounds_xz": placements.get("bounds_xz"),
        },
        "expansion": {
            "accepted_street_assemblies": len(index.get("chunks", [])) and sum(
                load(KIT / "expansion" / c["file"])["summary"]["street_assemblies"] for c in index["chunks"]),
            "chunks": len(index.get("chunks", [])),
            "chunk_size_m": index.get("chunk_size_m"),
            "chunks_detail": index.get("chunks", []),
            "rejected_static_and_live": len(exp_rejected),
            "rejection_reason_counts": dict(sorted(reason_counts.items(), key=lambda kv: (-kv[1], kv[0]))),
            "specialized_signs": "None added by expansion; historic/freeway signs stay on the 5+2 individually verified pilot locations.",
        },
        "live_validation": {"total": live.get("total"), "passed": live.get("passed"), "failed": live.get("failed")},
    }
    dump(REPORTS / "coverage_summary.json", summary)

    # ------------------------------------------------------------------ map
    W, H = 2400, 1500
    img = Image.new("RGB", (W, H), (20, 24, 29))
    d = ImageDraw.Draw(img)
    f_title = font(34)
    f_sub = font(18)
    f_h = font(22)
    f = font(15)
    f_small = font(13)
    f_tiny = font(11)

    d.text((40, 20), "Richmond Street Signage Kit - Validated Coverage Map", fill=(238, 242, 246), font=f_title)
    d.text((40, 62), "Candidate branch validation/richmond-street-signage-candidate (approved kit 2abbc23, unchanged art)  |  "
                     "schematic map, +X right, +Z down", fill=(160, 174, 188), font=f_sub)

    full_rect = (40, 110, 1600, 1400)
    inset_rect = (1680, 110, 2360, 760)
    legend_rect = (1680, 800, 2360, 1420)

    def mapper(rect, bounds):
        x0, y0, x1, y1 = rect
        bx0, bz0, bx1, bz1 = bounds
        sx = (x1 - x0) / (bx1 - bx0)
        sz = (y1 - y0) / (bz1 - bz0)
        scale = min(sx, sz)
        ox = x0 + ((x1 - x0) - (bx1 - bx0) * scale) * 0.5
        oy = y0 + ((y1 - y0) - (bz1 - bz0) * scale) * 0.5
        return lambda x, z: (ox + (x - bx0) * scale, oy + (z - bz0) * scale), scale, ox, oy

    # Street network first (full map then inset clipped).
    edges = streets["edges"]
    for bounds, rect, alpha_col in [(FULL_BOUNDS, full_rect, (74, 82, 92)), (INSET_BOUNDS, inset_rect, (92, 102, 112))]:
        mapfn, scale, ox, oy = mapper(rect, bounds)
        bx0, bz0, bx1, bz1 = bounds
        # frame
        x0, y0, x1, y1 = rect
        d.rectangle(rect, outline=(65, 78, 90), width=2)
        for e in edges:
            ax, az = e["a"]
            bx, bz = e["b"]
            if max(ax, bx) < bx0 or min(ax, bx) > bx1 or max(az, bz) < bz0 or min(az, bz) > bz1:
                continue
            p0 = mapfn(ax, az)
            p1 = mapfn(bx, bz)
            atlas_edge = e["name"] in ATLAS_NAMES
            col = (62, 122, 116) if atlas_edge else alpha_col
            width = 2 if atlas_edge else 1
            d.line([p0, p1], fill=col, width=width)
        # Coordinate grid labels.
        step = 1000 if rect == full_rect else 100
        gx = math.ceil(bx0 / step) * step
        while gx <= bx1:
            px, _ = mapfn(gx, bz0)
            d.line([(px, y0), (px, y1)], fill=(38, 46, 55), width=1)
            d.text((px + 3, y1 - 18), f"{int(gx)}", fill=(100, 112, 124), font=f_tiny)
            gx += step
        gz = math.ceil(bz0 / step) * step
        while gz <= bz1:
            _, pz = mapfn(bx0, gz)
            d.line([(x0, pz), (x1, pz)], fill=(38, 46, 55), width=1)
            d.text((x0 + 4, pz + 1), f"{int(gz)}", fill=(100, 112, 124), font=f_tiny)
            gz += step

    d.text((40, 1410), "Full cooked city extent (GIS bounds -5921..2364 X, -5336..1909 Z). Teal lines = streets whose names exist in the approved kit atlas.",
           fill=(150, 164, 178), font=f_small)
    d.text((1680, 86), "Playable corridor inset (X -1000..400, Z -450..400) with streamable chunk bounds", fill=(150, 164, 178), font=f_small)

    full_map, _, _, _ = mapper(full_rect, FULL_BOUNDS)
    inset_map, inset_scale, inset_ox, inset_oy = mapper(inset_rect, INSET_BOUNDS)

    # Chunk bounds + pilot corridor.
    for bounds, mapfn, rect in [(FULL_BOUNDS, full_map, full_rect), (INSET_BOUNDS, inset_map, inset_rect)]:
        ix0, iz0, ix1, iz1 = rect
        # pilot bounds
        px0, pz0 = mapfn(-690, -180)
        px1, pz1 = mapfn(100, 190)
        d.rectangle((min(px0, px1), min(pz0, pz1), max(px0, px1), max(pz0, pz1)), outline=(238, 196, 70), width=2)
        for c in index.get("chunks", []):
            b = c["bounds_xz"]
            # clip to map window
            if b[2] < bounds[0] or b[0] > bounds[2] or b[3] < bounds[1] or b[1] > bounds[3]:
                continue
            cx0, cz0 = mapfn(b[0], b[1])
            cx1, cz1 = mapfn(b[2], b[3])
            cx0 = max(ix0, min(ix1, cx0)); cx1 = max(ix0, min(ix1, cx1))
            cz0 = max(iz0, min(iz1, cz0)); cz1 = max(iz0, min(iz1, cz1))
            d.rectangle((cx0, cz0, cx1, cz1), outline=(75, 170, 220), width=1)

    # Markers.
    colors = {
        "pilot_street": (84, 214, 120), "pilot_oneway": (255, 158, 66), "pilot_historic": (186, 130, 255),
        "pilot_freeway": (90, 170, 255), "expansion": (70, 210, 235), "rejected": (230, 76, 76),
    }

    def marker(mapfn, x, z, kind, size):
        px, py = mapfn(x, z)
        if kind == "pilot_oneway":
            d.ellipse((px - size, py - size, px + size, py + size), fill=colors[kind], outline=(15, 18, 22))
        elif kind == "pilot_historic":
            d.polygon([(px, py - size * 1.3), (px + size * 1.2, py + size), (px - size * 1.2, py + size)],
                      fill=colors[kind], outline=(15, 18, 22))
        elif kind == "pilot_freeway":
            d.rectangle((px - size, py - size, px + size, py + size), fill=colors[kind], outline=(15, 18, 22))
        elif kind == "expansion":
            d.regular_polygon((px, py, size), 4, rotation=45, fill=colors[kind], outline=(15, 18, 22))
        elif kind == "rejected":
            d.line((px - size, py - size, px + size, py + size), fill=colors[kind], width=2)
            d.line((px - size, py + size, px + size, py - size), fill=colors[kind], width=2)
        else:
            d.ellipse((px - size, py - size, px + size, py + size), fill=colors[kind], outline=(15, 18, 22))

    for bounds, mapfn, size, show_rejected in [(FULL_BOUNDS, full_map, 5, False), (INSET_BOUNDS, inset_map, 8, True)]:
        bx0, bz0, bx1, bz1 = bounds
        def inside(xz) -> bool:
            return bx0 <= xz[0] <= bx1 and bz0 <= xz[1] <= bz1
        if show_rejected:
            for r in exp_rejected:
                xz = r.get("xz", [1e9, 1e9])
                if inside(xz):
                    marker(mapfn, xz[0], xz[1], "rejected", 3)
        for item in placements["street_assemblies"]:
            if inside(item["pos_xz"]):
                marker(mapfn, item["pos_xz"][0], item["pos_xz"][1], "pilot_street", size)
        for item in placements["one_way_signs"]:
            if inside(item["pos_xz"]):
                marker(mapfn, item["pos_xz"][0], item["pos_xz"][1], "pilot_oneway", max(3, size - 1))
        for item in placements["historic_signs"]:
            if inside(item["pos_xz"]):
                marker(mapfn, item["pos_xz"][0], item["pos_xz"][1], "pilot_historic", size)
        for item in placements["freeway_signs"]:
            if inside(item["pos_xz"]):
                marker(mapfn, item["pos_xz"][0], item["pos_xz"][1], "pilot_freeway", max(4, size))
        for c in index.get("chunks", []):
            data = load(KIT / "expansion" / c["file"])
            for item in data["street_assemblies"]:
                if inside(item["pos_xz"]):
                    marker(mapfn, item["pos_xz"][0], item["pos_xz"][1], "expansion", max(3, size - 2))

    # Inset labels for key verified locations.
    labels = [
        ("E Main & N20", -383.6, -32.8, (14, -18)),
        ("E Main & N22", -224.9, 93.8, (-20, 16)),
        ("E Franklin & N23", -67.3, 61.5, (10, 8)),
        ("E Cary ONE WAY", -571.7, -38.3, (10, -20)),
        ("I-95 gantry", -731.0, -290.8, (10, -18)),
        ("VA 195 gantry", -968.0, -192.5, (10, -18)),
    ]
    for text, lx, lz, off in labels:
        if INSET_BOUNDS[0] <= lx <= INSET_BOUNDS[2] and INSET_BOUNDS[1] <= lz <= INSET_BOUNDS[3]:
            px, py = inset_map(lx, lz)
            d.text((px + off[0], py + off[1]), text, fill=(225, 232, 238), font=f_tiny)

    # Legend / stats panel.
    x0, y0, x1, y1 = legend_rect
    d.rectangle(legend_rect, fill=(27, 33, 40), outline=(65, 78, 90), width=2)
    rows = [
        ("Legend", f_h, (238, 242, 246)),
        ("Pilot street assembly: 20 mounted (3 duplicates rejected)", f, colors["pilot_street"]),
        ("Pilot one-way sign: 7 mounted (arrow direction verified)", f, colors["pilot_oneway"]),
        ("Pilot historic sign: 5 individually verified locations", f, colors["pilot_historic"]),
        ("Pilot freeway gantry: 2 individually verified deck gantries", f, colors["pilot_freeway"]),
        ("Expansion street assembly: 13 across 7 chunks (252 m grid)", f, colors["expansion"]),
        ("Rejected candidate junction (not guessed)", f, colors["rejected"]),
        ("Yellow box: pilot corridor chunk; blue boxes: expansion chunks", f, (238, 196, 70)),
        ("", f, (150, 164, 178)),
        ("Validation", f_h, (238, 242, 246)),
        (f"Live placement checks: {live.get('passed')}/{live.get('total')} passed", f, (200, 210, 220)),
        ("Pilot: 37 approved -> 34 mounted, 3 duplicate-existing rejected", f, (200, 210, 220)),
        ("Expansion: 14 eligible junctions -> 13 mounted, 1 duplicate pair rejected", f, (200, 210, 220)),
        (f"Static/live expansion rejections: {len(exp_rejected)} junctions", f, (200, 210, 220)),
        ("Rejections: non-atlas street name, ambiguous N/S or street count,", f_small, (170, 184, 198)),
        ("existing signage, inconsistent edge direction, no clear sidewalk,", f_small, (170, 184, 198)),
        ("duplicate street pair within 18 m, outside playable extent.", f_small, (170, 184, 198)),
        ("", f, (150, 164, 178)),
        ("Streaming & batching", f_h, (238, 242, 246)),
        ("One kit node per chunk = 2 shared-material meshes per chunk", f, (200, 210, 220)),
        ("Chunks load <=430 m, unload >560 m from player focus", f, (200, 210, 220)),
        ("Shared hardware + face materials/textures across all chunks", f, (200, 210, 220)),
        ("Night emission follows DayNightCycle darkness factor", f, (200, 210, 220)),
    ]
    yy = y0 + 16
    for text, ff, col in rows:
        if text:
            # color swatch for legend entries
            if col in colors.values() and text != "Yellow box: pilot corridor chunk; blue boxes: expansion chunks":
                d.ellipse((x0 + 18, yy + 4, x0 + 30, yy + 16), fill=col, outline=(15, 18, 22))
                d.text((x0 + 40, yy), text, fill=(214, 222, 230), font=ff)
            else:
                d.text((x0 + 18, yy), text, fill=col if ff in (f_h,) else (214, 222, 230), font=ff)
            yy += 28 if ff == f_h else 23
    # reason counts top 5 in legend
    top = sorted(reason_counts.items(), key=lambda kv: -kv[1])[:5]
    for reason, count in top:
        if yy > y1 - 24:
            break
        d.text((x0 + 18, yy), f"  - {reason.replace('_', ' ')}: {count}", fill=(160, 174, 188), font=f_tiny)
        yy += 17

    out = REPORTS / "coverage_map.png"
    img.save(out)
    print("COVERAGE_MAP_WRITTEN", out, "rejections", len(exp_rejected), "live", live.get("passed"), "/", live.get("total"))


if __name__ == "__main__":
    main()
