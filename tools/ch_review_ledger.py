"""Build resumable rectified wall evidence. The output images never enter the asset tree."""
from pathlib import Path
from collections import Counter
import csv,json,hashlib,math,os
from PIL import Image
import numpy as np
from ch_source_viewer import ROOT, SOURCE, read, terrain_camera, CALIBRATION

OUT=ROOT/'outputs/ch-survey'
CACHE=OUT/'planes'
CACHE.mkdir(exist_ok=True)
def save(path,value):
    tmp=path.with_suffix('.tmp')
    tmp.write_text(json.dumps(value,indent=2),encoding='utf8')
    import time
    for n in range(10):
        try:
            os.replace(tmp,path)
            return
        except PermissionError:
            if n==9:raise
            time.sleep(.25)

def plane(c,v,base,height):
    # Project an upright metre grid directly into the perspective source.
    # For CCW XZ rings the second endpoint appears on the viewer's left.
    a,b=np.array(v['wall_xz'])
    width=np.linalg.norm(a-b)
    pixels=min(28,700/width)
    w,h=round(width*pixels),round(height*pixels)
    yaw,pitch,roll=map(math.radians,(c['grid_yaw'],c['pitch'],c['roll']))
    D=np.array([math.sin(yaw),0.,-math.cos(yaw)])
    X=np.array([math.cos(yaw),0.,math.sin(yaw)])
    Y=np.array([0.,1.,0.])
    up=Y*math.cos(pitch)-D*math.sin(pitch)
    forward=D*math.cos(pitch)+Y*math.sin(pitch)
    f=320/math.tan(math.radians(c['fov']/2))
    u=X*math.cos(roll)+up*math.sin(roll)
    vaxis=up*math.cos(roll)-X*math.sin(roll)
    proj=np.array([320*forward+f*u,320*forward-f*vaxis,forward])
    delta=(a-b)/w
    H=proj@np.array([[delta[0],0,b[0]-c['x']],[0,-height/h,base+height-c['y']],[delta[1],0,b[1]-c['z']]])
    if min(H[2,2],H[2,2]+H[2,0]*w)<=.05:return None
    return (w,h),(H/H[2,2]).ravel()[:8].tolist()

def main():
    sites=read(OUT/'sites.json')
    calibrated=read(CALIBRATION)
    camera=terrain_camera()
    cameras={c['filename']:c for c in read(OUT/'cameras.json')}
    bs={str(b['osm_id']):b for b in read(ROOT/'outputs/church-hill-all/bake.json')['buildings']}
    specs={k:s for f in (ROOT/'data/ch_reconstruction').glob('*.json') for k,s in read(f).items()}
    judgments=read(ROOT/'data/ch_benchmark_review.json') if (ROOT/'data/ch_benchmark_review.json').exists() else {}
    prior=read(ROOT/'data/church_hill_site_screen.json')
    ledger={}
    if (OUT/"manifest_snapshot.json").exists():
        current=read(OUT/'manifest_snapshot.json')
        assert all(any(c['filename'] in cameras for c in r['views']) for r in sites if r['views'])
        assert len(current)==read(OUT/'inputs.json')['manifest_rows']
    for idx,r in enumerate(sites):
        key=r['id']
        b=bs.get(key.split('/')[-1],{})
        bid=b.get('id')
        s=specs.get(bid,{})
        rows=[]
        for v in r['views']:
            name=v['filename']
            c=cameras[name]
            cam=camera(c,calibrated.get(name,{}))
            base=b.get('ground_y',cam['terrain_y'])
            height=max(13,s.get('eave',b.get('eave_height_m',10))+5)
            warp=plane(cam,v,base,height)
            row=dict(file=name,wall=v['wall_id'],height_m=height,base_y=base,
                base_source='building' if b else 'camera terrain estimate',rays_clear=v['clear_samples'],date=c['capture_date'])
            if warp:
                size,coeff=warp
                digest=hashlib.sha256(json.dumps([c['sha256'],size,coeff]).encode()).hexdigest()[:24]
                path=CACHE/(digest+'.jpg')
                if not path.exists():
                    with Image.open(SOURCE/name) as im:
                        im.transform(size,Image.Transform.PERSPECTIVE,coeff,Image.Resampling.BILINEAR,fillcolor=(38,42,46)).save(path.with_suffix('.tmp'),format='JPEG',quality=90)
                    path.with_suffix('.tmp').replace(path)
                row['rectified']=path.name
            rows.append(row)
        status='Reference matched but unresolved' if rows else 'No matching imagery'
        if s:status=judgments.get(bid,{}).get('status','Partially reconstructed')
        ledger[key]=dict(address=r['address'],name=r['name'],center_xz=r.get('centroid_xz'),building_id=bid,status=status,
            previous_screen=prior.get(key),evidence=rows,authored_sources=s.get('photos',[]),
            model_height_source=b.get('height_source','profile estimate' if b else None),
            review=judgments.get(bid),manual_review_required=not bool(judgments.get(bid)))
        if idx%300==299:save(OUT/'batch.json',dict(last_id=key,processed=idx+1,total=len(sites)))
    save(OUT/'ledger.json',ledger)
    with (OUT/'coverage.csv').open('w',newline='',encoding='utf-8-sig') as f, (OUT/'missing.csv').open('w',newline='',encoding='utf-8-sig') as m:
        for stream in [f,m]:csv.writer(stream).writerow(['OSM','Address','Name','x','z','Status','Distinct photos','Wall views','Review needed'])
        for key,item in ledger.items():
            ev=item['evidence']
            row=[key,item['address'],item['name'],*(item['center_xz'] or ['','']),item['status'],len({v['file'] for v in ev}),len(ev),item['manual_review_required']]
            csv.writer(f).writerow(row)
            if not ev:csv.writer(m).writerow(row)
    result=dict(frames=len(cameras),unassigned=len(read(OUT/'unassigned_frames.json')),buildings=len(ledger),statuses=Counter(r['status'] for r in ledger.values()),wall_views=sum(len(r['evidence']) for r in ledger.values()),rectifications=sum('rectified' in v for r in ledger.values() for v in r['evidence']))
    save(OUT/'batch.json',result)
    print(result)
if __name__=='__main__':main()
