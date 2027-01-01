"""Build an offline street diagram directly from the drivable overlay."""
from pathlib import Path
import json

root = Path(__file__).resolve().parents[1]
out = root / "reports/roads"
g = json.loads((root/"data/ring_gps.json").read_bytes())
colors = {"street":"#698997","access":"#86e1bd","motorway":"#50c8ff","ramp":"#ffb461"}
lines = {k:[] for k in colors}
ramps = {}
for u,v,dist,flags,street,way in g["edges"]:
    a,b = g["nodes"][u],g["nodes"][v]
    if not (-4850<a[0]<-3450 and 410<a[1]<1400): continue
    k = "ramp" if -65003<=way<=-65000 else "motorway" if flags&16 else "access" if way in (-65004,561373262,294874987,6040250,633128650) else "street"
    lines[k].append(f"M{a[0]} {a[1]}L{b[0]} {b[1]}")
    if k=="ramp": ramps.setdefault(way,[]).append((a,b))
parts=['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1250 640" style="background:#10232e;font-family:Segoe UI,Arial,sans-serif"><g transform="translate(4810,-525)" fill="none" stroke-linecap="round">']
for k,w in zip(colors,[2,6,8,5]):
    for c,sz in [("#10232e",w+3),(colors[k],w)]:
        parts.append(f'<path stroke="{c}" stroke-width="{sz}" d="{"".join(lines[k])}"/>')
for way,pairs in ramps.items():
    import math
    a,b=pairs[len(pairs)//2]
    angle=math.degrees(math.atan2(b[1]-a[1],b[0]-a[0]))
    parts.append(f'<path transform="translate({a[0]} {a[1]}) rotate({angle})" fill="#fff1d0" d="M10 0L-9 -8L-5 0L-9 8Z"/>')
parts.append('</g><g fill="#ecf6fb" stroke="#10232e" stroke-width="5" paint-order="stroke" font-size="17" font-weight="600">')
for x,y,label in [(275,220,'Riverside Drive'),(491,292,'Riverside access'),(730,344,'W 30th St'),(315,390,'Eastbound exit'),(785,516,'Eastbound entry'),(385,271,'Westbound entry'),(890,419,'Westbound exit'),(48,163,'To Powhite'),(1020,604,'To I-95')]:
    parts.append(f'<text x="{x}" y="{y}">{label}</text>')
parts.append('</g><rect width="1250" height="102" fill="#10232e"/><text x="36" y="48" fill="white" font-size="30" font-weight="700">Riverside Drive / Southern Ring</text><text x="36" y="80" fill="#bcd3de" font-size="16">North up  ·  Fictional game alignment  ·  Street data © OpenStreetMap contributors</text>')
for x,c,label in [(740,'motorway','Freeway'),(883,'ramp','Ramps'),(1013,'access','Local connections')]:
    parts.append(f'<path d="M{x} 48h32" stroke="{colors[c]}" stroke-width="5"/><text x="{x+42}" y="54" font-size="16" fill="white">{label}</text>')
parts.append('</svg>')
(out/'Riverside.svg').write_text(''.join(parts),encoding='utf-8')
html = """<!doctype html><meta charset=utf-8><title>Riverside drive review</title>
<style>body{margin:4vw auto;max-width:1170px;background:#081820;color:#eaf3f7;font:16px/1.5 Segoe UI,Arial}main{margin:16px}img{width:100%}section{display:grid;grid-template-columns:repeat(auto-fit,minmax(360px,1fr));gap:24px}video{width:100%;background:#10232e}p{color:#b8cdd6}h3{margin-bottom:8px}h2{margin-top:36px}</style>
<main><img src="Riverside.svg" alt="Route diagram showing the four ramp directions">
<p>Westbound traffic exits to West 30th Street and joins from Riverside Drive. Eastbound traffic uses the access road under both carriageways. The arrows show one-way ramp travel.</p>
<p>These are fixed-step game captures at simulation speed. They show the driving path and camera behavior. See the test logs for actual stalls during play.</p>"""
for title,items in [('Westbound mainline',[('Ring-Before','Before'),('Ring-After','After')]),('Interchange',[('West-Exit','Westbound exit'),('West-Entry','Westbound entry'),('East-Exit','Eastbound exit'),('East-Entry','Eastbound entry')]),('North 33rd Street',[('Curb-Before','Before'),('Curb-After','After')]),('Continuous eastbound run',[('Southside-Drive','Western approach to Rocketts')])]:
    html+=f'<h2>{title}</h2><section>'
    for file,name in items:
        poster = f' poster="{file}.jpg"' if (out/(file+'.jpg')).exists() else ''
        html+=f'<div><h3>{name}</h3><video{poster} controls muted preload="metadata" src="{file}.mp4"></video></div>'
    html+='</section>'
html+='<h2>Driver views</h2><section><div><h3>Right-drag orbit</h3><img src="Orbit.jpg"></div><div><h3>Access road underpass</h3><img src="Underpass.jpg"></div></section>'
(out/'Review.html').write_text(html+'</main>',encoding='utf-8')
