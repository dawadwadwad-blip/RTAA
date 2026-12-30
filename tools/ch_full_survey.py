"""Match local perspective frames against exposed GIS facade segments, offline."""
import json, math, hashlib, collections
import os
from pathlib import Path
from PIL import Image, ImageDraw
from pyproj import Transformer
from shapely.geometry import shape, LineString, Point
from shapely.geometry.polygon import orient
from shapely.ops import transform
from shapely import STRtree
from concurrent.futures import ThreadPoolExecutor

root=Path(__file__).resolve().parents[1]
src=Path.home()/'rva_streetview/church_hill'
out=root/'outputs'/os.getenv('CH_REVIEW_DIR','ch-survey')
out.mkdir(exist_ok=True)
gis=root/'outputs/rva_gis_metro_expansion'
def read(p): return json.loads(p.read_bytes())
def save(name,data): (out/name).write_text(json.dumps(data,indent=2),encoding='utf8')
def check(row):
    path=src/row['filename']
    try:
        with Image.open(path) as im:
            im.load()
            assert im.size==(640,640)
        return hashlib.sha256(path.read_bytes()).hexdigest()
    except (OSError,AssertionError):
        return None

def main():
    manifest=read(src/'manifest.json')
    files={f.name for f in src.glob('*.jpg')}
    listed={v['filename'] for v in manifest}
    save("manifest_snapshot.json",manifest)
    with ThreadPoolExecutor(6) as pool: hashes=list(pool.map(check,manifest))
    save('inputs.json',dict(manifest_rows=len(manifest),files=len(files),unlisted=sorted(files-listed),failed=[v["filename"] for v,h in zip(manifest,hashes) if not h],duplicate_content=sum(bool(h) for h in hashes)-len(set(h for h in hashes if h))))
    seen=set()
    geo=read(gis/'rva_gis_manifest.json')
    E,N=geo['origin_grid_m_en']
    project=Transformer.from_crs(4326,geo['horizontal_epsg'],always_xy=True)
    def local(lon,lat):
        x,y=project.transform(lon,lat)
        return x-E,N-y
    cameras=[]
    for row,h in zip(manifest,hashes):
        if not h or h in seen: continue
        seen.add(h)
        x,z=local(row['lng'],row['lat'])
        u,v=local(row['lng'],row['lat']+.0001)
        cameras.append(dict(row,x=x,z=z,yaw=row['heading']+math.degrees(math.atan2(u-x,z-v)),sha256=h))
    save('cameras.json',cameras)
    print('frames',len(cameras),flush=True)
    points=[Point(c['x'],c['z']) for c in cameras]
    tree=STRtree(points)
    profiles=collections.defaultdict(list)
    for r in read(root/'outputs/whole-neighborhood-facades/profiles.json'):
        profiles[r['building_id']].append(r)
    pilot={str(b['osm_id']):b for b in read(root/'data/church_hill_pilot_v3.json')['buildings']}
    polygons=[]; info=[]
    for feature in read(gis/'rva_buildings.geojson')['features']:
        prop=feature['properties']; tags=prop.get('tags',{})
        if tags.get('building') in ('roof','ruins'): continue
        g=shape(feature['geometry'])
        if not g.is_valid:g=g.buffer(0)
        for poly in getattr(g,'geoms',[g]):
            if poly.geom_type!='Polygon' or poly.is_empty: continue
            poly=transform(local,poly)
            if poly.area<6 or not len(tree.query(poly,predicate='dwithin',distance=55)):continue
            polygons.append(orient(poly))
            info.append((f"osm/{prop['osm_type']}/{prop['osm_id']}",tags))
    walls=STRtree(polygons)
    result={}; used=set()
    for poly,(key,tags) in zip(polygons,info):
        p=pilot.get(key.split('/')[-1])
        address=' '.join(tags.get(s,'') for s in ('addr:housenumber','addr:street')).strip()
        record=result.setdefault(key,dict(id=key,centroid_xz=[poly.centroid.x,poly.centroid.y],address=address,name=tags.get('name',''),pilot=p['id'] if p else None,
            building=tags.get('building'),levels=tags.get('building:levels'),height_tag=tags.get('height'),views=[]))
        pts=list(poly.exterior.coords)
        for j,(a,b) in enumerate(zip(pts,pts[1:])):
            length=math.dist(a,b)
            if length<2.4:continue
            nx,nz=(b[1]-a[1])/length,(a[0]-b[0])/length
            u,v=(a[0]+b[0])/2,(a[1]+b[1])/2
            match=next((r for r in profiles[key] if min(math.dist(a,r['wall_a_xz'])+math.dist(b,r['wall_b_xz']),math.dist(b,r['wall_a_xz'])+math.dist(a,r['wall_b_xz']))<.5),None)
            front=bool(p and math.dist((u,v),[(x+y)/2 for x,y in zip(p['pts_xz_world'][p['front_edge_idx']],p['pts_xz_world'][(p['front_edge_idx']+1)%len(p['pts_xz_world'])])])<.3)
            for idx in tree.query(Point(u,v),predicate='dwithin',distance=45):
                c=cameras[idx];x,z=c['x'],c['z']
                d=math.hypot(u-x,v-z)
                if d<4:continue
                cosine=((x-u)*nx+(z-v)*nz)/d
                if cosine<.47: continue
                def angle(px,pz):return (math.degrees(math.atan2(px-x,z-pz))-c['yaw']+180)%360-180
                half=c['fov']/2
                if abs(angle(u,v))>half-1:continue
                def pixel(t):return round(320+320*math.tan(math.radians(max(-80,min(80,t))))/math.tan(math.radians(half)))
                left,right=sorted((pixel(angle(*a)),pixel(angle(*b))))
                span=min(right,640)-max(left,0)
                if span<42:continue
                def clear(t):
                    end=(a[0]+(b[0]-a[0])*t+.07*nx,a[1]+(b[1]-a[1])*t+.07*nz)
                    return not len(walls.query(LineString([(x,z),end]),predicate='intersects'))
                if not clear(.5):continue
                visible=sum(clear(t) for t in (.12,.88))
                primary=front or bool(match and match['primary_frontage'])
                score=35*primary+14*bool(match)+cosine*32+visible*8+min(span,300)/10-abs(angle(u,v))*.65-abs(d-15)*.65+min(0,int((c['capture_date'] or '2000')[:4])-2024)*.5
                used.add(c['filename'])
                record['views'].append(dict(filename=c['filename'],pano_id=c['pano_id'],capture_date=c['capture_date'],heading=c['heading'],
                    wall_id=match['wall_id'] if match else key+'/segment/'+str(j),primary=primary,pilot_front=front,
                    street=match['street'] if match else None,wall_xz=[a,b],normal_xz=[nx,nz],width_m=round(length,2),
                    chunk=[math.floor(u/64),math.floor(v/64)],camera_local_xz=[round(x-64*math.floor(u/64),2),round(z-64*math.floor(v/64),2)],
                    distance_m=round(d,2),incidence_deg=round(math.degrees(math.acos(min(1,cosine))),1),endpoints_px=[left,right],center_px=pixel(angle(u,v)),clear_samples=1+visible,score=round(score,2)))
    for r in result.values():
        ranked=sorted(r['views'],key=lambda a:-a['score'])
        r['views']=list({(a['filename'],a['wall_id']):a for a in reversed(ranked)}.values())
        r['views']=sorted(r['views'],key=lambda a:-a['score'])
    records=sorted(result.values(),key=lambda r:(not bool(r['views']),not bool(r['pilot']),not bool(r['views'] and r['views'][0]['primary']),r['id']))
    for i,r in enumerate(records):r['index']=i
    save('sites.json',records)
    print(len(records),len(used),collections.Counter((bool(r['pilot']),r['views'][0]['primary'] if r['views'] else None) for r in records),flush=True)
    save('unassigned_frames.json',[c['filename'] for c in cameras if c['filename'] not in used])
    for r in records:
        if not r['views']:break
        i=r['index'];v=r['views'][0]
        if i%64==0:
            sheet=Image.new('RGB',(8*146,8*130))
            draw=ImageDraw.Draw(sheet)
        x=i%8*146;y=i%64//8*130
        l,h=v['endpoints_px'];mid=v['center_px']
        w=min(640,max(190,int((h-l)*1.32),round(5500/v['distance_m'])))
        start=max(0,min(640-w,mid-w//2))
        with Image.open(src/v['filename']) as im:
            top=max(0,320-round(.64*w))
            sheet.paste(im.crop((start,top,start+w,top+int(w*.81))).resize((144,116)),(x,y))
        draw.text((x,y+116),str(i),fill='white')
        for pt in (l,h,mid):
            px=x+max(0,min(143,round((pt-start)*144/w)))
            draw.line((px,y+109,px,y+115),fill='yellow' if pt==mid else 'cyan',width=2)
        if i%64==63 or i+1==len(records) or not records[i+1]['views']:sheet.save(out/f'sheet{i//64}.jpg',quality=93)
if __name__=='__main__':main()


