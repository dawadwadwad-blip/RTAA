"""Rebuild fictional western VA-195 links and Grove diamond against the Riverside ring."""
import json, sys
from pathlib import Path
import numpy as np
import rasterio
from scipy.interpolate import PchipInterpolator

data = Path(__file__).resolve().parents[1]/'data'
read = lambda name: json.loads((data/(name+'.json')).read_bytes())
ring = [w for w in read('southern_ring') if not (-64140<=w['id']<=-64125 or -65104<=w['id']<=-65100)]
ways = {w['id']:w for w in ring+read('metro_drive')['ways']+read('ring_streets')}
dem = rasterio.open(sys.argv[1])

def point(k,i):
    x,y,z = ways[k]['pts'][i]
    if k in [123061030,253547090,600023669,90276740]:
        y += (79-y)*np.clip((-x-5020)/525,0,1)
    return np.array([x,y,z])

def link(k,name,a,b,curves,profile=None):
    p = [a[::2]]
    for u,v,end in curves:
        start = p[-1]
        end = np.array(end) if end else b[::2]
        controls = np.array([start,u,v,end])
        count = int(np.ceil(np.linalg.norm(np.diff(controls,axis=0),axis=1).sum()/5))
        for t in np.linspace(0,1,count+1)[1:]:
            p.append(np.array([(1-t)**3,3*t*(1-t)**2,3*t*t*(1-t),t**3])@controls)
    s = np.r_[0,np.cumsum(np.linalg.norm(np.diff(p,axis=0),axis=1))]
    L = s[-1]
    knots = [(0,a[1]),*(profile(L) if profile else []),(L,b[1])]
    h = PchipInterpolator(*zip(*knots))(s)
    if k == -64129:
        # Share the westbound deck through the gore, including its cross sections.
        from shapely.geometry import LineString, Point
        wb = LineString([point(123061030,i)[[0,2,1]] for i in range(44,53)])
        for i,dist in enumerate(s):
            if dist > 70:
                break
            weight = np.clip((dist-49)/21,0,1)
            h[i] = h[i]*weight + wb.interpolate(wb.project(Point(p[i]))).z*(1-weight)
    pts = np.column_stack((np.array(p)[:,0],h,np.array(p)[:,1])).round(4).tolist()
    ground = [round(float(v[0]),2) for v in dem.sample([(286036.806+x,4156591.391-z) for x,y,z in pts])]
    assert max(abs(np.diff(h)/np.diff(s))) <= 0.08, k
    print(k,round(L),round(max(abs(np.diff(h)/np.diff(s))),3),round(min(h-ground),2))
    ring.append(dict(id=k,name=name,hw='motorway_link',ln=1,br=True,freeway=True,ref='I 64',pts=pts,ground=ground))

link(-64125,'Downtown Expressway to Powhite North',point(600023669,-1),point(-64036,32),[
    ((-5640,-2513),(-5631,-2620),None)])
link(-64127,'Powhite North to Downtown Expressway',point(-64034,42),point(90276740,0),[
    ((-5642,-2075),(-5627,-2090),(-5627,-2190)),
    ((-5627,-2360),(-5620,-2489),None)])
link(-64129,'Downtown Expressway to Powhite South',point(123061030,44),point(-64082,29),[
    ((-5360,-2370),(-5405,-2500),(-5500,-2500)),
    ((-5610,-2500),(-5692,-2330),(-5692,-2160)),
    ((-5692,-2010),(-5657,-1940),None)],
    lambda L:[(55,72.8),(105,76.1),(235,84.6),(310,87),(440,87),(L-145,79)])
link(-64134,'Powhite South to Downtown Expressway',point(-64080,4),point(253547090,39),[
    ((-5651,-2720),(-5699,-2690),(-5699,-2550)),
    ((-5699,-2356),(-5570,-2190),(-5390,-2172)),
    ((-5290,-2162),(-5230,-2166),None)],
    lambda L:[(80,79),(160,82.8),(305,92.2),(383,96),(470,96),(580,91),(820,75),(L-42,point(253547090,34)[1])])

near = point(502782285,-1)
far = np.array([-5645,68.301,-3219.2])
ring.append(dict(id=-65104,hw='secondary',ln=2,br=False,name='Grove Avenue',infill=True,
                 pts=np.linspace(near,far,9).round(4).tolist()))
down = lambda L:[(100,79),(L-15,near[1])]
up = lambda L:[(15,near[1]),(L-88,79)]
link(-65100,'Powhite North to Grove Avenue',point(-64036,46),near,[
    ((-5622,-2975),(-5596,-3010),(-5593,-3125)),
    ((-5592,-3165),(-5600,-3172),None)],down)
link(-65101,'Grove Avenue to Powhite North',near,point(-64038,26),[
    ((-5548,-3285),(-5574,-3445),None)],up)
link(-65102,'Powhite South to Grove Avenue',point(-64078,18),far,[
    ((-5596,-3472),(-5658,-3335),None)],down)
link(-65103,'Grove Avenue to Powhite South',far,point(-64079,45),[
    ((-5682,-3140),(-5650,-3022),None)],up)
(data/'southern_ring.json').write_text(json.dumps(ring,separators=(',',':'))+'\n')
