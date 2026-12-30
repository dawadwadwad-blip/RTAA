"""Render matched Church Hill comparisons in Godot and package a standalone contact viewer."""
from pathlib import Path
import argparse, base64, hashlib, json, math, os, struct, subprocess
from pyproj import Transformer

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'outputs/ch-reconstruction'
SOURCE = Path.home() / 'rva_streetview/church_hill'
GIS = ROOT / 'outputs/rva_gis_metro_expansion'
PROJECT = ROOT / 'godot/station_trial'
CALIBRATION = ROOT / 'data/ch_source_calibration.json'
GODOT = ROOT.parent / '.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe'

def read(path):
    return json.loads(path.read_bytes())

def terrain_camera():
    geo = read(GIS / 'rva_gis_manifest.json')
    project = Transformer.from_crs(4326, geo['horizontal_epsg'], always_xy=True)
    east, north = geo['origin_grid_m_en']
    hm = geo['heightmap']
    width, height = hm['size_px']
    xmin, _, _, ymax = hm['bounds_en_m']
    dx, dy = hm['pixel_size_en_m']
    raw = (GIS / hm['raw_little_endian_uint16']).read_bytes()

    def sample(i, j):
        if not (0 <= i < width and 0 <= j < height):
            raise ValueError('Camera outside terrain')
        return struct.unpack_from('<H', raw, 2*(i+width*j))[0]

    def camera(row, offsets):
        e, n = project.transform(row['lng'], row['lat'])
        te, tn = project.transform(row['lng'], row['lat']+.0001)
        yaw = row['heading'] + math.degrees(math.atan2(te-e,tn-n))
        e += offsets.get('east_m',0)
        n += offsets.get('north_m',0)
        x, y = (e-xmin)/dx-.5, (ymax-n)/dy-.5
        i, j = math.floor(x), math.floor(y)
        u, v = x-i, y-j
        code = sample(i,j)*(1-max(u,v)) + sample(i+1,j+1)*min(u,v)
        code += (u-v)*sample(i+1,j) if u>v else (v-u)*sample(i,j+1)
        ground = hm['z_offset_m']+hm['z_scale_per_code_m']*code-geo['origin_elevation_m']
        return dict(filename=row['filename'], capture_date=row['capture_date'], heading=row['heading'],
                    x=e-east,y=ground+offsets.get('height_m',2.5),z=north-n, terrain_y=ground,
                    grid_yaw=yaw+offsets.get('yaw_deg',0),pitch=row['pitch']+offsets.get('pitch_deg',0),
                    roll=offsets.get('roll_deg',0), fov=row['fov']+offsets.get('fov_deg',0), offsets=offsets)
    return camera

def jobs(specs, calibration=None):
    cameras = {r['filename']:r for r in read(SOURCE/'manifest.json')}
    buildings = {b['id']: b for b in read(ROOT/'outputs/church-hill-all/bake.json')['buildings']}
    offsets = read(CALIBRATION) if CALIBRATION.exists() else {}
    if calibration is not None: offsets = calibration
    camera = terrain_camera()
    data = []
    for key, spec in sorted(specs.items(), key=lambda kv: kv[0]!='CH-1511169131'):
        b = spec.get('b') or buildings[key]
        photos = []
        for i, filename in enumerate(dict.fromkeys(spec['photos'])):
            if key=="CH-751156474" and filename=="37.530606_-77.419365_ppGI-qoal_h090.jpg":
                # Context for the neighbouring blue duplex. The red facade is wholly off frame.
                continue
            path = SOURCE / filename
            if path.name != filename or not path.is_file():
                raise ValueError(filename)
            c = camera(cameras[filename],offsets.get(filename,{}))
            photos.append(dict(c,path=str(path),key=f'{key}_{i}',source_sha256=hashlib.sha256(path.read_bytes()).hexdigest()))
        if not photos:
            raise ValueError('Missing photos for '+key)
        pts = b['pts_xz_local']
        i = spec.get('edge',b['front_edge_idx'])
        a,d = pts[i],pts[(i+1)%len(pts)]
        direction = [d[1]-a[1],a[0]-d[0]]
        data.append(dict(b=b,spec=spec,photos=photos,normal=spec.get('front_normal',direction)))
    return data

def render(batch, out=OUT):
    out.mkdir(parents=True, exist_ok=True)
    path = out/'camera_jobs.json'
    path.write_text(json.dumps(batch,indent=2),encoding='utf8')
    cmd = [str(GODOT),'--path',str(PROJECT),'--log-file',str(out/'camera.log'),'--resolution','320x200',
           '--disable-vsync','--script','res://tools/ch_source_capture.gd','--',str(path)]
    runtime = out/'runtime'
    runtime.mkdir(exist_ok=True)
    subprocess.run(cmd,check=True,timeout=max(90,30*len(batch)),
                   env=dict(os.environ,APPDATA=str(runtime),LOCALAPPDATA=str(runtime)))
    log = (out/'camera.log').read_text(encoding='utf8')
    if 'SCRIPT ERROR' in log or log.count('CAPTURED ') != len(batch):
        raise RuntimeError('Missing captures. See '+str(out/'camera.log'))

def package(batch):
    files = {}
    def embed(path):
        data = path.read_bytes()
        if not data.startswith(b'\xff\xd8') or b'\xff\xd9' not in data:
            raise ValueError('Invalid JPEG '+str(path))
        if path.name not in files:
            files[path.name] = 'data:image/jpeg;base64,'+base64.b64encode(data).decode()
        return path.name

    catalogue = []
    for job in batch:
        b = job['b']
        key = b['id']
        views = []
        for p in job['photos']:
            c = {k:v for k,v in p.items() if k not in ('path','source_sha256')}
            views.append(dict(c,ref=embed(Path(p['path'])),old=embed(OUT/(p['key']+'_old.jpg')),
                              new=embed(OUT/(p['key']+'_new.jpg'))))
        catalogue.append(dict(id=key,label='Pohlig Brothers Box Factory' if key=='CH-1511169131' else
                              job['spec'].get('address') or job['spec'].get('label') or b.get('label') or b.get('front_road_name') or key,
                              typology=job['spec'].get('benchmark','Industrial corner factory'),
                              notes=job['spec'].get('evidence',job['spec'].get('observed','')),
                              views=views,elevation=embed(OUT/(key+'_elevation.jpg')),
                              focused_old=embed(OUT/(key+'_focused_old.jpg')),
                              focused_new=embed(OUT/(key+'_focused_new.jpg')),
                              oblique=embed(OUT/(key+'_oblique.jpg'))))
    html = Path(__file__).with_suffix('.html').read_text(encoding='utf8')
    payload = json.dumps(dict(sites=catalogue,files=files),ensure_ascii=True).replace('<','\\u003c')
    (OUT/'index.tmp').write_text(html.replace('__PAYLOAD__',payload),encoding='utf8')
    (OUT/'index.tmp').replace(OUT/'index.html')
    print(len(batch),'buildings,',sum(len(j['photos']) for j in batch),'cameras,',len(files),'embedded JPEGs')
    print((OUT/'index.html').as_uri())

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--force',action='store_true',help='Recapture every camera')
    args = parser.parse_args()
    specs = {}
    for path in sorted((ROOT/'data/ch_reconstruction').glob('*.json')):
        extra = read(path)
        if specs.keys() & extra.keys():
            raise ValueError('Duplicate specifications in '+str(path))
        specs.update(extra)
    if not specs:
        raise ValueError('No reconstruction specifications')
    reviews = read(PROJECT/'assets/ch_photo/manifest.json').get('exterior_review', {})
    specs = {k:v for k,v in specs.items() if reviews.get(k)=='verified_exterior'}
    if not specs:
        raise ValueError('Bake reviewed exteriors before publishing comparisons')
    batch = jobs(specs)
    OUT.mkdir(exist_ok=True, parents=True)
    cache = OUT/'completed_cameras.json'
    completed = {} if args.force or not cache.exists() else read(cache)
    tools = PROJECT/'tools'
    modules = [Path(__file__), *sorted(tools.glob('ch_*.gd')), tools/'church_hill_building_generator_v3.gd',
               tools/'church_hill_component_kit_v2.gd']
    signature = hashlib.sha256(b''.join(p.read_bytes() for p in modules)).hexdigest()
    changed, hashes = [], {}
    for job in batch:
        key = job['b']['id']
        hashes[key] = hashlib.sha256((json.dumps(job,sort_keys=True)+signature).encode()).hexdigest()
        required = [OUT/(p['key']+ext+'.jpg') for p in job['photos'] for ext in ('','_old','_new')]
        required += [OUT/(key+'_'+kind+'.jpg') for kind in ('oblique','elevation','focused_old','focused_new')]
        if completed.get(key) != hashes[key] or not all(p.exists() for p in required):
            changed.append(job)
    for i in range(0,len(changed),12):
        group = changed[i:i+12]
        render(group)
        for job in group:
            key = job['b']['id']
            completed[key] = hashes[key]
        cache.write_text(json.dumps(completed,indent=2))
    (OUT/'all_cameras.json').write_text(json.dumps(batch,indent=2),encoding='utf8')
    package(batch)

if __name__ == '__main__':
    main()

