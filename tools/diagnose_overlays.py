"""Measure how the cooked street network overlaps the runtime metro overlays.

Compares the cooked network edges (rounded-neighbourhood extension) with the
ways built at runtime by TargetAreaRoads/BroadStUS250Bridge (data/metro_drive.json),
reporting overlap length and surface height differences.
"""
import json
import math
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import prepare_richmond_free_drive as prep  # noqa: E402
from shapely.geometry import LineString, Point  # noqa: E402
from shapely.strtree import STRtree  # noqa: E402


def main():
    streets = prep.read_json(ROOT / "outputs/neighborhoods_extension/streets.json")
    nodes = {n["id"]: n["xz"] for n in streets["network"]["nodes"]}
    edges = streets["network"]["edges"]
    folder = ROOT / "outputs/rva_gis"
    manifest = prep.read_json(folder / "rva_gis_manifest.json")
    surface = prep.read_surface(folder, manifest)
    exp_folder = ROOT / "outputs/rva_gis_neighborhoods"
    exp_manifest = prep.read_json(exp_folder / "rva_gis_manifest.json")
    exp_surface = prep.read_surface(exp_folder, exp_manifest)
    preserve = prep.read_json(ROOT / "outputs/development/cache/streets.json")
    existing_extent = preserve.get("modeled_site_approach", {}).get("extent_en", list(surface.bounds))
    surface = prep.expanded_neighborhood_scope(surface, exp_surface, existing_extent)

    metro = prep.read_json(ROOT / "data/metro_drive.json")["ways"]
    covered = {int(edge["way"]) for edge in streets["network"].get("edges", [])}
    overlay = [w for w in metro if "ground" not in w and int(w["id"]) not in covered]
    print("overlay ways skipped because the cooked network covers them:",
          sum(1 for w in metro if "ground" not in w and int(w["id"]) in covered),
          "of", sum(1 for w in metro if "ground" not in w))
    overlay_lines = [LineString([(p[0], p[2]) for p in w["pts"]]) for w in overlay if len(w["pts"]) >= 2]
    tree = STRtree(overlay_lines)
    metro_id = {int(w["id"]): w for w in metro}

    def surface_y(x, z):
        return surface.height(x, -z)

    def metro_y(w, x, z, tol=6.0):
        pts = w["pts"]
        best = None
        for i in range(1, len(pts)):
            ax, az = pts[i - 1][0], pts[i - 1][2]
            bx, bz = pts[i][0], pts[i][2]
            dx, dz = bx - ax, bz - az
            l2 = dx * dx + dz * dz
            if l2 < 1e-9:
                continue
            t = max(0.0, min(1.0, ((x - ax) * dx + (z - az) * dz) / l2))
            px, pz = ax + t * dx, az + t * dz
            d = math.hypot(x - px, z - pz)
            if d <= tol and (best is None or d < best[0]):
                best = (d, pts[i - 1][1] + t * (pts[i][1] - pts[i - 1][1]), i - 1)
        return best

    total_len = 0.0
    overlap_len = 0.0
    by_name = Counter()
    overlap_by_name = Counter()
    diffs = []
    bracket = Counter()
    samples = []
    for e in edges:
        a, b = nodes[e["a"]], nodes[e["b"]]
        line = LineString([(a[0], a[1]), (b[0], b[1])])
        length = line.length
        total_len += length
        by_name[e["name"]] += length
        mid = line.interpolate(0.5, normalized=True)
        cand = tree.query(mid.buffer(8.0))
        hit_len = 0.0
        n = max(2, int(length / 4.0) + 1)
        for k in range(n):
            p = line.interpolate(k / (n - 1), normalized=True)
            best = None
            for idx in cand:
                w = overlay[int(idx)]
                r = metro_y(w, p.x, p.y, 12.0)
                if r and (best is None or r[0] < best[0]):
                    best = (r[0], r[1], w)
            if best is None or best[0] > 4.5:
                continue
            hit_len += length / (n - 1)
            d = best[1] - (surface_y(p.x, p.y) + 0.125)
            diffs.append((d, e["name"], p.x, p.y, best[2].get("hw"), best[2].get("br"), best[2].get("name")))
            if abs(d) <= 0.02:
                bracket["<=2cm"] += 1
            elif abs(d) <= 0.06:
                bracket["2-6cm"] += 1
            elif abs(d) <= 0.12:
                bracket["6-12cm"] += 1
            elif abs(d) <= 0.25:
                bracket["12-25cm"] += 1
            elif abs(d) <= 0.5:
                bracket["25-50cm"] += 1
            else:
                bracket[">50cm"] += 1
        if hit_len > 0:
            overlap_len += min(length, hit_len)
            overlap_by_name[e["name"]] += min(length, hit_len)

    print(f"cooked edges {len(edges)} length {total_len:.0f} m; within 4.5 m of a runtime overlay way: {overlap_len:.0f} m ({100*overlap_len/total_len:.1f}%)")
    print("bracket", dict(bracket))
    if diffs:
        diffs.sort()
        vals = [d[0] for d in diffs]
        print("overlay minus cooked road height: min %.3f p05 %.3f median %.3f p95 %.3f max %.3f" % (
            vals[0], vals[int(0.05 * len(vals))], vals[len(vals) // 2], vals[int(0.95 * len(vals))], vals[-1]))
        print("largest overlay above cooked:")
        for row in sorted(diffs, reverse=True)[:12]:
            print("  %+.2f m at (%.1f, %.1f) %s | overlay %s br=%s name=%s" % (row[0], row[2], row[3], row[1], row[4], row[5], row[6]))
        print("largest overlay below cooked:")
        for row in sorted(diffs)[:12]:
            print("  %+.2f m at (%.1f, %.1f) %s | overlay %s br=%s name=%s" % (row[0], row[2], row[3], row[1], row[4], row[5], row[6]))
    print("top streets covered by overlays:")
    for name, length in overlap_by_name.most_common(15):
        print("  %-32s %6.0f / %6.0f m" % (name, length, by_name[name]))

    # Metro ground ways vs cooked: are they the same roads as the cooked network?
    grounded = [w for w in metro if "ground" in w]
    print("metro ways with ground:", len(grounded))
    # way id matches with the cooked network
    cooked_ways = {int(e["way"]) for e in edges}
    print("cooked OSM ways", len(cooked_ways), "metro ways sharing a way id:", sum(int(w["id"]) in cooked_ways for w in metro),
          "of which overlay", sum(int(w["id"]) in cooked_ways and "ground" not in w for w in metro))


if __name__ == "__main__":
    main()
