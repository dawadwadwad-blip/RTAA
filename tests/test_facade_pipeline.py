"""Meaningful invariants for optional facade assets and bounded resumable IO."""
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

import numpy as np
from PIL import Image
from pyproj import Transformer

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from facade_area import read,sha
from facade_quality import rectangles
from facade_acquire import Client


class Response:
    def __init__(self,data,status=200):self.data,self.status_code=data,status
    def __enter__(self):return self
    def __exit__(self,*args):pass
    def iter_content(self,size):
        for offset in range(0,len(self.data),100):yield self.data[offset:offset+100]


class FacadeTests(unittest.TestCase):
    def test_coordinate_axes_and_round_trip(self):
        forward=Transformer.from_crs(4326,26918,always_xy=True)
        inverse=Transformer.from_crs(26918,4326,always_xy=True)
        lon,lat=-77.421,37.533
        e,n=forward.transform(lon,lat)
        self.assertLess(np.linalg.norm(np.array(inverse.transform(e,n))-[lon,lat]),1e-8)
        origin=read(ROOT/'outputs/rva_gis/rva_gis_manifest.json')['origin_grid_m_en']
        x,z=e-origin[0],origin[1]-n
        e2,n2=forward.transform(lon+.0001,lat+.0001)
        self.assertGreater(e2-origin[0],x)
        self.assertLess(origin[1]-n2,z)

    def test_rectangle_gate_never_invents_pixels(self):
        valid=np.zeros((160,240),dtype=bool)
        valid[10:150,20:220]=True
        valid[70:100,90:140]=False
        selected=rectangles(valid,16,minimum_area=1)
        self.assertFalse(np.any(selected&~valid))
        self.assertGreater(selected.mean(),.2)
        self.assertFalse(rectangles(np.zeros_like(valid),16).any())

    def test_budget_resume_and_dedup(self):
        buffer=io.BytesIO();Image.new('RGB',(64,32),'#963a31').save(buffer,format='JPEG')
        payload=buffer.getvalue()
        with tempfile.TemporaryDirectory(dir=ROOT/'outputs/facades') as directory,patch.dict('os.environ',{'MAPILLARY_TOKEN':'unit-test-only'}):
            folder=Path(directory)
            client=Client(folder,350)
            def response(url,headers,**kwargs):
                offset=int(headers.get('Range','bytes=0-').split('=')[1].split('-')[0])
                return Response(payload[offset:],206 if offset else 200)
            with patch.object(client.session,'get',side_effect=response) as request:
                record={'id':'123','thumb_original_url':'https://example.invalid/photo'}
                target=folder/'123.jpg'
                self.assertFalse(client.download(record,'thumb_original_url',target))
                self.assertLessEqual(client.used(),350)
                self.assertTrue(target.with_suffix('.jpg.part').exists())
                client.maximum=5000
                self.assertTrue(client.download(record,'thumb_original_url',target))
                self.assertEqual(target.read_bytes(),payload)
                calls=request.call_count
                self.assertTrue(client.download(record,'thumb_original_url',target))
                self.assertEqual(request.call_count,calls)

    def test_geographic_assets_are_unchanged(self):
        area=read(ROOT/'outputs/facades/church_hill/area.json')
        for name,expected in area['source_assets_unchanged'].items():
            self.assertEqual(sha(ROOT/name),expected,name)

    def test_shared_sample_and_provenance(self):
        area=read(ROOT/'outputs/facades/church_hill/area.json')
        open_report=read(ROOT/'outputs/facades/church_hill/openfacades-report.json')
        self.assertEqual(open_report['sample_ids'],area['sample_ids'])
        self.assertEqual(len(area['sample_ids']),16)
        buildings={b['id'] for b in read(ROOT/'outputs/facades/church_hill/buildings.json')}
        self.assertTrue(set(area['sample_ids'])<=buildings)

    def test_no_neighbor_or_shared_wall_assignments(self):
        path=ROOT/'godot/station_trial/assets/church_hill_facades/manifest.json'
        data=read(path)
        buildings={b['id']:b for b in data['buildings']}
        for photo in data['photographic_walls']:
            self.assertIn(photo['building_id'],buildings)
            self.assertTrue(photo['wall_id'].startswith(photo['building_id']+'/'))
            self.assertFalse(photo['wall']['shared'])
            self.assertLessEqual(photo['quality']['matching_error_m'],.12)
            self.assertTrue(photo['sources'])
            self.assertTrue(all(s['license']=='CC-BY-SA-4.0' and s['creator'] for s in photo['sources']))
            self.assertTrue(0<=photo['s_clip'][0]<photo['s_clip'][1]<=1)

    def test_detector_nms_preserves_distinct_openings(self):
        from facade_detection import deduplicate
        rows=[{'label':'window','score':.8,'box':[0,0,10,20]},
              {'label':'window','score':.7,'box':[1,1,11,21]},
              {'label':'window','score':.6,'box':[30,0,40,20]},
              {'label':'door','score':.9,'box':[0,0,10,20]}]
        kept=deduplicate(rows)
        self.assertEqual(len(kept),3)
        self.assertEqual(sum(r['label']=='window' for r in kept),2)

    def test_photo_uv_height_uses_raster_metres(self):
        assets=ROOT/'godot/station_trial/assets/church_hill_facades'
        for photo in read(assets/'manifest.json')['photographic_walls']:
            image=Image.open(assets/photo['texture'])
            self.assertAlmostEqual(photo['photo_height_m'],image.height/photo['quality']['output_ppm'])
            self.assertEqual(photo['photo_height_m'],photo['quality']['raster_physical_height_m'])

    def test_inference_is_distinguished_from_photo(self):
        data=read(ROOT/'godot/station_trial/assets/church_hill_facades/manifest.json')
        self.assertTrue(data['templates_are_inferred'])
        self.assertTrue(data['no_collision_changes'])
        for photo in data['photographic_walls']:
            self.assertTrue(photo['verified_pixels_only'])
            for feature in photo['features']:
                self.assertIn('inferred',feature['provenance'])


if __name__=='__main__':unittest.main()
