"""Bake offline Church Hill detail scenes against the existing OSM/DEM shells."""
from collections import defaultdict
from pathlib import Path
import json
import math

import numpy as np
from pyproj import Transformer
from shapely import intersects_xy, orient_polygons
from shapely.geometry import LineString, Point, shape
from shapely.ops import nearest_points, transform, unary_union

from build_rva_3d_blocks import Terrain, building_height, chunk_id, footprint_profile
from prepare_richmond_free_drive import checked_file, read_json

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "godot/station_trial"
GIS = ROOT / "outputs/rva_gis"
OUTPUT = PROJECT / "assets/church_hill_architecture"
CHURCH = "osm/way/400327565"
COLORS = {
    "clapboard": "e8e2d2", "cream": "f8ecd2", "slate": "494c51",
    "shadow": "333f45", "glass": "536971", "stone": "aaa393",
    "oxblood": "69423d", "sage": "647769", "pine": "354f4b",
    "brick": "995f50", "buff": "ae7960", "red": "894e42",
    "lap": "d3cdbe", "shutter": "354039",
}


class Batch:
    """Godot MultiMesh transforms, batched by primitive and finish per GIS cell."""
    def __init__(self):
        self.groups = defaultdict(list)
        self.ids = []

    def part(self, p, y, size, tangent, finish, mesh="box"):
        dx, dz = tangent
        w, h, d = size
        self.groups[(mesh, finish)].extend(
            [dx*w, 0, -dz*d, p[0], 0, h, 0, y, dz*w, 0, dx*d, p[1]])

    def save(self, path):
        lines = ["[gd_scene format=3]", '',
                 '[ext_resource type="Texture2D" path="res://assets/shockoe_materials/Bricks097_Color.jpg" id="masonry"]']
        for finish in sorted({finish for _, finish in self.groups}):
            # Godot serialization stores linear colors.
            rgb = [int(COLORS[finish][i:i+2], 16)/255 for i in (0, 2, 4)]
            rgb = [v/12.92 if v <= .04045 else ((v+.055)/1.055)**2.4 for v in rgb]
            masonry = finish in ("brick","red","buff")
            if masonry:
                rgb = [.48+1.35*v for v in rgb]
            lines += [f'\n[sub_resource type="StandardMaterial3D" id="{finish}"]',
                      'albedo_color = Color(%s, 1)' % ', '.join(f'{v:.5f}' for v in rgb)]
            if masonry:
                lines += ['albedo_texture = ExtResource("masonry")', 'uv1_triplanar = true',
                          'uv1_world_triplanar = true', 'uv1_scale = Vector3(0.62, 0.62, 0.62)',
                          'texture_filter = 5']
        for (mesh, finish), values in sorted(self.groups.items()):
            key = mesh + "_" + finish
            kind = {"box": "BoxMesh", "gable": "PrismMesh", "spire": "CylinderMesh",
                    "octagon": "CylinderMesh"}[mesh]
            lines += [f'\n[sub_resource type="{kind}" id="shape_{key}"]',
                      f'material = SubResource("{finish}")']
            if mesh in ("spire", "octagon"):
                lines += ["radial_segments = 8", "rings = 0", "height = 1.0",
                          "bottom_radius = 0.5", "top_radius = " + ("0.0" if mesh == "spire" else "0.5")]
            lines += [f'\n[sub_resource type="MultiMesh" id="instances_{key}"]',
                      'transform_format = 1', f'mesh = SubResource("shape_{key}")',
                      f'instance_count = {len(values)//12}',
                      'buffer = PackedFloat32Array(' + ','.join(f'{v:.4f}' for v in values) + ')']
        lines += ['\n[node name="ChurchHillArchitecture" type="Node3D"]',
                  'metadata/osm_ids = PackedStringArray(' + ','.join(map(json.dumps, self.ids)) + ')']
        for mesh, finish in sorted(self.groups):
            key = mesh + "_" + finish
            lines += [f'\n[node name="{key}" type="MultiMeshInstance3D" parent="."]',
                      f'multimesh = SubResource("instances_{key}")']
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def windows(part, x, y, w, h):
    part(x, y, .09, w+.19, h+.20, .12, "cream")
    part(x, y, .165, w, h, .055, "glass")
    part(x, y, .204, w, .065, .045, "cream")
    part(x, y, .204, .045, h, .045, "cream")
    part(x, y-h/2-.12, .16, w+.31, .13, .32, "stone")


def wall_detail(batch, a, b, floor, roof, tags, seed, church=False):
    width = np.linalg.norm(b-a)
    tangent = (b-a)/width
    normal = np.array([-tangent[1], tangent[0]])
    def part(x, y, out, w, h, d, finish):
        batch.part((a+b)/2 + tangent*x + normal*out, y, (w,h,d), tangent, finish)
    height = roof-floor
    color = "clapboard" if church else ("buff","red","brick")[seed%3]
    if tags.get("building:material") in ("wood","weatherboard"):
        color = "clapboard"
    part(0, floor+height/2-.3, .018, width, height+.6, .035, color)
    part(0, roof-.15, .12, width+.10, .30, .27, "cream")
    if church:
        for y in np.arange(floor+.4, roof-.4, .31):
            part(0, y, .044, width, .030, .06, "lap")
        if width >= 4.8:
            bays = max(1, round(width/4.4))
            for i in range(bays):
                x = width*((i+.5)/bays-.5)
                y = floor+height*.51
                windows(part, x, y, 1.28, 3.6)
                for side in (-1,1):
                    part(x+side*1.02,y,.11,.55,3.64,.13,"shutter")
                for offset in (-1.2,-.60,.60,1.2):
                    part(x,y+offset,.205,1.28,.055,.045,"cream")
        return
    part(0, roof-.48, .095, width, .12, .22, "stone")
    for x in np.arange(-width/2+.29, width/2-.1, .64):
        part(x, roof-.34, .15, .12, .19, .23, "cream")
    bays = max(2, round(width/2.4))
    stories = max(2, min(4, round(height/3.25)))
    door = seed%2*(bays-1)
    for bay in range(bays):
        x = width*((bay+.5)/bays-.5)
        for level in range(stories):
            if level == 0 and bay == door:
                part(x, floor+1.50, .12, 1.33, 2.60, .20, "cream")
                part(x, floor+1.38, .24, 1.06, 2.13, .09, ("oxblood","sage","pine")[seed%3])
                part(x, floor+2.60, .23, 1.07, .25, .08, "glass")
                for step in range(3):
                    part(x, floor-.20+.09*step, .26+(2-step)*.29, 1.52, .48+.18*step, .37, "stone")
            else:
                windows(part, x, floor+(level+.57)*height/stories, min(1.05,width/bays*.48), 1.50)


def church_roof(batch, ring, roof, grade):
    # Snapshot vertices bound the north tower, nave and projecting transept.
    t = ring[0]-ring[1]
    t /= np.linalg.norm(t)
    south = np.array([-t[1], t[0]])
    front = (ring[2]+ring[4])/2
    def part(x,z,y,w,h,d,finish,mesh="box",axis=None):
        batch.part(front+t*x+south*z, roof+y, (w,h,d), t if axis is None else axis, finish, mesh)
    part(0,-.12,grade-roof+1.95,2.45,3.90,.24,"cream")
    part(0,-.26,grade-roof+1.76,2.06,3.52,.12,"pine")
    part(0,-.35,grade-roof+1.76,.08,3.52,.05,"clapboard")
    part(0,-.58,grade-roof+.12,2.83,.26,1.20,"stone")
    part(0,-.58,grade-roof+4.15,3.05,.66,1.35,"clapboard","gable")
    for side in (-1,1):
        part(side*1.30,-1.10,grade-roof+2.00,.18,3.80,.18,"cream")
    part(0,-.09,-3.30,1.48,2.35,.20,"cream")
    part(0,-.21,-3.30,1.22,2.12,.09,"shadow")
    for y in np.arange(-4.18,-2.24,.24):
        part(0,-.28,y,1.22,.085,.08,"cream")
    for z,w,d,h,axis in [(17.8,15.2,28.2,5.5,t),(19.4,9.2,19.4,4.2,south)]:
        part(0,z,h/2,w,h,d,"slate","gable",axis)
        for sign in (-1,1):
            center = front+south*z + np.array([-axis[1],axis[0]])*sign*d*.5
            batch.part(center,roof+h*.48,(w*.95,h*.96,.12),axis,"clapboard","gable")
    part(0,2.30,2.2,4.1,4.5,4.55,"clapboard")
    part(0,2.30,4.5,4.48,.46,4.85,"cream")
    part(0,2.30,6.3,3.40,3.2,3.52,"shadow")
    for angle in range(4):
        a = t*math.cos(angle*math.pi/2)+south*math.sin(angle*math.pi/2)
        outward = np.array([-a[1],a[0]])
        mid = front+south*2.30+outward*1.76
        for side in (-1,1):
            batch.part(mid+a*side*1.47,roof+6.3,(.36,3.26,.28),a,"cream")
        for y in np.arange(5.05,7.78,.34):
            batch.part(mid,roof+y,(2.66,.11,.22),a,"clapboard")
    part(0,2.30,8.05,4.06,.45,4.18,"cream")
    part(0,2.30,8.92,3.18,1.35,3.18,"clapboard","octagon")
    part(0,2.30,9.77,3.32,.35,3.32,"cream","octagon")
    part(0,2.30,10.98,2.40,2.12,2.40,"clapboard","octagon")
    part(0,2.30,12.12,2.60,.28,2.60,"cream","octagon")
    part(0,2.30,13.54,2.48,2.60,2.48,"slate","spire")
    part(0,2.30,15.42,.13,1.25,.13,"cream")
    part(0,2.30,15.61,.78,.12,.13,"cream")


def build():
    manifest = read_json(GIS/"rva_gis_manifest.json")
    project = Transformer.from_pipeline(manifest["source_projection"])
    east,north = manifest["origin_grid_m_en"]
    def local(point):
        return np.array([point[0]-east,north-point[1]])
    def features(name):
        return read_json(checked_file(GIS,manifest,name))["features"]
    shapes = {f["id"]:(orient_polygons(transform(project.transform,shape(f["geometry"]))),f["properties"]["tags"])
              for f in features("rva_buildings.geojson")}
    church = shapes[CHURCH][0]
    roads = unary_union([transform(project.transform,shape(f["geometry"])) for f in features("rva_roads.geojson")
                         if f["properties"]["tags"].get("highway") in {"residential","tertiary","secondary","primary","unclassified"}])
    grid = manifest["heightmap"]
    codes = np.fromfile(checked_file(GIS,manifest,grid["raw_little_endian_uint16"]),dtype="<u2")
    terrain = Terrain(grid,codes.reshape(grid["size_px"][::-1]),np)
    chunk_size = read_json(PROJECT/"assets/rva_gis/meshes/rva_chunks.json")["streaming_cell_m"]
    inventory = read_json(ROOT/"outputs/facades/church_hill/buildings.json")
    taken = {b["id"] for b in inventory}
    batches = defaultdict(Batch)
    count = 0
    for id_, (poly,tags) in sorted(shapes.items(), key=lambda item:(item[1][0].distance(church),item[0])):
        landmark = id_ == CHURCH
        if not landmark and (count >= 24 or id_ in taken or poly.distance(church)>230 or
                tags.get("building") not in ("semidetached_house","terrace","house")):
            continue
        if poly.geom_type != "Polygon":
            continue
        if not landmark and tags["building"] == "house" and not any(
                other != id_ and poly.boundary.intersection(p.buffer(.22)).length > 4
                for other,(p,_) in shapes.items() if p.distance(poly)<.22):
            continue
        pts = list(poly.exterior.coords)
        candidates = []
        for a,b in zip(pts,pts[1:]):
            line = LineString([a,b])
            if not 4 <= line.length <= 18:
                continue
            mid = line.interpolate(.5,normalized=True)
            street = nearest_points(mid,roads)[1]
            ray = LineString([mid,street])
            if ray.length > 25 or ray.length < 1 or ray.intersection(poly).length>.2:
                continue
            if any(ray.intersection(p).length>.25 for other,(p,_) in shapes.items()
                   if other!=id_ and p.distance(mid)<=ray.length):
                continue
            candidates.append((ray.length,a,b))
        if not landmark and not candidates:
            continue
        center = poly.representative_point()
        cell = chunk_id("church_hill",math.floor((center.x-east)/chunk_size),math.floor((center.y-north)/chunk_size))
        batch = batches[cell]
        grade,_ = footprint_profile(poly,terrain,intersects_xy)
        roof = grade + building_height(tags,"church_hill",poly.area)[0] - manifest["origin_elevation_m"]
        edges = list(zip(pts,pts[1:])) if landmark else [min(candidates)[1:]]
        for a,b in edges:
            profile = terrain.edge(a,b)
            ground = sum(z for _,z in profile)/len(profile)-manifest["origin_elevation_m"]
            wall_detail(batch,local(a),local(b),ground,roof,tags,int(id_.split("/")[-1]),landmark)
            if not landmark:
                edge = np.subtract(b,a)
                tangent = edge/np.linalg.norm(edge)
                chimney = a + edge*.18 + np.array([-tangent[1],tangent[0]])*2.65
                if poly.contains(Point(chimney).buffer(.64)):
                    direction = tangent * [1,-1]
                    batch.part(local(chimney),roof+.69,(.78,1.4,.68),direction,"brick")
                    batch.part(local(chimney),roof+1.43,(.89,.16,.79),direction,"stone")
        if landmark:
            # Use source ordering for the surveyed north projection.
            raw = next(f for f in features("rva_buildings.geojson") if f["id"]==id_)
            ring = [local(project.transform(*p)) for p in raw["geometry"]["coordinates"][0]]
            church_roof(batch,ring,roof,grade-manifest["origin_elevation_m"])
        else:
            count += 1
        batch.ids.append(id_)
    if count != 24:
        raise ValueError(f"Expected 24 street-visible residential frontages, found {count}")
    OUTPUT.mkdir(exist_ok=True)
    for cell,batch in sorted(batches.items()):
        batch.save(OUTPUT/(cell+".tscn"))
        print(cell,len(batch.ids),len(batch.groups))


if __name__ == "__main__":
    build()
