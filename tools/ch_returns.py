"""Inspect unclassified above-ground returns in local facade coordinates. Never substitute DEM for roof."""
from pathlib import Path
import sys, json
root=Path(__file__).resolve().parents[1]
src=root/'outputs/facades/church_hill/roof-evidence'
sys.path.insert(0,str(src/'python-deps'))
import laspy, pyproj,numpy as np
from shapely import Polygon,contains_xy
def sample(buildings):
    geo=json.loads((root/'outputs/rva_gis_metro_expansion/rva_gis_manifest.json').read_bytes())
    E,N=geo['origin_grid_m_en']
    crs=pyproj.Transformer.from_crs(3748,geo['horizontal_epsg'],always_xy=True)
    for file in (src/'noaa').glob('*.laz'):
        with laspy.open(file) as reader:
            for points in reader.chunk_iterator(500000):
                x,z=crs.transform(points.x,points.y);x-=E;z=N-z
                for b in buildings:
                    p=np.asarray(b['pts_xz_world'])
                    if (p.max(0)<[x.min(),z.min()]).any() or (p.min(0)>[x.max(),z.max()]).any():continue
                    m=contains_xy(Polygon(p).buffer(-.25),x,z)
                    if not m.any():continue
                    a=b['front_edge_idx'];v=p[(a+1)%len(p)]-p[a];v/=np.linalg.norm(v)
                    uv=(np.c_[x[m],z[m]]-p[(a+1)%len(p)])@np.array([[-v[0],-v[1]],[-v[1],v[0]]]).T
                    yield b['id'],file.name,np.c_[uv,np.asarray(points.z)[m],np.asarray(points.classification)[m]]
if __name__=='__main__':
    bs=json.loads((root/'outputs/church-hill-all/bake.json').read_bytes())['buildings']
    wanted=sys.argv[1:] or [k for f in (root/'data/ch_reconstruction').glob('*.json') for k in json.loads(f.read_bytes())]
    out=root/'outputs/ch-survey'
    with (out/'roof_points.csv').open('w') as f:
        f.write('building,tile,from_viewer_left_m,inward_m,y_m,classification\n')
        for key,tile,pts in sample([b for b in bs if b['id'] in wanted]):
            np.savetxt(f,pts,fmt=key+','+tile+',%.3f,%.3f,%.3f,%d')
