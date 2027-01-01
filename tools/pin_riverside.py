"""Pin the local UA2 road overlay and confirm every new GPS edge matches its way."""
import hashlib
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
project = root/'godot/station_trial'
pilot = project/'assets/rva_gis/pilot'
base = json.loads((pilot/'rva_gps_graph.json').read_bytes())
overlay = json.loads((root/'data/ring_gps.json').read_bytes())
assert overlay['base_hash'] == base['generation_hash']
for key in ('scene_generation','scene_manifest_sha256'):
    assert overlay[key] == base[key]
ways = {w['id']:w for w in json.loads((root/'data/southern_ring.json').read_bytes())}
junctions = {}
for row in overlay['edges']:
    for node in row[:2]:
        junctions.setdefault(node,set()).add(row[-1])
for key in [*range(-65004,-64999),*range(-65104,-65099),-64125,-64127,-64129,-64134]:
    rows = [row for row in overlay['edges'] if row[-1]==key]
    pts = ways[key]['pts']
    assert len(rows)==len(pts)-1
    if key in (-64125,-64127,-64129,-64134) or -65104<=key<=-65100:
        # Reject false turns where a flyover crosses a lower road.
        assert all(junctions[row[0]] == {key} for row in rows[1:]), key
        assert all(len(junctions[node])>1 for node in (rows[0][0],rows[-1][1])), key
    for row,a,b in zip(rows,pts,pts[1:]):
        assert row[3] == (3 if key in (-65004,-65104) else 17)
        for i,p in zip(row[:2],(a,b)):
            assert all(abs(v-w)<0.006 for v,w in zip(overlay['nodes'][i],p[::2]))
assert (project/'data/metro_drive.json').read_bytes()==(root/'data/metro_drive.json').read_bytes()

def digest(b):
    return hashlib.sha256(b).hexdigest()

files = [root/'data'/f for f in ['southern_ring.json','ring_gps.json','ring_streets.json']]
files += [project/f for f in ['tools/metro_network.gd','tools/i95_shockoe_viaduct.gd','tools/target_area_roads.gd',
    'free_drive.gd','gps_router.gd','data/metro_drive.json','data/i95_corridor_extended_route.json']]
files += [pilot/'richmond_free_drive.tscn',pilot/'rva_gps_graph.json']
hashes = {f.relative_to(root).as_posix():digest(f.read_bytes().replace(b'\r\n',b'\n')) for f in files}
report = {k:overlay[k] for k in ['scene_generation','scene_manifest_sha256','base_hash','generation_hash']}
report.update(roads_sha256=digest(json.dumps(hashes,sort_keys=True).encode()),files_lf_sha256=hashes,
              nodes=len(overlay['nodes']),edges=len(overlay['edges']))
(root/'data/riverside_manifest.json').write_text(json.dumps(report,indent=2)+'\n')
print(report['roads_sha256'],report['generation_hash'],report['nodes'],report['edges'])
