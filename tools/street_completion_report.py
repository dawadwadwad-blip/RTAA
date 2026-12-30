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
        "what": "Cooked bridge decks. 49 bridge-flagged edges are in the cooked network (bridge ways that keep a "
                "connection to the spawn). 46 of them are graded on a flat deck plane between the DEM heights at "
                "the two heads of their bridge chain, so a bridge road does not dive into the river bed or rail "
                "cut under it. The DEM grid nodes inside each deck corridor are lifted to the deck plane, never "
                "below the DEM (lift up to 10.88 m over the river bed or rail cut); the unmodified grid still "
                "builds the terrain tiles, so a road set below the DEM would be buried under them.",
        "effect": "The bridge road and the surface under it agree exactly (max drape error 0.0003 m; worst 2 m "
                  "station delta on the 46 deck segments 0.626 m, worst grade 0.312). Three bridge chains cross a "
                  "ground street below them: osm/way/185937323/0 (Shockoe Slip over East Canal Street), "
                  "osm/way/267610383/0 and osm/way/267610385/0 (West Commerce Road over Semmes Avenue). One "
                  "surface can not hold both the deck and the street under it, so these three chains keep the "
                  "plain DEM drape and still show the DEM step at their ends: 16 audit defect points. One more "
                  "point is on the South 14th Street ramp chain (osm/way/76185594/1): the DEM there humps about "
                  "1 m above the straight deck line between the heads, and the surface keeps the higher DEM so "
                  "the road stays at or above the terrain (1.13 m step over one 2 m station, grade 0.595).",
        "handling": "The runtime validator counts bridge edges with a gap above 1.25 m as bridge_deck_probes and "
                    "does not count them as floating or stepping roads. The 17 audit defect points on these 4 "
                    "bridge edges are reported, not hidden. Setting the corridor nodes to the pure deck plane "
                    "was tried and rejected: it removed the 1 step but put the road up to 1 m below the terrain "
                    "tiles at the hump (50 buried runtime probes, 26-28 of them on the South 14th Street ramp "
                    "chain); that run is kept in outputs/street-completion/circle/deck_cut/.",
    },
    {
        "id": "EX-08",
        "what": "Remaining road_elevation_discontinuity defects are DEM cliffs on plain (non-bridge) streets: "
                "rail cuts, highway ramps and the river bluff. The 2 m DEM surface can jump several metres "
                "between two neighbouring grid nodes.",
        "effect": "134 audit defect points on 66 non-bridge edges on 33 streets (max 2 m station delta 2.25 m, "
                  "median 0.85 m, max grade 1.32; the same 134 points and 66 edges as before the bridge deck "
                  "work). The street is continuous and has full collision on every station; it only rises or "
                  "falls steeply where the DEM cliff crosses it.",
        "handling": "Reported as open defects in the audit. Not changed in this pass: the street follows the DEM "
                    "ground truth, and smoothing these edges would move roads away from the ground.",
    },
    {
        "id": "EX-09",
        "what": "Cached terrain tiles from the base scene. The streamer loads four prepared terrain tiles from "
                "assets/rva_gis/terrain_cache (terrain_252_0, terrain_252_126, terrain_126_0, terrain_756_630), "
                "which apply authored edits to the DEM: the I-95 freeway cut, the Capitol lawn and Libby Hill lawn "
                "(tools/bake_drive_terrain.gd).",
        "effect": "At the edge band of the cooked road (3.4 m from the centreline) beside the North 14th Street / "
                  "East Main Street corner, the freeway-cut tile terrain_252_0 is 1.5-1.8 m below the road (6 runtime "
                  "floating probes). The road is at the DEM height there (29.012 m at the first probe point, DEM "
                  "28.887 m); the source survey tile and the DEM agree.",
        "handling": "The authored terrain edit is preserved. Reported as floating_road in the runtime report; the "
                    "road mesh, collision and drive corridor are intact.",
    },
    {
        "id": "EX-10",
        "what": "Terrain seam samples between streamed terrain tiles. One sample on the west edge of the old "
                "terrain (Godot x -1377.81, z -284.01, a hillside) has a midpoint deviation of 0.084 m against "
                "the 0.08 m limit.",
        "effect": "chunk_seam_gaps_zero is false by 4 mm of deviation on 1 of 282 samples (max seam delta 0.634 m "
                  "over 1 m, which is a steep continuous slope, not a gap). The same boundary gave 1 sample in the "
                  "earlier three-neighbourhood run.",
        "handling": "Reported, not hidden. The seam is at the joint of the old base terrain and the new extension "
                    "terrain, which keeps the old vertices and blends the expanded DEM over 24 m.",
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
