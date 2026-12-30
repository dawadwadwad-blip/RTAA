"""Run after tools/east_roof_check.gd with the graphical renderer."""
import json
from pathlib import Path
out_dir=Path(__file__).resolve().parents[1]/'outputs'
b=json.loads((out_dir/'rva_gis/rva_buildings.geojson').read_text(encoding='utf8'))['features']
import shapely as sh, numpy as np
from pyproj import Transformer
t=Transformer.from_crs(4326,26918,always_xy=True)
f=np.fromfile(out_dir/'roof_triangles.bin',np.float32).reshape(-1,3,3)
print(len(f))
normal=np.cross(f[:,1]-f[:,0],f[:,2]-f[:,0])
f=f[(abs(normal[:,1])>.03)&(f[:,:,1].min(axis=1)>41)]
tri=sh.polygons(f[:,:,[0,2]])
tree=sh.STRtree(tri)
result=[]
for a in b:
 if a['geometry']['type']!='Polygon':continue
 x,y=t.transform(*zip(*a['geometry']['coordinates'][0]))
 p=sh.Polygon(np.stack([np.array(x)-286036.806,4156591.391-np.array(y)],axis=1)).buffer(-.7)
 if p.area<40 or p.centroid.distance(sh.Point(160,0))>180:continue
 x,z,X,Z=p.bounds
 grid=sh.points(np.mgrid[x:X:1.5,z:Z:1.5].reshape(2,-1).T)
 grid=grid[sh.contains(p,grid)]
 i,j=tree.query(grid,predicate='intersects')
 if len(set(i))<.85*len(grid):continue
 v=f[j];n=np.cross(v[:,1]-v[:,0],v[:,2]-v[:,0])
 ht=v[:,0,1]-((sh.get_coordinates(grid[i])-v[:,0,:][:,[0,2]])*n[:,[0,2]]).sum(axis=1)/n[:,1]
 top=np.full(len(grid),-1.)
 np.maximum.at(top,i,ht)
 g=a['properties']['tags']
 result.append((np.mean(abs(top[top>0]-np.median(top[top>0]))<.05),a['id'],g.get('name',''),g.get('roof:shape',''),g.get('addr:housenumber',''),g.get('addr:street','')))
print(len(result),sum(a[0]>=.9 for a in result))
from collections import Counter
print(Counter((a[3],a[0]>=.9) for a in result))
for a in sorted(result):
 if a[3] in ('gabled','hipped','mansard'): print(round(a[0],2),*a[1:])
import csv
with open(out_dir/'East_End_roof_audit.csv','w',newline='',encoding='utf-8-sig') as out:
 writer=csv.writer(out)
 writer.writerow(['OSM ID','Name','Number','Street','Local OSM roof shape','Fraction within 5 cm of median','Review'])
 for frac,ref,name,shape,num,street in sorted(result,key=lambda a:(a[5],a[4])):
  writer.writerow([ref,name,num,street,shape,round(frac,3),'Check silhouette' if frac>=.9 and shape in ('gabled','hipped','mansard') else 'Check drainage slope' if frac>=.9 and shape=='skillion' else 'Unclassified'])
