"""Build the ring overlay with the local UA2 scene and its OSM access flags."""
import json
import build_gps_graph as gps

data = gps.ROOT / "data"
base, sha = gps._extract_scene_network(gps.SCENE_PATH)
generation = gps._extract_scene_generation(gps.SCENE_PATH)
base_graph = json.loads(gps.OUT_PATH.read_bytes())
assert generation == base_graph["scene_generation"] and sha == base_graph["scene_manifest_sha256"]
raw = gps._load_raw_ways(gps.RAW_ROADS_PATH)
metro = json.loads((data/"metro_drive.json").read_bytes())["ways"]
ring = json.loads((data/"southern_ring.json").read_bytes())
result = json.loads((data/"ring_streets.json").read_bytes())
cooked = {int(e["way"]) for e in base["edges"]}
active = [w for w in metro if w["id"] not in cooked or "ground" in w]
for way in ring:
    raw[way["id"]] = {"tags":{"highway":way["hw"],"oneway":"yes" if way.get("freeway") else "no","foot":"no"}}
extra = {"ways":active+ring+result}
payload = json.dumps(extra,separators=(",",":")).encode()
graph = gps.build_graph_from_sources(base,sha,payload,extra,raw,generation,"expanded_ring")
graph["base_hash"] = base_graph["generation_hash"]
for name,x,z in [("Grove Avenue at Powhite",-5590,-3194),("Veterans Memorial Bridge",330,1588),("Powhite Parkway",-5376,273),
                 ("Stony Run",1790,-700),("Downtown Expressway",-4700,-1956)]:
    graph["destinations"].append(dict(id=name.lower().replace(" ","_"),name=name,neighborhood="Southern Ring",xz=[x,z]))
out = data/"ring_gps.json"
gps.write_json(out,graph)
print("GPS",len(graph["edges"]),len(graph["streets"]),"ring",len({e[5] for e in graph["edges"] if e[5]<0}),len(ring))
