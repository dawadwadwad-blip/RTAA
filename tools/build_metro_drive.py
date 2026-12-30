"""Join the clipped metro roads to the live Free Drive cook using offline OSM node IDs."""
import collections
import heapq
import json
import math
import re
from pathlib import Path

import numpy as np

root = Path(__file__).resolve().parents[1]
gis = root / "outputs/rva_gis_metro_expansion"


def read(path):
    return json.loads((root / path).read_text(encoding="utf-8-sig"))


scene = (root / "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn").read_text(encoding="utf8")
base = {frozenset((int(a), int(b))) for a,b in re.findall(r'"a": "(\d+)",\s*"b": "(\d+)"', scene)}
probes = np.array(json.loads(scene.split("metadata/free_drive_probes = ")[1].splitlines()[0]))
target = {int(w["id"]) for w in read("data/target_area_roads.json")["ways"]}
profiles = {int(k): v for k,v in read("outputs/metro_profiles.json").items()}
ways = {f["properties"]["osm_id"]: f["properties"] for f in read(gis/"rva_roads.geojson")["features"]}
selected = target | profiles.keys()
graph = collections.defaultdict(list)
xy = {}
roads = {"primary","secondary","tertiary","motorway","trunk","residential","unclassified","living_street"}
roads |= {k+"_link" for k in roads}
for k,w in ways.items():
    tags = w["tags"]
    ids = w["osm_node_ids"]
    points = w["centerline_local_xz_m"]
    for i,node in enumerate(ids):
        if node is None:
            ids[i] = -k*100000-i
    xy.update(zip(ids,points))
    if k not in selected and (tags.get("highway") not in roads or any(tags.get(t) in ("private","no") for t in ("access","vehicle","motor_vehicle"))):
        continue
    if tags.get("name") in ("Manchester Bridge","Mayo Bridge","Robert E. Lee Memorial Bridge"):
        selected.add(k)
    for a,b in zip(ids,ids[1:]):
        length = math.dist(xy[a],xy[b])
        graph[a].append((b,length,k))
        graph[b].append((a,length,k))

# Grow from the original network. Pay only for missing links, tracing shortest
# public connections to each target component, never drawing straight shortcuts.
starts = set().union(*base) & graph.keys()
dist = dict.fromkeys(starts,0)
heap = [(0,n) for n in starts]
heapq.heapify(heap)
prev = {}
while heap:
    d,a = heapq.heappop(heap)
    if d != dist[a]:
        continue
    for b,length,k in graph[a]:
        cost = d + (0 if k in selected else length)
        if cost < dist.get(b,math.inf):
            prev[b] = (a,k)
            dist[b] = cost
            heapq.heappush(heap,(cost,b))
missing = set()
visited = set(starts)
for k in sorted(selected):
    a = ways[k]["osm_node_ids"][0]
    if a not in dist:
        missing.add(k)
        continue
    while a not in visited:
        visited.add(a)
        a,link = prev[a]
        selected.add(link)
print("base",len(base),"selected",len(selected),"disconnected",missing,"extra",len(selected-target-profiles.keys()))

if missing:
    raise ValueError(f"Disconnected roads: {missing}")
manifest = read(gis/"rva_gis_manifest.json")
h = manifest["heightmap"]
dem = np.fromfile(gis/"rva_heightmap.r16",dtype="<u2").reshape(h["size_px"][::-1])
east,north = manifest["origin_grid_m_en"]
def ground(p):
    x,z = p
    u = (east+x-h["bounds_en_m"][0])/h["pixel_size_en_m"][0]-.5
    v = (h["bounds_en_m"][3]-north+z)/h["pixel_size_en_m"][1]-.5
    i,j = max(0,min(int(u),dem.shape[1]-2)),max(0,min(int(v),dem.shape[0]-2))
    a,b = min(1,max(0,u-i)),min(1,max(0,v-j))
    value = (1-b)*((1-a)*dem[j,i]+a*dem[j,i+1])+b*((1-a)*dem[j+1,i]+a*dem[j+1,i+1])
    return float(h["z_offset_m"]+value*h["z_scale_per_code_m"])

# One height per junction. Preserve authored flyover profiles and limit grades
# on both sides of a deck, including across OSM way boundaries.
heights = {}
links = collections.defaultdict(list)
result = []
for k in sorted(selected):
    w = ways[k]
    t = w["tags"]
    bridge = t.get("bridge","no") != "no"
    ids = w["osm_node_ids"]
    profile = profiles.get(k)
    run = []
    for a,b in zip(ids,ids[1:]):
        length = math.dist(xy[a],xy[b])
        if length < .01 or (frozenset((a,b)) in base and k not in profiles):
            run = []
            continue
        if not run:
            run = [a]
            lanes = t.get("lanes","2").split(";")[0]
            result.append(dict(id=k,hw=t["highway"],ln=int(lanes) if lanes.isdigit() else 2,
                               br=bridge,name=t.get("name") or t.get("ref",""),pts=run))
        for n in (a,b):
            y = ground(xy[n])+.24
            if profile:
                nearest = min(profile,key=lambda p: math.dist(p[::2],xy[n]))
                if math.dist(nearest[::2],xy[n]) < 1:
                    y = nearest[1]
            elif bridge:
                y = max(y+3.6,14 if xy[n][1]>400 else 0)
            heights[n] = max(y,heights.get(n,-100))
        links[a].append((b,length))
        links[b].append((a,length))
        run.append(b)

for a in starts & heights.keys():
    x,z = xy[a]
    ds = (probes[:,0]-x)**2+(probes[:,2]-z)**2
    if ds.min()<16:
        heights[a] = float(probes[ds.argmin(),1])
# Level the first seven metres of each intersection. A sloping cross street
# otherwise presents the edge of its collision mesh as a step to through traffic.
junctions = {a for a in links if len(links[a]) >= 3}
near = dict.fromkeys(junctions,0.0)
heap = [(0.0,n) for n in junctions]
heapq.heapify(heap)
while heap:
    d,a = heapq.heappop(heap)
    for b,length in links[a]:
        if d+length < near.get(b,7):
            near[b] = d+length
            heapq.heappush(heap,(d+length,b))

def landing(n):
    return 7-near.get(n,7)

heap = [(-y,n) for n,y in heights.items()]
heapq.heapify(heap)
while heap:
    neg,a = heapq.heappop(heap)
    if -neg < heights[a]:
        continue
    for b,length in links[a]:
        y = -neg - .12*max(0,length-landing(a)-landing(b))
        if heights[b] < y:
            heights[b] = y
            heapq.heappush(heap,(-y,b))
for w in result:
    if w["id"] in profiles:
        w["ground"] = [round(ground(xy[n]),3) for n in w["pts"]]
    points = []
    for a,b in zip(w["pts"],w["pts"][1:]):
        points.append([xy[a][0],round(heights[a],3),xy[a][1]])
        length = math.dist(xy[a],xy[b])
        if w["id"] not in profiles and length > landing(a)+landing(b)+.2:
            for n,other in ((a,b),(b,a)):
                if landing(n) > .2:
                    x,z = [round(p+(q-p)*landing(n)/length,4) for p,q in zip(xy[n],xy[other])]
                    points.append([x,round(heights[n],3),z])
    points.append([xy[b][0],round(heights[b],3),xy[b][1]])
    w["pts"] = points
from downtown_freeways import fit
fit(result, ways, ground)
print("runs",len(result),"km",sum(math.dist(a[::2],b[::2]) for w in result for a,b in zip(w["pts"],w["pts"][1:]))/1000)
(root/"data/metro_drive.json").write_text(json.dumps(dict(ways=result),separators=(",",":")),encoding="utf8")
import build_gps_graph
build_gps_graph.main()
