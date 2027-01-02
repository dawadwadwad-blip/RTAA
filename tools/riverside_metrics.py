"""Measure changes and directional connectivity without relying on ray hits."""
from pathlib import Path
from statistics import median
from collections import defaultdict
import math,json,re,hashlib

root=Path(__file__).resolve().parents[1]
out=root/'reports/roads'
def data(name):
    return json.loads((root/'data'/f'{name}.json').read_bytes())

g=data('ring_gps')
forward,back=defaultdict(set),defaultdict(set)
ramp_nodes=set()
for a,b,length,flags,street,key in g['edges']:
    if flags&1:
        forward[a].add(b)
        back[b].add(a)
    if flags&2:
        forward[b].add(a)
        back[a].add(b)
    if -65004<=key<=-65000:
        ramp_nodes.update((a,b))

def reach(start,graph):
    seen=set()
    stack=[start]
    while stack:
        key=stack.pop()
        if key not in seen:
            seen.add(key)
            stack.extend(graph[key]-seen)
    return seen

start=min(forward,key=lambda i:math.dist(g['nodes'][i],(-303,20)))
both=reach(start,forward) & reach(start,back)
assert not ramp_nodes-both, sorted(ramp_nodes-both)[:10]
old={w['id']:w for w in data('ring_source')}
delta=[]
totals=defaultdict(float)
grades={}
for w in data('southern_ring'):
    key=w['id']
    pts=w['pts']
    for i,(a,b) in enumerate(zip(pts,pts[1:])):
        m=math.dist(a[::2],b[::2])
        if key<=-65000:
            grades[key]=max(grades.get(key,0),abs(a[1]-b[1])/m)
        x,y,z=[(a[j]+b[j])*.5 for j in range(3)]
        if not (-5200<x<-150 and z>400 and w['hw']=='motorway'): continue
        delta.append(old[key]['pts'][i][1]-a[1])
        above=y-sum(w['ground'][i:i+2])*.5
        span=(-3940<x<-3535 or any(abs(x-c)<26 for c in [-4730,-4415,-4251,-4135,-4068,-3594,-3435,-3075,-3010,-2617,-2420,-2230,-1844,-1384,-1270,-1110,-820]))
        # Classification at input segment midpoints approximates runtime resampling.
        totals['span' if span or above>10.5 else 'low_fill_or_cut' if above<=3 else 'retained_fill']+=m
summary=dict(core=len(both),nodes=len(g['nodes']),access_nodes=len(ramp_nodes),start_xz=g['nodes'][start],
    median_deck_reduction_m=round(median(delta),2),max_grade_percent={k:round(v*100,2) for k,v in grades.items()},
    estimated_carriageway_m={k:round(v) for k,v in totals.items()})
print(summary)
if (out/'timing.txt').exists():
    routes={}
    for line in (out/'timing.txt').read_text().splitlines():
        cols=line.split()
        if line.startswith('START '):
            routes[cols[1]]={'route':cols[2],'attaches':[]}
        if line.startswith('ATTACH '):
            routes[cols[1]]['attaches'].append((int(cols[3])*.001,cols[2],cols[4].split('/')[-1]))
        if line.startswith('END '):
            record=routes[cols[1]]
            record['max_attach']=max(record.pop('attaches'),default=None)
            record['distance']=cols[2]
            record.update({k:float(v) for k,v in re.findall(r'(peak|air|walls|deviation|frames|p50|p95|max)=([.0-9]+)',line)})
    summary['timing']=routes
(out/'metrics.json').write_text(json.dumps(summary,indent=2)+'\n')
