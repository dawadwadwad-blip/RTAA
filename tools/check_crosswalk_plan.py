"""Fast check of crosswalk and network planning without draping (pre-cook test)."""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import prepare_richmond_free_drive as prep  # noqa: E402
import shapely  # noqa: E402
from shapely.geometry import LineString  # noqa: E402


def main():
    folder = ROOT / "outputs/rva_gis"
    manifest = prep.read_json(folder / "rva_gis_manifest.json")
    surface = prep.read_surface(folder, manifest)
    config_path = ROOT / "data/richmond_free_drive.json"
    config = prep.read_json(config_path)
    preserved = prep.read_json(ROOT / "outputs/development/cache/streets.json")
    ef = ROOT / "outputs/rva_gis_neighborhoods"
    em = prep.read_json(ef / "rva_gis_manifest.json")
    esurf = prep.read_surface(ef, em)
    existing_extent = preserved.get("modeled_site_approach", {}).get("extent_en", list(surface.bounds))
    surface = prep.expanded_neighborhood_scope(surface, esurf, existing_extent)
    features = prep.read_json(prep.checked_file(ef, em, "rva_roads.geojson"))["features"]
    base = prep.plan_network(features, config)
    scope = prep.neighborhood_scope(config_path.with_name(config["neighborhoods"]), em, surface)
    nodes, edges, corners, circuit, coverage = prep.extend_network(features, config, base, scope)
    style = prep.read_json(ROOT / "outputs/rva_gis_east_main/east_main.json")
    legacy = prep.legacy_footprint(style)
    lines, polygons = [], []
    for edge in edges:
        line = LineString([(nodes[n][0], -nodes[n][1]) for n in (edge["a"], edge["b"])])
        lines.append(line)
        polygons.append(line.buffer(edge["width_m"] / 2, cap_style="round", join_style="round", quad_segs=4))
    roads = shapely.union_all(polygons, grid_size=0.0001)
    new_asphalt = roads.difference(legacy.buffer(0.002))
    crosswalks, approaches = prep.plan_crosswalks(
        edges, nodes, new_asphalt, set(coverage["ring_edges"]), set(coverage["bridge_edges"]))
    print("edges", len(edges), "nodes", len(nodes), "covered_ways", len(coverage["covered_ways"]),
          "skipped", len(coverage["skipped"]))
    print("crosswalk approaches", approaches, "paint area m2", round(crosswalks.area, 1))
    # per-borough sample count
    near = shapely.get_coordinates(crosswalks) if not crosswalks.is_empty else []
    print("crosswalk vertices", len(near))


if __name__ == "__main__":
    main()
