"""Prepare the East Main pilot packet from the playable street graph."""
from pathlib import Path
from functools import lru_cache
import collections
import hashlib
import json
import math

from atomic_output import write_json
ROOT=Path(__file__).resolve().parents[1]; BASE=ROOT/'outputs/whole-neighborhood-facades'; OUT=BASE/'demo-block'/'block'
START='49615892'; END='49615890'; STREET='East Main Street'; TOL=1.0

@lru_cache(maxsize=None)
def verified_image(image_id):
    if not str(image_id).isascii() or not str(image_id).isdigit():
        return False
    folders = (
        BASE / 'mapillary-cache/panos',
        ROOT / 'outputs/facades/church_hill/lab/cache/panos',
    )
    for folder in folders:
        path = folder / f'{image_id}.jpg'
        sidecar = path.with_suffix('.jpg.sha256')
        if path.is_file() and sidecar.is_file():
            expected = sidecar.read_text(encoding='utf-8').strip().lower()
            if expected == hashlib.sha256(path.read_bytes()).hexdigest():
                return True
    return False


def verified(item):
    return bool(item and verified_image(item.get('image_id')))

def dist_point_segment(p,a,b):
    dx=b[0]-a[0]; dz=b[1]-a[1]; den=dx*dx+dz*dz
    t=0 if den==0 else max(0,min(1,((p[0]-a[0])*dx+(p[1]-a[1])*dz)/den))
    return math.hypot(p[0]-(a[0]+t*dx),p[1]-(a[1]+t*dz))
def edge_path(net,start,end,street):
    es=[e for e in net['edges'] if e.get('name')==street]
    adj=collections.defaultdict(list)
    for e in es:
        adj[e['a']].append((e['b'],e));adj[e['b']].append((e['a'],e))
    q=collections.deque([start]); prev={start:None}; via={}
    while q:
        n=q.popleft()
        if n==end: break
        for nxt,e in sorted(adj[n],key=lambda z:z[0]):
            if nxt not in prev: prev[nxt]=n;via[nxt]=e;q.append(nxt)
    if end not in prev: raise RuntimeError(f'No {street} path between {start} and {end}')
    path=[]; cur=end
    while cur!=start: path.append(via[cur]);cur=prev[cur]
    return list(reversed(path))
def main():
    profiles=json.loads((BASE/'profiles.json').read_text(encoding='utf-8'))
    mr=json.loads((BASE/'mapillary-matches.json').read_text(encoding='utf-8'))
    graph=json.loads((ROOT/'outputs/development/cache/streets.json').read_text(encoding='utf-8'))
    cfg=json.loads((ROOT/'data/richmond_free_drive.json').read_text(encoding='utf-8'))
    pilot=json.loads((ROOT/'reports/pilot_street_graph.json').read_text(encoding='utf-8'))
    geodata=json.loads((ROOT/'data/richmond_drive_neighborhoods.geojson').read_text(encoding='utf-8'))
    prior_path = ROOT / 'outputs/freebuff-facade-east-broad/selected-walls.json'
    prior = json.loads(prior_path.read_text(encoding='utf-8')) if prior_path.is_file() else []
    excluded={(x.get('building_id'),x.get('wall_id')) for x in prior}
    names={f.get('properties',{}).get('Name') for f in geodata.get('features',[])}
    if not {'Church Hill','Shockoe Bottom'} <= names: raise RuntimeError('Authorized polygons missing')
    net=graph['network']; nodes={n['id']:n['xz'] for n in net['nodes']}; edges=net['edges']
    path=edge_path(net,START,END,STREET)
    if not all(e.get('forward') and e.get('backward') for e in path): raise RuntimeError('Selected East Main corridor is not bidirectionally traversable')
    # Ensure endpoints are actual intersections with named cross streets and degree topology.
    incident={n:[e for e in edges if e['a']==n or e['b']==n] for n in (START,END)}
    cross={START:sorted({e['name'] for e in incident[START] if e['name']!=STREET}),END:sorted({e['name'] for e in incident[END] if e['name']!=STREET})}
    if not cross[START] or not cross[END]: raise RuntimeError('Intersection cross street names missing')
    pathseg=[(nodes[e['a']],nodes[e['b']],e) for e in path]
    eligible=[]
    for w in profiles:
        if w.get('street')!=STREET or w.get('neighborhood')!='Shockoe Bottom' or (w.get('building_id'),w.get('wall_id')) in excluded: continue
        p=w.get('road_xz')
        if not p: continue
        ds=[dist_point_segment(p,a,b) for a,b,e in pathseg]
        if min(ds)<=TOL: eligible.append((w,min(ds)))
    # Establish actual two-sided coverage and matcher association on stable IDs.
    matchmap = {(m['building_id'], m['wall_id']): m for m in mr['matches']}
    stats=collections.Counter(w['side'] for w,d in eligible); cache=collections.Counter(); blocks=collections.Counter(); buildings=set(); packet_walls=[]; plan=collections.defaultdict(lambda:{'wall_count':0,'rank_score':0.0})
    for w,d in sorted(eligible,key=lambda wd:(wd[0]['side'],wd[0]['building_id'],wd[0]['wall_id'])):
        blocks[w['block']] += 1
        buildings.add(w['building_id'])
        m = matchmap.get((w['building_id'], w['wall_id']))
        imgs=[] if not m else [m.get('best'),*m.get('alternates',[])]
        available=[i for i in imgs if i and i.get('image_id')]
        # Keep best and one distinct sequence alternate; sort chosen by matcher score.
        chosen=[]
        if available:
            best=next((i for i in available if i is (m.get('best') if m else None)),available[0]);chosen.append(best)
            alt=next((i for i in available if i not in chosen and i.get('sequence') and best.get('sequence') and i['sequence']!=best['sequence']),None)
            if alt is None:
                alt=next((i for i in available if i not in chosen and abs((float(i.get('target_bearing_deg',0))-float(best.get('target_bearing_deg',0))+180)%360-180)>=15),None)
            if alt: chosen.append(alt)
        local = [image['image_id'] for image in chosen if verified(image)]
        if local:
            cache[w['side']] += 1
        for view_number, image in enumerate(chosen):
            if verified(image):
                continue
            entry = plan[image['image_id']]
            entry['wall_count'] += 1
            entry['rank_score'] = max(entry['rank_score'], float(image.get('geometry_rank_score', 0)))
            entry['primary'] = entry.get('primary', False) or view_number == 0
        packet_walls.append({
            'building_id': w['building_id'],
            'wall_id': w['wall_id'],
            'side': w['side'],
            'address_hint': w.get('address', ''),
            'profile_block_id': w['block'],
            'route_projection_distance_m': round(d, 3),
            'wall_a_xz': w['wall_a_xz'],
            'wall_b_xz': w['wall_b_xz'],
            'profile_width_m': w['wall_length_m'],
            'matched_image_ids': [image['image_id'] for image in chosen],
            'locally_verified_image_ids': local,
            'fallback': not local,
        })
    if not eligible or not stats['left'] or not stats['right']: raise RuntimeError(f'No bilateral wall coverage: {stats}')
    # Compare other physical profile blocks on East Main and East Broad, within authorized polygons,
    # excluding the prior East Broad Freebuff package.
    candidates=collections.defaultdict(list)
    for w in profiles:
        if w.get('street') not in ('East Main Street','East Broad Street') or w.get('neighborhood') not in ('Church Hill','Shockoe Bottom') or (w.get('building_id'),w.get('wall_id')) in excluded: continue
        candidates[(w['street'],w['neighborhood'],w['block'])].append(w)
    comp=[]
    for (street,hood,block),ws in candidates.items():
        sides=collections.Counter(w['side'] for w in ws); cc=collections.Counter(); acq=0;rank=0
        for w in ws:
            m = matchmap.get((w['building_id'], w['wall_id']))
            ims=[] if not m else [m.get('best'),*m.get('alternates',[])]
            acq+=sum(bool(i and i.get('image_id')) for i in ims)
            rank+=max([float(i.get('geometry_rank_score',0)) for i in ims if i and i.get('image_id')] or [0])
            if any(verified(i) for i in ims):cc[w['side']]+=1
        comp.append({'street':street,'neighborhood':hood,'profile_block_id':block,'walls':len(ws),'side_counts':dict(sorted(sides.items())),'cached_wall_counts':dict(sorted(cc.items())),'matched_candidate_count':acq,'rank_score_sum':round(rank,5),'physical_demo_overlap':'selected named graph path' if (street==STREET and hood=='Shockoe Bottom' and block in blocks) else ('other configured playable road; not this bounded demo segment' if street in cfg.get('streets',[]) else 'not configured playable')})
    comp.sort(key=lambda c:(0 if c['street']==STREET and c['neighborhood']=='Shockoe Bottom' and c['profile_block_id'] in blocks else 1,-min(c['side_counts'].get('left',0),c['side_counts'].get('right',0)),-c['matched_candidate_count'],c['street'],c['profile_block_id']))
    endpoint_degrees={n:len(incident[n]) for n in incident}
    packet={'street':STREET,'neighborhood':'Shockoe Bottom','block_id':'physical/North 19th Street--North 20th Street','endpoint_intersection_node_ids':[START,END],'endpoint_cross_streets':cross,'profile_block_ids':sorted(blocks),'geometry_basis':'Every included wall road_xz projects within 1.0 m of the named East Main graph edge path connecting the two intersection nodes.','route_coverage':'confirmed playable graph edge overlap','wall_count':len(eligible),'building_count':len(buildings),'side_counts':dict(sorted(stats.items())),'cached_evidence_side_counts':dict(sorted(cache.items())),'fallback_wall_count':sum(w['fallback'] for w in packet_walls),'walls':packet_walls}
    OUT.mkdir(parents=True,exist_ok=True)
    planned = sorted(
        plan.items(),
        key=lambda item: (-item[1]['primary'], -item[1]['wall_count'], -item[1]['rank_score'], item[0]),
    )
    write_json(OUT / 'download-plan.json', {
        'schema': 'rva-mapillary-download-plan/1',
        'planned_images': [
            {'image_id': image_id, 'wall_count': entry['wall_count'], 'rank_score': round(entry['rank_score'], 6)}
            for image_id, entry in planned
        ],
    })
    report={'selection_method':'Anchor the candidate to the named, bidirectional playable East Main graph path between North 19th and North 20th; project each target profile road_xz to path edges and include all profiles within 1.0 m. Compare candidate East Main/East Broad profile blocks in authorized polygons for context, but exact playable graph overlap takes priority. Exclude existing Freebuff East Broad wall IDs.','selected_block':packet['block_id'],'endpoint_cross_streets':cross,'endpoint_node_ids':[START,END],'endpoint_graph_degrees':endpoint_degrees,'path_edges':[e['id'] for e in path],'path_edge_count':len(path),'all_path_edges_bidirectional':all(e['forward'] and e['backward'] for e in path),'selected_profile_block_wall_counts':dict(sorted(blocks.items())),'wall_count':len(eligible),'building_count':len(buildings),'side_counts':dict(stats),'cached_wall_counts':dict(cache),'fallback_wall_count':packet['fallback_wall_count'],'download_plan_missing_image_count':len(plan),'source_ids':{'production_graph_snapshot_sha256':graph['snapshot_sha256'],'production_graph_config_sha256':graph['config_sha256'],'pilot_graph_sha256':pilot['graph_sha256'],'pilot_source_capture_sha256':pilot['source_capture_sha256']},'ranking':comp}
    report['source_ids']['facade_match_snapshot_sha256'] = mr['source_snapshot']
    write_json(OUT / 'selection-report.json', report)
    write_json(OUT / 'packet.json', packet)
    print(json.dumps({'walls':len(eligible),'buildings':len(buildings),'sides':dict(stats),'cache':dict(cache),'fallback':packet['fallback_wall_count'],'profile_blocks':dict(blocks),'plan_images':len(plan),'endpoints':cross,'degrees':endpoint_degrees,'route_edges':len(path)}))
if __name__=='__main__':main()
