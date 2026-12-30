"""Fit the downtown freeway decks to the offline GIS and the existing street cook."""
from collections import defaultdict
from math import ceil, dist
from shapely.geometry import LineString
from shapely.strtree import STRtree

# Adjacent OSM ways between the two clipped portions of I-95 / I-64.
NORTH = {31839583,31839711,45088166,45103256,45103262,45103264,601102852,
         601102856,601102857,601102859,601102864,601102866,1341490793,1539455045}


def fit(roads, source, ground):
    for k in sorted(NORTH - {r["id"] for r in roads}):
        props = source[k]
        tags = props["tags"]
        pts = [[x,ground((x,z))+.24,z] for x,z in props["centerline_local_xz_m"]]
        roads.append(dict(id=k,hw="motorway",ln=int(tags["lanes"]),name=tags["name"],
                          br=tags.get("bridge") == "yes",pts=pts))
    free = set()
    for i,r in enumerate(roads):
        tags = source[r["id"]]["tags"]
        if r["hw"] == "motorway" and "95" in tags.get("ref","") or (
                r["hw"] == "motorway_link" and "ground" in r):
            free.add(i)
            r["freeway"] = True
            r["ref"] = tags.get("ref") or tags.get("destination:ref","")
            pts = []
            for a,b in zip(r["pts"],r["pts"][1:]):
                count = ceil(dist(a[::2],b[::2])/10)
                pts.extend([[round(x+(y-x)*j/count,4) for x,y in zip(a,b)] for j in range(count)])
            pts.append(r["pts"][-1])
            r["pts"] = pts
            r["ground"] = [round(ground(p[::2]),3) for p in pts]

    # Shared vertices keep ramps flush with their parent carriageway.
    lines = [LineString([(x,z,y) for x,y,z in r["pts"]]) for r in roads]
    tree = STRtree(lines)
    def key(p):
        return p[0],p[2]
    y = {}
    fixed = set()
    neighbors = defaultdict(dict)
    for i,r in enumerate(roads):
        if i not in free:
            fixed.update(map(key,r["pts"]))
            continue
        grade = .055 if r["hw"]=="motorway" else .078
        for p in r["pts"]:
            x,h,z = p
            # The DEM returns water elevations between the abutments.
            if r["id"] in (601107595,601107596,1539455042):
                h = max(h,26.2-.019*max(0,z-230))
            # VA-195 is double-decked here. The two lines run nearly parallel
            # for 170 m, so point intersections alone miss this entire overlap.
            # Use opposing approach grades to reach the stacked span.
            if r["id"] == 175298361:
                h = max(h,min(28.6,22.8+.053*(x+1178.5)))
            if r["id"] in (37961319,175298409,38232909):
                h = min(h,21.7+.05*max(-1078-x,x+950,0))
            y[key(p)] = h
        for a,b in zip(r["pts"],r["pts"][1:]):
            u,v = key(a),key(b)
            neighbors[u][v] = neighbors[v][u] = dist(u,v)*grade
    # Constrain the whole shared footprint, including the first metres of each fork.
    upper = set()
    lower = set()
    for r in roads:
        if r["id"] in (175298361,38232907,90276665):
            upper.update(key(p) for p in r["pts"] if -1088 <= p[0] <= -908)
        if r["id"] in (37961319,175298409,38232909):
            lower.update(key(p) for p in r["pts"] if -1088 <= p[0] <= -908)
    # The acceleration lane and mainline already overlap before the OSM
    # junction. Share a level landing through the full width of the taper.
    merge = {key(p) for r in roads if r["id"] in
             (175298408,45088311,1539455043,1539455044,601103323)
             for p in r["pts"] if -532 <= p[2] <= -424}
    for a in merge:
        y[a] = 20.4
    fixed.update(merge)
    initial = y.copy()
    constraints = []
    for i in sorted(free):
        for j in tree.query(lines[i],predicate="crosses"):
            if j in free and i>j:
                continue
            hits = lines[i].intersection(lines[j])
            for hit in getattr(hits,"geoms",[hits]):
                if hit.geom_type != "Point":
                    continue
                pair = []
                for n in (i,j):
                    r = roads[n]
                    h = lines[n].interpolate(lines[n].project(hit)).z
                    layer = int(source[r["id"]]["tags"].get("layer",0))
                    ends = sorted(map(key,r["pts"]),key=lambda a:dist(a,(hit.x,hit.y)))
                    pair.append((layer,h,n,ends[0]))
                lo,hi = sorted(pair)
                if hi[0]==lo[0] and abs(hi[1]-lo[1])<.5:
                    continue
                constraints.append((lo,hi))
    # Project local slopes and deck clearances repeatedly. Surface roads stay fixed.
    def movable(k):
        return k in y and k not in fixed
    def separate(a,b,gap):
        u,v = movable(a),movable(b)
        dh = gap/(u+v) if u or v else 0
        if u:
            y[a] -= dh
        if v:
            y[b] += dh
    for step in range(160):
        if step < 100:
            new = {}
            for a,nb in neighbors.items():
                if movable(a) and len(nb)==2:
                    b,c = nb
                    avg = (y[b]*nb[c]+y[c]*nb[b])/(nb[b]+nb[c])
                    new[a] = .45*y[a]+.5*avg+.05*initial[a]
            y.update(new)
        for lo,hi in constraints:
            a,b = lo[3],hi[3]
            gap = 6.4 + (y[a] if lo[2] in free else lo[1]) - (y[b] if hi[2] in free else hi[1])
            if gap>0:
                separate(a,b,gap)
        for a in upper:
            y[a] = max(28.5,y[a])
        for a in lower:
            y[a] = min(21.7,y[a])
        for a,nb in neighbors.items():
            for b,limit in nb.items():
                excess = y[a]-y[b]-limit
                if excess>0:
                    separate(a,b,excess)
    for i in free:
        for p in roads[i]["pts"]:
            p[1] = round(y[key(p)],3)
    print("Freeway ways",len(free),"crossings",len(constraints))
    for lo,hi in constraints:
        gap = (y[hi[3]] if hi[2] in free else hi[1])-(y[lo[3]] if lo[2] in free else lo[1])
        if gap < 5:
            print("Review",roads[lo[2]]["id"],roads[hi[2]]["id"],round(gap,2))
