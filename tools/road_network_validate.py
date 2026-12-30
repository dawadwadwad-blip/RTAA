"""Validate intended road-network plans against cooked Godot road chunks.

The validator detects missing road sections, disconnected intersections,
elevation discontinuities, sidewalk gaps and road collision holes. It writes a
machine-readable JSON report and an annotated SVG map for visual review.
It reads geometry only and never edits road geometry.
"""

from array import array
import argparse
from collections import Counter, defaultdict
from html import escape
import json
import math
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = "rva-road-network-validation/1"
FIXTURE_SCHEMA = "rva-road-chunks/1"
PACKAGE_SCHEMA = "rva-free-drive/1"
EAST_MAIN_SCHEMA = "rva-gis-east-main/1"
COLLISION_AUDIT_SCHEMA = "rva-road-collision-audit/1"
CATEGORIES = (
    "missing_road_section",
    "disconnected_intersection",
    "elevation_discontinuity",
    "sidewalk_gap",
    "collision_hole",
)
ROAD_PART_TYPES = {
    "corridor_road", "corridor_setts", "corridor_crossing", "corridor_border",
    "approach_asphalt", "approach_brick",
}
WALK_PART_TYPES = {
    "corridor_walk", "corridor_brick_walk", "corridor_curb_ramp", "approach_walk",
}
DEFAULTS = {
    "sample_step_m": 2.0,
    "elevation_step_m": 1.0,
    "max_grade": 0.35,
    "max_step_m": 0.5,
    "sidewalk_width_m": 1.8,
    "gutter_width_m": 0.18,
    "min_gap_m": 1.0,
    "intersection_radius_m": 2.0,
    "sidewalk_end_margin_m": 0.0,
}
EPS = 1e-7


def _num(value, digits=3):
    return round(float(value), digits)


class TriangleMesh:
    """2D XZ triangle index with per-triangle height and owner chunk."""

    def __init__(self, cell_m=16.0):
        self.cell = cell_m
        self.coords = array("d")
        self.bboxes = array("d")
        self.owners = []
        self.grid = defaultdict(list)
        self.chunk_bounds = {}
        self.bounds = [math.inf, math.inf, -math.inf, -math.inf]

    def add(self, ax, ay, az, bx, by, bz, cx, cy, cz, owner):
        area = (bx - ax) * (cz - az) - (cx - ax) * (bz - az)
        if abs(area) < 1e-12:
            return
        index = len(self.owners)
        self.coords.extend((ax, az, ay, bx, bz, by, cx, cz, cy))
        minx, maxx = min(ax, bx, cx), max(ax, bx, cx)
        minz, maxz = min(az, bz, cz), max(az, bz, cz)
        self.bboxes.extend((minx, minz, maxx, maxz))
        self.owners.append(owner)
        self.bounds[0] = min(self.bounds[0], minx)
        self.bounds[1] = min(self.bounds[1], minz)
        self.bounds[2] = max(self.bounds[2], maxx)
        self.bounds[3] = max(self.bounds[3], maxz)
        existing = self.chunk_bounds.get(owner)
        if existing is None:
            self.chunk_bounds[owner] = [minx, minz, maxx, maxz]
        else:
            existing[0] = min(existing[0], minx)
            existing[1] = min(existing[1], minz)
            existing[2] = max(existing[2], maxx)
            existing[3] = max(existing[3], maxz)
        gx0 = math.floor(minx / self.cell)
        gx1 = math.floor(maxx / self.cell)
        gz0 = math.floor(minz / self.cell)
        gz1 = math.floor(maxz / self.cell)
        for gx in range(gx0, gx1 + 1):
            for gz in range(gz0, gz1 + 1):
                self.grid[(gx, gz)].append(index)

    def add_tri_tuple(self, triangle, owner):
        self.add(*triangle, owner)

    def add_flat(self, values, owner):
        for index in range(0, len(values) - 8, 9):
            self.add(*values[index:index + 9], owner)

    def sample(self, x, z):
        """Return highest surface height and owner chunks at XZ, or (None, [])."""
        best_y = None
        owners = set()
        base_cell = self.grid.get((math.floor(x / self.cell), math.floor(z / self.cell)))
        if not base_cell:
            return None, []
        coords = self.coords
        bboxes = self.bboxes
        for tri in base_cell:
            bb = tri * 4
            if x < bboxes[bb] - EPS or x > bboxes[bb + 2] + EPS:
                continue
            if z < bboxes[bb + 1] - EPS or z > bboxes[bb + 3] + EPS:
                continue
            p = tri * 9
            x1, z1, y1 = coords[p], coords[p + 1], coords[p + 2]
            x2, z2, y2 = coords[p + 3], coords[p + 4], coords[p + 5]
            x3, z3, y3 = coords[p + 6], coords[p + 7], coords[p + 8]
            det = (z2 - z3) * (x1 - x3) + (x3 - x2) * (z1 - z3)
            if abs(det) < 1e-12:
                continue
            l1 = ((z2 - z3) * (x - x3) + (x3 - x2) * (z - z3)) / det
            l2 = ((z3 - z1) * (x - x3) + (x1 - x3) * (z - z3)) / det
            l3 = 1.0 - l1 - l2
            if l1 < -EPS or l2 < -EPS or l3 < -EPS:
                continue
            y = l1 * y1 + l2 * y2 + l3 * y3
            owners.add(self.owners[tri])
            if best_y is None or y > best_y:
                best_y = y
        return best_y, sorted(owners)

    def covered(self, x, z):
        y, _ = self.sample(x, z)
        return y is not None


def _segment_stations(length, step):
    count = max(1, int(math.ceil(length / step)))
    width = length / count
    return [(index + 0.5) * width for index in range(count)], width


def _load_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def _effective_chunk_id(chunk_id, schema):
    if schema == EAST_MAIN_SCHEMA:
        if chunk_id.startswith("East_Main_Approach_"):
            return "EastMain_" + chunk_id
        if chunk_id.startswith("corridor_"):
            return "EastMain_" + chunk_id
    return chunk_id


def _package_chunks(data, road_mesh, walk_mesh):
    vertices = [(float(p[0]), float(p[1]), float(p[2])) for p in data["vertices"]]
    schema = data.get("schema")
    for chunk_id, parts in data["parts"].items():
        owner = _effective_chunk_id(chunk_id, schema)
        for part, faces in parts.items():
            if part in ROAD_PART_TYPES:
                mesh = road_mesh
            elif part in WALK_PART_TYPES:
                mesh = walk_mesh
            else:
                continue
            for face in faces:
                if len(face) == 3:
                    a, b, c = (vertices[int(face[0])], vertices[int(face[1])], vertices[int(face[2])])
                    mesh.add(*a, *b, *c, owner)
                elif len(face) == 4:
                    a, b, c, d = (vertices[int(face[0])], vertices[int(face[1])],
                                  vertices[int(face[2])], vertices[int(face[3])])
                    mesh.add(*a, *b, *c, owner)
                    mesh.add(*a, *c, *d, owner)


def _fixture_chunks(data, road_mesh, walk_mesh, collision_mesh):
    explicit_collision = False
    for chunk in data["chunks"]:
        owner = chunk["id"]
        for key, mesh in (("road", road_mesh), ("walk", walk_mesh),
                          ("collision_road", collision_mesh)):
            if key not in chunk:
                continue
            if key == "collision_road":
                explicit_collision = True
            for triangle in chunk[key]:
                a, b, c = triangle
                mesh.add(float(a[0]), float(a[1]), float(a[2]),
                         float(b[0]), float(b[1]), float(b[2]),
                         float(c[0]), float(c[1]), float(c[2]), owner)
    return explicit_collision


def _collision_audit(data, collision_mesh):
    scale = 0.001 if data.get("unit") == "mm" else 1.0
    records = {}
    for chunk in data["chunks"]:
        owner = chunk["id"]
        road = [value * scale for value in chunk.get("road", [])]
        collision_mesh.add_flat(road, owner)
        records[owner] = {
            "loaded": bool(chunk.get("loaded")),
            "road_faces": int(chunk.get("road_faces", len(road) // 9)),
            "walk_faces": int(chunk.get("walk_faces", 0)),
            "scene": chunk.get("path") or chunk.get("scene"),
        }
    return records


def _read_network(source):
    network = source.get("network", source)
    nodes = {}
    for row in network["nodes"]:
        nodes[str(row["id"])] = (float(row["xz"][0]), float(row["xz"][1]))
    edges = []
    for index, row in enumerate(network["edges"]):
        edge = dict(row)
        edge["a"] = str(edge["a"])
        edge["b"] = str(edge["b"])
        edge["id"] = str(edge.get("id", index))
        edge["name"] = edge.get("name") or "Unnamed Street"
        edge["width_m"] = float(edge.get("width_m", 8.0))
        edges.append(edge)
    return nodes, edges


def _build_blocks(nodes, edges):
    incident = defaultdict(list)
    for index, edge in enumerate(edges):
        incident[edge["a"]].append(index)
        incident[edge["b"]].append(index)
    by_street = defaultdict(list)
    for index, edge in enumerate(edges):
        by_street[edge["name"]].append(index)
    edge_block = {}
    for street, street_edges in sorted(by_street.items()):
        street_set = set(street_edges)
        seen = set()
        for seed in sorted(street_edges, key=lambda i: edges[i]["id"]):
            if seed in seen:
                continue
            component = []
            stack = [seed]
            seen.add(seed)
            while stack:
                edge_index = stack.pop()
                component.append(edge_index)
                edge = edges[edge_index]
                for node_id in (edge["a"], edge["b"]):
                    attached = incident[node_id]
                    if len(attached) != 2:
                        continue
                    if any(e["name"] != street for e in (edges[i] for i in attached)):
                        continue
                    for neighbour in attached:
                        if neighbour in street_set and neighbour not in seen:
                            seen.add(neighbour)
                            stack.append(neighbour)
            component_set = set(component)
            degree_in_component = Counter()
            for edge_index in component:
                edge = edges[edge_index]
                degree_in_component[edge["a"]] += 1
                degree_in_component[edge["b"]] += 1
            endpoints = sorted(node_id for node_id, degree in degree_in_component.items()
                               if degree == 1)
            labels = []
            for node_id in endpoints:
                cross = sorted({edges[i]["name"] for i in incident[node_id]
                                if i not in component_set and edges[i]["name"] != street})
                labels.append(" / ".join(cross) if cross else f"end {node_id}")
            if len(labels) >= 2:
                if labels[0] == labels[1]:
                    label = f"{street} at {labels[0]}"
                else:
                    label = f"{street} between {labels[0]} and {labels[1]}"
            elif len(labels) == 1:
                label = f"{street} at {labels[0]}"
            else:
                midpoint = edges[component[0]]
                x = (nodes[midpoint["a"]][0] + nodes[midpoint["b"]][0]) / 2.0
                z = (nodes[midpoint["a"]][1] + nodes[midpoint["b"]][1]) / 2.0
                label = f"{street} block {math.floor(x / 126)}_{math.floor(-z / 126)}"
            for edge_index in component:
                edge_block[edges[edge_index]["id"]] = label
    return edge_block, incident


def _nearest_chunk(locator, x, z):
    if not locator:
        return ["unassigned"]
    inside = []
    for owner, bbox in locator.items():
        if bbox[0] - EPS <= x <= bbox[2] + EPS and bbox[1] - EPS <= z <= bbox[3] + EPS:
            inside.append(owner)
    if inside:
        return sorted(inside)
    best = math.inf
    result = []
    for owner, bbox in locator.items():
        dx = max(bbox[0] - x, 0.0, x - bbox[2])
        dz = max(bbox[1] - z, 0.0, z - bbox[3])
        distance = math.hypot(dx, dz)
        if distance < best - 0.01:
            best = distance
            result = [owner]
        elif abs(distance - best) <= 0.01:
            result.append(owner)
    return sorted(result) if result else ["unassigned"]


def _chunk_list(chunks, locator, x, z):
    found = sorted(set(chunks or []))
    if found:
        return found
    return _nearest_chunk(locator, x, z)


def validate_road_network(nodes, edges, road_mesh, walk_mesh, collision_mesh,
                          collision_checked, config, validation_kind, inputs,
                          collision_audit_records=None):
    cfg = dict(DEFAULTS)
    cfg.update(config or {})
    step = float(cfg["sample_step_m"])
    elevation_step = float(cfg["elevation_step_m"])
    max_grade = float(cfg["max_grade"])
    max_step = float(cfg["max_step_m"])
    sidewalk_width = float(cfg["sidewalk_width_m"])
    gutter = float(cfg["gutter_width_m"])
    min_gap = float(cfg["min_gap_m"])
    node_xz = dict(nodes)
    edge_lines = []
    for edge in edges:
        ay, az = node_xz[edge["a"]]
        by, bz = node_xz[edge["b"]]
        dx, dz = by - ay, bz - az
        length = math.hypot(dx, dz)
        if length < 1e-6:
            continue
        ux, uz = dx / length, dz / length
        nx, nz = -uz, ux
        edge_lines.append((edge, ay, az, length, ux, uz, nx, nz))
    edge_block, incident = _build_blocks(nodes, edges)
    locator = {}
    for mesh in (road_mesh, walk_mesh):
        for owner, bbox in mesh.chunk_bounds.items():
            existing = locator.get(owner)
            if existing is None:
                locator[owner] = list(bbox)
            else:
                existing[0] = min(existing[0], bbox[0])
                existing[1] = min(existing[1], bbox[1])
                existing[2] = max(existing[2], bbox[2])
                existing[3] = max(existing[3], bbox[3])
    failures = []

    def add_failure(category, street, block, x, z, y, chunks, **extra):
        owner_chunks = _chunk_list(chunks, locator, x, z)
        if y is None:
            y, _ = road_mesh.sample(x, z)
        if y is None:
            y, _ = walk_mesh.sample(x, z)
        if y is None:
            y = 0.0
        record = {
            "id": f"RN-{len(failures) + 1:04d}",
            "category": category,
            "severity": "error",
            "street_name": street,
            "block": block,
            "coordinates_m": [_num(x), _num(y), _num(z)],
            "xz_m": [_num(x), _num(z)],
            "affected_chunk": owner_chunks[0] if len(owner_chunks) == 1 else ", ".join(owner_chunks),
            "affected_chunks": owner_chunks,
        }
        record.update(extra)
        failures.append(record)

    def edge_point(line, distance, lateral=0.0):
        edge, ax, az, length, ux, uz, nx, nz = line
        return ax + ux * distance + nx * lateral, az + uz * distance + nz * lateral

    def nearby_height(edge_points, x, z, mesh):
        y, _ = mesh.sample(x, z)
        if y is not None:
            return y
        values = [value[2] for value in edge_points if value[2] is not None]
        if values:
            return sum(values) / len(values)
        return None

    # 1. Missing road sections.
    for line in edge_lines:
        edge, ax, az, length, ux, uz, nx, nz = line
        stations, spacing = _segment_stations(length, step)
        samples = []
        for distance in stations:
            x, z = edge_point(line, distance)
            y, owners = road_mesh.sample(x, z)
            samples.append((distance, x, z, y, owners))
        missing = [i for i, row in enumerate(samples) if row[3] is None]
        groups = []
        for index in missing:
            if groups and index == groups[-1][-1] + 1:
                groups[-1].append(index)
            else:
                groups.append([index])
        for group in groups:
            first, last = samples[group[0]], samples[group[-1]]
            start_d = max(0.0, first[0] - spacing / 2.0)
            end_d = min(length, last[0] + spacing / 2.0)
            gap_length = end_d - start_d
            if gap_length < min_gap:
                continue
            mid_d = (start_d + end_d) / 2.0
            mx, mz = edge_point(line, mid_d)
            sx, sz = edge_point(line, start_d)
            ex, ez = edge_point(line, end_d)
            chunks = []
            for i in group:
                chunks.extend(_nearest_chunk(locator, samples[i][1], samples[i][2]))
            covered_ys = [row[3] for row in samples if row[3] is not None]
            y = sum(covered_ys) / len(covered_ys) if covered_ys else None
            if y is None:
                y, _ = road_mesh.sample(sx, sz)
            add_failure(
                "missing_road_section", edge["name"], edge_block.get(edge["id"], edge["name"]),
                mx, mz, y, chunks,
                edge_id=edge["id"],
                length_m=_num(gap_length),
                start_xz_m=[_num(sx), _num(sz)],
                end_xz_m=[_num(ex), _num(ez)],
                missing_sample_count=len(group),
            )

    # 2. Disconnected intersections.
    junction_radius = float(cfg["intersection_radius_m"])
    for node_id, attached in sorted(incident.items()):
        if len(attached) < 2:
            continue
        names = sorted({edges[i]["name"] for i in attached})
        if len(attached) < 3 and len(names) < 2:
            continue
        nx, nz = node_xz[node_id]
        approaches = []
        for edge_index in attached:
            edge = edges[edge_index]
            other = edge["b"] if edge["a"] == node_id else edge["a"]
            ox, oz = node_xz[other]
            dx, dz = ox - nx, oz - nz
            distance = math.hypot(dx, dz)
            if distance < 1e-6:
                continue
            radius = min(junction_radius, distance * 0.45)
            px, pz = nx + dx / distance * radius, nz + dz / distance * radius
            py, owners = road_mesh.sample(px, pz)
            approaches.append((edge_index, px, pz, py, owners, radius))
        covered = [row for row in approaches if row[3] is not None]
        if len(covered) < 2:
            continue
        cy, center_owners = road_mesh.sample(nx, nz)
        center_covered = cy is not None
        disconnected = not center_covered
        if not disconnected:
            for i in range(len(covered)):
                for j in range(i + 1, len(covered)):
                    a = covered[i]
                    b = covered[j]
                    if not _junction_connected(road_mesh, nx, nz, a[1], a[2], b[1], b[2]):
                        disconnected = True
                        break
                if disconnected:
                    break
        if not disconnected:
            continue
        chunks = list(center_owners)
        heights = []
        for row in covered:
            chunks.extend(row[4])
            heights.append(row[3])
        y = sum(heights) / len(heights) if heights else cy
        street = " / ".join(names) if names else edges[attached[0]]["name"]
        block = "junction " + " / ".join(names) if names else "junction"
        add_failure(
            "disconnected_intersection", street, block, nx, nz, y, chunks,
            node_id=node_id,
            degree=len(attached),
            covered_approaches=len(covered),
            center_covered=center_covered,
        )

    # 3. Elevation discontinuities along the intended road centerline.
    for line in edge_lines:
        edge, ax, az, length, ux, uz, nx, nz = line
        stations, spacing = _segment_stations(length, elevation_step)
        rows = []
        for distance in stations:
            x, z = edge_point(line, distance)
            y, owners = road_mesh.sample(x, z)
            rows.append((distance, x, z, y, owners))
        violations = []
        for index in range(len(rows) - 1):
            first, second = rows[index], rows[index + 1]
            if first[3] is None or second[3] is None:
                continue
            distance = max(second[0] - first[0], 1e-6)
            delta = second[3] - first[3]
            grade = abs(delta) / distance
            if grade > max_grade or abs(delta) > max_step:
                violations.append((index, distance, delta, grade))
        groups = []
        for row in violations:
            if groups and row[0] <= groups[-1][-1][0] + 1:
                groups[-1].append(row)
            else:
                groups.append([row])
        for group in groups:
            worst = max(group, key=lambda row: (abs(row[2]), row[3]))
            index = worst[0]
            first, second = rows[index], rows[index + 1]
            mx = (first[1] + second[1]) / 2.0
            mz = (first[2] + second[2]) / 2.0
            my = (first[3] + second[3]) / 2.0
            mid_y, mid_owners = road_mesh.sample(mx, mz)
            chunks = list(first[4]) + list(second[4]) + list(mid_owners)
            start_xz = [first[1], first[2]]
            end_xz = [second[1], second[2]]
            gap_length = math.hypot(second[1] - first[1], second[2] - first[2])
            if len(group) > 1:
                a = rows[group[0][0]]
                b = rows[group[-1][0] + 1]
                gap_length = math.hypot(b[1] - a[1], b[2] - a[2])
                # Report the worst pair coordinates; keep the full affected span.
                start_xz = [a[1], a[2]]
                end_xz = [b[1], b[2]]
            add_failure(
                "elevation_discontinuity", edge["name"], edge_block.get(edge["id"], edge["name"]),
                mx, mz, my, chunks,
                edge_id=edge["id"],
                start_xz_m=[_num(start_xz[0]), _num(start_xz[1])],
                end_xz_m=[_num(end_xz[0]), _num(end_xz[1])],
                length_m=_num(gap_length),
                height_delta_m=_num(worst[2]),
                grade=_num(worst[3]),
                step_distance_m=_num(worst[1]),
            )

    # 4. Sidewalk gaps along both sides of each intended edge.
    margin_override = float(cfg.get("sidewalk_end_margin_m", 0.0))
    for line in edge_lines:
        edge, ax, az, length, ux, uz, nx, nz = line
        offset = edge["width_m"] / 2.0 + gutter + sidewalk_width / 2.0
        margin = margin_override if margin_override > 0.0 else offset
        stations, spacing = _segment_stations(length, step)
        stations = [distance for distance in stations
                    if distance >= margin and length - distance >= margin]
        if not stations:
            continue
        for side_name, side_sign in (("left", 1.0), ("right", -1.0)):
            samples = []
            for distance in stations:
                x, z = edge_point(line, distance, side_sign * offset)
                if road_mesh.covered(x, z):
                    y, _ = road_mesh.sample(x, z)
                    samples.append((distance, x, z, True, y, []))
                    continue
                y, owners = walk_mesh.sample(x, z)
                samples.append((distance, x, z, y is not None, y, owners))
            missing = [index for index, row in enumerate(samples) if not row[3]]
            groups = []
            for index in missing:
                if groups and index == groups[-1][-1] + 1:
                    groups[-1].append(index)
                else:
                    groups.append([index])
            for group in groups:
                first, last = samples[group[0]], samples[group[-1]]
                start_d = max(0.0, first[0] - spacing / 2.0)
                end_d = min(length, last[0] + spacing / 2.0)
                gap_length = end_d - start_d
                if gap_length < min_gap:
                    continue
                mid_d = (start_d + end_d) / 2.0
                mx, mz = edge_point(line, mid_d, side_sign * offset)
                sx, sz = edge_point(line, start_d, side_sign * offset)
                ex, ez = edge_point(line, end_d, side_sign * offset)
                chunks = []
                for i in group:
                    chunks.extend(_nearest_chunk(locator, samples[i][1], samples[i][2]))
                y = road_mesh.sample(mx, mz)[0]
                if y is None:
                    y, _ = walk_mesh.sample(mx, mz)
                if y is None:
                    nearby = sorted((abs(row[0] - mid_d), row[4]) for row in samples
                                    if row[3] and row[4] is not None)
                    if nearby:
                        y = nearby[0][1]
                add_failure(
                    "sidewalk_gap", edge["name"], edge_block.get(edge["id"], edge["name"]),
                    mx, mz, y, chunks,
                    edge_id=edge["id"],
                    side=side_name,
                    offset_m=_num(offset),
                    length_m=_num(gap_length),
                    start_xz_m=[_num(sx), _num(sz)],
                    end_xz_m=[_num(ex), _num(ez)],
                )

    # 5. Road collision holes where visual road exists but road collision is absent.
    if collision_checked:
        for line in edge_lines:
            edge, ax, az, length, ux, uz, nx, nz = line
            stations, spacing = _segment_stations(length, step)
            lanes = (-0.3 * edge["width_m"], 0.0, 0.3 * edge["width_m"])
            samples = []
            for distance in stations:
                hole = False
                chunks = []
                heights = []
                for lane in lanes:
                    x, z = edge_point(line, distance, lane)
                    y, owners = road_mesh.sample(x, z)
                    if y is None:
                        continue
                    if not collision_mesh.covered(x, z):
                        hole = True
                        chunks.extend(owners)
                        heights.append(y)
                samples.append((distance, hole, chunks, heights))
            groups = []
            for index, row in enumerate(samples):
                if not row[1]:
                    continue
                if groups and index == groups[-1][-1] + 1:
                    groups[-1].append(index)
                else:
                    groups.append([index])
            for group in groups:
                first, last = samples[group[0]], samples[group[-1]]
                start_d = max(0.0, first[0] - spacing / 2.0)
                end_d = min(length, last[0] + spacing / 2.0)
                gap_length = end_d - start_d
                if gap_length < min_gap:
                    continue
                mid_d = (start_d + end_d) / 2.0
                mx, mz = edge_point(line, mid_d)
                sx, sz = edge_point(line, start_d)
                ex, ez = edge_point(line, end_d)
                chunks = []
                for i in group:
                    chunks.extend(samples[i][2])
                y, _ = road_mesh.sample(mx, mz)
                if y is None:
                    values = [value for row in samples[group[0]:group[-1] + 1] for value in row[3]]
                    y = sum(values) / len(values) if values else None
                add_failure(
                    "collision_hole", edge["name"], edge_block.get(edge["id"], edge["name"]),
                    mx, mz, y, chunks,
                    edge_id=edge["id"],
                    surface="road",
                    length_m=_num(gap_length),
                    start_xz_m=[_num(sx), _num(sz)],
                    end_xz_m=[_num(ex), _num(ez)],
                )

    failures.sort(key=lambda row: (CATEGORIES.index(row["category"]), row["street_name"],
                                   row["block"], row["coordinates_m"][0], row["coordinates_m"][2]))
    for index, row in enumerate(failures, 1):
        row["id"] = f"RN-{index:04d}"
    counts = Counter(row["category"] for row in failures)
    categories = {category: counts.get(category, 0) for category in CATEGORIES}
    groups = []
    grouped = defaultdict(list)
    for row in failures:
        grouped[(row["street_name"], row["block"])].append(row)
    for (street, block), rows in sorted(grouped.items()):
        groups.append({
            "street_name": street,
            "block": block,
            "failure_count": len(rows),
            "categories": sorted({row["category"] for row in rows}),
            "affected_chunks": sorted({chunk for row in rows for chunk in row["affected_chunks"]}),
            "failure_ids": [row["id"] for row in rows],
        })
    audit_records = collision_audit_records or {}
    visual_chunks = sorted(set(road_mesh.chunk_bounds) | set(walk_mesh.chunk_bounds))
    audit_missing = []
    if collision_checked and audit_records:
        for chunk in sorted(road_mesh.chunk_bounds):
            record = audit_records.get(chunk)
            if not record or not record.get("loaded"):
                audit_missing.append(chunk)
    summary = {
        "intended_nodes": len(nodes),
        "intended_edges": len(edges),
        "chunks": len(visual_chunks),
        "failure_count": len(failures),
        "counts_by_category": categories,
        "streets_with_failures": sorted({row["street_name"] for row in failures}),
        "blocks_with_failures": sorted({row["block"] for row in failures}),
        "collision_holes_verified": bool(collision_checked),
        "collision_audit_missing_chunks": audit_missing,
        "passed": len(failures) == 0,
        "review_required": bool(failures),
    }
    report = {
        "schema": SCHEMA,
        "validation_kind": validation_kind,
        "dataset": inputs.get("dataset") or inputs.get("name") or "road network",
        "inputs": inputs,
        "thresholds": {
            "sample_step_m": step,
            "elevation_step_m": elevation_step,
            "max_grade": max_grade,
            "max_step_m": max_step,
            "sidewalk_width_m": sidewalk_width,
            "gutter_width_m": gutter,
            "min_gap_m": min_gap,
            "intersection_radius_m": junction_radius,
            "sidewalk_end_margin_m": margin_override if margin_override > 0.0 else "sidewalk_center_offset",
        },
        "summary": summary,
        "groups": groups,
        "failures": failures,
    }
    return report


def _junction_connected(mesh, nx, nz, ax, az, bx, bz):
    lines = (
        (ax, az, nx, nz),
        (nx, nz, bx, bz),
    )
    for x1, z1, x2, z2 in lines:
        distance = math.hypot(x2 - x1, z2 - z1)
        count = max(2, int(math.ceil(distance / 0.5)))
        for index in range(1, count):
            t = index / count
            if not mesh.covered(x1 + (x2 - x1) * t, z1 + (z2 - z1) * t):
                return False
    return True


CATEGORY_COLORS = {
    "missing_road_section": "#d62828",
    "disconnected_intersection": "#9b2c9b",
    "elevation_discontinuity": "#f08c00",
    "sidewalk_gap": "#1c7ed6",
    "collision_hole": "#5f3dc4",
}
CATEGORY_LABELS = {
    "missing_road_section": "Missing road section",
    "disconnected_intersection": "Disconnected intersection",
    "elevation_discontinuity": "Elevation discontinuity",
    "sidewalk_gap": "Sidewalk gap",
    "collision_hole": "Collision hole",
}


def write_annotated_map(path, nodes, edges, report, locator):
    failures = report["failures"]
    xs = [point[0] for point in nodes.values()] + [row["xz_m"][0] for row in failures]
    zs = [point[1] for point in nodes.values()] + [row["xz_m"][1] for row in failures]
    for row in failures:
        for key in ("start_xz_m", "end_xz_m"):
            if key in row:
                xs.append(row[key][0])
                zs.append(row[key][1])
    if not xs:
        xs, zs = [0.0], [0.0]
    minx, maxx = min(xs) - 8.0, max(xs) + 8.0
    minz, maxz = min(zs) - 8.0, max(zs) + 8.0
    span_x = max(maxx - minx, 1.0)
    span_z = max(maxz - minz, 1.0)
    map_w, map_h = 860, 680
    pad = 34
    scale = min((map_w - pad * 2) / span_x, (map_h - pad * 2) / span_z)
    off_x = pad + ((map_w - pad * 2) - span_x * scale) / 2.0
    off_z = pad + ((map_h - pad * 2) - span_z * scale) / 2.0

    def project(x, z):
        return off_x + (x - minx) * scale, off_z + (z - minz) * scale

    panel_w = 460
    list_count = min(len(failures), 55)
    height = max(map_h, 170 + list_count * 23)
    width = map_w + panel_w
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#f7f6f0"/>',
        f'<rect x="0" y="0" width="{map_w}" height="{map_h}" fill="#fbfaf6" stroke="#c8c4b8"/>',
    ]
    parts.append(f'<text x="16" y="22" font-family="Arial, sans-serif" font-size="14" font-weight="bold" fill="#222">'
                 f'{escape(report["dataset"])} - {escape(report["validation_kind"])} annotated road-network map</text>')
    for owner, bbox in sorted(locator.items()):
        x1, y1 = project(bbox[0], bbox[1])
        x2, y2 = project(bbox[2], bbox[3])
        if x2 - x1 < 1 or y2 - y1 < 1:
            continue
        affected = any(owner in row["affected_chunks"] for row in failures)
        stroke = "#c92a2a" if affected else "#d9d5c8"
        dash = ' stroke-dasharray="4 4"' if affected else ""
        parts.append(f'<rect x="{x1:.1f}" y="{y1:.1f}" width="{x2 - x1:.1f}" height="{y2 - y1:.1f}" '
                     f'fill="none" stroke="{stroke}" stroke-width="1"{dash}/>')
        if affected:
            label = escape(owner)
            parts.append(f'<text x="{x1 + 3:.1f}" y="{y1 + 12:.1f}" font-family="Arial, sans-serif" '
                         f'font-size="9" fill="#a61e1e">{label}</text>')
    for edge in edges:
        if edge["a"] not in nodes or edge["b"] not in nodes:
            continue
        ax, az = project(*nodes[edge["a"]])
        bx, bz = project(*nodes[edge["b"]])
        parts.append(f'<line x1="{ax:.1f}" y1="{az:.1f}" x2="{bx:.1f}" y2="{bz:.1f}" '
                     f'stroke="#6b7f99" stroke-width="4" stroke-linecap="round" opacity="0.85"/>')
    for row in failures:
        color = CATEGORY_COLORS.get(row["category"], "#d62828")
        if "start_xz_m" in row and "end_xz_m" in row:
            sx, sz = project(*row["start_xz_m"])
            ex, ez = project(*row["end_xz_m"])
            parts.append(f'<line x1="{sx:.1f}" y1="{sz:.1f}" x2="{ex:.1f}" y2="{ez:.1f}" '
                         f'stroke="{color}" stroke-width="6" stroke-linecap="round" opacity="0.8"/>')
        x, z = project(row["xz_m"][0], row["xz_m"][1])
        parts.append(f'<circle cx="{x:.1f}" cy="{z:.1f}" r="8" fill="{color}" stroke="#ffffff" stroke-width="1.5"/>')
        parts.append(f'<text x="{x:.1f}" y="{z + 3.2:.1f}" text-anchor="middle" '
                     f'font-family="Arial, sans-serif" font-size="8.5" font-weight="bold" fill="#ffffff">'
                     f'{escape(row["id"].split("-")[-1])}</text>')
    legend_x = 16
    legend_y = map_h - 122
    parts.append(f'<rect x="{legend_x}" y="{legend_y}" width="220" height="106" rx="4" fill="#ffffff" '
                 f'fill-opacity="0.92" stroke="#c8c4b8"/>')
    parts.append(f'<text x="{legend_x + 9}" y="{legend_y + 17}" font-family="Arial, sans-serif" '
                 f'font-size="11" font-weight="bold" fill="#222">Legend</text>')
    for index, category in enumerate(CATEGORIES):
        cy = legend_y + 34 + index * 15
        parts.append(f'<circle cx="{legend_x + 16}" cy="{cy - 3}" r="5" fill="{CATEGORY_COLORS[category]}"/>')
        parts.append(f'<text x="{legend_x + 28}" y="{cy}" font-family="Arial, sans-serif" '
                     f'font-size="10" fill="#222">{escape(CATEGORY_LABELS[category])}</text>')
    panel_x = map_w + 14
    parts.append(f'<text x="{panel_x}" y="25" font-family="Arial, sans-serif" font-size="15" '
                 f'font-weight="bold" fill="#222">Road-network review</text>')
    summary = report["summary"]
    kind = "REAL MAP" if report["validation_kind"] == "real_map" else "SYNTHETIC FIXTURE"
    parts.append(f'<text x="{panel_x}" y="45" font-family="Arial, sans-serif" font-size="11" '
                 f'fill="#444">Scope: {kind} | Failures: {summary["failure_count"]}</text>')
    for index, category in enumerate(CATEGORIES):
        parts.append(f'<text x="{panel_x}" y="{64 + index * 15}" font-family="Arial, sans-serif" '
                     f'font-size="10" fill="#333">{escape(CATEGORY_LABELS[category])}: '
                     f'{summary["counts_by_category"][category]}</text>')
    y = 64 + len(CATEGORIES) * 15 + 14
    if not failures:
        parts.append(f'<text x="{panel_x}" y="{y + 6}" font-family="Arial, sans-serif" font-size="12" '
                     f'fill="#2b8a3e">No network failures detected.</text>')
    for row in failures[:list_count]:
        color = CATEGORY_COLORS.get(row["category"], "#d62828")
        parts.append(f'<circle cx="{panel_x + 5}" cy="{y - 3}" r="4" fill="{color}"/>')
        line1 = f'{row["id"]} {CATEGORY_LABELS[row["category"]]}'
        line2 = f'{row["street_name"]} | {row["block"]}'
        line3 = f'chunk: {row["affected_chunk"]} | xz: {row["xz_m"][0]:.1f}, {row["xz_m"][1]:.1f}'
        parts.append(f'<text x="{panel_x + 15}" y="{y}" font-family="Arial, sans-serif" font-size="10" '
                     f'font-weight="bold" fill="#222">{escape(line1[:58])}</text>')
        parts.append(f'<text x="{panel_x + 15}" y="{y + 10}" font-family="Arial, sans-serif" font-size="9" '
                     f'fill="#444">{escape(line2[:66])}</text>')
        parts.append(f'<text x="{panel_x + 15}" y="{y + 19}" font-family="Arial, sans-serif" font-size="9" '
                     f'fill="#666">{escape(line3[:70])}</text>')
        y += 34
    if len(failures) > list_count:
        parts.append(f'<text x="{panel_x}" y="{y + 2}" font-family="Arial, sans-serif" font-size="10" '
                     f'fill="#a61e1e">+ {len(failures) - list_count} more failures in the JSON report.</text>')
    parts.append("</svg>")
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_text("\n".join(parts) + "\n", encoding="utf-8")


def _load_inputs(args):
    config = {}
    if args.config:
        config_data = _load_json(args.config)
        for key in DEFAULTS:
            if key in config_data:
                config[key] = config_data[key]
        dataset = config_data.get("name")
    else:
        dataset = None
    for key in DEFAULTS:
        value = getattr(args, key, None)
        if value is not None:
            config[key] = value
        elif key in ("sample_step_m", "elevation_step_m", "max_grade", "max_step_m",
                     "sidewalk_width_m", "gutter_width_m", "min_gap_m", "intersection_radius_m",
                     "sidewalk_end_margin_m"):
            config.setdefault(key, DEFAULTS[key])
    chunk_paths = [Path(p) for p in args.chunks]
    road_mesh, walk_mesh, collision_mesh = TriangleMesh(), TriangleMesh(), TriangleMesh()
    inputs = {"chunks": [str(p) for p in chunk_paths], "config": str(args.config) if args.config else None}
    if args.intended:
        inputs["intended_network"] = str(args.intended)
    first = _load_json(chunk_paths[0])
    first_schema = first.get("schema")
    validation_kind = args.validation_kind
    collision_checked = False
    audit_records = None
    if first_schema == FIXTURE_SCHEMA:
        if validation_kind == "auto":
            validation_kind = "synthetic_fixture"
        if args.intended is None:
            nodes, edges = _read_network(first)
            inputs["intended_network"] = str(chunk_paths[0]) + "#network"
        else:
            nodes, edges = _read_network(_load_json(args.intended))
        fixture_config = first.get("config") or {}
        for key in DEFAULTS:
            if key in fixture_config:
                config[key] = fixture_config[key]
        for key in DEFAULTS:
            config.setdefault(key, DEFAULTS[key])
        explicit = False
        for path in chunk_paths:
            data = first if path == chunk_paths[0] else _load_json(path)
            explicit = _fixture_chunks(data, road_mesh, walk_mesh, collision_mesh) or explicit
        collision_checked = explicit
        inputs["collision_source"] = "fixture" if explicit else "not_provided"
        inputs["chunk_sources"] = [str(p) for p in chunk_paths]
        inputs["dataset"] = dataset or first.get("name") or "synthetic road fixture"
        inputs["collision_audit_missing_chunks"] = []
    else:
        if validation_kind == "auto":
            validation_kind = "real_map" if first_schema in (PACKAGE_SCHEMA, EAST_MAIN_SCHEMA) else "real_map"
        intended_path = Path(args.intended) if args.intended else chunk_paths[0]
        intended_data = _load_json(intended_path)
        nodes, edges = _read_network(intended_data)
        inputs["intended_network"] = str(intended_path) + "#network"
        for path in chunk_paths:
            package = _load_json(path)
            if package.get("schema") not in (PACKAGE_SCHEMA, EAST_MAIN_SCHEMA):
                raise ValueError(f"Unsupported chunk package schema in {path}: {package.get('schema')}")
            _package_chunks(package, road_mesh, walk_mesh)
            if dataset is None:
                dataset = package.get("name")
            for key in ("snapshot_sha256", "config_sha256", "schema"):
                if key in package:
                    inputs[f"package_{path.name}_{key}"] = package[key]
        if args.collision_audit:
            audit_data = _load_json(args.collision_audit)
            if audit_data.get("schema") != COLLISION_AUDIT_SCHEMA:
                raise ValueError(f"Unsupported collision audit schema: {audit_data.get('schema')}")
            audit_records = _collision_audit(audit_data, collision_mesh)
            collision_checked = True
            inputs["collision_audit"] = str(args.collision_audit)
            inputs["collision_source"] = "godot_scene_audit"
        else:
            inputs["collision_source"] = "not_provided"
        inputs["chunk_sources"] = [str(p) for p in chunk_paths]
        inputs["dataset"] = dataset or "Richmond / Church Hill"
        inputs["collision_audit_missing_chunks"] = []
    for key in DEFAULTS:
        config.setdefault(key, DEFAULTS[key])
    return nodes, edges, road_mesh, walk_mesh, collision_mesh, collision_checked, config, validation_kind, inputs, audit_records


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--intended", type=Path, help="Intended network JSON (or package containing network)")
    parser.add_argument("--chunks", type=Path, action="append", required=True,
                        help="Generated chunk package, collision audit fixture, or synthetic fixture JSON")
    parser.add_argument("--collision-audit", type=Path, help="Road collision audit exported from Godot scenes")
    parser.add_argument("--config", type=Path, help="Free-drive config JSON (sidewalk width, thresholds)")
    parser.add_argument("--output", type=Path, required=True, help="Machine-readable JSON report")
    parser.add_argument("--map", type=Path, required=True, help="Annotated SVG map for visual review")
    parser.add_argument("--validation-kind", choices=("auto", "real_map", "synthetic_fixture"), default="auto")
    parser.add_argument("--sample-step-m", dest="sample_step_m", type=float)
    parser.add_argument("--elevation-step-m", dest="elevation_step_m", type=float)
    parser.add_argument("--max-grade", dest="max_grade", type=float)
    parser.add_argument("--max-step-m", dest="max_step_m", type=float)
    parser.add_argument("--sidewalk-width-m", dest="sidewalk_width_m", type=float)
    parser.add_argument("--min-gap-m", dest="min_gap_m", type=float)
    parser.add_argument("--intersection-radius-m", dest="intersection_radius_m", type=float)
    parser.add_argument("--sidewalk-end-margin-m", dest="sidewalk_end_margin_m", type=float)
    args = parser.parse_args(argv)
    nodes, edges, road_mesh, walk_mesh, collision_mesh, collision_checked, config, kind, inputs, audit = _load_inputs(args)
    report = validate_road_network(nodes, edges, road_mesh, walk_mesh, collision_mesh,
                                   collision_checked, config, kind, inputs, audit)
    locator = {}
    for mesh in (road_mesh, walk_mesh):
        for owner, bbox in mesh.chunk_bounds.items():
            existing = locator.get(owner)
            if existing is None:
                locator[owner] = list(bbox)
            else:
                existing[0] = min(existing[0], bbox[0])
                existing[1] = min(existing[1], bbox[1])
                existing[2] = max(existing[2], bbox[2])
                existing[3] = max(existing[3], bbox[3])
    report["map"] = {"path": str(args.map), "format": "svg"}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2, sort_keys=False) + "\n", encoding="utf-8")
    write_annotated_map(args.map, nodes, edges, report, locator)
    summary = report["summary"]
    print(json.dumps({
        "report": str(args.output),
        "map": str(args.map),
        "validation_kind": kind,
        "failure_count": summary["failure_count"],
        "counts_by_category": summary["counts_by_category"],
        "collision_holes_verified": summary["collision_holes_verified"],
    }, separators=(",", ":")))
    return 0 if summary["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
