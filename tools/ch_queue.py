"""Refresh manual review status and group unresolved candidates without committing new geometry."""
from ch_review_ledger import OUT,read,ROOT,save
from collections import Counter
import csv,json
def main():
    records=read(OUT/'ledger.json')
    review=read(ROOT/'data/ch_benchmark_review.json')
    stats=read(OUT/'batch.json')
    assert stats['buildings']==len(records)
    seen=set()
    by_site={v['site']:k for k,v in review.items() if 'site' in v}
    sources={k:v['photos'] for f in (ROOT/'data/ch_reconstruction').glob('*.json') for k,v in read(f).items()}
    for osm,row in records.items():
        key=by_site.get(osm,row['building_id'])
        if key in review:
            row['authored_sources']=sources.get(key,[])
            row.update(status=review[key]['status'],review=review[key],manual_review_required=review[key].get('manual_review_required',False))
            seen.add(key)
    assert seen==review.keys(),review.keys()-seen
    save(OUT/'ledger.json',records)
    stats['statuses']=Counter(r['status'] for r in records.values())
    save(OUT/'batch.json',stats)
    with (OUT/'coverage.csv').open(encoding='utf-8-sig') as f:rows=list(csv.reader(f))
    for r in rows[1:]:
        item=records[r[0]]
        r[5]=item['status']
        r[-1]=item['manual_review_required']
    with (OUT/'coverage.csv').open('w',newline='',encoding='utf-8-sig') as f:csv.writer(f).writerows(rows)
    queue=[]
    for site in read(OUT/'sites.json'):
        item=records[site['id']]
        if not site['views'] or item['review']:continue
        v=site['views'][0]
        x,z=site['centroid_xz']
        order=(not bool(site['pilot']),not v['primary'],len(set(t['filename'] for t in site['views']))<2,int(((x-52)**2+(z-179)**2)**.5/100),v['street'] or '',-v['score'])
        queue.append((order,site))
    queue.sort(key=lambda r:r[0])
    with (OUT/'modeling_queue.csv').open('w',newline='',encoding='utf-8-sig') as f:
        w=csv.writer(f)
        w.writerow(['Proposed batch','OSM','Name','Address','Wall','First photo','Additional photos','Requires visual confirmation'])
        for i,(_,s) in enumerate(queue):
            v=s['views'][0]
            w.writerow([1+max(v["batch"] for v in review.values())+i//5,s['id'],s['name'],s['address'],v['wall_id'],v['filename'],len(set(t['filename'] for t in s['views']))-1,True])
    print(stats)
if __name__=='__main__':main()
