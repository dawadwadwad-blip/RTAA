"""Create a searchable, offline side-by-side reviewer using local source files."""
from match_church_hill_sites import *
import csv
import base64, io
renders={}
specs=read(out/'specs.json')
cams=read(out/'cameras.json')
files={c['filename'] for c in cams}
used=collections.defaultdict(list)
models=set()
for s in specs:
    for f in [s['source']['filename'],*s['alternatives']]:
        assert f in files
        used[f].append(s['id'])
    if s['model_use']!='reference_only':
        k=s['pilot'] or 'CH-'+s['id'].split('/')[-1]
        models.add(k)
        for v in ([0,1] if s['pilot'] else [1]):
            path=out/'renders'/f'{k}_{v}.png'
            with Image.open(path) as im:
                assert im.size==(960,540)
                buffer=io.BytesIO()
                im.convert('RGB').save(buffer,format='JPEG',quality=92,subsampling=0)
                renders[path.stem]='data:image/jpeg;base64,'+base64.b64encode(buffer.getvalue()).decode('ascii')
assert len(models)==sum(s['model_use']!='reference_only' for s in specs)
assert len(set(s['id'] for s in specs))==len(specs)
assert len(files)==len(cams)
with (out/'frames.csv').open('w',encoding='utf-8-sig',newline='') as f:
    w=csv.writer(f)
    w.writerow(['filename','pano_id','lat','lng','heading','capture_date','shortlisted_for'])
    for c in cams:w.writerow([c[k] for k in ['filename','pano_id','lat','lng','heading','capture_date']]+[' '.join(used.get(c['filename'],[]))])
summary=dict(images=len(files),panos=len({c['pano_id'] for c in cams}),sites=len(specs),with_number=sum(any(i.isdigit() for i in s['address'].split(' ')[0]) for s in specs),
   models=collections.Counter(s['model_use'] for s in specs),status=collections.Counter(s['status'] for s in specs),
   opening_proposals=sum(len(s['facade_spec']['openings']) for s in specs),shortlisted_images=len(used),no_ray_hit=len(read(out/'unassigned_frames.json')))
print(summary)
save('summary.json',summary)
page="""<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width, initial-scale=1">
<title>Church Hill • RTAA facade review</title>
<style>
*{box-sizing:border-box}body{margin:0;color:#222f33;background:#f6f4ed;font:15px/1.45 Segoe UI,Arial,sans-serif}
header{background:#17353a;color:#fff;padding:18px 3%;display:flex;align-items:center;gap:22px;flex-wrap:wrap}
header b{letter-spacing:2px;color:#f3cd8b}input,select,button{padding:10px;border:1px solid #c7cdc6;border-radius:4px;font:inherit;background:white}
button{cursor:pointer}button:hover,button.on{background:#ffdea1}input{width:300px;max-width:90vw}
main{display:grid;grid-template-columns:280px 1fr;gap:24px;padding:18px 3%}nav{height:82vh;overflow:auto}
nav button{display:block;text-align:left;width:100%;border-radius:0;border-width:0 0 1px}
small{display:block;color:#526669}h1{margin:0;font-size:26px}article{min-width:0}
.grid{display:grid;grid-template-columns:1fr 1fr;gap:14px;margin-top:14px}img{width:100%;display:block}
strong{display:block;font-size:12px;text-transform:uppercase;letter-spacing:1.4px;margin:10px 0;color:#266160}
pre{background:white;overflow:auto;padding:15px;max-height:50vh}#shots{overflow-wrap:anywhere}#shots button{font:12px Consolas,monospace;margin:3px 0;max-width:100%}
aside{padding:12px;background:#e6ece8;margin-top:14px}a{color:#165962}details{margin-top:10px}
@media(max-width:850px){main,.grid{grid-template-columns:1fr}nav{height:150px}}
</style>
<header><b>RTAA / CHURCH HILL</b><input id=q placeholder="Address, OSM ID, chunk x,z or filename"><select id=filter>
<option value=models>Godot studies</option><option value=all>All matched sites</option><option value=pilot>Pilot comparisons</option>
<option value=expanded>New studies</option><option value=reference_only>Reference only</option><option value=obscured_or_ambiguous>Unresolved</option><option value=awaiting_review>New candidates</option></select><span id=count></span></header>
<main><nav id=list></nav><article id=view></article></main>
<script>
const renders=RENDERDATA;
const data=DATASET,base=SOURCEPATH,el=id=>document.getElementById(id);
const label=r=>r.address||r.name||r.id;
function add(p,t,text){let n=document.createElement(t);n.textContent=text||'';p.append(n);return n}
function show(r,b){
document.querySelectorAll('nav button.on').forEach(n=>n.className='');b.className='on';
let p=el('view');p.replaceChildren();let s=r.source;
add(p,'h1',label(r));add(p,'small',[r.id,'Wall chunk '+s.chunk.join(', '),s.width_m+' m GIS edge',r.status.replaceAll('_',' ')].join('   /   '));
let g=add(p,'div');g.className='grid';let a=add(g,'div'),c=add(g,'div');
let title=add(a,'strong'),im=add(a,'img');im.alt='Local image missing. Open this HTML file in your desktop browser.';
let shots=add(a,'div');shots.id='shots';
[s.filename,...r.alternatives].forEach((f,i)=>{let n=add(shots,'button',f);n.onclick=()=>{title.textContent=i?'Alternate '+i:'Selected view / '+s.heading+'° / '+s.capture_date;im.src=base+encodeURIComponent(f);shots.querySelectorAll('button').forEach(x=>x.className='');n.className='on'};if(!i)n.click()});
if(r.model_use!='reference_only'){
let k=r.pilot||'CH-'+r.id.split('/').pop();
for(let v of r.pilot?[1,0]:[1]){add(c,'strong',v?'Godot / facade study':'Godot / original');let pic=add(c,'img');pic.alt=label(r)+(v?' study':' original');pic.src=renders[k+'_'+v]}
}else{add(c,'strong','Reference only');add(c,'p','No model applied. The selected image may show a side, an obstruction or a neighboring property.')}
add(c,'aside','Views are ranked by geometry. Colors and dimensions are estimates. Opening proposals are incomplete and excluded from the bake. Null means unknown. Camera and model viewpoints differ.');
let det=add(c,'details');add(det,'summary','View facade JSON and selected camera');add(det,'pre',JSON.stringify(r,null,2));
}
function update(){let term=el('q').value.trim().toLowerCase(),k=el('filter').value,l=el('list');l.replaceChildren();el('view').replaceChildren();
for(let r of data){if(!(k==='all'||k===r.status||k===r.model_use||k==='models'&&r.model_use!=='reference_only'))continue;
if(![r.name,r.id,r.pilot,r.address,r.source.chunk.join(','),r.source.filename,...r.alternatives].join(' ').toLowerCase().includes(term))continue;
let b=add(l,'button',label(r));add(b,'small',r.model_use.replaceAll('_',' ')+' / '+r.source.chunk.join(', '));b.onclick=()=>show(r,b)}
el('count').textContent=l.children.length+' sites';if(l.firstChild)l.firstChild.click();else el('view').textContent='No matches. Try All matched sites.'}
el('filter').onchange=el('q').oninput=update;update()
</script>"""
page=page.replace('SOURCEPATH',json.dumps(src.as_uri()+'/')).replace('DATASET',json.dumps(specs).replace('<',r'\u003c'))
page=page.replace('RENDERDATA',json.dumps(renders),1)
(out/'Church-Hill.html').write_text(page,encoding='utf8')

