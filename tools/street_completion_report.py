"""Build the street-completion defect inventory and resolution report.

Combines the before/after coverage audits with the in-engine runtime validation
report and writes one machine-readable JSON file and one Markdown summary.
"""

import argparse
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = "rva-street-completion-resolution-report/1"

RESOLUTIONS = {
    "missing_street_segment": "Resolved: the extended cook includes every intended edge with road, curb and sidewalk collision.",
    "missing_terrain": "Resolved: the 2 m surface grid and its terrain tiles cover the whole playable area.",
    "disconnected_intersection": "Resolved: all approaches and centres carry continuous road collision.",
    "sidewalk_gap": "Resolved: sidewalk bands follow every cooked street.",
    "road_without_terrain": "Resolved: no road face lies outside cooked terrain.",
    "road_elevation_discontinuity": "Only the documented exceptions remain; every other street is below the step and grade limits.",
}

DOCUMENTED_EXCEPTIONS = [
    {
        "id": "EX-01",
        "what": "East Main Street (OSM way 699605461) nominal OSM width is 14.7 m, wider than the preserved "
                "legacy East Main corridor road mesh baked into the base scene.",
        "effect": "A few road-width ray points at the outer edge of the nominal width land on the terrain "
                  "surface (layer 1) instead of the road layer (layer 2). Support collision exists and the "
                  "drive corridor is continuous.",
        "handling": "Counted as road_reference_over_support in the runtime report, not as missing collision.",
    },
    {
        "id": "EX-02",
        "what": "Steep but continuous streets: North 23rd Street and East Clay Street (grades about 25-30%).",
        "effect": "Elevation changes exceed 0.35 m per 2 m station without any break.",
        "handling": "Audit and runtime validator flag only real steps (> 1.0 m over 2 m) or grades above the "
                    "configured limit (audit max_grade 0.35; runtime step limit grade 0.36 with 2 m stations).",
    },
    {
        "id": "EX-03",
        "what": "Pre-existing authored overlays FreeDrive/ChurchHill/North26Surface (Church Hill photo track) "
                "and TargetAreaRoads (layer 16) lie above some road samples.",
        "effect": "Earlier runs reported road samples as buried; vertical column probes show the road sits "
                  "0.12-0.13 m above the terrain and the overlays are separate authored meshes. See EX-05 and "
                  "EX-06 for the measured overlap and the duplicate-overlay removal.",
        "handling": "Terrain collision is identified by streamer ancestry; overlays are preserved, not changed.",
    },
    {
        "id": "EX-04",
        "what": "Public OSM ways in the circle that are not ground streets: 46 bridge ways (river bridges, "
                "viaducts and rail overpasses, for example the Manchester Bridge, Robert E. Lee Memorial "
                "Bridge, Leigh Street Viaduct, East Broad Street bridges and Chamberlayne Avenue bridges; "
                "Broad Street is built by the authored Broad Street / US 250 corridor and the other river "
                "bridges by the runtime metro builders), 12 no-motor-access ways, 2 tunnel ways (North 13th "
                "Street 68.1 m, Shockoe Slip 28.0 m) and 1 layer-tagged way (West Main Street 28.0 m).",
        "effect": "Excluded from the ground street network by the pipeline (not ground streets or no motor "
                  "access). Ground bridges that connect to the street network stay cooked and get a deck "
                  "(see EX-07).",
        "handling": "Listed with reason and length under excluded_public_ways in the audit report. 24 "
                   "intended edges are skipped with reason not_connected_to_spawn (disconnected islands).",
    },
    {
        "id": "EX-05",
        "what": "Pre-existing authored North 26th Street photo-track surface (FreeDrive/ChurchHill/North26Surface, "
                "layer 2 road strip). It follows North 26th Street for about 1.1 km and sits above or below the "
                "cooked North 26th Street road.",
        "effect": "332 of the cooked road probes lie inside the 6 m photo-track strip: 306 have the strip above "
                  "the cooked road (0.025-0.487 m above), 13 have it below (0.025-0.184 m below) and 13 agree "
                  "within 0.025 m. The strip is the top drivable surface there.",
        "handling": "The photo track is preserved. The Free Drive regression check accepts the topmost "
                   "authored layer-2 overlay at a probe only when the cooked streamed road underneath still "
                   "matches the probe height within the same 0.025 m tolerance.",
    },
    {
        "id": "EX-07",
        "what": "Cooked bridge decks and bridge chains over a ground street. 49 bridge-flagged edges are cooked; "
                "46 sit on a graded deck plane between their chain heads (DEM grid nodes lifted to the deck, never "
                "below the DEM). Three bridge chains cross a ground street below them and keep the plain DEM drape: "
                "osm/way/185937323/0 (Shockoe Slip over East Canal Street), osm/way/267610383/0 and "
                "osm/way/267610385/0 (West Commerce Road over Semmes Avenue). The South 14th Street ramp chain "
                "(osm/way/76185594/1) keeps the higher DEM at a hump about 1 m above the straight deck line.",
        "effect": "12 audit defect points remain on these 4 bridge edges: Shockoe Slip 4 (delta 0.95-1.61 m, grade "
                  "0.51-0.87), West Commerce Road 7 (delta 0.82-1.32 m, grade 0.42-0.68), South 14th ramp 1 "
                  "(delta -1.13 m, grade 0.60). These are the true physical conflict between a bridge deck and the "
                  "street or terrain under it. Grade smoothing relaxed the nearby plain road approaches, which "
                  "reduced the 17 earlier points to 12. The runtime validator counts raised bridge probes as "
                  "bridge_deck_probes, not as floating or buried roads.",
        "handling": "Reported as documented exceptions, not hidden. Pure-deck setting was tried and rejected "
                    "earlier: it buried the South 14th ramp road up to 1 m under the terrain tiles (50 buried "
                    "runtime probes). Evidence: outputs/street-completion/circle/exception-evidence.json and "
                    "screenshots ex-07_Shockoe_Slip_185937323_0, ex-07_West_Commerce_Road_267610383_0, "
                    "ex-07_West_Commerce_Road_267610385_0, ex-07_Unnamed_public_street_76185594_1.",
    },
    {
        "id": "EX-08",
        "what": "DEM cliffs and steps on plain (non-bridge) streets: rail cuts, highway ramps and the river bluff. "
                "The 2 m DEM surface can jump several metres between two neighbouring grid nodes.",
        "effect": "Before this repair pass there were 134 audit defect points on 66 plain edges on 33 streets. "
                  "Localized grade smoothing (tools/prepare_richmond_free_drive.py, grade_smoothing_surface) "
                  "relaxed 61 flagged edges and their 4-hop street chains with a 0.32 grade limit and a 3 m "
                  "tapered shoulder, without changing the old terrain extent, lifted bridge nodes or the seam "
                  "edge. All 134 plain defects away from the old terrain border and bridge heads are resolved.",
        "handling": "Resolved in the cook. Remaining plain-street points are only the old terrain border (EX-12), "
                    "bridge-head fill (EX-11) and 3 isolated low-grade points (EX-13).",
    },
    {
        "id": "EX-09",
        "what": "Cached terrain tiles from the base scene. The streamer loads four prepared tiles from "
                "assets/rva_gis/terrain_cache (terrain_252_0, terrain_252_126, terrain_126_0, terrain_756_630) "
                "that apply authored edits to the DEM: the I-95 freeway cut, the Capitol lawn and the Libby Hill "
                "lawn (tools/bake_drive_terrain.gd, tools/i95_shockoe_viaduct.gd).",
        "effect": "The freeway cut used to lower terrain under North 14th Street beside the East Main corner, "
                  "giving 6 floating probes (1.5-1.8 m gap). The cut now protects 19,275 ground-level street "
                  "segments (width/2 + sidewalk + 0.6 m, bridges and the 8 freeway ways excluded) and the four "
                  "cached tiles were rebaked. The 6 floating probes are gone in the new runtime validation.",
        "handling": "Resolved by ground-street protection in _fit_freeway_cut and a windowed rebake of the four "
                    "cached tiles. The Capitol lawn and Libby Hill lawn edits and the true bridge decks are kept.",
    },
    {
        "id": "EX-10",
        "what": "Terrain seam between the old terrain rectangle and the expanded circle terrain. The old terrain "
                "vertices are kept exactly; the expanded DEM is blended over 24 m outside the old extent.",
        "effect": "The old linear blend matched the boundary height but not the old boundary slope, making a "
                  "kink of 0.084 m on 1 of 282 seam samples (limit 0.08 m). The blend now continues the old "
                  "boundary grid cells linearly with the same slope and a zero-slope weight "
                  "((1 - (d/24)^2)^2). Simulation gave 0 of 282 samples over the limit and maximum deviation "
                  "0.0592 m; the runtime validator confirms the result.",
        "handling": "Resolved in expanded_neighborhood_scope in tools/prepare_richmond_free_drive.py. The old "
                    "terrain inside the existing extent is unchanged.",
    },
    {
        "id": "EX-11",
        "what": "Bridge-head fill steps on 10 plain edges next to bridge edges: South Harrison Street, South "
                "7th Street, South Meadow Street (3 edges), South 4th Street, South Allen Avenue (2 edges), "
                "South 5th Street and South 3rd Street.",
        "effect": "Each has one audit point (delta 0.50-0.96 m, grade 0.35-0.93) where the ground street meets "
                  "the raised grid fill or lifted deck node of a bridge head 1-2 m away. The lifted bridge "
                  "nodes are protected to keep the true bridge deck elevations, so the short approach ramp "
                  "keeps a step above the 0.35 audit limit. Grade smoothing with lifted bridge nodes as "
                  "fixed anchors reduced the earlier 14 points to 10; the runtime 0.36 limit flags the subset "
                  "listed in the runtime report.",
        "handling": "Documented individually in exception-evidence.json, with one screenshot per edge "
                    "(screenshots/ex-11_*.png). No terrain was buried and no bridge deck height was changed.",
    },
    {
        "id": "EX-12",
        "what": "Old terrain border: streets that cross or run along the existing terrain rectangle, where the "
                "old terrain vertices must stay unchanged to protect the old tiles and the terrain seam: "
                "South 11th Street (2 points), Mayo Bridge (3 points on osm/way/1204470639/0 and "
                "osm/way/37957184/3) and Pear Street (1 point).",
        "effect": "6 audit points (delta 0.57-1.09 m, grade 0.37-0.76) lie inside the existing terrain extent "
                  "or within 7 m of its border. Grade smoothing protects the existing extent plus a 6 m margin, "
                  "so these points are unchanged from the base terrain.",
        "handling": "Documented as old-terrain constraint exceptions with evidence and screenshots "
                    "(screenshots/ex-12_*.png). Changing them would modify the existing terrain tiles or the "
                    "seam boundary.",
    },
    {
        "id": "EX-13",
        "what": "Isolated residual low-grade points at 3 plain edges away from bridges and the old terrain "
                "border: North 7th Street (delta -0.62 m, grade 0.374), North Lombardy Street (-0.75 m, 0.380) "
                "and Chamberlayne Avenue (-0.69 m, 0.356).",
        "effect": "Each is one audit point slightly above the 0.35 audit grade limit, at the outer boundary of "
                  "the 4-hop repair street chain where the relaxed profile meets the original DEM.",
        "handling": "Reported with evidence and screenshots (screenshots/ex-13_*.png); the streets stay "
                    "continuous and drivable.",
    },
    {
        "id": "EX-06",
        "what": "Pre-existing runtime metro road builders (TargetAreaRoads, BroadStUS250Bridge, I95ShockoeViaduct) "
                "build I-95, the Broad Street / US 250 corridor, motorway ramps and all metro ways outside the "
                "cooked network. 161 of those overlay ways used to duplicate cooked streets (60.5% of "
                "cooked street length, overlay up to 3.7 m above or 0.9 m below the cooked road).",
        "effect": "Two road meshes at different heights made lips, bumps and z-fighting on 60% of the "
                  "cooked streets.",
        "handling": "The scene records every OSM way the cooked network touches (world meta "
                   "cooked_street_ways, from network edges and network.covered_ways); TargetAreaRoads skips "
                   "those ways. In the earlier three-neighbourhood measurement the overlay overlap on cooked "
                   "length was 91 m of 48,746 m (0.2%), at the North 25th / Fairmount boundary roundabout. "
                   "In the circle run TargetAreaRoads built 179 overlay ways (26 bridges, 98 piers), "
                   "I95ShockoeViaduct 117 ways and BroadStUS250Bridge 54 ways; their ways are not cooked "
                   "streets. Overlay-only bridges, ramps and the authored Broad Street corridor stay in the "
                   "runtime builders.",
    },
]


def _load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


ROUTE_KEYS = ("completed", "distance_m", "sim_seconds", "max_speed_mps", "avg_speed_mps",
              "fall_events", "terrain_missing_ticks", "below_terrain_ticks",
              "road_support_failures", "road_center_missing_ticks", "stall_events",
              "attached_during", "attached_terrain_during", "attached_max_us_during", "max_tick_ms")


def _route_summary(routes):
    out = {}
    for name, row in routes.items():
        entry = {"label": row.get("label")}
        for key in ("out", "back"):
            leg = row.get(key, {})
            entry[key] = {k: leg.get(k) for k in ROUTE_KEYS}
        out[name] = entry
    return out


def _pct(value):
    return f"{float(value):.2f}%"


def build(args):
    before = _load(args.before)
    after = _load(args.after)
    runtime = _load(args.validation) if args.validation and Path(args.validation).is_file() else None
    b_sum, a_sum = before["summary"], after["summary"]
    inventory = []
    for category in sorted(set(b_sum.get("counts_by_category", {})) | set(a_sum.get("counts_by_category", {}))):
        b_count = int(b_sum.get("counts_by_category", {}).get(category, 0))
        a_count = int(a_sum.get("counts_by_category", {}).get(category, 0))
        inventory.append({
            "category": category,
            "before_count": b_count,
            "after_count": a_count,
            "resolved_count": max(0, b_count - a_count),
            "remaining_count": a_count,
            "resolution": RESOLUTIONS.get(category, "Resolved."),
            "status": "resolved" if a_count == 0 else "open",
        })
    report = {
        "schema": SCHEMA,
        "coverage": {
            "before": {
                "street_pct": b_sum.get("street_coverage_pct"),
                "street_pct_overall": b_sum.get("street_coverage_pct_overall"),
                "terrain_pct": b_sum.get("terrain_coverage_pct"),
                "missing_terrain_area_m2": b_sum.get("missing_terrain_area_m2"),
                "defects": b_sum.get("defect_count"),
                "cooked_road_chunks": b_sum.get("cooked_road_chunks"),
                "road_probes_in_package": b_sum.get("road_probes_in_package"),
            },
            "after": {
                "street_pct": a_sum.get("street_coverage_pct"),
                "street_pct_overall": a_sum.get("street_coverage_pct_overall"),
                "terrain_pct": a_sum.get("terrain_coverage_pct"),
                "missing_terrain_area_m2": a_sum.get("missing_terrain_area_m2"),
                "defects": a_sum.get("defect_count"),
                "cooked_road_chunks": a_sum.get("cooked_road_chunks"),
                "road_probes_in_package": a_sum.get("road_probes_in_package"),
            },
            "intended_edges": a_sum.get("intended_edges"),
            "passed": bool(a_sum.get("passed")),
        },
        "defect_inventory": inventory,
        "defect_totals": {
            "before": int(b_sum.get("defect_count", 0)),
            "after": int(a_sum.get("defect_count", 0)),
            "resolved": max(0, int(b_sum.get("defect_count", 0)) - int(a_sum.get("defect_count", 0))),
        },
        "excluded_public_ways": after.get("intended_excluded_public_ways", []),
        "excluded_public_ways_by_reason": after.get("excluded_public_ways_by_reason", {}),
        "documented_exceptions": DOCUMENTED_EXCEPTIONS,
        "exception_evidence": (_load(ROOT / "outputs/street-completion/circle/exception-evidence.json")
                               if (ROOT / "outputs/street-completion/circle/exception-evidence.json").is_file() else None),
        "runtime_validation": None,
    }
    if runtime is not None:
        streets = runtime.get("street_checks", {})
        junctions = runtime.get("junction_checks", {})
        terrain = runtime.get("terrain_checks", {})
        seams = runtime.get("seam_checks", {})
        routes = runtime.get("vehicle_routes", {})
        stress = runtime.get("high_speed_stress", {})
        walking = runtime.get("on_foot", {})
        report["runtime_validation"] = {
            "inputs": runtime.get("inputs"),
            "source_manifest_sha256": runtime.get("source_manifest_sha256"),
            "gis_extent_xz": runtime.get("gis_extent_xz"),
            "acceptance": runtime.get("acceptance"),
            "passed": runtime.get("passed"),
            "exit_code": runtime.get("exit_code"),
            "streets": {k: streets.get(k) for k in (
                "edges", "stations", "rays", "missing_road_collision", "road_reference_over_support",
                "road_reference_by_street", "road_without_terrain", "buried_road", "floating_road",
                "road_step", "max_road_terrain_gap_m", "max_grade")},
            "junctions": {k: junctions.get(k) for k in ("junctions", "rays", "missing")},
            "terrain": {k: terrain.get(k) for k in ("samples", "missing", "min_y", "max_y", "by_neighborhood")},
            "seams": {k: seams.get(k) for k in ("samples", "missing", "over_limit", "max_delta_m", "max_deviation_m")},
            "routes": _route_summary(routes),
            "high_speed_stress": stress,
            "targeted_high_speed": runtime.get("targeted_high_speed", {}),
            "on_foot": walking,
            "streaming": runtime.get("streaming"),
        }
    return report


def markdown(report):
    c = report["coverage"]
    lines = ["# Street completion: defect inventory and resolution report", "",
             "Generated by `tools/street_completion_report.py` from the before/after audits and the",
             "in-engine runtime validation report.", "",
             "## Coverage", "",
             "| Measure | Before | After |", "| --- | --- | --- |"]
    street_labels = list(dict.fromkeys(list(c['before']['street_pct']) + list(c['after']['street_pct'])))
    terrain_labels = list(dict.fromkeys(list(c['before']['terrain_pct']) + list(c['after']['terrain_pct'])))
    for label in street_labels:
        lines.append(f"| Street coverage, {label} | {_pct(c['before']['street_pct'].get(label, 0))} | {_pct(c['after']['street_pct'].get(label, 0))} |")
    if len(street_labels) > 1 or 'overall' in street_labels or c['before'].get('street_pct_overall') is not None:
        lines.append(f"| Street coverage, overall | {_pct(c['before']['street_pct_overall'])} | {_pct(c['after']['street_pct_overall'])} |")
    for label in terrain_labels:
        lines.append(f"| Terrain coverage, {label} | {_pct(c['before']['terrain_pct'].get(label, 0))} | {_pct(c['after']['terrain_pct'].get(label, 0))} |")
    lines.append(f"| Missing terrain area (m2) | {c['before']['missing_terrain_area_m2']} | {c['after']['missing_terrain_area_m2']} |")
    lines.append(f"| Defects | {c['before']['defects']} | {c['after']['defects']} |")
    lines.append("")
    lines += ["## Defect inventory", "", "| Category | Before | After | Resolution |", "| --- | ---: | ---: | --- |"]
    for row in report["defect_inventory"]:
        lines.append(f"| {row['category']} | {row['before_count']} | {row['after_count']} | {row['resolution']} |")
    t = report["defect_totals"]
    lines += ["", f"Total: {t['before']} before, {t['after']} after, {t['resolved']} resolved.", ""]
    lines += ["## Documented exceptions", ""]
    for ex in report["documented_exceptions"]:
        lines.append(f"- **{ex['id']}** {ex['what']} {ex['effect']} Handling: {ex['handling']}")
    evidence = report.get("exception_evidence") or {}
    if evidence.get("groups"):
        lines += ["", "## Exception evidence (individual locations)", "",
                  "| Exception | Street | Edge | Bridge | Points | Delta m | Grade | Old extent | Screenshot |",
                  "| --- | --- | --- | --- | ---: | --- | --- | --- | --- |"]
        for row in evidence["groups"]:
            deltas = ", ".join(str(p["delta_m"]) for p in row["points"])
            grades = ", ".join(str(p["grade"]) for p in row["points"])
            old = ", ".join("yes" if p["inside_old_extent"] else "no" for p in row["points"])
            lines.append(f"| {row['category']} | {row['street']} | {row['edge']} | {row['bridge']} | "
                         f"{row['count']} | {deltas} | {grades} | {old} | screenshots/{row['shot']}.png |")
    lines += ["", "## Excluded public ways (not ground roads)", ""]
    for row in report["excluded_public_ways"]:
        lines.append(f"- OSM way {row['osm_way']} {row['name']} ({row['highway']}): {row['reason']}, {row['length_m']} m")
    rv = report.get("runtime_validation")
    if rv:
        lines += ["", "## In-engine runtime validation", "",
                  f"- Result: passed = {rv['passed']}, exit code = {rv['exit_code']}",
                  f"- Scene manifest sha256: `{rv['source_manifest_sha256']}`",
                  f"- GIS extent xz: {rv['gis_extent_xz']}",
                  f"- Street rays: {rv['streets']['rays']} on {rv['streets']['stations']} stations, missing = {rv['streets']['missing_road_collision']}, "
                  f"reference over support = {rv['streets']['road_reference_over_support']}, road without terrain = {rv['streets']['road_without_terrain']}, "
                  f"buried = {rv['streets']['buried_road']}, floating = {rv['streets']['floating_road']}, steps = {rv['streets']['road_step']}",
                  f"- Junctions: {rv['junctions']['junctions']} junctions, {rv['junctions']['rays']} rays, missing = {rv['junctions']['missing']}",
                  f"- Terrain: {rv['terrain']['samples']} samples, missing = {rv['terrain']['missing']}, y range {rv['terrain']['min_y']} to {rv['terrain']['max_y']} m",
                  f"- Seams: {rv['seams']['samples']} samples, missing = {rv['seams']['missing']}, over limit = {rv['seams']['over_limit']}, "
                  f"max delta = {rv['seams']['max_delta_m']} m, max deviation = {rv['seams']['max_deviation_m']} m"]
        for name, row in rv["routes"].items():
            for key in ("out", "back"):
                leg = row[key]
                lines.append(f"- Route {name} {key} ({row['label']}): completed = {leg['completed']}, distance = {leg['distance_m']} m, "
                             f"sim = {leg['sim_seconds']} s, max speed = {leg['max_speed_mps']} m/s, falls = {leg['fall_events']}, "
                             f"terrain missing = {leg['terrain_missing_ticks']}, support failures = {leg['road_support_failures']}, "
                             f"cells attached = {leg['attached_during']} (terrain {leg['attached_terrain_during']})")
        stress = rv.get("high_speed_stress") or {}
        if stress:
            lines.append(f"- High-speed stress: completed = {stress.get('completed')}, distance = {stress.get('distance_m')} m, "
                         f"max speed = {stress.get('max_speed_mps')} m/s, falls = {stress.get('fall_events')}, "
                         f"terrain missing ticks = {stress.get('terrain_missing_ticks')}, support failures = {stress.get('road_support_failures')}, "
                         f"cells attached = {stress.get('attached_during')} (terrain {stress.get('attached_terrain_during')}, max attach {stress.get('attached_max_us_during')} us)")
        for name, row in (rv.get("targeted_high_speed") or {}).items():
            lines.append(f"- Targeted high-speed {name}: completed = {row.get('completed')}, distance = {row.get('distance_m')} m, "
                         f"max speed = {row.get('max_speed_mps')} m/s, falls = {row.get('fall_events')}, "
                         f"terrain missing ticks = {row.get('terrain_missing_ticks')}, support failures = {row.get('road_support_failures')}")
        walk = rv.get("on_foot") or {}
        if walk:
            lines.append(f"- On foot: completed = {walk.get('completed')}, exit by door = {walk.get('exit_by_door')}, distance = {walk.get('distance_m')} m, "
                         f"ticks = {walk.get('ticks')}, falls = {walk.get('fall_events')}, blocked = {walk.get('blocked_ticks')}, "
                         f"sidewalk ticks = {walk.get('sidewalk_hits')}, terrain missing = {walk.get('terrain_missing_ticks')}")
        lines += ["", "Acceptance flags:", ""]
        for key, value in (rv.get("acceptance") or {}).items():
            lines.append(f"- {key}: {value}")
    lines.append("")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, default=ROOT / "outputs/street-completion/before/audit.json")
    parser.add_argument("--after", type=Path, default=ROOT / "outputs/street-completion/after/audit.json")
    parser.add_argument("--validation", type=Path, default=ROOT / "outputs/street-completion/after/runtime-validation.json")
    parser.add_argument("--json", type=Path, default=ROOT / "outputs/street-completion/resolution-report.json")
    parser.add_argument("--markdown", type=Path, default=ROOT / "outputs/street-completion/resolution-report.md")
    args = parser.parse_args()
    report = build(args)
    args.json.parent.mkdir(parents=True, exist_ok=True)
    args.json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    args.markdown.write_text(markdown(report), encoding="utf-8")
    print(json.dumps({"json": str(args.json), "markdown": str(args.markdown),
                      "defect_totals": report["defect_totals"],
                      "after_passed": report["coverage"]["passed"]}, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
