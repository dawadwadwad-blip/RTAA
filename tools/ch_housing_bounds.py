"""Prepare registration scan from the frozen pre-bake housing queue."""
from ch_source_viewer import *
from shapely.geometry import shape
from shapely.geometry.polygon import orient
from shapely.ops import transform
import csv
folder=ROOT/'outputs/ch-winter-survey'

def main():
    queue={r['OSM']:r for r in csv.DictReader((folder/'survey-input.csv').open(encoding='utf-8-sig'))}
    sites={r['id']:r for r in read(folder/'sites.json') if r['id'] in queue}
    geo=read(GIS/'rva_gis_manifest.json')
    project=Transformer.from_crs(4326,geo['horizontal_epsg'],always_xy=True)
    E,N=geo['origin_grid_m_en']
    def local(lon,lat):
     x,y=project.transform(lon,lat)
     return x-E,N-y
    cam=terrain_camera()
    def ground(x,y):
     return cam(dict(lng=x,lat=y,filename='',capture_date='',heading=0,pitch=0,fov=90),{})['terrain_y']
    data={}
    for feature in read(GIS/'rva_buildings.geojson')['features']:
     prop=feature['properties'];key=f"osm/{prop['osm_type']}/{prop['osm_id']}"
     if key not in sites:continue
     s=sites[key];v=s['views'][0];g=shape(feature['geometry'])
     if g.geom_type!='Polygon' or not g.is_valid or g.interiors:continue
     p=orient(transform(local,g));pts=list(p.exterior.coords)[:-1]
     x,z=p.centroid.coords[0];edge=min(range(len(pts)),key=lambda i:math.dist(pts[i],v['wall_xz'][0]))
     if math.dist(pts[edge],v['wall_xz'][0])>.1:continue
     try:ys=[ground(*q) for q in list(g.exterior.coords)[:-1]]
     except ValueError:continue
     k='CH-'+str(prop['osm_id'])
     data[k]=dict(id=k,osm_id=prop['osm_id'],label=s['address'] or key,world_cx=x,world_cz=z,ground_y=sum(ys)/len(ys),ground_y_min=min(ys),pts_xz_world=pts,pts_xz_local=[[u-x,w-z] for u,w in pts],front_edge_idx=edge,front_normal=v['normal_xz'],area_m2=p.area,source_key=key)
    (folder/'housing-bounds.json').write_text(json.dumps(data))
    src=(PROJECT/'tools/bake_ch_photo.gd').read_text().replace('for id in OS.get_cmdline_user_args().slice(1):specs[id]={}', 'data=read_json(repo.path_join("outputs/ch-winter-survey/housing-bounds.json"))\n\t\tfor id in data:specs[id]={}')
    (ROOT/'outputs/fullscan.gd').write_text(src)
    print(len(data))

if __name__ == "__main__":
    main()
