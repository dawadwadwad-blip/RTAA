"""Small OpenFACADES experiment on the SAME locked sample and cached photographs.

Executes unmodified upstream isovist and perspective routines directly. Avoids
the package's eager import of its CUDA-only InternVL/ZenSVI stack. Model-backed
obstruction experiments are separately labelled; they are not InternVL results.
"""
import ast
import importlib.util
import math
import time
from pathlib import Path

import cv2
import geopandas as gpd
import numpy as np
from PIL import Image
from pyproj import Transformer
from shapely.geometry import Point, shape
from shapely.ops import transform

from facade_area import ROOT, OUT, read, write


def module(name, path):
    spec=importlib.util.spec_from_file_location(name,path)
    result=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


def evaluate():
    start=time.perf_counter()
    vendor=ROOT/'outputs/facades/vendor/OpenFACADES/src/openfacades'
    aov=module('rva_openfacades_aov',vendor/'streetview/aovcalculator.py')
    persp=module('rva_openfacades_persp',vendor/'detection/pano2pers.py')
    # Use the upstream blur calculation verbatim without triggering downloads
    # from filter.py's eager `zensvi.cv` import.
    file=vendor/'detection/filter.py'
    tree=ast.parse(file.read_text(encoding='utf-8'))
    function=next(node for node in tree.body if isinstance(node,ast.FunctionDef) and node.name=='calculate_blur_score')
    namespace={'cv2':cv2,'np':np}
    exec(compile(ast.Module(body=[function],type_ignores=[]),str(file),'exec'),namespace)
    area=read(OUT/'area.json')
    buildings=read(OUT/'buildings.json')
    context=read(OUT/'context_buildings.json')
    proj=Transformer.from_crs(4326,26918,always_xy=True)
    gdf=gpd.GeoDataFrame({'building_id':[f['id'] for f in context],
                         'geometry':[transform(proj.transform,shape(f['geometry'])) for f in context]},crs=26918)
    metadata=read(OUT/'lab/cache/panos.json')['panos']
    output=OUT/'openfacades'
    output.mkdir(parents=True,exist_ok=True)
    results=[]
    for building_id in area['sample_ids']:
        target=next(b for b in buildings if b['id']==building_id)
        candidates=[]
        center=gdf.loc[gdf.building_id==building_id].geometry.iloc[0].centroid
        for photo in metadata:
            lon,lat=(photo.get('computed_geometry') or photo['geometry'])['coordinates'][:2]
            x,y=proj.transform(lon,lat)
            at=Point(x,y)
            if at.distance(center)>100:
                continue
            row={'pid':photo['id'],'lat':lat,'lng':lon,'compass_angle':photo.get('computed_compass_angle') or photo.get('compass_angle') or 0,'geometry':at}
            for metric in aov.process_point(row,gdf,100,2,target_building_id=building_id):
                if metric['aov_geo']>=3:
                    metric['score']=metric['frontality']/(max(metric['distance'],4))
                    candidates.append(metric)
        candidates.sort(key=lambda r:r['score'],reverse=True)
        result={'building_id':building_id,'identified':bool(candidates),'candidate_count':len(candidates),
                'classification':'InternVL and GroundingDINO not run; geometry association and blur filter only',
                'geographic_identity_verified':False,'views':[]}
        for rank,metric in enumerate(candidates[:2]):
            photo=next(p for p in metadata if p['id']==metric['pid'])
            left,right=metric['left_angle_geo'],metric['right_angle_geo']
            heading=(left+((right-left)%360)/2)%360
            fov=min(120,max(20,metric['aov_geo']*1.2))
            raw=Image.open(OUT/'lab/cache/panos'/f"{photo['id']}.jpg").convert('RGB')
            crop=persp.get_perspective(np.asarray(raw),fov,heading-metric['compass_angle'],5,720,1024)
            name=building_id.replace('/','_')+f'_{rank}.jpg'
            path=output/name
            crop.save(path,quality=94)
            blur=float(namespace['calculate_blur_score'](str(path)))
            result['views'].append({**metric,'path':path.relative_to(ROOT).as_posix(),'blur_score':blur,'blur_pass':blur>=30,
                                   'crop_fov':fov,'crop_heading':heading,'raw_pose_roll_corrected':False,
                                   'source_image_url':'https://www.mapillary.com/app/?pKey='+photo['id'],
                                   'creator':photo.get('creator'),'license':'CC-BY-SA-4.0'})
        results.append(result)
        print('OpenFACADES',building_id,len(candidates),'geometric candidates',flush=True)
    report={'upstream':read(ROOT/'data/facade_pilot.json')['upstreams']['OpenFACADES'],
            'sample_ids':area['sample_ids'],'buildings':results,'identified':sum(r['identified'] for r in results),
            'seconds':time.perf_counter()-start,'download_bytes':0,
            'scope':'Unmodified isovist/perspective/blur components; no trained detector or VLM inference.',
            'limitations':['Geometric association is not object detection or independently verified building identity.',
                          'Heading-only perspective crops retain rig roll; do not apply them as orthographic wall textures.',
                          'Full upstream InternVL unconditionally uses CUDA and flash attention. This experiment uses the CPU.']}
    write(OUT/'openfacades-report.json',report)
    return report


def attributes(building_ids=None, output_directory=None):
    """CPU substitute for the separately untested CUDA attribute stack."""
    from facade_semantics import segment
    from facade_detection import detect,deduplicate
    from PIL import ImageDraw
    start=time.perf_counter()
    report=read(OUT/'openfacades-report.json')
    results=[]
    records = {b["building_id"]:b for b in report["buildings"]}
    selected = list(records) if building_ids is None else building_ids
    if output_directory is not None:
        output_directory.mkdir(parents=True,exist_ok=True)
    for building_id in selected:
        building = records.get(building_id,{"building_id":building_id,"views":[]})
        item={'building_id':building['building_id'],'status':'unknown','color':None,
              'provenance':'OpenFACADES crop + separate MIT pretrained CPU segmentation; not InternVL',
              'dimensions':'Use existing OSM/district defaults; no measured window/door counts'}
        if building['views']:
            view=building['views'][0]
            rgb=np.asarray(Image.open(ROOT/view['path']).convert('RGB'))
            labels,names=segment(rgb)
            architecture=[int(k) for k,v in names.items() if v in ('building','house')]
            useful=np.isin(labels,architecture)
            fraction=float(useful.mean())
            item['architectural_fraction']=fraction
            item['source']=view['source_image_url']
            detection=detect(rgb)
            unique=deduplicate(detection['detections'])
            item['detection']=detection
            item['unique_window_candidates']=sum('window' in r['label'] for r in unique)
            item['unique_door_candidates']=sum('door' in r['label'] for r in unique)
            item['candidate_counts_verified']=False
            canvas=Image.fromarray(rgb);draw=ImageDraw.Draw(canvas)
            for row in unique:
                draw.rectangle(row['box'],outline='magenta',width=2)
                draw.text(row['box'][:2],row['label'],fill='magenta')
            image_dir = output_directory if output_directory is not None else OUT/"openfacades"
            canvas.save(image_dir/(building_id.replace("/","_")+"_detections.jpg"),quality=93)
            if fraction>.20 and view['blur_pass']:
                color=np.median(rgb[useful],axis=0)/255
                item.update(status='inferred',color=color.tolist(),material_hint='red masonry' if color[0]>color[1]*1.15 else 'painted or neutral facade; material unknown')
        results.append(item)
    result={'seconds':time.perf_counter()-start,'buildings':results,'model':'openmmlab/upernet-convnext-tiny',
            'detector':read(ROOT/'data/facade_pilot.json')['detection_model'],
            'model_role':'GroundingDINO family through Transformers CPU adapter plus separate CPU segmentation; not OpenFACADES InternVL/ZenSVI results'}
    write((output_directory or OUT)/'openfacades-attributes.json',result)
    return result


if __name__=='__main__':
    print(evaluate()['identified'])
