"""North-up comparison from game-space way coordinates, identical scale and extent."""
import json
import subprocess
from pathlib import Path
import numpy as np

root = Path(__file__).resolve().parents[1]
data = root/'data'
read = lambda name: json.loads((data/(name+'.json')).read_bytes())
old = json.loads(subprocess.check_output(['git','show','ce27a38:data/southern_ring.json'],cwd=root))
new = read('southern_ring')
streets = read('metro_drive')['ways']+read('ring_streets')
output = ['<svg xmlns="http://www.w3.org/2000/svg" width="1120" height="1010" viewBox="0 0 1120 1010">',
          '<rect width="100%" height="100%" fill="#10232f"/><g font-family="Segoe UI, sans-serif">']
def text(x,y,s,size=17,color='#eaf4fc'):
    output.append(f'<text x="{x}" y="{y}" font-size="{size}" fill="{color}">{s}</text>')
text(26,38,'Powhite Parkway  /  Western connections',28)
text(976,36,'NORTH  ↑',15)
for x,s,c in [(27,'Ring road','#54c4fd'),(154,'VA-195','#f9efd3'),(270,'Directional ramps','#ffab48'),(475,'Grove Avenue access','#7be3ae')]:
    text(x,69,s,17,c)
for left,ring,title in [(24,old,'Before   /   Riverside'),(568,new,'After   /   Grove Avenue')]:
    text(left,113,title,22)
    output.append(f'<svg x="{left}" y="130" width="528" height="789" viewBox="-5890 -3710 1680 2510" overflow="hidden"><rect x="-5890" y="-3710" width="1680" height="2510" fill="#17313e"/>')
    def draw(w,color,width):
        a = np.array(w['pts'])
        if a[:,0].min()>-4210 or a[:,2].min()>-1200 or a[:,2].max()<-3710: return
        coords=' '.join(f'{x:.1f},{z:.1f}' for x,y,z in a)
        output.append(f'<polyline points="{coords}" fill="none" stroke="{color}" stroke-width="{width}" stroke-linejoin="round" stroke-linecap="round"/>')
    for w in streets:
        draw(w,'#48616c',2)
    for w in streets:
        if w['name']=='Grove Avenue':draw(w,'#7be3ae',8)
        if w['name']=='Downtown Expressway':draw(w,'#f9efd3',9)
    for w in ring:
        if -64095<=w['id']<=-64000:draw(w,'#54c4fd',10)
        if -64140<=w['id']<=-64125:draw(w,'#ffab48',10)
        if -65104<=w['id']<=-65100:draw(w,'#7be3ae',10)
    output.append('</svg>')
    text(left+16,951,'164 m west of southbound lanes' if ring is old else '44 m west of southbound lanes',18)
text(24,991,'Game geometry  •  Peak westward offset measured between centerlines at equal northing  •  Street data © OpenStreetMap contributors',14,'#abc4d2')
output.append('</g></svg>')
(root/'reports/west/Powhite.svg').write_text(''.join(output),encoding='utf-8')
