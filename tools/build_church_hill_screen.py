"""Build provisional facade specs and isolated Godot inputs. No reference pixels enter game assets."""
from match_church_hill_sites import *
import numpy as np
import cv2, copy, csv
cv2.setNumThreads(1)
palette={'p':'#a35340','h':'#9d503f','b':'#994733','r':'#9d503c','s':'#9d503c','c':'#965640',
         'w':'#e4e0d4','t':'#b29774','a':'#e5e3d9','u':'#698497','g':'#87918a','y':'#d7c28e','m':'#af736e'}
def inspect(view,cam,height):
    # Perspective wall-plane rectification for analysis only. Camera elevation is an estimate.
    photo=cv2.imdecode(np.fromfile(src/view['filename'],dtype=np.uint8),cv2.IMREAD_COLOR)
    a,b=view['wall_xz']
    if screen(a,cam)[0]>screen(b,cam)[0]: a,b=b,a
    width=view['width_m']
    px=36
    corners=np.float32([screen(p,cam,h) for h in (height,0) for p in (a,b)])
    w,h=round(px*width),round(px*height)
    warp=cv2.getPerspectiveTransform(corners,np.float32([[0,0],[w,0],[0,h],[w,h]]))
    wall=cv2.warpPerspective(photo,warp,(w,h),borderValue=(255,255,255))
    gray=cv2.cvtColor(wall,cv2.COLOR_BGR2GRAY)
    # Dark inset rectangles. Exclude foliage, clipped boundaries and long shadows.
    mask=cv2.adaptiveThreshold(gray,255,cv2.ADAPTIVE_THRESH_GAUSSIAN_C,cv2.THRESH_BINARY_INV,63,16)
    mask=cv2.morphologyEx(mask,cv2.MORPH_CLOSE,np.ones((4,4),np.uint8))
    proposals=[]
    for contour in cv2.findContours(mask,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE)[0]:
        x,y,dx,dy=cv2.boundingRect(contour)
        if not (16<=dx<=62 and 30<=dy<=90 and 1.12<dy/dx<3.1 and x>1 and y>1 and x+dx<w-1 and y+dy<h-1):continue
        if cv2.contourArea(contour)/(dx*dy)<.66:continue
        sill=(h-y-dy)/px
        if sill<.15 or sill>height-1:continue
        patch=wall[y:y+dy,x:x+dx].astype(float)
        if np.mean(patch[:,:,1]>patch[:,:,2]+12)>.22:continue
        proposals.append(dict(kind='door' if sill<1.15 and dy>65 else 'window',floor=max(1,int((sill+.3)/3.35)+1),
             center_x_ratio=round((x+dx/2)/w,4),width_m=round(dx/px,2),height_m=round(dy/px,2),sill_y_m=round(sill,2),
             frame_hex=None,shutter_hex=None,has_arch_header=None,has_lintel=None,has_awning=None))
    return sorted(proposals,key=lambda v:(v['floor'],v['center_x_ratio']))
def screen(p,cam,h=0):
    dx,dz=p[0]-cam['x'],p[1]-cam['z']
    yaw=math.radians(cam['yaw'])
    depth=max(.1,dx*math.sin(yaw)-dz*math.cos(yaw))
    scale=320/math.tan(math.radians(cam['fov']/2))/depth
    return (320+(dx*math.cos(yaw)+dz*math.sin(yaw))*scale,320+(2.5-h)*scale)
def main():
    records=read(out/'sites.json')
    cameras={c['filename']:c for c in read(out/'cameras.json')}
    review=read(root/'data/church_hill_site_screen.json')
    details=read(root/'data/church_hill_site_details.json')
    manual=read(root/'data/church_hill_camera_edits.json')
    pilot=read(root/'data/church_hill_pilot_v3.json')['buildings']
    original={b['id']:b for b in pilot}
    profiles={p['wall_id']:p for p in read(root/'outputs/whole-neighborhood-facades/profiles.json')}
    geo=read(gis/'rva_gis_manifest.json')
    E,N=geo['origin_grid_m_en']
    proj=Transformer.from_crs(4326,geo['horizontal_epsg'],always_xy=True)
    def local(x,y):
        u,v=proj.transform(x,y)
        return u-E,N-v
    buildings={}
    for f in read(gis/'rva_buildings.geojson')['features']:
        t=f['properties']; key=f"osm/{t['osm_type']}/{t['osm_id']}"
        if key in review:buildings[key]=shape(f['geometry'])
    specs=[];expanded=[]; changes={}; counts=collections.Counter()
    for r in records:
        if not r['views']:continue
        code,filename=review.get(r['id'],('x',r['views'][0]['filename']))
        v=next((x for x in r['views'] if x['filename']==filename),None)
        if not v:
            code='x';v=r['views'][0]
        cam=cameras[v['filename']];pid=r['pilot'];p=original.get(pid);profile=profiles.get(v['wall_id'])
        selected=manual.get(pid)
        if selected and not v['pilot_front']: selected=None
        width=v['width_m']; color=palette.get(code)
        material=('brick' if code in 'phbrs' else 'horizontal_siding' if code in 'augym' else None)
        hints=details.get(r['id'],{})
        porch=hints.get('porch_type',{'p':'full_covered','h':'entry_hood'}.get(code))
        bay=code=='b' or None
        if selected:
            props={**p,**selected['changes']}
            color=props['wall_color'];porch=props['porch_type']
            material='horizontal_siding' if props['arch_class']=='frame_clapboard' else 'brick'
        levels=int(r['levels']) if str(r['levels']).isdigit() else None
        height=p['eave_height_m'] if p else profile['roof_m']-min(profile['base_m']) if profile else None
        status='obscured_or_ambiguous' if code=='x' else 'partial_or_secondary'
        if r['id'] not in review:status='awaiting_review'
        eligible=(v['primary'] and (not p or v['pilot_front']) and v['clear_samples']==3 and v['incidence_deg']<=47
                  and v['distance_m']<=30 and 3.8<=width<=16 and v['endpoints_px'][0]>=-35 and v['endpoints_px'][1]<=675
                  and v['endpoints_px'][1]-v['endpoints_px'][0]>=130 and code in 'phbragyuym' and (not p or p['front_confidence']>=.8))
        if eligible:status='front_candidate'
        if selected:status='manual_pilot'
        openings=inspect(v,cam,min(16,max(5,height or 9))) if code not in 'xs' and v['primary'] and width<50 and v['incidence_deg']<52 else []
        changeset={}
        if selected:changeset=selected['changes']
        elif eligible:
            changeset={'wall_color':color}
            if code in 'phbr' and (not p or p['arch_class']!='civic_brick'):
                changeset['arch_class']='victorian_bay_rowhouse' if bay else 'italianate_rowhouse'
            elif code in 'augym':changeset['arch_class']='frame_clapboard'
            if porch:changeset['porch_type']=porch
            changeset.update(hints)
        if p and changeset:
            changes[pid]=dict(osm_id=p['osm_id'],changes=changeset,filename=v['filename'])
        if not p and eligible and profile and height and 6.6<=height<=11.6 and r['building'] not in ('garage','garages','shed','commercial','industrial','school','church','retail'):
            g=buildings.get(r['id'])
            if g is not None and g.geom_type=='Polygon' and g.is_valid and not g.interiors:
                poly=orient(transform(local,g)); a=list(poly.exterior.coords)[:-1]
                u,z=poly.centroid.coords[0]
                j=min(range(len(a)),key=lambda i:math.dist(a[i],v['wall_xz'][0]))
                if math.dist(a[j],v['wall_xz'][0])<.05 and math.dist(a[(j+1)%len(a)],v['wall_xz'][1])<.05 and 30<poly.area<450:
                    roles=['party_wall']*len(a);roles[j]='front_primary'
                    oid=int(r['id'].split('/')[-1])
                    expanded.append(dict(id='CH-'+str(oid),osm_id=oid,label=r['address'],world_cx=u,world_cz=z,
                        ground_y=sum(profile['base_m'])/2,ground_y_min=min(profile['base_m']),eave_height_m=height,max_roof_height_m=height+.3,
                        pts_xz_local=[[x-u,y-z] for x,y in a],pts_xz_world=a,edge_roles=roles,front_edge_idx=j,front_normal=v['normal_xz'],
                        front_dist_m=v['distance_m'],roof_shape='parapet',seed=oid,
                        bay_count=changeset.pop('bay_count',max(2,min(5,round(width/2.7)))),
                        **{'porch_type':'none',**changeset}))
        counts[status]+=1
        spec=dict(wall=dict(cladding=material,base_hex=color if material else None,secondary_hex=None,mortar_contrast=None,roughness=None),
          stories=dict(count=levels,ground_floor_height_m=None,upper_floor_height_m=None,foundation_height_m=None,foundation_hex=None),
          porch_or_stoop=dict(present=None if not porch else porch!='none',type=porch,width_m=None,depth_m=None,steps_count=None,
            railing_style=None,railing_hex=None,column_count=None,column_style=None),
          openings=openings,roofline=dict(type=None,parapet_or_fascia_height_m=None,cornice_hex=None,has_brackets=None,dormer_count=None),
          extras=dict(bay_window=bay,iron_fence=None,signage=None,fire_escape=None,address_plaque=None,side_alley_gap=None))
        specs.append(dict(id=r['id'],address=r['address'],name=r['name'],pilot=pid,status=status,screen_code=code,
          source=v,lat=cam['lat'],lng=cam['lng'],grid_yaw=cam['yaw'],alternatives=[o['filename'] for o in r['views'] if o!=v],
          model_height_m=height,height_source=p.get('height_source') if p else 'profile_estimate' if profile else None,
          facade_spec=spec,openings_complete=False,opening_basis='unverified image rectangles; assumed 2.5m camera; wall base origin',
          model_use='pilot' if pid in changes else 'expanded' if expanded and str(expanded[-1]['osm_id'])==r['id'].split('/')[-1] else 'reference_only'))
    for b in pilot:
        b.update(changes.get(b['id'],{}).get('changes',{}))
    save('specs.json',specs)
    save('pilot_edits.json',changes)
    save('bake.json',dict(buildings=pilot+expanded))
    print(counts,len(changes),len(expanded),sum(len(s['facade_spec']['openings']) for s in specs))
    with (out/'index.csv').open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.writer(f);writer.writerow(['id','address','name','status','model_use','chunk_x','chunk_z','heading','width_m','preferred','alternate_1','alternate_2','alternate_3'])
        for s in specs:
            v=s['source'];writer.writerow([s['id'],s['address'],s['name'],s['status'],s['model_use'],*v['chunk'],v['heading'],v['width_m'],v['filename'],*s['alternatives'],*['']*(3-len(s['alternatives']))])
if __name__=='__main__':main()

