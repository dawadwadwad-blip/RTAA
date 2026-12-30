"""Independent geometry/pixel gates and physical UVs for existing Godot walls."""
import math
import dataclasses
import shutil
import sys
import time
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from pyproj import Transformer

from facade_area import ROOT, OUT, read, write, sha
from facade_semantics import mask


def rectangles(valid, ppm, minimum_area=4.0):
    """Keep large all-valid rectangles, avoiding tree-shaped cutout collages."""
    step=max(1,round(ppm*.25))
    rows,cols=valid.shape[0]//step,valid.shape[1]//step
    grid=valid[:rows*step,:cols*step].reshape(rows,step,cols,step).mean((1,3))>=.995
    kept=np.zeros_like(valid)
    for _ in range(3):
        heights=np.zeros(cols,dtype=int);best=(0,0,0,0,0)
        for y in range(rows):
            heights=np.where(grid[y],heights+1,0)
            stack=[]
            for x in range(cols+1):
                current=heights[x] if x<cols else 0
                start=x
                while stack and stack[-1][1]>current:
                    left,h=stack.pop();start=left
                    width=x-left;area=width*h
                    if width*step/ppm>=1.5 and h*step/ppm>=1 and area>best[0]:
                        best=(area,left,y-h+1,x,y+1)
                if not stack or stack[-1][1]<current:stack.append((start,current))
        area,x0,y0,x1,y1=best
        if area*(step/ppm)**2<minimum_area:break
        kept[y0*step:y1*step,x0*step:x1*step]=True
        grid[y0:y1,x0:x1]=False
    return kept


def prepare(run_name='rva32-masked', allow_partial=True, quality_overrides=None):
    start=time.perf_counter()
    area=read(OUT/'area.json')
    config=read(ROOT/'data/facade_pilot.json')
    quality=config['quality']
    for key,value in (quality_overrides or {}).items():
        if key not in quality or not isinstance(value,(int,float)) or value<=0:
            raise ValueError('Unknown or invalid quality threshold: '+key)
        quality[key]=value
    if quality['max_missing_fraction']>=1:raise ValueError('Missing fraction must be below one.')
    reviews=read(ROOT/'data/facade_visual_reviews.json')['reviews']
    buildings=read(OUT/'buildings.json')
    identities=read(OUT/'lab/cache/osm-identities.json') if (OUT/'lab/cache/osm-identities.json').exists() else {}
    metadata={r['id']:r for r in read(OUT/'lab/cache/panos.json')['panos']}
    run=OUT/'lab/out'/run_name
    records=[]
    for path in (run/'texture/blocks').glob('*.json'):
        records.append(read(path))
    project=Transformer.from_crs(4326,26918,always_xy=True)
    inverse=Transformer.from_crs(26918,4326,always_xy=True)
    sys.path.insert(0,str(ROOT/'outputs/facades/vendor/orthofacade'))
    from common import Frame, Wall, PlaneFit
    import plane
    frame=Frame.from_json(read(run/'geometry/frame.json'))
    original_walls={w['key']:Wall.from_json(w) for w in read(run/'geometry/walls.json')}
    assets=ROOT/'godot/station_trial/assets/church_hill_facades'
    assets.mkdir(parents=True,exist_ok=True)
    source_origin=np.array(area['origin_grid_m_en'])
    manifests=[]
    audit=[]
    for record in records:
        if not record.get('tex'):
            continue
        building_id=('osm/relation/' if record['building_key'].startswith('r') else 'osm/way/')+str(record['osm_id'])
        building_id=identities.get(record['building_key'],building_id)
        building=next((b for b in buildings if b['id']==building_id),None)
        if building is None:
            continue
        # Upstream rasterization rounds the physical rect to metre blocks.
        # Its estimated height field can differ by almost half a metre.
        photo_height=float(record['rows'])
        flags=[]
        source_a=np.array(project.transform(*record['a_lonlat']))
        source_b=np.array(project.transform(*record['b_lonlat']))
        source_a=np.array([source_a[0]-source_origin[0],source_origin[1]-source_a[1]])
        source_b=np.array([source_b[0]-source_origin[0],source_origin[1]-source_b[1]])
        direction=(source_b-source_a)/np.linalg.norm(source_b-source_a)
        matches=[]
        for wall in building['walls']:
            if wall['shared'] or wall['ring']!=0:
                continue
            a,b=np.array(wall['a_xz']),np.array(wall['b_xz'])
            t=(b-a)/wall['length_m']
            normal_error=max(abs(direction[0]*(v-source_a)[1]-direction[1]*(v-source_a)[0]) for v in (a,b))
            spans=[float((v-source_a)@direction) for v in (a,b)]
            if normal_error<.12 and abs(float(t@direction))>.995 and min(spans)>-.2 and max(spans)<np.linalg.norm(source_b-source_a)+.2:
                matches.append((float(normal_error),wall))
        if not matches:
            flags.append('NO_EXACT_SOURCE_WALL_MATCH')
        plane_info=record.get('plane',{})
        if abs(plane_info.get('offset_vs_osm_m',1e9))>quality['max_plane_offset_m']:
            flags.append('PLANE_OFFSET')
        if abs(plane_info.get('angle_vs_osm_deg',180))>quality['max_plane_angle_deg']:
            flags.append('PLANE_ANGLE')
        if plane_info.get('rms_m') is not None and plane_info['rms_m']>.3:
            flags.append('PLANE_RMS')
        if record.get('fuse_mode')=='fused' and record.get('agreement_m',0)>quality['max_multiview_disagreement_m']:
            flags.append('FUSION_DISAGREEMENT')
        review=reviews.get(record['key'],{})
        if record.get('fuse_mode')=='best_view' and not review.get('allow_single_view'):
            # No bad views were blended, but disagreement is unresolved evidence.
            flags.append('UNRESOLVED_MULTIVIEW_DISAGREEMENT')
        height_difference=abs(photo_height-building['height_m'])
        if height_difference>min(2.5,building['height_m']*.2) and not review.get('allow_metric_height_clip'):
            flags.append('HEIGHT_CONFLICT')
        source=run/'texture/tex'/record['tex']
        if review.get('source_texture_sha256') and sha(source)!=review['source_texture_sha256']:
            flags.append('VISUAL_REVIEW_SOURCE_CHANGED')
        rgba=np.array(Image.open(source).convert('RGBA'))
        excluded,classes,names=mask(rgba[:,:,:3])
        object_result=None
        if not flags:
            from facade_detection import obstruction_mask,deduplicate
            foreground,object_result=obstruction_mask(rgba[:,:,:3])
            excluded |= foreground
        valid=(rgba[:,:,3]>127)&~excluded
        ppm=rgba.shape[1]/max(record['extent']['s_r']-record['extent']['s_l'],.1)
        # Cars/people are the weakest upstream mask. Exclude the near-ground
        # band on manually reviewed single-view results rather than baking it.
        if review:
            heights=photo_height*(1-(np.arange(valid.shape[0])+.5)/valid.shape[0])
            valid[heights<2.2]=False
        if valid.mean()<.95:
            valid &= rectangles(valid,ppm)
        # Keep tiny holes transparent too. The procedural substrate supplies them.
        missing=float(1-valid.mean())
        views=record.get('views',[])
        effective=[]
        for view in views:
            meta=metadata.get(view['pano'],{})
            effective.append((meta.get('width') or 2048)/(2*math.pi)*max(.1,math.cos(math.radians(view.get('incidence_deg',70))))/max(view.get('dist_m',50),1))
        effective_ppm=min(effective,default=0)
        if effective_ppm<quality['min_effective_ppm']:
            flags.append('SOURCE_RESOLUTION')
        full=missing<=quality['max_missing_fraction'] and height_difference<=quality['max_height_difference_m']
        partial=allow_partial and missing<=.75 and valid.mean()>=.25
        if not full and not partial:
            flags.append('OBSTRUCTION_OR_MISSING_DATA')
        status='fallback' if flags else ('photographic' if full else 'partial_photographic')
        row={'upstream_wall':record['key'],'building_id':building_id,'status':status,'reasons':flags,
             'matching_error_m':min((m[0] for m in matches),default=None),'mask_missing_fraction':missing,
             'effective_source_ppm_estimate':effective_ppm,'output_ppm':rgba.shape[1]/max(record['extent']['s_r']-record['extent']['s_l'],.1),
             'height_difference_m':height_difference,'upstream_height_estimate_m':record['height_used_m'],'raster_physical_height_m':photo_height,'plane':plane_info,'upstream_tier':record.get('tier'),
             'agreement_m':record.get('agreement_m'),'source_ids':[v['pano'] for v in views],
             'visual_review':review or None,
             'feature_extraction':'CPU semantic mask and GroundingDINO candidates; approximate, not architectural survey',
             'object_detection':object_result}
        audit.append(row)
        # Evidence is kept for rejected walls too; never copy them into game assets.
        debug=OUT/'quality'/run_name
        debug.mkdir(parents=True,exist_ok=True)
        preview=rgba[:,:,:3].copy();preview[~valid]=(220,0,160)
        Image.fromarray(preview).save(debug/(record['key']+'.png'))
        if flags:
            continue
        rgba[:,:,3]=valid.astype(np.uint8)*255
        rgba[~valid,:3]=0
        texture_name=record['key']+'.png'
        Image.fromarray(rgba).save(assets/texture_name)
        features=[]
        if object_result and review.get('allow_hybrid_visual_height'):
            for detection in deduplicate(object_result['detections']):
                if 'window' not in detection['label'] or detection['score']<.25:continue
                x0,y0,x1,y1=detection['box']
                x,y=max(0,int(x0)),max(0,int(y0))
                right,bottom=min(rgba.shape[1],int(np.ceil(x1))),min(rgba.shape[0],int(np.ceil(y1)))
                wm=(right-x)/rgba.shape[1]*(record['extent']['s_r']-record['extent']['s_l'])
                hm=(bottom-y)/rgba.shape[0]*photo_height
                if .35<wm<1.9 and .8<hm<3 and valid[y:bottom,x:right].mean()>.95:
                    features.append({'type':'window_candidate','uv_box':[x/rgba.shape[1],y/rgba.shape[0],right/rgba.shape[1],bottom/rgba.shape[0]],
                                     'width_m_estimate':wm,'height_m_estimate':hm,'provenance':'inferred pretrained GroundingDINO candidate on reviewed photo; approximate, not surveyed',
                                     'score':detection['score'],'projection_depth_m_template':.08})
        if not features and review.get('allow_hybrid_visual_height'):
            rgb=rgba[:,:,:3].astype(np.int16)
            trim=((rgb.max(2)-rgb.min(2)<65)&(rgb.min(2)>145)&valid).astype(np.uint8)*255
            trim=cv2.morphologyEx(trim,cv2.MORPH_CLOSE,np.ones((3,3),np.uint8))
            for contour in cv2.findContours(trim,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE)[0]:
                x,y,w,h=cv2.boundingRect(contour)
                wm=w/rgba.shape[1]*(record['extent']['s_r']-record['extent']['s_l'])
                hm=h/rgba.shape[0]*photo_height
                if .35<wm<1.9 and .8<hm<3 and 1.1<hm/wm<3.8 and valid[y:y+h,x:x+w].mean()>.98:
                    features.append({'type':'window_trim_candidate','uv_box':[x/rgba.shape[1],y/rgba.shape[0],(x+w)/rgba.shape[1],(y+h)/rgba.shape[0]],
                                     'width_m_estimate':wm,'height_m_estimate':hm,'provenance':'inferred bright-trim component on reviewed photograph; not surveyed',
                                     'projection_depth_m_template':.08})
        wall_class=[int(k) for k,v in names.items() if v in ('wall','building','house')]
        wall_pixels=valid&np.isin(classes,wall_class)
        color=np.median(rgba[:,:,:3][wall_pixels],axis=0)/255 if wall_pixels.any() else np.array([.45,.22,.16])
        # A repeated material swatch fills gaps without inventing architecture.
        # Exclude detected openings/foreground and high-contrast trim first.
        material_pixels=valid.copy()
        if object_result:
            for detection in object_result['detections']:
                if not any(word in detection['label'] for word in ['window','door','porch','person','tree','lamp','pole','car','truck']):continue
                x0,y0,x1,y1=detection['box']
                material_pixels[max(0,int(y0)-3):min(rgba.shape[0],int(y1)+4),max(0,int(x0)-3):min(rgba.shape[1],int(x1)+4)]=False
        patch_size=max(8,round(ppm*.5));best=None
        target_color=np.median(rgba[:,:,:3][material_pixels],axis=0) if material_pixels.any() else color*255
        for y in range(0,rgba.shape[0]-patch_size,4):
            for x in range(0,rgba.shape[1]-patch_size,4):
                if not material_pixels[y:y+patch_size,x:x+patch_size].all():continue
                patch=rgba[y:y+patch_size,x:x+patch_size,:3]
                score=float(np.linalg.norm(np.median(patch,axis=(0,1))-target_color)+np.std(patch,axis=(0,1)).mean()*.25)
                if best is None or score<best[0]:best=(score,x,y,patch.copy())
        fill_name=''
        if best:
            patch=best[3]
            tile=np.concatenate([np.concatenate([patch,patch[:,::-1]],axis=1),np.concatenate([patch[::-1],patch[::-1,::-1]],axis=1)],axis=0)
            fill_name=record['key']+'_fill.png'
            Image.fromarray(tile).save(assets/fill_name)
        fit_path=run/'align/planes'/(record['key']+'.json')
        fit_data=read(fit_path)
        fit=PlaneFit.from_json({k:v for k,v in fit_data.items() if k in {f.name for f in dataclasses.fields(PlaneFit)}})
        fw=plane.fitted_wall(original_walls[record['key']],fit)
        s_l,s_r=record['extent']['s_l'],record['extent']['s_r']
        for error,wall in matches:
            a,b=np.array(wall['a_xz']),np.array(wall['b_xz'])
            points=[]
            for p in (a,b):
                ll=inverse.transform(source_origin[0]+p[0],source_origin[1]-p[1])
                en=frame.to_enu(*ll)
                points.append(float((en-fw.a)@fw.tangent()))
            us=[(s-s_l)/(s_r-s_l) for s in points]
            if abs(us[1]-us[0])<.001:
                continue
            # Clip instead of stretching or repeating a trimmed photograph.
            low=max(0,min((0-us[0])/(us[1]-us[0]),(1-us[0])/(us[1]-us[0])))
            high=min(1,max((0-us[0])/(us[1]-us[0]),(1-us[0])/(us[1]-us[0])))
            if high-low<.05:
                continue
            base=float(np.mean(wall['base_m']))
            manifests.append({'building_id':building_id,'wall_id':wall['id'],'wall':wall,'texture':texture_name,
                              'u_at_a':us[0],'u_at_b':us[1],'s_clip':[low,high],
                              'photo_base_m':base,'photo_height_m':photo_height,
                              'hybrid_height_m':photo_height if review.get('allow_hybrid_visual_height') else None,
                              'color':color.tolist(),'source_texture_sha256':sha(source),'quality':row,'verified_pixels_only':True,'features':features,
                              'inferred_fill_texture':fill_name,'fill_tile_size_m':patch_size*2/ppm,
                              'fill_provenance':'Repeated architectural material swatch, mirrored at tile seams; inferred fill, no new photographic coverage or openings',
                              'sources':[{'id':v['pano'],'creator':metadata.get(v['pano'],{}).get('creator'),
                                          'url':'https://www.mapillary.com/app/?pKey='+v['pano'],'license':'CC-BY-SA-4.0'} for v in views]})
    manifest={'schema':'rva-facade-assets/1','area':'church_hill','upstream_run':run_name,
              'source_area_sha256':sha(OUT/'area.json'),'photographic_walls':manifests,'buildings':buildings,
              'source_assets_unchanged':area['source_assets_unchanged'],
              'baseline_authored_ids':['osm/way/746447785'],'no_collision_changes':True,
              'templates_are_inferred':True,'quality_thresholds':quality,'model':read(ROOT/'outputs/facades/models/upernet-convnext-tiny/provenance.json')}
    from facade_side_profile import fit as fit_side_profile
    building_index={b['id']:b for b in buildings}
    for photo in manifests:
        if (photo['quality'].get('visual_review') or {}).get('model_family')=='three_bay_portico':
            profile=fit_side_profile(photo,building_index[photo['building_id']],run)
            if profile:photo['side_profile']=profile
    attribute_path=OUT/'openfacades-attributes.json' 
    manifest['openfacades_attributes']=read(attribute_path)['buildings'] if attribute_path.exists() else []
    write(assets/'manifest.json',manifest)
    summary={'records_with_textures':len(audit),'usable_photo_walls':len(manifests),
             'full_photo_records':sum(r['status']=='photographic' for r in audit),
             'partial_photo_records':sum(r['status']=='partial_photographic' for r in audit),
             'buildings_with_photo':len({m['building_id'] for m in manifests}),
             'target_buildings':len(buildings),'sample_buildings':len(area['sample_ids']),
             'street_facing_walls':sum(w['street_facing'] and not w['shared'] and w['length_m']>=3 for b in buildings for w in b['walls']),
             'seconds':time.perf_counter()-start,'walls':audit,
             'warnings':['Full building identity accuracy requires visual review; automated ID/edge checks are not ground truth.',
                         'Partial photos keep their metric scale. Missing pixels show the procedural substrate.',
                         'Source PPM is an angular sampling estimate; resampling cannot create new detail.']}
    write(OUT/'quality-report.json',summary)
    return summary


if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser();parser.add_argument('--run',default='rva32-masked')
    args=parser.parse_args()
    result=prepare(args.run)
    print({k:v for k,v in result.items() if k!='walls'})
