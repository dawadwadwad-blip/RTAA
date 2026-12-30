import json
from collections import Counter

p = r"C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\rva_gis\pilot\rva_gps_graph.json"
with open(p, encoding="utf-8") as f:
    g = json.load(f)

nodes = g["nodes"]
edges = g["edges"]
streets = g["streets"]

print(f"schema={g.get('schema')} nodes={len(nodes)} edges={len(edges)} streets={len(streets)}")
print("destinations:")
for d in g.get("destinations", []):
    print(" ", d)

# Build drivable non-freeway adjacency
adj = {i: [] for i in range(len(nodes))}
for ei, e in enumerate(edges):
    u, v, l, fl, si, wid = e
    if fl & 16:
        continue
    if not (fl & 3):
        continue
    if fl & 1:
        adj[u].append((v, ei, True))
    if fl & 2:
        adj[v].append((u, ei, False))

# Check rough bounding boxes
boxes = [
    ("Church Hill (N 21st-29th)", -300, 120, -400, 150),
    ("Shockoe Bottom (14th-20th)", -850, -300, -350, 250),
    ("Downtown (8th-14th / Broad-Main-Cary)", -1450, -850, -450, 250),
]
for label, xmin, xmax, zmin, zmax in boxes:
    pts = [i for i, (x, z) in enumerate(nodes) if xmin <= x <= xmax and zmin <= z <= zmax and adj[i]]
    sc = Counter()
    oneway = 0
    twoway = 0
    for u in pts:
        for v, ei, _ in adj[u]:
            fl = edges[ei][3]
            if (fl & 3) == 3:
                twoway += 1
            else:
                oneway += 1
            sc[streets[edges[ei][4]]] += 1
    print(f"\n{label}: nodes={len(pts)} directed_edges_twoway={twoway} directed_edges_oneway={oneway}")
    print("  top streets:", sc.most_common(12))
