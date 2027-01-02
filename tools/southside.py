"""Local corridor cook. Run with the 7118c6090... DEM used by the original perimeter."""
import json
from pathlib import Path
import sys
import numpy as np
import rasterio
from scipy.interpolate import PchipInterpolator

data = Path(__file__).resolve().parents[1]/"data"
ring = json.loads((data/"ring_source.json").read_bytes())
streets = json.loads((data/"ring_streets.json").read_bytes()) + json.loads((data/"metro_drive.json").read_bytes())["ways"]
ways = {w["id"]: w for w in streets+ring}
dem = rasterio.open(sys.argv[1])
# Survey chainage along the south bank, with vertical curves through low points.
# Lift only where necessary for streets, ravines and existing approach ties.
stations = [
    (-5200,77.14),(-4740,54),(-4610,48),(-4460,44),(-4380,42),
    (-4260,45),(-4110,49),(-4020,49),(-3910,51),(-3825,52),(-3710,48.5),
    (-3595,52),(-3430,51),(-3220,44),(-3060,43),(-2960,41),
    (-2800,34),(-2620,40.5),(-2420,41),(-2250,39),(-2090,31),
    (-1940,27),(-1830,31.5),(-1660,24),(-1460,21.5),(-1360,21),
    (-1180,18),(-1010,16),(-920,16),(-750,19),(-540,30),(-310,39),(-150,43)]
profile = PchipInterpolator(*zip(*stations))
for w in ring:
    for p in w["pts"]:
        x,y,z = p
        if w["hw"]=="motorway" and z>400 and -5200<x<-150:
            p[1]=round(float(profile(x)),4)
            w["br"]=False
        if -64122<=w["id"]<=-64118 and x < -750:
            # Share the mainline plane at both I-95 ramp noses.
            p[1]=round(float(np.interp(x,[-1180,-1100,-920,-810,-750],[profile(-1180),19,24,29,30.5]) if x>-1180 else profile(x)),4)
            w["br"]=False

def point(key,i):
    return ways[key]["pts"][i]

river = point(294874987,22)
near = [river[0],31.05,854.0]
far = [river[0],33.6,906.0]
ring.append(dict(id=-65004,hw="secondary",ln=2,br=False,name="Riverside Access Road",
                 pts=[river,near,far],infill=True))

def ramp(key,name,main,index,end,is_exit):
    # Densify the taper along the through lane, then diverge into a separate lane.
    anchor=point(main,index)
    east=main in (-64062,-64064)
    sign=1 if east else -1
    path=np.array([p for w in ring if w["hw"]=="motorway" and w["id"] in (
        [-64061,-64062,-64063,-64064,-64065] if east else [-64023,-64024,-64025,-64026,-64027])
        for p in w["pts"]])
    path=path[np.argsort(path[:,0])]
    n=int(abs(end[0]-anchor[0])/4)+1
    x=np.linspace(anchor[0],end[0],n)
    station=abs(x-x[0])
    def ease(t):
        u=np.clip(t,0,1)
        return u*u*(3-2*u)
    offset=10.8*ease(station/125)
    z=np.interp(x,path[:,0],path[:,2])+sign*offset
    z+=(end[2]-z[-1])*ease((station-120)/(station[-1]-120))
    y=profile(x)
    # Use a constant grade away from the shared gore, softened at the joints.
    blend=np.clip((station-95)/(station[-1]-95),0,1)
    y = np.where(station<95,y,float(profile(np.interp(95,station,x)))*(1-blend)+end[1]*blend)
    # Round the local terminal. End tangents follow the receiving road.
    corner = {-65000:939.0,-65001:865.0,-65002:920.0,-65003:920.0}[key]
    z += (corner-end[2])*ease((station-120)/(station[-1]-120))
    if key == -65000:
        # Keep the outside of the bend clear of the through deck as the
        # carriageways diverge vertically. Finish tangent to West 30th.
        z -= 9.5*ease((station-75)/125)
        corner = 933.0
    join = -7
    v = np.array([x[join],z[join]])
    tangent = v-np.array([x[join-1],z[join-1]])
    control = v+12*tangent/np.linalg.norm(tangent)
    t = np.linspace(0,1,15)[:,None]
    rounded = (1-t)**3*v+3*(1-t)**2*t*control+3*t*t*(1-t)*[end[0],corner]+t**3*end[::2]
    x,z = np.vstack((np.stack([x[:join],z[:join]],1),rounded)).T
    distance = np.r_[0,np.cumsum(np.linalg.norm(np.diff(rounded,axis=0),axis=1))]
    y = np.r_[y[:join],np.interp(distance,[0,distance[-1]],[y[join],end[1]])]
    pts=np.round(np.column_stack([x,y,z]),4).tolist()
    pts[0],pts[-1]=anchor,end
    if not is_exit: pts.reverse()
    ground=[round(float(v[0]),2) for v in dem.sample([(286036.806+x,4156591.391-z) for x,y,z in pts])]
    ring.append(dict(id=key,name=name,hw="motorway_link",ln=1,freeway=True,br=False,pts=pts,ground=ground))
    print(key,main,index,pts[0],pts[-1])

ramp(-65000,"I-64 West to West 30th Street",-64024,28,point(561373262,-1),True)
ramp(-65001,"Riverside Drive to I-64 West",-64026,30,near,False)
ramp(-65002,"I-64 East to Riverside Drive",-64062,34,far,True)
ramp(-65003,"Riverside Drive to I-64 East",-64064,9,far,False)
for w in ring:
    p=np.array(w["pts"])
    grade=np.max(abs(np.diff(p[:,1]))/np.linalg.norm(np.diff(p[:,::2],axis=0),axis=1))
    if grade>.08: print("grade",w["id"],round(grade,3))
(data/"southern_ring.json").write_text(json.dumps(ring,separators=(",",":"))+"\n")
