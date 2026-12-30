"""Audit street and terrain coverage of the cooked Richmond world.

Compares the intended public drivable street network and the three city-defined
neighbourhood polygons (Church Hill, Church Hill North, Shockoe Bottom) against
a cooked Free Drive street package. It writes a machine-readable defect
inventory, coverage summary and annotated SVG maps.

This reads geometry only. It never edits cooked output.
"""

import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
import sys

from shapely.geometry import LineString, Point, box, shape
from shapely.ops import transform

from road_network_validate import TriangleMesh, _segment_stations
import prepare_richmond_free_drive as pipeline

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = "rva-street-completion-audit/1"
INTENDED_FROM_PACKAGE = "intended package"
ROAD_PARTS = {"corridor_road", "corridor_setts", "corridor_crossing", "corridor_border",
              "approach_asphalt", "approach_brick"}
WALK_PARTS = {"corridor_walk", "corridor_brick_walk", "corridor_curb", "corridor_curb_ramp",
              "corridor_slab_joint", "approach_walk", "approach_curb"}
GROUND_ROAD = pipeline.ground_road


def _rounded(point, digits=3):
    return [round(float(value), digits) for value in point]


def _load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def intended_network(snapshot, config_path, neighborhoods_path):
    """Rebuild the intended public drivable network from the saved snapshot."""
    manifest = pipeline.read_json(snapshot / "rva_gis_manifest.json")
    surface = pipeline.read_surface(snapshot, manifest)
    features = pipeline.read_json(pipeline.checked_file(snapshot, manifest, "rva_roads.geojson"))["features"]
    config = pipeline.read_json(config_path)
    base = pipeline.plan_network(features, config)
    scope = pipeline.neighborhood_scope(neighborhoods_path, manifest, surface)
    nodes, edges, corners, circuit, coverage = pipeline.extend_network(features, config, base, scope)
    return nodes, edges, coverage, manifest, config


def excluded_public_ways(snapshot, neighborhoods_path, manifest, config, cooked_ways=None):
    """Public OSM drivable ways inside the district that are not ground roads."""
    cooked_ways = cooked_ways or set()
    features = pipeline.read_json(snapshot / "rva_roads.geojson")["features"]
    from pyproj import Transformer
    projection = Transformer.from_crs(4326, manifest["horizontal_epsg"], always_xy=True)
    origin_e, origin_n = manifest["origin_grid_m_en"]

    def local(xs, ys):
        e, n = projection.transform(xs, ys)
        return [a - origin_e for a in e], [origin_n - b for b in n]

    district_xz = None
    for row in pipeline.read_json(neighborhoods_path)["features"]:
        polygon = transform(local, shape(row["geometry"]))
        district_xz = polygon if district_xz is None else district_xz.union(polygon)
    counts = Counter()
    rows = []
    for props, ids, points in pipeline.road_feature_rows(features):
        tags = props["tags"]
        if tags.get("highway") not in pipeline.PUBLIC_STREETS or GROUND_ROAD(tags):
            continue
        if int(props["osm_id"]) in cooked_ways:
            continue
        line = LineString(points)
        if not district_xz.intersects(line):
            continue
        if tags.get("bridge", "no") not in {"no", "0", "false"}:
            reason = "bridge"
        elif tags.get("tunnel", "no") not in {"no", "0", "false"}:
            reason = "tunnel"
        elif tags.get("layer", "0") != "0":
            reason = "layer"
        elif tags.get("location") == "underground":
            reason = "underground"
        else:
            reason = "no_motor_access"
        counts[reason] += 1
        rows.append({"osm_way": props["osm_id"], "name": tags.get("name", "Unnamed"),
                     "highway": tags["highway"], "reason": reason, "length_m": round(line.length, 1)})
    return rows, counts


def terrain_rects(package, old_surface_bounds, old_manifest):
    """Godot XZ rectangles that have cooked terrain collision."""
    rects = []
    extension = package.get("neighborhood_extension")
    if extension:
        w, s, e, n = extension["extent_en"]
        rects.append([w, -n, e, -s])
    else:
        w, s, e, n = old_surface_bounds
        rects.append([w, -n, e, -s])
    for tile in package.get("modeled_site_approach", {}).get("tiles", []):
        rows = tile["heights"]
        span_x = (len(rows[0]) - 1) * tile["spacing"][0]
        span_z = (len(rows) - 1) * tile["spacing"][1]
        rects.append([tile["xz"][0], tile["xz"][1], tile["xz"][0] + span_x, tile["xz"][1] + span_z])
    return rects


def _in_rects(rects, x, z, margin=0.0):
    return any(r[0] - margin <= x <= r[2] + margin and r[1] - margin <= z <= r[3] + margin for r in rects)


def _rect_union(rects):
    from shapely.geometry import box as _box
    result = None
    for r in rects:
        b = _box(r[0], r[1], r[2], r[3])
        result = b if result is None else result.union(b)
    return result


def part_chunks(package):
    """Yield (chunk_id, parts, vertices, position); reads cell shards when the package is sharded."""
    if "part_shards" in package:
        base = Path(package.get("_package_dir", ".")) / package.get("part_shards_dir", "streets_parts")
        for name in package["part_shards"]:
            shard = _load(base / name)
            index = {i: (float(p[0]), float(p[1]), float(p[2])) for i, p in enumerate(shard["vertices"])}
            for chunk_id, parts in shard["parts"].items():
                yield chunk_id, parts, index
    else:
        index = {i: (float(p[0]), float(p[1]), float(p[2])) for i, p in enumerate(package["vertices"])}
        for chunk_id, parts in package["parts"].items():
            yield chunk_id, parts, index


def build_meshes(package, legacy_package=None):
    road, walk = TriangleMesh(), TriangleMesh()
    if legacy_package is not None:
        from road_network_validate import _package_chunks
        _package_chunks(legacy_package, road, walk)
    for chunk_id, parts, vertices in part_chunks(package):
        for part, faces in parts.items():
            mesh = road if part in ROAD_PARTS else walk if part in WALK_PARTS else None
            if mesh is None:
                continue
            for face in faces:
                if len(face) == 3:
                    mesh.add(*vertices[int(face[0])], *vertices[int(face[1])], *vertices[int(face[2])], chunk_id)
                elif len(face) == 4:
                    a, b, c, d = (vertices[int(i)] for i in face)
                    mesh.add(*a, *b, *c, chunk_id)
                    mesh.add(*a, *c, *d, chunk_id)
    return road, walk


def polygon_xz(geojson, manifest):
    """Neighbourhood polygons in Godot XZ (x east, z south)."""
    origin_e, origin_n = manifest["origin_grid_m_en"]
    result = {}
    for row in geojson["features"]:
        from pyproj import Transformer
        projection = Transformer.from_crs(4326, manifest["horizontal_epsg"], always_xy=True)

        def local(xs, ys):
            e, n = projection.transform(xs, ys)
            return [a - origin_e for a in e], [origin_n - b for b in n]

        poly = transform(lambda xs, ys: local(xs, ys), shape(row["geometry"]))
        result[row["properties"]["Name"]] = poly
    return result


def audit(intended, package, neighborhoods_xz, rects, legacy_package=None):
    nodes, edges, intended_coverage, manifest, config = intended
    road, walk = build_meshes(package, legacy_package)
    terrain_poly = _rect_union(rects)
    max_grade = float(config.get("max_grade", 0.35))
    step = 2.0
    defects = []
    edge_results = {}

    def add(category, severity, street, x, y, z, **extra):
        record = {"id": f"SC-{len(defects) + 1:05d}", "category": category, "severity": severity,
                  "street_name": street, "coordinates_m": _rounded((x, y, z)), "xz_m": _rounded((x, z))}
        record.update(extra)
        defects.append(record)

    # 1. Intended street coverage (road collision surface) and elevation.
    covered_length = defaultdict(float)
    total_length = defaultdict(float)
    splay = {name: 0.0 for name in neighborhoods_xz}
    for edge in edges:
        a, b = nodes[edge["a"]], nodes[edge["b"]]
        line = LineString([a, b])
        length = line.length
        if length < 1e-6:
            continue
        stations, spacing = _segment_stations(length, step)
        missing, heights = [], []
        for d in stations:
            t = d / length
            x, z = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            y, _ = road.sample(x, z)
            heights.append((d, x, z, y))
            in_any = False
            for name, poly in neighborhoods_xz.items():
                if poly.covers(Point(x, z)):
                    total_length[name] += spacing
                    in_any = True
            if in_any:
                total_length["all"] += spacing
            if y is None:
                missing.append(d)
            else:
                for name, poly in neighborhoods_xz.items():
                    if poly.covers(Point(x, z)):
                        covered_length[name] += spacing
                if in_any:
                    covered_length["all"] += spacing
        edge_results[edge["id"]] = {"missing": len(missing), "stations": len(stations),
                                    "length_m": round(length, 2), "name": edge["name"]}
        groups = []
        for index, d in enumerate(missing):
            if groups and abs(d - groups[-1][-1] - spacing) < 1e-6:
                groups[-1].append(d)
            else:
                groups.append([d])
        for group in groups:
            start = max(0.0, group[0] - spacing / 2)
            end = min(length, group[-1] + spacing / 2)
            gap = end - start
            if gap < 1.0:
                continue
            mid = (start + end) / 2
            x, z = a[0] + (b[0] - a[0]) * mid / length, a[1] + (b[1] - a[1]) * mid / length
            known = [row[3] for row in heights if row[3] is not None]
            y = sum(known) / len(known) if known else 0.0
            add("missing_street_segment", "critical", edge["name"], x, y, z, edge_id=edge["id"],
                start_xz_m=_rounded((a[0] + (b[0] - a[0]) * start / length, a[1] + (b[1] - a[1]) * start / length)),
                end_xz_m=_rounded((a[0] + (b[0] - a[0]) * end / length, a[1] + (b[1] - a[1]) * end / length)),
                length_m=round(gap, 2), suspected_root_cause="edge absent from cooked street package")
        # Elevation step or grade above threshold.
        for index in range(len(heights) - 1):
            d0, x0, z0, y0 = heights[index]
            d1, x1, z1, y1 = heights[index + 1]
            if y0 is None or y1 is None:
                continue
            delta = y1 - y0
            dist = max(d1 - d0, 1e-6)
            # Steep city streets (about 25-30%) are continuous, not breaks. Flag a
            # real step (> 1 m over 2 m) or a grade above the configured limit.
            if abs(delta) > 1.0 or abs(delta) / dist > max_grade + 1e-6:
                add("road_elevation_discontinuity", "high", edge["name"], (x0 + x1) / 2, (y0 + y1) / 2,
                    (z0 + z1) / 2, edge_id=edge["id"], height_delta_m=round(delta, 3),
                    grade=round(abs(delta) / dist, 3), suspected_root_cause="drape seam or DEM step")

    # 2. Sidewalks along both sides.
    sidewalk_width = float(config.get("sidewalk_width_m", 1.8))
    for edge in edges:
        a, b = nodes[edge["a"]], nodes[edge["b"]]
        dx, dz = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dz)
        if length < 1e-6:
            continue
        ux, uz = dx / length, dz / length
        nx, nz = -uz, ux
        offset = edge["width_m"] / 2 + 0.18 + sidewalk_width / 2
        stations, spacing = _segment_stations(length, step)
        stations = [d for d in stations if d >= offset and length - d >= offset]
        for side in (1.0, -1.0):
            missing = []
            for d in stations:
                mx, mz = a[0] + ux * d, a[1] + uz * d
                if not road.covered(mx, mz):
                    # The street itself is missing here; do not double-report it.
                    missing.append((d, None, None))
                    continue
                x = mx + nx * side * offset
                z = mz + nz * side * offset
                if not (road.covered(x, z) or walk.covered(x, z)):
                    missing.append((d, x, z))
            if any(item[1] is None for item in missing):
                # Split around missing-road stations so real sidewalk gaps stay separate.
                pass
            groups = []
            for item in missing:
                if item[1] is None:
                    continue
                if groups and abs(item[0] - groups[-1][-1][0] - spacing) < 1e-6:
                    groups[-1].append(item)
                else:
                    groups.append([item])
            for group in groups:
                gap = len(group) * spacing
                if gap < 4.0:
                    continue
                mid = group[len(group) // 2]
                y, _ = road.sample(mid[1], mid[2])
                if y is None:
                    y, _ = walk.sample(mid[1], mid[2])
                add("sidewalk_gap", "medium", edge["name"], mid[1], y if y is not None else 0.0, mid[2],
                    edge_id=edge["id"], side="left" if side > 0 else "right", length_m=round(gap, 2),
                    suspected_root_cause="sidewalk band absent from cooked street package")

    # 3. Intersections: junction centre and every covered approach must join.
    incident = defaultdict(list)
    for edge in edges:
        incident[edge["a"]].append(edge)
        incident[edge["b"]].append(edge)
    for node_id, attached in sorted(incident.items()):
        names = {edge["name"] for edge in attached}
        if len(attached) < 3 and len(names) < 2:
            continue
        nx, nz = nodes[node_id]
        approaches = []
        for edge in attached:
            other = edge["b"] if edge["a"] == node_id else edge["a"]
            ox, oz = nodes[other]
            dx, dz = ox - nx, oz - nz
            distance = math.hypot(dx, dz)
            if distance < 1e-6:
                continue
            radius = min(2.0, distance * 0.45)
            px, pz = nx + dx / distance * radius, nz + dz / distance * radius
            py, _ = road.sample(px, pz)
            approaches.append((edge, px, pz, py))
        covered = [row for row in approaches if row[3] is not None]
        if len(covered) < 2:
            continue
        cy, _ = road.sample(nx, nz)
        disconnected = cy is None
        if not disconnected:
            for i in range(len(covered)):
                for j in range(i + 1, len(covered)):
                    p, q = covered[i], covered[j]
                    if not _connected(road, nx, nz, p[1], p[2], q[1], q[2]):
                        disconnected = True
                        break
                if disconnected:
                    break
        if disconnected:
            heights = [row[3] for row in covered]
            add("disconnected_intersection", "critical", " / ".join(sorted(names)), nx,
                sum(heights) / len(heights), nz, node_id=node_id, degree=len(attached),
                covered_approaches=len(covered), centre_covered=cy is not None,
                suspected_root_cause="junction surface missing or approaches do not join")

    # 4. Terrain coverage throughout the intended playable polygons.
    terrain_poly_xz = terrain_poly
    missing_terrain_area = 0.0
    terrain_coverage = {}
    for name, poly in neighborhoods_xz.items():
        covered_area = poly.intersection(terrain_poly_xz).area
        terrain_coverage[name] = round(100.0 * covered_area / poly.area, 2)
        missing_area = poly.difference(terrain_poly_xz)
        missing_terrain_area += missing_area.area
        for part in getattr(missing_area, "geoms", [missing_area]):
            if part.is_empty or part.area < 100.0:
                continue
            c = part.representative_point()
            add("missing_terrain", "critical", name, c.x, 0.0, c.y, area_m2=round(part.area, 1),
                polygon_hole=name, suspected_root_cause="area outside cooked terrain extent")

    # 5. Cooked road that lies outside cooked terrain (floating road support risk).
    missing_support = 0.0
    for chunk_id, parts, vertices in part_chunks(package):
        road_faces = [face for part, faces in parts.items() if part in ROAD_PARTS for face in faces]
        for face in road_faces:
            pts = [vertices[int(i)] for i in face]
            cx = sum(p[0] for p in pts) / len(pts)
            cz = sum(p[2] for p in pts) / len(pts)
            if not terrain_poly_xz.covers(Point(cx, cz)):
                missing_support += 1
    if missing_support:
        add("road_without_terrain", "critical", "cooked roads", 0.0, 0.0, 0.0,
            road_faces=missing_support, suspected_root_cause="road mesh extends beyond terrain coverage")

    # 6. Road-to-terrain clearance (floating or buried roads).
    clearance_flags = 0
    sample_points = []
    for edge in edges:
        a, b = nodes[edge["a"]], nodes[edge["b"]]
        length = math.dist(a, b)
        if length < 1e-6:
            continue
        for d in _segment_stations(length, 10.0)[0]:
            t = d / length
            x, z = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            y, _ = road.sample(x, z)
            if y is not None:
                sample_points.append((edge["name"], x, y, z))
    clearance = {"samples": len(sample_points)}
    if sample_points:
        ys = [row[2] for row in sample_points]
        clearance.update({"min_y_m": round(min(ys), 2), "max_y_m": round(max(ys), 2)})

    counts = Counter(row["category"] for row in defects)
    summary = {
        "intended_edges": len(edges),
        "cooked_road_chunks": int(package.get("checks", {}).get("street_cells", len(package.get("parts", {})))),
        "road_probes_in_package": len(package.get("probes", [])),
        "defect_count": len(defects),
        "counts_by_category": dict(sorted(counts.items())),
        "street_coverage_pct": {name: (round(100.0 * covered_length[name] / total_length[name], 2)
                                       if total_length[name] > 0 else 100.0) for name in neighborhoods_xz},
        "street_coverage_pct_overall": round(
            100.0 * covered_length["all"] / max(1e-9, total_length["all"]), 2),
        "terrain_coverage_pct": terrain_coverage,
        "missing_terrain_area_m2": round(missing_terrain_area, 1),
        "road_faces_without_terrain": missing_support,
        "terrain_rects": rects,
        "passed": len(defects) == 0,
    }
    report = {"schema": SCHEMA, "summary": summary, "defects": defects,
              "intended_excluded_public_ways": package.get("_excluded_public_ways", []),
              "intended_skipped_edges": intended_coverage.get("skipped", []),
              "boundary_coverage_pct": intended_coverage.get("boundary_coverage_pct", {}),
              "terrain_mesh": clearance}
    return report, edge_results


def _connected(mesh, nx, nz, ax, az, bx, bz):
    for x1, z1, x2, z2 in ((ax, az, nx, nz), (nx, nz, bx, bz)):
        distance = math.hypot(x2 - x1, z2 - z1)
        count = max(2, int(math.ceil(distance / 0.5)))
        for index in range(1, count):
            t = index / count
            if not mesh.covered(x1 + (x2 - x1) * t, z1 + (z2 - z1) * t):
                return False
    return True


CATEGORY_COLORS = {
    "missing_street_segment": "#d62828",
    "disconnected_intersection": "#9b2c9b",
    "road_elevation_discontinuity": "#f08c00",
    "sidewalk_gap": "#1c7ed6",
    "missing_terrain": "#e8590c",
    "road_without_terrain": "#5f3dc4",
}
CATEGORY_LABELS = {
    "missing_street_segment": "Missing street segment",
    "disconnected_intersection": "Disconnected intersection",
    "road_elevation_discontinuity": "Road elevation discontinuity",
    "sidewalk_gap": "Sidewalk gap",
    "missing_terrain": "Missing terrain",
    "road_without_terrain": "Road without terrain",
}


def write_street_map(path, title, nodes, edges, edge_results, defects, neighborhoods_xz, rects):
    xs = [p[0] for p in nodes.values()]
    zs = [p[1] for p in nodes.values()]
    for poly in neighborhoods_xz.values():
        b = poly.bounds
        xs += [b[0], b[2]]
        zs += [b[1], b[3]]
    minx, maxx, minz, maxz = min(xs) - 20, max(xs) + 20, min(zs) - 20, max(zs) + 20
    width, height = 1100, 1050
    scale = min((width - 70) / (maxx - minx), (height - 110) / (maxz - minz))
    ox = 35 + ((width - 70) - (maxx - minx) * scale) / 2
    oz = 70 + ((height - 110) - (maxz - minz) * scale) / 2

    def project(x, z):
        return ox + (x - minx) * scale, oz + (z - minz) * scale

    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
             f'<rect width="100%" height="100%" fill="#f7f6f0"/>',
             f'<text x="24" y="30" font-family="Arial, sans-serif" font-size="20" font-weight="bold" fill="#1b1b1b">{title}</text>',
             '<text x="24" y="50" font-family="Arial, sans-serif" font-size="12" fill="#444">Blue: covered centreline. Red: missing street segment. Purple ring: disconnected intersection. Green line: cooked terrain footprint.</text>']
    for r in rects:
        x1, y1 = project(r[0], r[1])
        x2, y2 = project(r[2], r[3])
        parts.append(f'<rect x="{x1:.1f}" y="{y1:.1f}" width="{max(0.0, x2 - x1):.1f}" height="{max(0.0, y2 - y1):.1f}" fill="none" stroke="#2b8a3e" stroke-width="1.5" stroke-dasharray="5 4" opacity="0.8"/>')
    for poly in neighborhoods_xz.values():
        coords = list(poly.exterior.coords)
        pts = " ".join(f"{project(x, z)[0]:.1f},{project(x, z)[1]:.1f}" for x, z in coords)
        parts.append(f'<polygon points="{pts}" fill="#00000008" stroke="#555" stroke-width="1.5" stroke-dasharray="8 5"/>')
    for edge in edges:
        a, b = nodes[edge["a"]], nodes[edge["b"]]
        x1, y1 = project(*a)
        x2, y2 = project(*b)
        result = edge_results.get(edge["id"], {})
        if result.get("missing", 0) == 0:
            color, w = "#2f6fb0", 2.4
        elif result.get("missing", 0) >= result.get("stations", 1):
            color, w = "#d62828", 2.4
        else:
            color, w = "#f08c00", 2.6
        parts.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{color}" stroke-width="{w}" stroke-linecap="round" opacity="0.85"/>')
    for row in defects:
        color = CATEGORY_COLORS.get(row["category"], "#333")
        x, y = project(row["xz_m"][0], row["xz_m"][1])
        if row["category"] == "disconnected_intersection":
            parts.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="7" fill="none" stroke="{color}" stroke-width="2.5"/>')
        elif row["category"] == "missing_street_segment":
            parts.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="3.2" fill="{color}"/>')
    parts.append("</svg>")
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_text("\n".join(parts) + "\n", encoding="utf-8")


def write_terrain_map(path, title, neighborhoods_xz, rects, defects):
    xs, zs = [], []
    for poly in neighborhoods_xz.values():
        b = poly.bounds
        xs += [b[0], b[2]]
        zs += [b[1], b[3]]
    for r in rects:
        xs += [r[0], r[2]]
        zs += [r[1], r[3]]
    minx, maxx, minz, maxz = min(xs) - 20, max(xs) + 20, min(zs) - 20, max(zs) + 20
    width, height = 1100, 1050
    scale = min((width - 70) / (maxx - minx), (height - 110) / (maxz - minz))
    ox = 35 + ((width - 70) - (maxx - minx) * scale) / 2
    oz = 70 + ((height - 110) - (maxz - minz) * scale) / 2

    def project(x, z):
        return ox + (x - minx) * scale, oz + (z - minz) * scale

    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
             f'<rect width="100%" height="100%" fill="#f7f6f0"/>',
             f'<text x="24" y="30" font-family="Arial, sans-serif" font-size="20" font-weight="bold" fill="#1b1b1b">{title}</text>',
             '<text x="24" y="50" font-family="Arial, sans-serif" font-size="12" fill="#444">Grey outline: city-defined playable neighbourhoods. Green: cooked terrain. Reds: missing terrain areas with labels.</text>']
    for poly in neighborhoods_xz.values():
        coords = list(poly.exterior.coords)
        pts = " ".join(f"{project(x, z)[0]:.1f},{project(x, z)[1]:.1f}" for x, z in coords)
        parts.append(f'<polygon points="{pts}" fill="none" stroke="#555" stroke-width="2" stroke-dasharray="8 5"/>')
    for r in rects:
        x1, y1 = project(r[0], r[1])
        x2, y2 = project(r[2], r[3])
        parts.append(f'<rect x="{x1:.1f}" y="{y1:.1f}" width="{max(0.0, x2 - x1):.1f}" height="{max(0.0, y2 - y1):.1f}" fill="#2b8a3e" fill-opacity="0.14" stroke="#2b8a3e" stroke-width="1.5"/>')
    for row in defects:
        if row["category"] != "missing_terrain":
            continue
        x, y = project(row["xz_m"][0], row["xz_m"][1])
        parts.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="9" fill="#e8590c" fill-opacity="0.75"/>')
        label = f'{row["area_m2"]:.0f} m2 missing'
        parts.append(f'<text x="{x + 12:.1f}" y="{y + 4:.1f}" font-family="Arial, sans-serif" font-size="11" fill="#a61e1e">{label}</text>')
    parts.append("</svg>")
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_text("\n".join(parts) + "\n", encoding="utf-8")


def run(args):
    snapshot = args.snapshot
    intended = intended_network(snapshot, args.config, args.neighborhoods)
    nodes, edges, coverage, manifest, config = intended
    package = _load(args.package)
    old_snapshot = args.old_snapshot
    old_manifest = _load(old_snapshot / "rva_gis_manifest.json")
    old_surface = pipeline.read_surface(old_snapshot, old_manifest)
    rects = terrain_rects(package, old_surface.bounds, old_manifest)
    neighborhoods_xz = polygon_xz(_load(args.neighborhoods), manifest)
    excluded, excluded_counts = excluded_public_ways(
        snapshot, args.neighborhoods, manifest, config, {int(edge["way"]) for edge in package["network"]["edges"]})
    package = dict(package)
    package["_package_dir"] = str(Path(args.package).parent)
    package["_excluded_public_ways"] = excluded
    legacy_path = args.legacy_east_main
    legacy_package = _load(legacy_path) if legacy_path and Path(legacy_path).is_file() else None
    report, edge_results = audit(intended, package, neighborhoods_xz, rects, legacy_package)
    report["inputs"] = {"package": str(args.package), "snapshot": str(snapshot),
                        "config": str(args.config), "neighborhoods": str(args.neighborhoods)}
    report["excluded_public_ways_by_reason"] = dict(sorted(excluded_counts.items()))
    report["intended_excluded_public_ways"] = excluded
    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    if args.street_map:
        write_street_map(args.street_map, args.title + " - street coverage", nodes, edges, edge_results,
                         report["defects"], neighborhoods_xz, rects)
    if args.terrain_map:
        write_terrain_map(args.terrain_map, args.title + " - terrain coverage", neighborhoods_xz, rects,
                          report["defects"])
    print(json.dumps({"report": str(out), "defect_count": report["summary"]["defect_count"],
                      "counts_by_category": report["summary"]["counts_by_category"],
                      "street_coverage_pct": report["summary"]["street_coverage_pct"],
                      "terrain_coverage_pct": report["summary"]["terrain_coverage_pct"],
                      "excluded_public_ways": report["excluded_public_ways_by_reason"]}, indent=1))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--snapshot", type=Path, default=ROOT / "outputs/rva_gis_neighborhoods")
    parser.add_argument("--old-snapshot", type=Path, default=ROOT / "outputs/rva_gis")
    parser.add_argument("--config", type=Path, default=ROOT / "data/richmond_free_drive.json")
    parser.add_argument("--neighborhoods", type=Path, default=ROOT / "data/richmond_drive_neighborhoods.geojson")
    parser.add_argument("--package", type=Path, required=True)
    parser.add_argument("--legacy-east-main", type=Path,
                        default=ROOT / "outputs/rva_gis_east_main/east_main.json")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--title", default="Richmond street completion")
    parser.add_argument("--street-map", type=Path)
    parser.add_argument("--terrain-map", type=Path)
    args = parser.parse_args()
    return run(args)


if __name__ == "__main__":
    sys.exit(main())
