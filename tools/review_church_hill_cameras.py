"""Offline Church Hill camera review. Only manually approved edits reach the baker."""
from pathlib import Path
import json, math, hashlib, sys
from collections import Counter
from PIL import Image, ImageDraw
from pyproj import Transformer
from shapely.geometry import LineString, Polygon

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'outputs/church-hill-camera-review'
SOURCE = ROOT / 'data/church_hill_pilot_v3.json'
read = lambda p: json.loads(p.read_text(encoding='utf-8-sig'))


def review(folder):
    OUT.mkdir(parents=True, exist_ok=True)
    rows = read(folder/'manifest.json')
    geo = read(ROOT/'outputs/rva_gis_metro_expansion/rva_gis_manifest.json')
    east, north = geo['origin_grid_m_en']
    project = Transformer.from_crs(4326, geo['horizontal_epsg'], always_xy=True)
    buildings = read(SOURCE)['buildings']
    footprints = [Polygon(b['pts_xz_world']) for b in buildings]
    files = {p.name:p for p in folder.glob('*.jpg')}
    hashes, sizes, issues, cameras = set(), Counter(), [], []
    for r in rows:
        name = r['filename']
        try:
            path = files[name]
            with Image.open(path) as im:
                im.load()
                sizes[str(im.size)] += 1
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            if digest in hashes:
                issues.append([name,'duplicate bytes'])
                continue
            hashes.add(digest)
        except (OSError, KeyError) as exc:
            issues.append([name,str(exc)])
            continue
        x,y = project.transform(r['lng'], r['lat'])
        cameras.append((x-east,north-y,r))
    matches = {}
    for b in buildings:
        pts = b['pts_xz_world']
        i = b['front_edge_idx']
        a,c = pts[i],pts[(i+1)%len(pts)]
        u,v = [(p+q)/2 for p,q in zip(a,c)]
        nx,nz = b['front_normal']
        options = []
        for x,z,r in cameras:
            dx,dz = u-x,v-z
            d = math.hypot(dx,dz)
            if not 6 < d < 36 or -(dx*nx+dz*nz)/d < .63:
                continue
            # Convert true north to grid heading using the local meridian.
            ex,ny = project.transform(r['lng'],r['lat']+.0001)
            yaw = r['heading'] + math.degrees(math.atan2(ex-east-x,ny-north+z))
            def offset(px,pz):
                return (math.degrees(math.atan2(px-x,z-pz))-yaw+180)%360-180
            angle = offset(u,v)
            if abs(angle) > r['fov']*.42:
                continue
            ray = LineString([(x,z),(u-.2*dx/d,v-.2*dz/d)])
            if any(p.intersects(ray) for p in footprints):
                continue
            fraction = .5+.5*math.tan(math.radians(angle))/math.tan(math.radians(r['fov']/2))
            score = abs(angle)+abs(d-14)+max(0,max(abs(offset(*p)) for p in [a,c])-r['fov']/2)
            options.append(dict(filename=r['filename'],date=r['capture_date'],x=round(fraction,4),
                                distance=round(d,1),score=round(score,2)))
        if options:
            matches[b['id']] = sorted(options,key=lambda o:o['score'])
    audit = dict(rows=len(rows),files=len(files),unique_images=len(hashes),sizes=sizes,
                 panoramas=len({r['pano_id'] for r in rows}),headings=Counter(r['heading'] for r in rows),
                 years=Counter(str(r['capture_date'])[:4] for r in rows),issues=issues,
                 unlisted=sorted(set(files)-{r['filename'] for r in rows}),pilot=len(buildings),candidates=len(matches))
    print(audit)
    (OUT/'review.json').write_text(json.dumps(dict(audit=audit,matches=matches),indent=2))
    for j,(key,opts) in enumerate(matches.items()):
        if j%16==0:
            sheet=Image.new('RGB',(1200,900))
            draw=ImageDraw.Draw(sheet)
        x,y=j%4*300,j%16//4*225
        o=opts[0]
        with Image.open(files[o['filename']]) as im:
            im.thumbnail((300,200))
            sheet.paste(im,(x,y))
            tx=x+int(o['x']*im.width)
            draw.line((tx,y+im.height-36,tx,y+im.height),fill='yellow',width=3)
        draw.text((x,y+201),f"{key}   {o['date']}   {o['distance']}m")
        if j%16==15 or j+1==len(matches):
            sheet.save(OUT/f'page{j//16}.jpg',quality=92)


if __name__ == '__main__':
    review(Path(sys.argv[1]) if len(sys.argv)>1 else Path.home()/'rva_streetview/church_hill')
