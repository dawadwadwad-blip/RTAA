"""Bounded, resumable Mapillary acquisition shared by both facade experiments."""
import math
import os
import time
import zlib
from pathlib import Path

import numpy as np
import requests
from pyproj import Transformer
from shapely.geometry import Point, LineString, shape

from facade_area import ROOT, OUT, read, write, sha, replace

GRAPH = 'https://graph.mapillary.com'
FIELDS = 'id,computed_geometry,geometry,computed_compass_angle,compass_angle,computed_rotation,computed_altitude,altitude,atomic_scale,camera_type,is_pano,quality_score,width,height,captured_at,sequence,thumb_2048_url,thumb_original_url,sfm_cluster,creator'


class Client:
    def __init__(self, cache, max_bytes, demo=False):
        self.cache, self.maximum = Path(cache), max_bytes
        self.token = os.environ.get('MAPILLARY_TOKEN')
        if not self.token and demo:
            # Read the upstream *published demo* token without copying it into
            # project code, command lines or committed configuration.
            import prefetch
            self.token = prefetch.DEFAULT_TOKEN
        self.session = requests.Session()
        self.session.headers['User-Agent'] = 'RVA-Church-Hill-Facade-Pilot/1'
        self.downloaded = 0

    def metadata(self, path, params):
        if not self.token:
            raise RuntimeError('MAPILLARY_TOKEN is unavailable. See docs/Church_Hill_Facades.md. Verified cache reuse and offline stages remain usable.')
        for attempt in range(5):
            try:
                response = self.session.get(GRAPH+path, params=params, headers={'Authorization':'OAuth '+self.token},timeout=40)
                if response.status_code in (429,502,503,504):
                    time.sleep(min(30,float(response.headers.get('Retry-After',2**attempt))))
                    continue
                if response.status_code == 500:
                    return None
                if not response.ok:
                    raise RuntimeError('Mapillary metadata HTTP %d; token may need replacement.' % response.status_code)
                return response.json()
            except (requests.ConnectionError, requests.Timeout):
                if attempt == 4:
                    raise RuntimeError('Mapillary connection retries exhausted.') from None
                time.sleep(2**attempt)
        raise RuntimeError('Mapillary retry limit reached.')

    def search(self, box, depth=0):
        result = self.metadata('/images',{'fields':FIELDS,'bbox':','.join(map(str,box)),'is_pano':'true','limit':2000})
        if result is None or len(result.get('data',[])) >= 2000 or result.get('paging',{}).get('next'):
            if depth >= 6:
                raise RuntimeError('Coverage query remains incomplete after subdivision.')
            w,s,e,n = box
            mx,my=(w+e)/2,(s+n)/2
            rows=[]
            for child in [(w,s,mx,my),(mx,s,e,my),(w,my,mx,n),(mx,my,e,n)]:
                rows += self.search(child,depth+1)
            return rows
        return result.get('data',[])

    def used(self):
        return sum(p.stat().st_size for p in self.cache.rglob('*') if p.is_file())

    def download(self, record, field, destination, cluster=False):
        destination=Path(destination)
        ledger_path=destination.with_suffix(destination.suffix+'.sha256')
        if destination.is_file() and ledger_path.is_file() and sha(destination)==ledger_path.read_text().strip():
            return True
        destination.parent.mkdir(parents=True,exist_ok=True)
        part=destination.with_suffix(destination.suffix+'.part')
        for attempt in range(5):
            url=(record.get('sfm_cluster') or {}).get('url') if cluster else record.get(field)
            if not url:
                return False
            offset=part.stat().st_size if part.exists() else 0
            try:
                with self.session.get(url, headers={'Range':f'bytes={offset}-'} if offset else {}, stream=True, timeout=45) as response:
                    if response.status_code in (403,404):
                        fresh=self.metadata('/'+str(record['id']),{'fields':'thumb_original_url,thumb_2048_url,sfm_cluster'})
                        record.update(fresh or {})
                        continue
                    if response.status_code == 429 or response.status_code >= 500:
                        time.sleep(min(30,2**attempt))
                        continue
                    if response.status_code not in (200,206):
                        return False
                    if response.status_code == 200:
                        offset=0
                    with part.open('ab' if offset else 'wb') as file:
                        used=self.used()
                        for chunk in response.iter_content(1<<18):
                            if used+len(chunk)>self.maximum:
                                return False
                            file.write(chunk)
                            used+=len(chunk)
                            self.downloaded+=len(chunk)
                if cluster:
                    data=part.read_bytes()
                    try:
                        decoder=zlib.decompressobj()
                        decoded=decoder.decompress(data,256_000_000)
                        if not decoder.eof:
                            raise ValueError('Oversized or truncated SfM cloud')
                    except zlib.error:
                        decoded=data
                    if self.used()+len(decoded)>self.maximum:
                        return False
                    import json
                    json.loads(decoded)
                    destination.write_bytes(decoded)
                    part.unlink()
                else:
                    from PIL import Image
                    with Image.open(part) as image:
                        image.verify()
                    replace(part,destination)
                ledger_path.write_text(sha(destination)+'\n')
                return True
            except (requests.RequestException, OSError, ValueError):
                if attempt < 4:
                    time.sleep(2**attempt)
        return False


def acquire(max_gb=1.5, max_panos=80, sample_only=True, demo=False, reuse=True, distance_limit=85):
    import sys
    sys.path.insert(0,str(ROOT/'outputs/facades/vendor/orthofacade'))
    area=read(OUT/'area.json')
    buildings=read(OUT/'buildings.json')
    cache=OUT/'lab/cache'
    cache.mkdir(parents=True,exist_ok=True)
    client=Client(cache,int(max_gb*1_000_000_000),demo)
    metadata_path=cache/'coverage.json'
    start=time.perf_counter()
    if reuse and metadata_path.exists():
        metadata=read(metadata_path)
    else:
        rows=client.search(area['imagery_bbox_wsen'])
        metadata=list({r['id']:r for r in rows}.values())
        write(metadata_path,metadata)
    targets=[b for b in buildings if not sample_only or b['id'] in area['sample_ids']]
    context=[shape(b['footprint_xz']) for b in buildings]
    project=Transformer.from_crs(4326,26918,always_xy=True)
    origin=area['origin_grid_m_en']
    positions={}
    for row in metadata:
        geom=row.get('computed_geometry') or row.get('geometry')
        if geom:
            e,n=project.transform(*geom['coordinates'][:2])
            positions[row['id']]=np.array([e-origin[0],origin[1]-n])
    rank={}
    selected={}
    # Best views per physical wall, then deduplicate. This is much smaller
    # than blindly acquiring every panorama in the external buffer.
    for building in sorted(targets,key=lambda b:b['id'] not in area['sample_ids']):
        for wall in building['walls']:
            if wall['shared'] or wall['length_m']<3 or not wall['street_facing']:
                continue
            mid=(np.array(wall['a_xz'])+wall['b_xz'])/2
            candidates=[]
            for row in metadata:
                if row['id'] not in positions:
                    continue
                delta=positions[row['id']]-mid
                distance=float(np.linalg.norm(delta))
                if not 4<distance<distance_limit:
                    continue
                cosine=float(delta@wall['outward_xz']/distance)
                if cosine < .45:
                    continue
                ray=LineString([positions[row['id']],mid+np.array(wall['outward_xz'])*.3])
                if any(ray.crosses(p) for p in context):
                    continue
                score=cosine*math.sqrt(row.get('width') or 2048)/distance
                candidates.append((score,row))
            candidates.sort(key=lambda pair:pair[0],reverse=True)
            picks=[]
            for score,row in candidates:
                if not picks or all(np.linalg.norm(positions[row['id']]-positions[p['id']])>2 for p in picks):
                    picks.append(row)
                    selected[row['id']]=row
                    rank[row['id']]=max(rank.get(row['id'],0),score)
                if len(picks)==3:
                    break
    ordered=sorted(selected.values(),key=lambda r:rank[r['id']],reverse=True)[:max_panos]
    successful=[]
    for i,row in enumerate(ordered):
        if client.download(row,'thumb_original_url',cache/'panos'/f"{row['id']}.jpg"):
            successful.append(row)
        print(f"Photographs {i+1}/{len(ordered)}; cached {client.used()/1e6:.1f} MB",flush=True)
    previous=cache/'panos.json'
    if previous.exists():
        current={r['id'] for r in successful}
        for row in read(previous)['panos']:
            image=cache/'panos'/f"{row['id']}.jpg"
            if row['id'] not in current and image.exists():
                successful.append(row)
    clusters={}
    for row in successful:
        cluster=row.get('sfm_cluster') or {}
        if cluster.get('id') and cluster['id'] not in clusters:
            clusters[cluster['id']]=client.download(row,'',cache/'sfm'/f"{cluster['id']}.json",cluster=True)
    w,s,e,n=area['imagery_bbox_wsen']
    # Upstream accepts a superset bbox. Final targets always use the locked IDs.
    write(cache/'panos.json',{'bbox':[s,w,n,e],'panos':successful,'fetched_at':time.time()})
    report={'panoramas_in_buffer':len(metadata),'ranked_selected':len(ordered),'cached_panoramas':len(successful),
            'sfm_clusters':sum(clusters.values()),'raw_cache_bytes':client.used(),
            'new_download_bytes':client.downloaded,'maximum_bytes':client.maximum,
            'seconds':time.perf_counter()-start,'sample_only':sample_only,
            'sample_ids':area['sample_ids'],'token_source':'environment' if os.environ.get('MAPILLARY_TOKEN') else 'upstream published demo' if client.token else 'none; verified cache reuse',
            'api_pages_complete':True}
    write(OUT/'acquisition-report.json',report)
    print(report)
    return report
