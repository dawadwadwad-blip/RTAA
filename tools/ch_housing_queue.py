"""Index local house photo candidates without treating projections as verified identities."""
import csv
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOUSE = {'house', 'detached', 'semidetached_house', 'terrace', 'bungalow', 'residential'}
def read(path):
    return json.loads(path.read_bytes())

def main():
    folder = ROOT/'outputs/ch-winter-survey'
    sites = read(folder/'sites.json')
    manifest = read(ROOT/'godot/station_trial/assets/ch_photo/manifest.json')
    reviewed = read(ROOT/'data/ch_exterior_review.json')
    by_address = {r['address'].casefold() for r in reviewed.values()}
    records = []
    for s in sites:
        if not s['views']:
            continue
        tag = s['building']
        if tag not in HOUSE and tag != 'yes':
            continue
        keys = {s['pilot'], 'CH-'+s['id'].split('/')[-1]}
        if any(manifest['exterior_review'].get(k)=='verified_exterior' for k in keys):
            continue
        views = sorted(s['views'],key=lambda v:(v['primary'],v['score']),reverse=True)
        v = views[0]
        count = len({x['pano_id'] for x in views})
        reason = ('check existing address' if s['address'].casefold() in by_address else
                  'confirm building use' if tag=='yes' else
                  'check frontage' if not v['primary'] else 'review identity')
        priority = (reason!='review identity',not s['address'],count<2,-v['score'])
        records.append((priority,[s['id'],s['address'],tag,reason,v['street'],v['capture_date'],
                        v['filename'],v['wall_id'],v['width_m'],count,s['index']//64,s['index']%64]))
    with (folder/'housing-review.csv').open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.writer(f)
        writer.writerow(['OSM','address','building','review','street','date','image','wall','width_m','panoramas','sheet','tile_0_based'])
        writer.writerows(row for _,row in sorted(records))
    print(len(records),sum(row[2] in HOUSE for _,row in records),sum(row[3]=='review identity' for _,row in records))
if __name__=='__main__':
    main()
