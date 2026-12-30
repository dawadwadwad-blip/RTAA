"""Rectify cached side views onto the existing footprint and fit its visible skyline."""
import hashlib
import json
import sys
import time
from pathlib import Path
import cv2
import numpy as np
from PIL import Image,ImageDraw
from facade_area import OUT, ROOT, read, write, sha

PPM = 48
MARGIN = 6
def rectified_views(photo, building, run):
    sys.path.insert(0,str(ROOT/'outputs/facades/vendor/orthofacade'))
    from common import Camera
    from pose import pixel_maps
    record=read(run/'texture/blocks'/(photo['quality']['upstream_wall']+'.json'))
    cameras=read(run/'align/cameras.json')
    wall=photo['wall']
    start=np.asarray(wall['a_xz'])
    along=np.asarray(wall['b_xz'])-start
    along/=np.linalg.norm(along)
    normal=np.asarray(wall['outward_xz'])
    footprint=np.asarray(building['footprint_xz']['coordinates'][0])
    side_offset=min((footprint-start)@along)
    depth=max((start-footprint)@normal)
    tangent=np.subtract(record['b_enu'],record['a_enu'])
    tangent/=np.linalg.norm(tangent)
    corner=record['a_enu']+side_offset*tangent
    inward=np.array([-tangent[1],tangent[0]])
    h=photo['photo_height_m']
    distance=np.arange(-MARGIN,depth+MARGIN,1/PPM)
    height=np.arange(h+5,2,-1/PPM)
    plane=corner+distance[:,None]*inward
    for view in record['views']:
        camera=Camera.from_json(cameras[view['pano']])
        if (camera.C[:2]-corner)@tangent>=-1:continue
        points=np.empty((len(height),len(distance),3))
        points[:,:,:2]=plane
        points[:,:,2]=height[:,None]+view['z_base']
        with Image.open(OUT/'lab/cache/panos'/(view['pano']+'.jpg')) as pic:
            u,v,_=pixel_maps(camera,points,*pic.size)
            rgb=cv2.remap(np.asarray(pic),u,v,cv2.INTER_LINEAR,borderMode=cv2.BORDER_WRAP)
        yield view['pano'],rgb,depth,camera.C[:2]


def extract(rgb, depth, base_height):
    """Locate footprint corners by persistent vertical edges, then fit five roof runs."""
    h,w=rgb.shape[:2]
    gray=cv2.cvtColor(rgb,cv2.COLOR_RGB2GRAY)
    edges=np.abs(cv2.Sobel(gray,cv2.CV_32F,1,0))
    gradient=np.mean(edges[int(.38*h):int(.78*h)],axis=0)
    def strongest(start,end):
        lo=max(1,int(start));hi=min(w-1,int(end))
        return lo+int(gradient[lo:hi].argmax())
    front=strongest((MARGIN-2)*PPM,(MARGIN+3)*PPM)
    rear=strongest((MARGIN+depth-2)*PPM,(MARGIN+depth+3)*PPM)
    if not .72 < (rear-front)/(PPM*depth) < 1.32:
        raise ValueError('Side wall span disagrees with footprint')
    # The shadowed masonry is dark against the sky. Following the component
    # connected to the wall rejects detached wires, leaves and clouds.
    lab=cv2.cvtColor(rgb,cv2.COLOR_RGB2LAB)
    masonry=(lab[:,:,0]<137)&(lab[:,:,1]>130)
    masonry=cv2.morphologyEx(masonry.astype('uint8'),cv2.MORPH_CLOSE,np.ones((5,5),np.uint8))
    _,labels=cv2.connectedComponents(masonry)
    region=labels[int(.4*h):int(.75*h),front+15:rear-15].ravel()
    if not np.any(region):raise ValueError('No connected masonry in the expected wall region')
    label=np.bincount(region[region>0]).argmax()
    connected=labels==label
    xs=np.linspace(front+.035*(rear-front),rear-.035*(rear-front),101).astype(int)
    if not connected[:,xs].any(0).all():raise ValueError('Broken roof trace')
    ys=np.argmax(connected[:,xs],axis=0).astype(float)
    # Least-squares piecewise constant trace: front, stack, middle, stack, rear.
    costs={(0,0):(0,[])}
    for k in range(1,6):
        for end in range(k*5,102):
            best=(float('inf'),[])
            for start in range((k-1)*5,end-4):
                prior=costs.get((k-1,start))
                if prior is None:continue
                part=ys[start:end]
                error=prior[0]+np.sum((part-part.mean())**2)
                if error<best[0]:best=(error,prior[1]+[(start,end)])
            costs[k,end]=best
    runs=costs[5,101][1]
    heights=np.array([np.median(ys[a:b]) for a,b in runs])
    clearance=min(heights[0]-heights[2],heights[4]-heights[2],heights[2]-heights[1],heights[2]-heights[3])/PPM
    if clearance<.20:raise ValueError('Five distinct roof levels are unsupported')
    # The visible end of a projecting stack can precede its side-face corner.
    # Snap each transition to a vertical image edge in that height band.
    breaks=[]
    for i,(a,b) in enumerate(runs[1:],start=1):
        y0,y1=sorted((int(heights[i-1]),int(heights[i])))
        margin=int((rear-front)*.09)
        x=int(xs[a])
        band=edges[y0+3:y1-2,x-margin:x+margin+1]
        if band.size and band.shape[0]>=5:
            strength=np.median(band,axis=0)
            if strength.max()>30:
                x+=int(strength.argmax())-margin
        breaks.append((x-front)/(rear-front))
    if min(np.diff([0,*breaks,1]))<.035:raise ValueError('Unresolved roof corners')
    # Connected pale openings inside the wall. Require a vertically aligned group.
    crop=gray[:,front:rear];bg=np.median(crop[int(.45*h):int(.75*h)])
    mask=(crop>bg+32).astype('uint8');mask[:int(ys.max()+8)]=0
    mask[:,:int(.15*crop.shape[1])]=0;mask[:,int(.85*crop.shape[1]):]=0
    mask=cv2.morphologyEx(mask,cv2.MORPH_CLOSE,np.ones((7,7),np.uint8))
    _,_,stats,_=cv2.connectedComponentsWithStats(mask)
    candidates=[(x,y,bw,bh) for x,y,bw,bh,area in stats[1:]
                if .045<(bw/(rear-front))<.21 and .6<bh/PPM<3.3 and area/(bw*bh)>.3]
    group=max(([b for b in candidates if abs((a[0]+a[2]/2)-(b[0]+b[2]/2))<(rear-front)*.05] for a in candidates),key=len,default=[])
    if len(group)!=3:raise ValueError(f'Expected aligned window landmarks, found {len(group)}')
    scale=depth/(rear-front)
    windows=[{'depth_fraction':(x+bw/2)/(rear-front),'height_m':base_height-(y+bh/2-heights[0])*scale,
              'width_m':bw*scale,'size_y_m':bh*scale} for x,y,bw,bh in sorted(group,key=lambda b:b[1])]
    overlay=Image.fromarray(rgb);draw=ImageDraw.Draw(overlay)
    for left,right,y in zip([0,*breaks],[*breaks,1],heights):
        draw.line((int(front+left*(rear-front)),int(y),int(front+right*(rear-front)),int(y)),fill='yellow',width=4)
    for x,y,bw,bh in group:draw.rectangle((x+front,y,x+front+bw,y+bh),outline='cyan',width=3)
    return {'breaks':breaks,'rises_m':((max(heights)-heights)*scale+.06).tolist(),'windows':windows},overlay


def fit(photo,building,run):
    out=OUT/'side-profile'
    out.mkdir(exist_ok=True)
    key=photo['quality']['upstream_wall']
    record_path=run/'texture/blocks'/(key+'.json')
    report_path=out/(key+'.json')
    sources=[v['pano'] for v in read(record_path)['views']]
    fingerprint=hashlib.sha256(json.dumps([
        sha(__file__),sha(record_path),sha(run/'align/cameras.json'),photo['wall'],photo['photo_height_m'],
        building['footprint_xz'],[(pid,sha(OUT/'lab/cache/panos'/(pid+'.jpg'))) for pid in sources]
    ],sort_keys=True).encode()).hexdigest()
    if report_path.exists():
        cached=read(report_path)
        if cached.get('fingerprint')==fingerprint and all(
                (out/(v['id']+'-fit.jpg')).exists() for v in cached['views'] if 'fit' in v):
            return cached.get('profile')
    start=time.perf_counter()
    fits=[];positions=[];views=[]
    for pid,rgb,depth,position in rectified_views(photo,building,run):
        if any(np.linalg.norm(position-old)<1 for old in positions):continue
        try:
            result,overlay=extract(rgb,depth,photo['photo_height_m'])
        except ValueError as error:
            views.append({'id':pid,'rejected':str(error)})
            continue
        overlay.thumbnail((960,640));overlay.save(out/(pid+'-fit.jpg'))
        views.append({'id':pid,'fit':result})
        fits.append(result);positions.append(position)
    report={'building':building['id'],'views':views,'accepted':False}
    profile=None
    if len(fits)>=2:
        def values(key):return np.array([v[key] for v in fits])
        stations=values('breaks')
        disagreement=float(np.max(np.ptp(stations,axis=0)))
        report['max_break_disagreement_fraction']=disagreement
        rises=values('rises_m')
        if disagreement<=.12 and np.ptp(rises,axis=0).max()<.65:
            profile={'breaks':np.median(stations,axis=0).tolist(),'rises_m':np.median(rises,axis=0).tolist(),
                     'windows':[{key:float(np.median([v['windows'][i][key] for v in fits]))
                                 for key in fits[0]['windows'][i]} for i in range(3)],
                     'sources':[v['id'] for v in views if 'fit' in v],'side':'left','inferred':True}
            report['accepted']=True
    report.update(profile=profile,fingerprint=fingerprint,analysis_seconds=time.perf_counter()-start)
    write(report_path,report)
    return profile


if __name__=='__main__':
    m=read(ROOT/'godot/station_trial/assets/church_hill_facades/manifest.json')
    for p in m['photographic_walls']:
        if (p['quality'].get('visual_review') or {}).get('model_family')=='three_bay_portico':
            b=next(b for b in m['buildings'] if b['id']==p['building_id'])
            print(fit(p,b,OUT/'lab/out'/m['upstream_run']))
