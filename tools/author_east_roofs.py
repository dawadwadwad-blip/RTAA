"""Build local roof planes from reviewed cross sections (metres along inward normal)."""
import json, csv, glob, hashlib, math
from pathlib import Path
import numpy as np
import shapely as sh
from pyproj import Transformer

t=Transformer.from_crs(4326,26918,always_xy=True)
s={k:v for f in glob.glob('data/ch_reconstruction/*.json') for k,v in json.load(open(f,encoding='utf8')).items()}
b={a['id']:a for f in ['outputs/church-hill-all/bake.json','data/church_hill_pilot_v3.json'] for a in json.load(open(f,encoding='utf8'))['buildings']}
b.update({k:v['b'] for k,v in s.items() if 'b'in v})
def poly(a):
 x,y=t.transform(*zip(*a['geometry']['coordinates'][0]))
 return sh.Polygon(np.stack([np.array(x)-286036.806,4156591.391-np.array(y)],axis=1))
polys={a['id'].split('/')[-1]:poly(a) for a in json.load(open('outputs/rva_gis/rva_buildings.geojson'))['features'] if a['id'].startswith('osm/way/') and a['geometry']['type']=='Polygon'}

reviews_path=Path('data/ch_exterior_review.json')
reviews=json.loads(reviews_path.read_text(encoding='utf8'))
new={}
profiles={}
# Edge, address, matching Street View, visible evidence, local base color.
sites={
746447813:(1,'2300 East Grace Street','37.53167_-77.42109_pCAoSFkNJ_h0.jpg','Tall end house beside the lower pitched house, stepped party wall and two stacks.'),
746447674:(4,'2302 East Grace Street','37.53167_-77.42109_pCAoSFkNJ_h0.jpg','Lower house on right of tall corner, pitched red roof behind hood.'),
746447820:(1,'2304 East Broad Street','37.532489_-77.420248_pCAoSF0NJ_h000.jpg','Porch with decorated white spandrels between two raised stoops.'),
746447821:(6,'2300 East Broad Street','37.532533_-77.420321_pCAoSFkNJ_h000.jpg','West end porch and red pitched roof beside raised white entrance.'),
746447720:(2,'2308 East Broad Street','37.53243_-77.42007_pCAoSFkNJ_h0.jpg','East end of row with exposed brick side and left entry stairs.'),
746447739:(2,'Carrington Rowhouses','37.532489_-77.420248_pCAoSF0NJ_h180.jpg','Continuous pale row with raised entrances, dormers and pitched roof.'),
746447656:(2,'2407 East Grace Street','37.531094_-77.42018_p271v_CIL_h180.jpg','Brick end with white sash, dormer and chimney right of garden gap, matching pitched survey profile.'),
746447761:(4,'2401 East Grace Street','37.53144_-77.42044_pf3TzQiwu_h180.jpg','Corner house with green porch roof to right of tall stepped end.'),
}
dem=np.fromfile('outputs/rva_gis/rva_heightmap.r16',dtype='<u2').reshape(722,917)
for key,(edge,addr,filename,note) in sites.items():
 i='CH-'+str(key)
 if i not in b:
  p=polys[str(key)]
  cx,cz=p.centroid.coords[0]
  pts=np.array(p.exterior.coords[:-1])
  y=dem[int((939.609+cz)/2),int((1378.806+cx)/2)]*.0008143488339613093-.09
  b[i]=dict(id=i,osm_id=key,world_cx=cx,world_cz=cz,pts_xz_local=(pts-[cx,cz]).tolist(),pts_xz_world=pts.tolist(),ground_y=y,ground_y_min=y-2,eave_height_m=7.0)
 photo=Path.home()/'rva_streetview/church_hill'/filename
 reviews[i]=dict(address=addr,edge=edge,source=filename,sha256=hashlib.sha256(photo.read_bytes()).hexdigest(),status='verified_exterior',match=note)
 new[i]=s[i]=dict(b=b[i],edge=edge,address=addr,photos=[filename],mass_only=True,survey26={},material='brick',wall='#c6b99e' if key==746447739 else '#9e5440',trim='#dad5ca',door='#383737',roof='flat',rise=0,openings=[],cornice='none',eave=7.)
# Depth and elevation knots from 2025 NOAA class 6 bands. Duplicate depth = vertical return.
runs={
746447813:[(0,57.45),(7.6,59.5),(14,57.8)],
746447674:[(0,54.65),(6.9,58.75),(12.3,55.45)],
746447820:[(0,53.1),(2.6,53.1),(8,56.65),(13.6,53.4),(25,53.4)],
746447821:[(0,52.65),(1.9,52.65),(8,56.46),(14.4,52.5),(24,52.5)],
746447720:[(0,53.48),(1.5,53.48),(7.12,57.63),(13.1,53.45),(18,53.45)],
746447739:[(0,54.95),(6.4,58.25),(14.7,54.32)],
746447656:[(0,55.8),(3.55,57.7),(10.5,53.8),(14,53.52)],
746447761:[(0,53.85),(12,52.97),(17,52.97),(17,49.78),(24,49.65)],
746447697:[(0,51.47),(21.5,50.15)],
746447719:[(0,51.47),(21.5,50.15)],
746447698:[(0,50.24),(5.7,49.68),(17,49.65),(17,46.9),(24.9,46.63)],
746447700:[(0,50.18),(8.3,49.4),(22,49.4),(24.9,49.0)],
746447767:[(0,54.83),(7.9,53.1),(13.3,53.1)],
751156322:[],1506312151:[]}
def vec(p,y):return np.round([p[0],y,p[1]],5).tolist()
def quad(dst,a,b,c,d):
 dst.extend([[a,b,c],[a,c,d]])
def box(dst,c,u,v,w,d,lo,hi):
 ring=[c+u*m*w/2+v*n*d/2 for m,n in [(-1,-1),(1,-1),(1,1),(-1,1)]]
 for a,b in zip(ring,ring[1:]+ring[:1]):quad(dst,vec(a,lo),vec(b,lo),vec(b,hi),vec(a,hi))
 quad(dst,*[vec(p,hi) for p in ring])
for key,knots in runs.items():
 i='CH-'+str(key)
 spec=s[i];site=b[i];edge=spec['edge']
 pts=np.array(site['pts_xz_local'])
 p=sh.Polygon(pts)
 a,c=pts[edge],pts[(edge+1)%len(pts)]
 u=(c-a)/np.linalg.norm(c-a);v=np.array([-u[1],u[0]]);v*=np.sign((pts.mean(0)-a)@v)
 depth=lambda q:float((q-a)@v)
 if i in new:spec['eave']=round(knots[0][1]-site['ground_y'],3)
 e=spec['eave']
 assert 3<e<17,(key,e)
 faces=[];walls=[];caps=[];light=[]
 profiles[i]=dict(faces=faces,walls=walls,caps=caps,light=light,
                  color={751156322:"#78787a",746447674:"#935b49",746447821:"#92564a"}.get(key,"#565b62"))
 def surface(ring,height):
  for tri in sh.get_parts(sh.constrained_delaunay_triangles(ring)):
   if tri.area<.00001:continue
   q=np.asarray(tri.exterior.coords[:3])
   if sh.is_ccw(tri.exterior):q=q[::-1]
   faces.append([vec(x,height(x)) for x in q])
 base=min(-4,site.get('ground_y_min',site['ground_y'])-site['ground_y']-1,spec.get('min_grade',0)-1)
 if knots:
  def section(d):return sh.LineString([a+v*d-u*60,a+v*d+u*60])
  for n,((d0,h0),(d1,h1)) in enumerate(zip(knots,knots[1:])):
   if d0==d1:
    for line in sh.get_parts(p.intersection(section(d0))):
     left,right=np.asarray(line.coords)[[0,-1]]
     quad(walls,vec(left,e+h0-knots[0][1]),vec(right,e+h0-knots[0][1]),vec(right,e+h1-knots[0][1]),vec(left,e+h1-knots[0][1]))
    continue
   height=lambda q:e+h0-knots[0][1]+(depth(q)-d0)*(h1-h0)/(d1-d0)
   slab=sh.Polygon(list(section(d0 if n else -50).coords)+list(section(d1 if n<len(knots)-2 else 60).coords)[::-1])
   surface(p.intersection(slab),height)
   for j,x in enumerate(pts):
    if i not in new and j==edge:continue
    line=sh.LineString([x,pts[(j+1)%len(pts)]]).intersection(slab)
    if line.length<.0001:continue
    l,r=np.asarray(line.coords)[[0,-1]]
    quad(walls,vec(l,base),vec(r,base),vec(r,height(r)),vec(l,height(l)))
 else:
  for j,x in enumerate(pts):
   if j==edge:continue
   y=pts[(j+1)%len(pts)]
   quad(walls,vec(x,base),vec(y,base),vec(y,e),vec(x,e))
  if key==751156322:
   # Hipped school and central cupola, proportions estimated from corner views.
   mid=pts.mean(0);half=(np.linalg.norm(c-a)-max(map(depth,pts)))/2
   ridge=[mid-u*half,mid+u*half]
   for j,x in enumerate(pts):
    y=pts[(j+1)%4]
    l,r=[min(ridge,key=lambda t:np.linalg.norm(t-q)) for q in (x,y)]
    ring=sh.Polygon([x,y,r,l]).simplify(.001)
    surface(ring,lambda q:e+(2.5 if min(np.linalg.norm(q-t) for t in ridge)<.01 else 0))
   box(walls,mid-u*6.7-v*5.9,u,v,1.15,1.05,e,e+4.25)
   for j in range(12):
    def pt(k,r):return mid+r*(u*math.cos(k*math.pi/6)+v*math.sin(k*math.pi/6))
    for lo,hi,r1,r2,target in [(2.25,4.05,1.1,1.1,light),(4.05,4.24,1.26,1.26,light),(4.24,4.8,1.26,.99,light),(4.8,5.24,.99,0,light)]:
     quad(target,vec(pt(j,r1),e+lo),vec(pt(j+1,r1),e+lo),vec(pt(j+1,r2),e+hi),vec(pt(j,r2),e+hi))
    if j%2==0:box(caps,pt(j,1.1),u,v,.42,.42,e+2.68,e+3.87)
  else:
   surface(p,lambda q:e)
   # 2518: exposed end wall, three parapet levels, no inferred ridge.
   for start,end,rise in [(0,3.3,.48),(3.3,8.4,.86),(8.4,10.85,.42)]:
    box(walls,a+v*.12+u*(start+end)/2,u,v,end-start,.24,e-.02,e+rise)
    box(caps,a+v*.12+u*(start+end)/2,u,v,end-start,.3,e+rise,e+rise+.07)
 area=sum(sh.Polygon(np.array(row)[:,[0,2]]).area for row in faces)
 assert abs(area-p.area)<.01,(key,area,p.area)
 print(i,len(faces),round(area,1),e)
for path,content in [(reviews_path,reviews),(Path('data/ch_reconstruction/east_mass.json'),new),(Path('data/east_roof_profiles.json'),profiles)]:
 path.write_text(json.dumps(content,indent=2,ensure_ascii=False)+'\n',encoding='utf8')

