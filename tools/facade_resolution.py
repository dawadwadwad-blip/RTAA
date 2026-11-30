"""Re-sample original panorama pixels, never upscale the upstream 8 PPM PNG."""
import dataclasses
import math
import sys
import time
import numpy as np
from PIL import Image
from pyproj import Transformer
from facade_area import ROOT,OUT,read,write


def experiment(run_name='rva32-adapted', wall_key='w746447813_2'):
    sys.path.insert(0,str(ROOT/'outputs/facades/vendor/orthofacade'))
    from common import Paths,Params,Wall,Camera,PlaneFit
    import pose,rectify,plane
    paths=Paths(str(OUT/'lab'),run_name)
    record=read(paths.blocks_json(wall_key))
    wall=next(Wall.from_json(w) for w in read(paths.geometry('walls')) if w['key']==wall_key)
    fit_data=read(paths.align_plane(wall_key))
    fit=PlaneFit.from_json({k:v for k,v in fit_data.items() if k in {f.name for f in dataclasses.fields(PlaneFit)}})
    views=record['views']
    view=next((v for v in views if v['pano']==fit.pano_id),views[0])
    cam=Camera.from_json(read(OUT/'lab/out'/run_name/'align/cameras.json')[view['pano']])
    pano,source=pose.load_pano(paths,view['pano'],True)
    rect=(record['extent']['s_l'],record['extent']['s_r'],0,record['height_used_m'])
    output=OUT/'resolution'
    output.mkdir(parents=True,exist_ok=True)
    results=[]
    for ppm in [8,32,64,128]:
        start=time.perf_counter()
        rgb,valid=rectify.resample_rect(wall,fit,cam,pano,rect,None,ppm,view['z_base'],Params(tex_ppb=ppm))
        path=output/f'{wall_key}-{ppm}ppm.png'
        Image.fromarray(rgb).save(path)
        results.append({'ppm':ppm,'size_px':list(rgb.shape[1::-1]),'bytes':path.stat().st_size,'seconds':time.perf_counter()-start})
    estimated=pano.shape[1]/(2*math.pi)*math.cos(math.radians(view['incidence_deg']))/view['dist_m']
    report={'wall_key':wall_key,'source_id':view['pano'],'source_dimensions':list(pano.shape[1::-1]),
            'source_ppm_estimate_at_midpoint':estimated,'results':results,
            'note':'Diagnostic unmasked single-view samples directly from the original; not deployed. Above source PPM adds interpolation, not real detail.'}
    write(OUT/'resolution-report.json',report)
    return report


def source_views(run_name='rva32-adapted'):
    sys.path.insert(0,str(ROOT/'outputs/facades/vendor/orthofacade'))
    from common import Paths,Frame,Camera,Wall
    import pose
    paths=Paths(str(OUT/'lab'),run_name)
    frame=Frame.from_json(read(paths.geometry('frame')))
    project=Transformer.from_crs(4326,26918,always_xy=True)
    area=read(OUT/'area.json')
    manifest=read(ROOT/'godot/station_trial/assets/church_hill_facades/manifest.json')
    all_walls={w['key']:Wall.from_json(w) for w in read(paths.geometry('walls'))}
    cameras=read(OUT/'lab/out'/run_name/'align/cameras.json')
    views=[]
    source=OUT/'source-comparisons';source.mkdir(exist_ok=True)
    for photo in manifest['photographic_walls']:
        key=photo['quality']['upstream_wall']
        record=read(paths.blocks_json(key))
        chosen=record['views'][0]
        cam=Camera.from_json(cameras[chosen['pano']])
        wall=all_walls[key]
        center=wall.midpoint()
        target=np.array([center[0],center[1],chosen['z_base']+photo['photo_height_m']*.5])
        forward=target-cam.C;forward/=np.linalg.norm(forward)
        right=np.cross(forward,[0,0,1]);right/=np.linalg.norm(right)
        down=np.cross(forward,right)
        axes=np.vstack([right,down,forward])
        pano,_=pose.load_pano(paths,chosen['pano'],True)
        square=pose.render_pinhole(pano,cam.axes,axes,1280,67)
        Image.fromarray(square[280:1000]).save(source/(key+'.jpg'),quality=95)
        lon,lat=frame.to_lonlat(cam.C[:2]);east,north=project.transform(lon,lat)
        at=[east-area['origin_grid_m_en'][0],photo['photo_base_m']+cam.C[2]-chosen['z_base'],area['origin_grid_m_en'][1]-north]
        a,b=np.array(photo['wall']['a_xz']),np.array(photo['wall']['b_xz']);mid=(a+b)/2
        views.append({'name':key,'building_id':photo['building_id'],'source_id':chosen['pano'],
                      'position':at,'target':[float(mid[0]),photo['photo_base_m']+photo['photo_height_m']*.5,float(mid[1])],
                      'fov':67,'horizontal_fov':True,'registration_shift':chosen.get('reg'),
                      'note':'Approximate registered photo viewpoint, not a surveyed camera pose.'})
    write(OUT/'source_views.json',views)
    return views


if __name__=='__main__':
    print(experiment())
    source_views()
