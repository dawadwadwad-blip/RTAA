"""Join the frozen photo queue to the base mesh scan and survey model set."""
from collections import Counter
import csv
from html import escape
from pathlib import Path
import re
import json
from ch_housing_queue import HOUSE, ROOT, read


def main():
    folder = ROOT/'outputs/ch-winter-survey'
    out = ROOT/'outputs/ch-reconstruction/house-survey'
    with (folder/'survey-input.csv').open(encoding='utf-8-sig', newline='') as f:
        rows = list(csv.DictReader(f))
    bounds = read(folder/'housing-bounds.json')
    keys = {b['source_key']: k for k,b in bounds.items()}
    scan = (ROOT/'outputs/fullscan.txt').read_text()
    failed = set(json.loads(scan.split('UNREGISTERED ')[1].splitlines()[0]))
    tested = set(re.findall(r'^REGISTER (CH-[0-9]+) ', scan, re.M))
    models = read(ROOT/'data/ch_reconstruction/survey_homes.json')
    assert failed <= bounds.keys() and models.keys() <= tested - failed
    assert len(keys) == len(bounds) and keys.keys() <= {r['OSM'] for r in rows}
    counts = Counter()
    for r in rows:
        k = keys.get(r['OSM'])
        if not k:
            result = 'Check footprint geometry or terrain'
        elif k not in tested:
            result = 'No matching mesh tested in current map'
        elif k in failed:
            result = 'Insufficient geometry overlap'
        elif k in models:
            result = 'Modeled'
        elif r['address'] in ('2301 Jefferson Avenue','2311 Jefferson Avenue'):
            result = 'Separate offset units before modeling'
        elif r['building'] == 'yes':
            result = 'Confirm house use and visible frontage'
        else:
            result = 'Unresolved facade or lot identity'
        r.update(model_id=k or '',result=result,source_used=models[k]['photos'][0] if k in models else '')
        counts[result,r['building'] in HOUSE] += 1
    with (out/'coverage.csv').open('w', encoding='utf-8-sig',newline='') as f:
        writer = csv.DictWriter(f,fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
    print(counts)
    pending = {r['OSM']:r for r in rows if keys.get(r['OSM']) in tested - failed - models.keys()}
    photos = Path.home()/'rva_streetview/church_hill'
    sites = {s['id']:s for s in read(folder/'sites.json') if s['id'] in pending}
    page = ["""<!doctype html><meta charset=utf-8><title>Richmond | Unresolved properties</title>
    <style>body{background:#142525;color:#f2e8d7;max-width:1100px;margin:2em auto;font:16px/1.5 system-ui}
    a{color:#bce9dd;margin-right:1em}article{padding:12px;border-top:1px solid #51736a}
    input,select{padding:10px;margin:8px}header{position:sticky;top:0;background:#142525}</style>
    <a href="index.html">Back to models</a><h1>Unresolved properties in the playable map</h1>
    <p>These are candidate sightings. The linked photos can show a neighbor, a rear wall or a nonresidential building.
    Check the lot and front door before using a view.</p>
    <header><input type=search placeholder="Address, street or ID" aria-label="Search properties">
    <select aria-label="Building type"><option value="">All tags</option><option value="house">Residential tag</option>
    <option value="other">Unspecified use</option></select><span></span></header>"""]
    for k,r in sorted(pending.items(),key=lambda item:(item[1]['building']=='yes',item[1]['street'],item[1]['address'])):
        tag = 'house' if r['building'] in HOUSE else 'other'
        label = escape(r['address'] or r['street'] or k)
        views = {v['filename']:v['capture_date'] for v in sites[k]['views']}
        links = ' '.join(f'<a href="{(photos/name).as_uri()}">{i+1} ({date})</a>' for i,(name,date) in enumerate(views.items()))
        page.append(f'<article data-tag="{tag}"><b>{label}</b> &middot; {k} &middot; {r["building"]}<br>{r["result"]}<br>{links}</article>')
    page.append("""<script>
    const box=document.querySelector('input'),tags=document.querySelector('select');
    function update(){let n=0;for(const row of document.querySelectorAll('article')){
    row.hidden=(tags.value!=='' && tags.value!==row.dataset.tag)||!row.textContent.toLowerCase().includes(box.value.toLowerCase());
    if(!row.hidden)n++}document.querySelector('span').textContent=n+' properties'}
    box.oninput=tags.onchange=update;update()</script>""")
    (out/'pending.html').write_text(''.join(page),encoding='utf-8')


if __name__ == '__main__':
    main()
