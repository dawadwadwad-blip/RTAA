"""Reproduce the limited OSM2World input from the local game snapshot."""

import argparse
from collections import Counter
from pathlib import Path
import json
import math
import sys
import xml.etree.ElementTree as ET

from pyproj import Transformer
from shapely.geometry import LineString, Point, Polygon, shape

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from prepare_richmond_free_drive import checked_file, read_json, read_surface


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "outputs/architecture-review/poc")
    folder = parser.parse_args().output
    gis = ROOT / "outputs/rva_gis"
    manifest = read_json(gis / "rva_gis_manifest.json")
    surface = read_surface(gis, manifest)
    roads = read_json(checked_file(gis, manifest, "rva_roads.geojson"))["features"]
    shells = read_json(checked_file(gis, manifest, "rva_buildings.geojson"))["features"]
    corners = [49619592, 569028311, 2724379775, 49624344]
    nodes = {}
    for road in roads:
        props = road["properties"]
        for node, lonlat, xz in zip(props["osm_node_ids"], road["geometry"]["coordinates"],
                                    props["centerline_local_xz_m"], strict=True):
            if node is not None:
                nodes[node] = (tuple(lonlat), xz)
    block = Polygon([nodes[n][1] for n in corners]).buffer(20)
    selected = {}
    ways = []
    counts = Counter()
    next_node = 100_000_000_000
    polygon_nodes = {}
    project = Transformer.from_pipeline(manifest["source_projection"])
    oe, on = manifest["origin_grid_m_en"]
    for shell in shells:
        props = shell["properties"]
        geom = shape(shell["geometry"])
        center = geom.representative_point()
        # Test shell inclusion in the same local projection used by the snapshot.
        east, north = project.transform(center.x, center.y)
        if not block.covers(Point(east - oe, on - north)):
            continue
        if props["osm_type"] != "way" or geom.geom_type != "Polygon" or geom.interiors:
            counts["omitted_complex_buildings"] += 1
            continue
        ring = []
        for xy in geom.exterior.coords:
            if xy not in polygon_nodes:
                polygon_nodes[xy] = next_node
                next_node += 1
            node = polygon_nodes[xy]
            selected[node] = xy
            ring.append(node)
        ways.append((props["osm_id"], ring, props["tags"]))
        counts["building_ways"] += 1
    for road in roads:
        props = road["properties"]
        ids = props["osm_node_ids"]
        if props["tags"].get("name") not in {
                "North 20th Street", "North 21st Street", "East Franklin Street", "East Grace Street"}:
            continue
        run = []
        for a, b in zip(ids, ids[1:]):
            if a is not None and b is not None and block.intersects(LineString([nodes[a][1], nodes[b][1]])):
                if not run:
                    run.append(a)
                if a != run[-1]:
                    raise ValueError("Noncontiguous road in fixture")
                run.append(b)
        if run:
            selected.update({n: nodes[n][0] for n in run})
            ways.append((props["osm_id"], run, props["tags"]))
            counts["road_ways"] += 1
    if len({way for way, _, _ in ways}) != len(ways):
        raise ValueError("Duplicate fixture way")
    osm = ET.Element("osm", version="0.6", generator="RVA fixed block comparison")
    for node, (lon, lat) in sorted(selected.items()):
        ET.SubElement(osm, "node", id=str(node), version="1", lon=str(lon), lat=str(lat))
    for way, ids, tags in sorted(ways):
        item = ET.SubElement(osm, "way", id=str(way), version="1")
        for node in ids:
            ET.SubElement(item, "nd", ref=str(node))
        for key, value in sorted(tags.items()):
            ET.SubElement(item, "tag", k=key, v=value)
    folder.mkdir(parents=True, exist_ok=True)
    ET.ElementTree(osm).write(folder / "block.osm", encoding="utf-8", xml_declaration=True)
    controls = []
    for n in corners:
        loc, (x, z) = nodes[n]
        controls.append(dict(node=n, lonlat=loc, xz_m=[x, z], ground_m=surface.height(x, -z)))
    grades = []
    for a, b in zip(controls, controls[1:] + controls[:1]):
        distance = math.dist(a["xz_m"], b["xz_m"])
        grades.append(100 * (b["ground_m"] - a["ground_m"]) / distance)
    result = dict(schema=1, counts=dict(counts), controls=controls, endpoint_grades_pct=grades,
                  source_hashes=manifest["files_sha256"], attribution=manifest["attributions"]["vectors"])
    (folder / "fixture.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps({"counts": dict(counts), "grades": grades}))


if __name__ == "__main__":
    main()
