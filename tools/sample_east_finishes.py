"""Offline East End appearance data. Run from RTAA-EastMain with the GIS Python."""
import json, glob
from pathlib import Path
import laspy
import numpy as np
import shapely as sh
from PIL import Image
from scipy import ndimage
from pyproj import Transformer

base=Path("outputs/rva_gis")
def read(path):
    return json.loads(Path(path).read_text(encoding="utf8"))
manifest=read(base/"rva_gis_manifest.json")
ox,oy=manifest["origin_grid_m_en"]
dem=manifest["heightmap"]
grid=np.fromfile(base/dem["raw_little_endian_uint16"],"<u2").reshape(722,917)*dem["z_scale_per_code_m"]+dem["z_offset_m"]
def ground(x,z):
    return ndimage.map_coordinates(grid,[(dem["bounds_en_m"][3]-oy+z)*.5-.5,(ox+x-dem["bounds_en_m"][0])*.5-.5],order=1,mode='nearest')
def ground_at(x,z):
    return ground(np.array([x]),np.array([z]))[0]
aerial=manifest["aerial"]
rgb=np.zeros((2407,3057,3),np.uint8)
for tile in aerial["tiles"]:
    x,y=tile["offset_px"];w,h=tile["size_px"]
    rgb[y:y+h,x:x+w]=np.asarray(Image.open(base/tile["path"]))[:,:,:3]
x0=ox-aerial["bounds_en_m"][0];z0=aerial["bounds_en_m"][3]-oy
dx,dz=aerial["pixel_size_en_m"]
geo=Transformer.from_crs(4326,26918,always_xy=True)
def local(x,y):
    e,n=geo.transform(x,y)
    return e-ox,oy-n
buildings={}
for f in read(base/"rva_buildings.geojson")["features"]:
    if f["geometry"]["type"]!="Polygon":continue
    buildings["CH-"+f["id"].split("/")[-1]]=sh.Polygon(np.array(local(*map(np.array,zip(*f["geometry"]["coordinates"][0])))).T).buffer(0)
roofs={}
review=read("data/ch_exterior_review.json")
for key,record in review.items():
    if key not in buildings or record.get("status")!="verified_exterior":continue
    p=buildings[key].buffer(-1.35)
    if p.is_empty:continue
    l,t,r,b=p.bounds
    X,Z=np.meshgrid(np.arange(int((x0+l)/dx),int((x0+r)/dx)+1),np.arange(int((z0+t)/dz),int((z0+b)/dz)+1))
    valid=sh.contains_xy(p,(X+.5)*dx-x0,(Z+.5)*dz-z0)
    px=rgb[Z[valid],X[valid]].astype(float)
    if len(px)<22:continue
    red,green,blue=px.T
    clean=px[(green-red<9)&(green-blue<14)&(px.mean(1)>43)]
    if len(clean)<max(18,len(px)*.46):continue
    med=np.median(clean,axis=0)
    if np.percentile(clean.mean(1),75)-np.percentile(clean.mean(1),25)>65:continue
    # Normalize extreme shadows / sun. Retain only supported hue and relative value.
    bright=np.clip((med.mean()-50)/160,0,1)
    col=np.clip((med-med.mean())*.78+[75,78,82]+bright*105,40,200)
    roofs[key]={"tint":"#%02x%02x%02x"%tuple(col.astype(int)),"pixels":len(clean),"median":med.astype(int).tolist()}
Path("data/east_roof_tints.json").write_text(json.dumps(roofs,indent=1))
print("roof samples",len(roofs))
# Keep trunks outside footprints, travel lanes and the authored stair route.
roads=[]
for f in read(base/"rva_roads.geojson")["features"]:
    props=f["properties"];pts=props.get("centerline_local_xz_m",[])
    if len(pts)<2:continue
    typ=props["tags"].get("highway","")
    width=2.1 if typ in ("footway","steps","path","service","cycleway") else 9 if typ in ("primary","secondary","trunk") else 5.4
    roads.append(sh.LineString(pts).buffer(width))
for way in read("data/jefferson_park_stairs_route.json")["ways"]:
    roads.append(sh.LineString([(x,z) for x,y,z in way["points_xyz"]]).buffer(3.2))
barriers=sh.STRtree(roads+[p.buffer(2.1) for p in buildings.values()])
trees=[]
def add(x,z,h,r,source):
    if len(barriers.query(sh.Point(x,z),predicate='intersects')):return
    if any(np.hypot(x-a,z-c)<max(5,(r+d)*.68) for a,b,c,_,d,_ in trees):return
    trees.append([round(float(a),2) for a in [x,ground_at(x,z),z,h,r]]+[source])
# NOAA high vegetation peaks. Exclude the already dressed avenue and low shrubs.
conv=Transformer.from_crs(3748,26918,always_xy=True)
canopy=np.zeros((660,480))
for path in glob.glob("outputs/facades/church_hill/roof-evidence/noaa/*32*W.copc.laz"):
    a=laspy.read(path)
    sel=(np.asarray(a.classification)==5)&(np.asarray(a.withheld)==0)
    e,n=conv.transform(np.asarray(a.x)[sel],np.asarray(a.y)[sel])
    x,z=e-ox,oy-n
    h=np.asarray(a.z)[sel]-ground(x,z)
    inside=(x>-220)&(x<250)&(z>-330)&(z<320)&(h>4)&(h<35)
    np.maximum.at(canopy,((z[inside]+335).astype(int),(x[inside]+225).astype(int)),h[inside])
tops=ndimage.gaussian_filter(ndimage.maximum_filter(canopy,3),1.25)
peaks=np.argwhere((tops==ndimage.maximum_filter(tops,9))&(tops>7.5))
for j,i in sorted(peaks,key=lambda q:-tops[tuple(q)]):
    x,z=i-224.5,j-334.5
    if not (-80<x<240 and -210<z<230):continue
    h=tops[j,i]
    if np.count_nonzero(canopy[j-4:j+5,i-4:i+5]>h*.4)<18:continue
    add(x,z,min(26,h),np.clip(h*.31,3,7.2),"lidar")
# Jefferson Park crowns traced on local ortho tile 02048 from row 460.
for u,v,r in [(83,246,16),(98,203,14),(132,182,17),(76,277,14),(51,296,10),(139,272,10),(152,306,10),(183,336,16),(200,360,13),(240,395,18),(264,404,16),(297,402,15),(327,417,16),(351,379,15),(334,353,14),(322,320,12),(365,320,14),(395,337,14),(420,322,11),(440,379,13),(455,452,18),(401,467,8),(363,475,8),(244,301,9),(261,263,12),(195,244,9),(159,241,8),(328,257,10)]:
    add((2048+u)*dx-x0,(460+v)*dz-z0,min(21,r*1.35),r*.48,"ortho")
print("crowns",len(trees),"park",sum(q[-1]=="ortho" for q in trees))
Path("godot/station_trial/assets/east_canopy.json").write_text(json.dumps(trees))
