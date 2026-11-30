"""Constrained ORB/RANSAC alternative to ambiguous periodic phase correlation.

Reuses Orthofacade's exposure matching, weighted median and small-hole policy.
Failure keeps its original best-view fallback; never force a bad registration.
"""
import json
import shutil
import sys
import time
from pathlib import Path
import cv2
import numpy as np
from PIL import Image
from facade_area import ROOT,OUT,read,write,sha


def orb_alignment(textures,valids,ppm,reference):
    detector=cv2.ORB_create(nfeatures=2500,scaleFactor=1.15,nlevels=8,edgeThreshold=8,patchSize=21,fastThreshold=7)
    features=[detector.detectAndCompute(cv2.cvtColor(t,cv2.COLOR_RGB2GRAY),(v*255).astype(np.uint8)) for t,v in zip(textures,valids)]
    ref_keys,ref_desc=features[reference]
    if ref_desc is None:return None
    aligned=[];masks=[];shifts=[];errors=[];evidence=[]
    for index,(texture,valid) in enumerate(zip(textures,valids)):
        if index==reference:
            aligned.append(texture);masks.append(valid);shifts.append([0,0]);continue
        keys,desc=features[index]
        if desc is None:return None
        pairs=cv2.BFMatcher(cv2.NORM_HAMMING).knnMatch(desc,ref_desc,k=2)
        matches=[pair[0] for pair in pairs if len(pair)==2 and pair[0].distance<.72*pair[1].distance]
        if len(matches)<16:return None
        source=np.array([keys[m.queryIdx].pt for m in matches],dtype=np.float32)
        target=np.array([ref_keys[m.trainIdx].pt for m in matches],dtype=np.float32)
        affine,inliers=cv2.estimateAffinePartial2D(source,target,method=cv2.RANSAC,ransacReprojThreshold=1.5,maxIters=3000,confidence=.995)
        if affine is None:return None
        use=inliers[:,0]>0
        if use.sum()<14 or use.mean()<.5:return None
        scale=float(np.linalg.norm(affine[0,:2]));angle=abs(np.degrees(np.arctan2(affine[1,0],affine[0,0])))
        if not .97<scale<1.03 or angle>3 or np.linalg.norm(affine[:,2])/ppm>2.5:return None
        coverage=np.ptp(target[use],axis=0)
        if np.prod(coverage)<texture.shape[0]*texture.shape[1]*.20:return None
        transformed=source@affine[:,:2].T+affine[:,2]
        residual=float(np.median(np.linalg.norm(transformed[use]-target[use],axis=1)))/ppm
        aligned.append(cv2.warpAffine(texture,affine,(texture.shape[1],texture.shape[0]),flags=cv2.INTER_LINEAR))
        masks.append(cv2.warpAffine(valid.astype(np.uint8),affine,(texture.shape[1],texture.shape[0]),flags=cv2.INTER_NEAREST)>0)
        shifts.append((affine[:,2]/ppm).tolist());errors.append(residual)
        evidence.append({'inliers':int(use.sum()),'inlier_fraction':float(use.mean()),'residual_m':residual,'scale':scale,'angle_deg':angle})
    return aligned,masks,shifts,max(errors,default=0),evidence


def apply(ppm=32):
    start=time.perf_counter()
    sys.path.insert(0,str(ROOT/'outputs/facades/vendor/orthofacade'))
    import fuse
    source=OUT/'lab/out'/f'rva{ppm}-adapted'
    destination=OUT/'lab/out'/f'rva{ppm}-orb'
    for name in ['geometry','align','texture/blocks','texture/tex']:
        shutil.copytree(source/name,destination/name,dirs_exist_ok=True)
    original=fuse.align_views
    evidence={}
    def align(textures,valids,ppb,max_shift_m=1.5,ref_index=0):
        baseline=original(textures,valids,ppb,max_shift_m,ref_index)
        if baseline[3]<=.45:return baseline
        result=orb_alignment(textures,valids,ppb,ref_index)
        if result is None:return baseline
        evidence['pairs']=result[4]
        return result[:4]
    fuse.align_views=align
    results=[]
    for file in (destination/'texture/blocks').glob('*.json'):
        record=read(file)
        if record.get('fuse_mode')!='best_view' or not record.get('tex'):
            continue
        views=[]
        for view in record['views']:
            image=source/'texture/tex'/(record['key']+'__'+view['pano']+'.png')
            if image.exists():
                rgba=np.array(Image.open(image).convert('RGBA'))
                views.append((view['pano'],rgba[:,:,:3],rgba[:,:,3]>127,view['score']))
        if len(views)<2:continue
        evidence.clear()
        result=fuse.fuse_views_detailed(views,ppm,agreement_max_m=.45)
        improved=result.mode=='fused' and bool(evidence)
        results.append({'wall':record['key'],'before_m':record['agreement_m'],'after_m':result.agreement_m,'accepted_orb':improved,'evidence':dict(evidence)})
        if not improved:continue
        rgba=np.dstack([result.rgb,result.valid.astype(np.uint8)*255])
        Image.fromarray(rgba).save(destination/'texture/tex'/record['tex'])
        record.update(fuse_mode='fused',agreement_m=result.agreement_m,selected_reference_pano=views[result.best_index][0],
                      rva_alignment={'method':'ORB/RANSAC constrained near-identity affine','evidence':dict(evidence)},
                      flags=[f for f in record.get('flags',[]) if f!='VIEWS_DISAGREE'])
        write(file,record)
    report={'run':destination.name,'parent_run':source.name,'seconds':time.perf_counter()-start,'walls':results,
            'source_sha256':sha(Path(__file__)),'accepted':sum(r['accepted_orb'] for r in results)}
    write(OUT/'fusion-report.json',report)
    return report


if __name__=='__main__':
    print(apply())
