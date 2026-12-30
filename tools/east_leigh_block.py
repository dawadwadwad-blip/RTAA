from pathlib import Path
import json, hashlib, collections
ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/'outputs/whole-neighborhood-facades'
OUT=BASE/'east-leigh'/'block'
PROFILES=BASE/'profiles.json'; MATCHES=BASE/'mapillary-matches.json'; GRAPH=ROOT/'reports'/'pilot_street_graph.json'

def verified(img):
    if not img or not img.get('image_available') or not img.get('image'): return False
    p=(ROOT/img['image']).resolve()
    sidecar=Path(str(p)+'.sha256')
    if not p.is_file() or not sidecar.is_file(): return False
    expected=sidecar.read_text(encoding='utf-8').strip().split()[0].lower()
    return hashlib.sha256(p.read_bytes()).hexdigest()==expected

def main():
    profiles=json.loads(PROFILES.read_text(encoding='utf-8'))
    report=json.loads(MATCHES.read_text(encoding='utf-8'))
    graph=json.loads(GRAPH.read_text(encoding='utf-8'))
    matches={(m['building_id'],m['wall_id']):m for m in report['matches'] if m.get('street')=='East Leigh Street' and m.get('neighborhood')=='Church Hill'}
    candidates=collections.defaultdict(list)
    for w in profiles:
        if w.get('street')=='East Leigh Street' and w.get('neighborhood')=='Church Hill': candidates[w['block']].append(w)
    scored=[]
    for block,walls in candidates.items():
        sides={s:0 for s in ('left','right')}; resolved=0
        for w in walls:
            m=matches.get((w['building_id'],w['wall_id']))
            imgs=[] if not m else [i for i in [m.get('best'),*m.get('alternates',[])] if verified(i)]
            if imgs: sides[w['side']]+=1; resolved+=1
        # Maximize complete locally verifiable wall evidence; then balance both sides;
        # deterministic tie-break uses stable block key.
        scored.append((resolved,min(sides.values()),len(walls),block,walls,sides))
    scored.sort(key=lambda x:(-x[0],-x[1],-x[2],x[3]))
    if not scored or scored[0][0]==0 or scored[0][5]['left']==0 or scored[0][5]['right']==0:
        raise SystemExit('No East Leigh intersection block has checksum-verified cached evidence on both sides.')
    best=scored[0]; _,_,_,block,walls,side_counts=best
    packet_walls=[]
    for w in sorted(walls,key=lambda x:(x['side'],x['building_id'],x['wall_id'])):
        m=matches.get((w['building_id'],w['wall_id']))
        valid=[]
        if m:
            for im in [m.get('best'),*m.get('alternates',[])]:
                if verified(im) and im['image_id'] not in [a['image_id'] for a in valid]: valid.append(im)
        packet_walls.append({'building_id':w['building_id'],'wall_id':w['wall_id'],'side':w['side'],'matched_image_ids':[i['image_id'] for i in valid],'fallback':not bool(valid)})
    node_ids=block.rsplit('/',2)[-2:]
    # Block identity contains OSM intersection node IDs; profiles provide the address span
    # for human-readable endpoints without geocoding or external lookups.
    addresses=sorted({w['address'] for w in walls if w.get('address')})
    packet={'street':'East Leigh Street','block_id':block,'endpoints':{'intersection_node_ids':node_ids,'address_span':addresses},'wall_count':len(walls),'side_counts':dict(sorted(collections.Counter(w['side'] for w in walls).items())),'walls':packet_walls}
    OUT.mkdir(parents=True,exist_ok=True)
    (OUT/'packet.json').write_text(json.dumps(packet,separators=(',',':'),ensure_ascii=False)+'\n',encoding='utf-8')
    details={'selection_method':'group East Leigh Street Church Hill wall profiles by profile.block; score each contiguous intersection-to-intersection segment by checksum-verified cached Mapillary matches on target walls, then bilateral minimum, then wall count, then lexical block ID.','association':'A match is associated only when both building_id and wall_id exactly equal the profile IDs. Cached candidates include best and alternates only when image file and adjacent .sha256 sidecar both exist and SHA-256 validates. Missing/unverified evidence remains an explicit fallback wall.','graph_sha256':graph.get('graph_sha256'),'selected_block':block,'endpoint_intersection_node_ids':node_ids,'endpoint_note':'OSM node IDs are the authoritative intersection endpoint identifiers encoded in the profile block key; address_span is the observed address label set for the selected segment.','wall_count':len(walls),'side_counts':packet['side_counts'],'cached_evidence_wall_counts':side_counts,'fallback_wall_count':sum(x['fallback'] for x in packet_walls),'ranking':[{'block_id':x[3],'wall_count':len(x[4]),'cached_wall_counts':x[5],'score':[x[0],x[1],x[2]]} for x in scored]}
    (OUT/'selection-report.json').write_text(json.dumps(details,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    print(json.dumps({'packet':str(OUT/'packet.json'),'selected_block':block,'endpoints':node_ids,'wall_count':len(walls),'side_counts':packet['side_counts'],'cached_evidence_wall_counts':side_counts,'fallback_wall_count':details['fallback_wall_count']}))
if __name__=='__main__': main()
