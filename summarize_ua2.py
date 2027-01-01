from pathlib import Path
import sys,json,statistics,math
def summarize(rows):
    groups={}
    for label in dict.fromkeys(r[1] for r in rows):
        data=[r for r in rows if r[1]==label]
        times=sorted(r[0] for r in data)
        n=len(times)
        mem=[r[2]/1048576 for r in data]
        groups[str(label)]=dict(frames=n,ms=[round(times[math.ceil(q*n)-1],2) for q in (.50,.95,.99,1)],over50=sum(t>50 for t in times),over100=sum(t>100 for t in times),static_MiB_start_peak_end=[round(x,1) for x in (mem[0],max(mem),mem[-1])],median_calls=statistics.median(r[3] for r in data),median_primitives=statistics.median(r[4] for r in data),mean_fps=round(1000*n/sum(times),1))
        if len(data[0])==8:
            ticks=sorted(r[5] for r in data)
            groups[str(label)].update(traffic_us_p50_p95_p99=[ticks[math.ceil(q*n)-1] for q in (.5,.95,.99)],peak_queue=max(r[7] for r in data))
    return groups
result={}
for name in sys.argv[1:]:
    p=Path(name)
    result[p.stem]=summarize(json.loads(p.read_text()))
print(json.dumps(result,indent=2))
