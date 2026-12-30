"""Make an offline review of the verified survey exteriors only."""
import csv,json,html
from pathlib import Path
from collections import Counter
from hashlib import sha256
ROOT=Path(__file__).resolve().parents[1]
out=ROOT/'outputs/ch-reconstruction/house-survey'
src=Path.home()/'rva_streetview/church_hill'
def read(p):return json.loads(p.read_bytes())
def main():
 models=read(ROOT/'data/ch_reconstruction/survey_homes.json')
 reviews=read(ROOT/'data/ch_exterior_review.json')
 manifest=read(ROOT/'godot/station_trial/assets/ch_photo/manifest.json')
 before=read(out/'before-manifest.json')
 assert all(manifest['exterior_review'][k]==v for k,v in before['exterior_review'].items())
 assert set(manifest['sites'])-before['sites'].keys()==models.keys()
 counts=Counter(k for chunk in manifest['chunks'].values() for k in chunk['ids'])
 assert not manifest['omitted'] and set(counts)==set(manifest['sites']) and max(counts.values())==1
 page=['''<!doctype html><meta charset=utf-8><title>Richmond | House studies</title>
 <style>body{margin:auto;max-width:1320px;padding:24px;background:#142525;color:#f2e8d7;font:16px/1.5 system-ui}header{position:sticky;top:0;background:#142525;padding:12px 0;border-bottom:1px solid #89af9c}input{background:#eff4ed;border:none;border-radius:4px;padding:12px;width:46%;margin-right:28px}section{padding:20px 0;border-bottom:1px solid #659c8b}img{width:100%;max-height:440px;object-fit:contain}small{color:#b9cfc6}div{display:grid;grid-template-columns:1fr 1fr 1fr;align-items:center;gap:10px}a{color:#eddabc}h2{margin-bottom:0}</style>
 <h1>Richmond house studies</h1><a href="pending.html">Unresolved properties</a> &nbsp; <a href="coverage.csv">Survey results (CSV)</a><p>Compare each source with the isolated Godot model. Open any image at full size. View scales differ. Dimensions are estimates except for mapped widths. Blank areas may be hidden by trees, vehicles or adjacent houses.</p>
 <header><input type=search placeholder="Find a street or house number" aria-label="Filter addresses"><span></span><br>Street photograph · Front elevation · Angled view</header>''']
 shots=[]
 for name,label in [('n24','North 24th'),('jefferson','Jefferson'),('marshall','Marshall'),('n23','North 23rd'),('duplex','308 and 310 North 23rd')]:
  path=ROOT/'outputs/ch-photo-live'/(name+'_survey.jpg')
  if path.is_file():
   shots.append(f'<a href="../../ch-photo-live/{path.name}"><img src="../../ch-photo-live/{path.name}" alt="{label}">{label}</a>')
 if shots:
  page[0]=page[0].replace('<header>', '<details><summary>Free Drive street views</summary><div style="grid-template-columns:1fr 1fr">'+''.join(shots)+'</div></details><header>')
 detail={}
 for k,q in sorted(models.items(),key=lambda t:(t[1]['address'].partition(' ')[2],t[1]['address'])):
  r=reviews[k];b=q['b'];f=src/r['source'];assert sha256(f.read_bytes()).hexdigest()==r['sha256']
  assert manifest['exterior_review'][k]=='verified_exterior'
  site=manifest['sites'][k]
  assert site['cut_collision_triangles']>0 and site['cut_triangles']>0
  paths=[f.as_uri(),k+'_elevation.jpg',k+'_oblique.jpg']
  assert all((out/p).is_file() for p in paths[1:])
  images=''.join(f'<a href="{p}"><img loading="lazy" src="{p}" alt="{t}"></a>' for p,t in zip(paths,['Source','Elevation','Oblique']))
  extra=' '.join(f'<a href="{(src/p).as_uri()}">View {i+2}</a>' for i,p in enumerate(q['photos'][1:]))
  note=html.escape(q['evidence'])
  page.append(f"""<section><h2>{html.escape(q['address'])}</h2><small>{q['dates'][0]} · {q['frontage_m']:.1f} m wide · {q['eave']:.1f} m to eave above datum · {q['roof']} · {k}</small><div>{images}</div><p>{note}</p>{extra}</section>""")
  detail[k]=dict(address=q['address'],dates=q['dates'],photos=q['photos'],estimated_dimensions=q['dimensions'],width_m=q['frontage_m'],eave_m=q['eave'],grade_m=q['grade'],rise_m=q['rise'],openings=q['openings'],porches=q.get('porches',[q.get('porch')]),bay=q.get('bay'),secondary_qa={'detail_connections':{'features':[dict(source=r['source'],render=paths[2],verdict='Draft. '+q['evidence'])]}},registration=site)
 page.append("""<script>const box=document.querySelector('input');function filter(){let n=0; for(const el of document.querySelectorAll('section')){el.hidden=!el.innerText.toLowerCase().includes(box.value.toLowerCase());if(!el.hidden)n++}document.querySelector('span').textContent=n+' houses'}box.oninput=filter;filter()</script>""")
 (out/'index.html').write_text(''.join(page).replace('el.innerText','el.textContent'),encoding='utf-8')
 (out/'review.json').write_text(json.dumps(detail,indent=2),encoding='utf-8')
 print(len(models),len(manifest['chunks']),Counter(manifest['exterior_review'].values()))
if __name__=='__main__':main()
