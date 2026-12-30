"""Bake the west river strip from the local 4 m USGS 3DEP grid and OSM trail."""
from pathlib import Path
import json
import numpy as np
import rasterio
from pyproj import Transformer
from shapely.geometry import LineString
from rasterio.features import rasterize

root = Path(__file__).resolve().parents[1]
cache = root / "outputs/rva_gis_cache"
out = root / "data"
# Reverse stationing along the north channel at 50 m steps, starting x=-1450.
level = [3.5,4.5,5.15,6.,6.35,6.55,6.7,7.,7.35,7.5,7.75,8.1,8.65,9.34,9.38,9.45,9.56,9.7,9.72,9.76,9.8,9.83,9.9,9.92,10.,10.1,10.2,10.35,10.55,10.75,11.1,11.54,12.1,12.5,13,13.5,14]
north = [-206,-216,-232,-237,-243,-256,-260,-264,-275,-292,-300,-310,-322,-332,-339,-343,-345,-348,-352,-350,-348,-343,-338,-335,-332,-326,-316,-306,-290,-275,-263,-240,-222,-204,-180,-148,-115]
south = [420,356,315,270,220,185,161,142,125,112,108,104,102,95,90,90,86,74,49,-80,-81,-77,-83,-79,-72,-58,-32,-4,19,40,60,82,105,118,140,160,180]
x,z=np.meshgrid(np.arange(-3250,-1369,5),np.arange(-610,551,5))
with rasterio.open(next(cache.glob("7118c*.tif"))) as src:
    rows,cols=rasterio.transform.rowcol(src.transform,286036.806+x.ravel(),4156591.391-z.ravel())
    ground=src.read(1)[rows,cols].reshape(x.shape).astype(float)
station=np.maximum(0,(-1450-x)/50)
def curve(v):
    return np.interp(station,np.arange(len(v)),v)
water=curve(level)
# Lower the hydro-flattened DEM underneath the boat. Raise a narrow lip above
# the water at the edge of the navigable strip, then blend back to surveyed land.
dist=np.minimum(z-curve(north),curve(south)-z)
ground=np.where(dist>0,water-.2-np.minimum(dist*.13,2.6),ground)
ground=np.where((dist<=0)&(dist>=-14),np.maximum(ground,water+.42-.07*dist),ground)
ground=np.where((x>-1450)&(dist>0),np.minimum(ground,1.),ground)
# Blend the abutments into the hillside and keep Tredegar Street clear.
for cx,cz,h,r in [(-2543,-58,12.91,11),(-2461,-389,15.,9),(-2550,-79,10.64,10)]:
    w=np.clip(2-np.hypot(x-cx,z-cz)/r,0,1)
    ground=ground*(1-w)+w*h
mask=(x>-2490)&(x<-2360)&(abs(z+365+.11*(x+2476))<8)
ground[mask]=np.minimum(ground[mask],12.1)
transform=Transformer.from_crs(4326,26918,always_xy=True)
paths={}
tracks={}
for f in json.loads((root/"outputs/rva_gis_metro_expansion/rva_roads.geojson").read_text())["features"]:
    oid=f["properties"]["osm_id"]
    tags=f["properties"].get("tags",{})
    if tags.get("highway") not in ("path","footway","steps"):continue
    pts=[[round(e-286036.806,2),round(4156591.391-n,2)] for e,n in (transform.transform(*p) for p in f["geometry"]["coordinates"])]
    if oid in (76230894,654765932,76131180):paths[oid]=pts
    if tags.get("informal")=="yes" or tags.get("access")=="private" or tags.get("bridge")=="yes":continue
    if not all(-3200<px<-2380 and -100<pz<420 for px,pz in pts):continue
    if oid in (1304362711,857186670,1147618735,1148100017):continue # cliff and wall edge
    tracks[oid]=pts
trail=paths[654765932][:-1]+paths[76230894]
assert len(trail)==17
# A short graded link joins the return ramp to the recorded north loop.
loop=[[-2543.05,-58.09],[-2573,-39],[-2608,1]]+paths[76131180][59:][::-1]
def sample(px,pz):
    return float(ground[round((pz+610)/5),round((px+3250)/5)])
walk=[[px,round(max(12.91,sample(px,pz)),2),pz] for px,pz in loop]
walk[0][1]=12.91
for i in range(1,len(walk)):
    a,b=walk[i-1],walk[i]
    length=np.hypot(b[0]-a[0],b[2]-a[2])
    b[1]=round(float(np.clip(b[1],a[1]-.06*length,a[1]+.06*length)),2)
    t=np.clip(((x-a[0])*(b[0]-a[0])+(z-a[2])*(b[2]-a[2]))/length**2,0,1)
    w=np.clip(2-np.hypot(x-a[0]-t*(b[0]-a[0]),z-a[2]-t*(b[2]-a[2]))/6,0,1)
    ground=ground*(1-w)+w*(a[1]+t*(b[1]-a[1]))
# Hydro-flattened pond edge sampled from 3DEP. Keep a shallow wading floor.
rim=[[-3147,300],[-3131,276],[-3111,262],[-3072,232],[-3051,219],[-3035,221],[-3036,243],[-3047,278],[-3055,309],[-3075,323],[-3105,333],[-3134,326],[-3147,315]]
from rasterio.features import geometry_mask
inside=geometry_mask([dict(type="Polygon",coordinates=[rim+[rim[0]]])],out_shape=x.shape,
    transform=rasterio.Affine(5,0,-3252.5,0,5,-612.5),invert=True)
ground[inside]=14.05
# Terrain-following trail mask at 25 cm per texel. Keep the ridge and the
# exposed rock face. Smooth individual raster steps only on the footpaths.
routes=[(LineString(pts),3.25 if oid in (76131180,294875025,1515659802,281597010) else 1.85)
        for oid,pts in tracks.items()]
routes.append((LineString(loop[:4]),3.25))
routes.sort(key=lambda item:item[1])
image=rasterize([(line.buffer(width/2),255 if width>3 else 140) for line,width in routes],
    out_shape=(2080,3280), transform=rasterio.Affine(.25,0,-3200,0,.25,-100),dtype="uint8")
with rasterio.open(out/"belle_paths.png","w",driver="PNG",count=1,width=3280,height=2080,dtype="uint8") as dst:
    dst.write(image,1)
grading=rasterize([(line.buffer(4),1) for line,width in routes],out_shape=x.shape,
    transform=rasterio.Affine(5,0,-3252.5,0,5,-612.5),dtype="uint8")
grading[(z<0)|inside|((x<-3025)&(z<345)&(z>202))]=0
for _ in range(2):
    adjacent=np.stack([np.roll(ground,step,axis=axis) for axis in (0,1) for step in (-1,1)])
    ground=np.where(grading,.52*ground+.48*adjacent.mean(axis=0),ground)
# Preserve a dry, graded tread at the southern shoreline.
ground=np.where(grading,np.maximum(ground,water+.83),ground)
print(len(tracks),"ways",round(sum(line.length for line,_ in routes)),"m of paths")
assert ground.shape==(233,377) and np.isfinite(ground).all()
(out/"belle_heights.bin").write_bytes(ground.astype("<f4").tobytes())
(root/"godot/station_trial/belle_profile.gd").write_text(
    "# Generated by tools/bake_belle_isle.py from local 3DEP and OpenStreetMap.\nextends RefCounted\n"+
    "".join(f"const {k} = {v}\n" for k,v in (("NORTH",north),("SOUTH",south),("LEVEL",level),("PATH",trail),("LOOP",walk),("RIM",rim),("TRACKS",tracks))), encoding="utf8")



