"""Recover a locked facade experiment from the existing Church Hill road graph.

Never cooks roads, terrain, building shells or collision. Dimensions follow the
same source snapshot and height calculation as build_rva_3d_blocks.py.
"""
import hashlib
import json
import math
import time
from pathlib import Path

import numpy as np
import shapely
from pyproj import Transformer
from shapely.geometry import LineString, Point, Polygon, shape, mapping
from shapely.ops import transform, unary_union, nearest_points

from build_rva_3d_blocks import DISTRICTS, Terrain, building_height, footprint_profile
from prepare_richmond_free_drive import read_surface, shortest_path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'outputs/facades/church_hill'


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def write(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + '.tmp')
    content=json.dumps(data, indent=2) + '\n'
    if path.exists() and path.read_text(encoding='utf-8')==content:
        return
    temporary.write_text(content, encoding='utf-8')
    replace(temporary,path)


def replace(source,destination):
    for attempt in range(8):
        try:
            Path(source).replace(destination)
            return
        except PermissionError:
            if attempt==7:
                raise
            time.sleep(min(2,.1*2**attempt))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def inventory(output=OUT):
    config = read(ROOT / 'data/richmond_free_drive.json')
    streets = read(ROOT / 'outputs/development/cache/streets.json')
    network = streets['network']
    gis = ROOT / 'outputs/rva_gis'
    source = read(gis / 'rva_gis_manifest.json')
    assert streets['snapshot_sha256'] == sha(gis / 'rva_gis_manifest.json')
    features = read(gis / 'rva_buildings.geojson')['features']
    assert sha(gis / 'rva_buildings.geojson') == source['files_sha256']['rva_buildings.geojson']
    project = Transformer.from_pipeline(source['source_projection'])
    inverse = Transformer.from_crs(26918, 4326, always_xy=True)
    origin = source['origin_grid_m_en']
    surface = read_surface(gis, source)
    grid = source['heightmap']
    terrain = Terrain(grid, np.fromfile(gis / grid['raw_little_endian_uint16'], dtype='<u2').reshape(grid['size_px'][::-1]), np)
    anchors = {name: project.transform(*point) for name, point in DISTRICTS.items()}
    nodes = {r['id']: r['xz'] for r in network['nodes']}
    edges = network['edges']

    def junction(pair):
        shared = [{edge[k] for edge in edges if edge['name'] == street for k in ('a', 'b')} for street in pair[:2]]
        ids = shared[0] & shared[1]
        if len(pair) == 3:
            ids &= {pair[2]}
        assert len(ids) == 1, pair
        return ids.pop()

    extension = config['extensions'][0]
    corners = [junction(pair) for pair in extension['corners']]
    boundary = []
    for i, street in enumerate(extension['streets']):
        boundary += [nodes[n] for n in shortest_path(nodes, edges, corners[i], corners[(i + 1) % len(corners)], street)[:-1]]
    block = Polygon(boundary)
    route_ids = set(network['opening']['route_nodes'] + network['opening']['return_nodes'])
    road_lines = [LineString([nodes[e['a']], nodes[e['b']]]) for e in edges if e['a'] in route_ids and e['b'] in route_ids]
    roads = unary_union(road_lines)
    # Buildings already rendered on both sides of the existing road. This
    # selection envelope adds no road, terrain, shell, or playable territory.
    region = block.union(roads.buffer(30))
    buffer = region.buffer(45)
    all_polygons = []
    for feature in features:
        poly = shapely.orient_polygons(transform(project.transform, shape(feature['geometry'])))
        if poly.geom_type != 'Polygon' or not poly.is_valid:
            continue
        local = transform(lambda e, n: (e-origin[0], origin[1]-n), poly)
        if local.intersects(buffer):
            all_polygons.append((feature, poly, local))
    buildings = []
    for feature, poly, local in all_polygons:
        if not local.intersects(region) or local.distance(roads) > 35:
            continue
        center = poly.representative_point().coords[0]
        district = min(anchors, key=lambda name: math.dist(center, anchors[name]))
        grade, profiles = footprint_profile(poly, terrain, shapely.intersects_xy)
        height, height_source = building_height(feature['properties']['tags'], district, poly.area)
        roof = grade + height - source['origin_elevation_m']
        walls = []
        for ring_index, ring in enumerate(profiles):
            for edge_index, (a, b, samples) in enumerate(ring):
                a = np.asarray([a[0]-origin[0], origin[1]-a[1]])
                b = np.asarray([b[0]-origin[0], origin[1]-b[1]])
                length = float(np.linalg.norm(b-a))
                tangent = (b-a) / length
                # X/east Z/south is mirrored relative to the CCW ENU ring.
                normal = np.array([-tangent[1], tangent[0]])
                mid = (a+b)/2
                line = LineString([a,b])
                shared = any(line.intersection(other.boundary.buffer(.18)).length > length*.65
                             for other_feature, _, other in all_polygons if other_feature['id'] != feature['id'])
                road = np.asarray(nearest_points(Point(mid), roads)[1].coords[0])
                facing = bool(float((road-mid) @ normal) > 0 and np.linalg.norm(road-mid) < 40 and not shared and ring_index == 0)
                base = [surface.height(float(p[0]), -float(p[1])) for p in (a,b)]
                walls.append({'id': f"{feature['id']}/ring/{ring_index}/edge/{edge_index}",
                              'edge': edge_index, 'ring': ring_index, 'a_xz': a.tolist(), 'b_xz': b.tolist(),
                              'outward_xz': normal.tolist(), 'length_m': length, 'base_m': base,
                              'roof_m': roof, 'shared': shared, 'street_facing': facing,
                              'ground_profile': [[float(u), float(z-source['origin_elevation_m'])] for u,z in samples]})
        buildings.append({'id': feature['id'], 'tags': feature['properties']['tags'],
                          'footprint_xz': mapping(local), 'height_m': height, 'height_source': height_source,
                          'roof_m': roof, 'walls': walls, 'source_geometry': feature['geometry'],
                          'district_assignment': district, 'photographically_verified': False})
    buildings.sort(key=lambda r:r['id'])
    # Deterministic, spatially distributed sample shared by both frameworks.
    eligible = [b for b in buildings if any(w['street_facing'] and w['length_m'] >= 3 for w in b['walls'])]
    chosen = []
    for preferred in ('osm/way/746447785',):
        chosen += [b for b in eligible if b['id'] == preferred]
    while len(chosen) < min(16, len(eligible)):
        candidates = [b for b in eligible if b not in chosen]
        def score(b):
            p = shape(b['footprint_xz']).centroid
            separation = min((p.distance(shape(c['footprint_xz']).centroid) for c in chosen), default=1)
            return separation * (1 + min(b['height_m'],20)/30 + (b['tags'].get('building') in ('commercial','retail'))*.5)
        chosen.append(max(candidates, key=score))
    views = []
    for building in chosen:
        wall = max((w for w in building['walls'] if w['street_facing']), key=lambda w:w['length_m'])
        mid = (np.array(wall['a_xz'])+wall['b_xz'])/2
        camera = np.asarray(nearest_points(Point(mid), roads)[1].coords[0])
        ground = surface.height(float(camera[0]), -float(camera[1]))
        views.append({'name': building['id'].replace('/','_'), 'building_id': building['id'], 'wall_id': wall['id'],
                      'position': [float(camera[0]), ground+1.7, float(camera[1])],
                      'target': [float(mid[0]), float(np.mean(wall['base_m'])+min(4,building['height_m']*.4)), float(mid[1])], 'fov': 67})
    center = np.asarray(block.centroid.coords[0])
    ground = surface.height(float(center[0]), -float(center[1]))
    views.append({'name':'elevated_overview','position':[float(center[0]-80),ground+75,float(center[1]+80)],
                  'target':[float(center[0]),ground,float(center[1])], 'fov':67})
    west,south,east,north = buffer.bounds
    lon1,lat1 = inverse.transform(origin[0]+west,origin[1]-north)
    lon2,lat2 = inverse.transform(origin[0]+east,origin[1]-south)
    area = {'schema':'rva-facade-area/1','name':'church_hill','horizontal_epsg':26918,
            'source_manifest_sha256':sha(gis/'rva_gis_manifest.json'),'origin_grid_m_en':origin,
            'origin_elevation_m':source['origin_elevation_m'],'axis_order':['east','up','south'],
            'height_convention':'Existing DEM maximum under footprint + unchanged OSM/district height. No LiDAR building-height claim.',
            'existing_block_polygon_xz':mapping(block),'target_region_xz':mapping(region),
            'imagery_margin_m':45,'imagery_bbox_wsen':[lon1,lat1,lon2,lat2],
            'sample_ids':[b['id'] for b in chosen], 'building_count':len(buildings),
            'source_assets_unchanged':{p:sha(ROOT/p) for p in ['data/richmond_free_drive.json','godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn']}}
    write(output/'area.json', area)
    write(output/'buildings.json', buildings)
    write(output/'baseline_views.json', views)
    write(output/'context_buildings.json',[f for f,p,l in all_polygons])
    return area


if __name__ == '__main__':
    print(json.dumps(inventory(), indent=2))
