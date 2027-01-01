"""Collect rendered SUAV footage and comparable local timings from the western trials."""
from pathlib import Path
import subprocess, re, shutil, hashlib
root = Path(__file__).resolve().parents[1]
out = root / 'reports/west'
ffmpeg = root.parent / '.tools/ffmpeg/bin/ffmpeg.exe'
names = ['North exit to Grove','Grove to northbound','South exit to Grove','Grove to southbound',
         'Downtown to southbound','Southbound to downtown','Northbound to downtown',
         'Downtown to northbound','Southbound through','Northbound through']
routes = ["-64036:36:47,-65100,502782285:::r","502782285,-65101,-64038:26:38","-64078:7:19,-65102,-65104:::r,502782285:::r","502782285,-65104,-65103,-64079:45,-64080:0:10","123061030:28:45,-64129,-64082:29","-64079:36,-64080:0:5,-64134,253547090:39","-64034:31:43,-64127,90276740,253547090:0:12","123061030:28,90276702,600023669,-64125,-64036:32","-64078:7,-64079,-64080,-64081,-64082","-64034:12,-64035,-64036,-64037,-64038:0:40"]
codes = [hashlib.md5(route.encode()).hexdigest()[:6] for route in routes]
def encode(src,code,filename):
    folder=root/'evidence'/src
    frames=sorted(folder.glob(code+'_*.jpg'))
    assert frames and all(frame.name==f'{code}_{i:05d}.jpg' for i,frame in enumerate(frames))
    movie=out/(filename+'.mp4')
    if movie.exists() and movie.stat().st_mtime>frames[-1].stat().st_mtime:
        return
    subprocess.run([ffmpeg,'-nostdin','-loglevel','error','-y','-framerate','15','-i',folder/(code+'_%05d.jpg'),
        '-c:v','libx264','-threads','2','-preset','veryfast','-crf','19','-pix_fmt','yuv420p','-movflags','+faststart',movie],check=True)

html = ['''<!doctype html><meta charset="utf-8"><title>Powhite | West review</title>
<style>body{margin:3% auto;padding:0 3%;max-width:1140px;background:#10232f;color:#ebf4fe;font:17px/1.5 system-ui}
h1,h2{margin-bottom:0}section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,420px),1fr));gap:18px}img,video{width:100%}p{color:#bdd3de}a{color:#73dcb6}article{padding-bottom:16px}small{display:block;color:#b0c5cf}</style>
<h1>Western ring road</h1><p>Free Drive &nbsp; / &nbsp; Powhite Parkway, VA-195 and Grove Avenue</p>
<img src="Powhite.svg" alt="Western interchange comparison">
<h2>What changed during testing</h2>
<p>Same vehicle, approach and simulation tick. The first pass used the draft redesign. The second uses the corrected geometry. Click a frame for the uninterrupted recording.</p>''']
first=(root/'west1.log').read_text()
final=(root/'west2.log').read_text()
for i,frame,caption in [(7,164,'The early parapet forced SUAV onto the southbound ramp. The through lane now stays open.'),
                        (2,184,'The first Grove exit dropped away under the truck for five ticks. The revised exit separates before descending.')]:
    html.append(f'<h3>{names[i]}</h3><p>{caption}</p><section>')
    for src,desc in [('west1','Draft'),('west2','Revised')]:
        file=codes[i]+('-before' if src=='west1' else '')
        encode(src,codes[i],file)
        shutil.copyfile(root/'evidence'/src/f'{codes[i]}_{frame:05d}.jpg',out/(file+'.jpg'))
        html.append(f'<article><a href="{file}.mp4"><img src="{file}.jpg">{desc}</a></article>')
    html.append('</section>')
html.append('<h2>Drive every movement</h2><p>Rendered at 800 × 450, played at simulation speed. Fixed-step recording conceals real-time streaming pauses. See the separate live log for timings.</p><section>')
live = (out/'live.log').read_text()
for i,code in enumerate(codes):
    line=re.search('^END '+code+' (.*)$',final,re.M)
    if not line:continue
    encode('west2',code,code)
    metrics=line[1].split(' at ')[0]
    html.append(f'<article><h3>{names[i]}</h3><video controls muted preload="metadata" src="{code}.mp4"></video><small>{round(float(metrics.split("/")[1].split()[0]))} m &nbsp; &middot; &nbsp; {metrics.split(" air=")[1].split()[0]} airborne ticks &nbsp; &middot; &nbsp; {metrics.split(" walls=")[1].split()[0]} wall contacts</small></article>')
html.append('</section><h2>Intel Arc 140V · Live frame times</h2><p>800 × 450, OpenGL, 60 fps cap, no video recording. Each route ran once. Terrain and street attachment durations are separate from frame times.</p>')
for i in (7,2):
    row = re.search('^END '+codes[i]+' .*p50=([.0-9]+) p95=([.0-9]+) max=([.0-9]+)',live,re.M)
    if row:
        durations = [int(n)/1000 for n in re.findall('^ATTACH '+codes[i]+' [a-z]+ ([0-9]+)',live,re.M)]
        med,p95,worst = map(float,row.groups())
        html.append(f'<h3>{names[i]}</h3><p>Median {med:.1f} ms · 95th percentile {p95:.1f} ms · Longest frame {worst:.1f} ms · Longest attachment {max(durations):.1f} ms</p>')
(out/'West.html').write_text(''.join(html),encoding='utf-8')
for logfile,name in [(first,'draft'),(final,'candidate')]:
    (out/(name+'.txt')).write_text('\n'.join(line for line in logfile.splitlines() if line.startswith(('START ','END ','AIR ','CONTACT ','STEP ','FAILURES ','OpenGL ')))+'\n')
