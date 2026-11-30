"""Orthofacade entry with the documented loose-crop mask extension enabled.

The source checkout stays untouched. Spawn workers execute the same patch. The
wrapper is part of processing provenance and must enter the stage fingerprint.
"""
import functools
import dataclasses
import os
import sys
import time
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
original_replace=os.replace
def replace_with_retry(source,destination):
    for attempt in range(8):
        try:
            return original_replace(source,destination)
        except PermissionError:
            if attempt==7 or not Path(destination).resolve().is_relative_to(ROOT/'outputs/facades'):
                raise
            time.sleep(min(2,.1*2**attempt))
os.replace=replace_with_retry
sys.path.insert(0,str(ROOT/'outputs/facades/vendor/orthofacade'))
import rectify
import visibility
import register
from common import OCC_SEG
from common import RegResult, read_json
from facade_semantics import mask

original=rectify.loose_crop
# The upstream fixed 512 px preview upsamples narrow Richmond facades. An
# absolute Laplacian threshold of 40 rejects sharp original photos of plain
# painted walls. Test 8 here, then independently gate source PPM and masks.
visibility.BLUR_MIN=8.0

# masked_process copies completed registration from an identical geometry /
# registration-parameter run. Reuse those expensive CPU fits while re-running
# image gates and wall selection with the adapted preview threshold.
if os.environ.get('RVA_REUSE_REGISTRATION'):
    lab=Path(sys.argv[sys.argv.index('--lab-dir')+1])
    run_name=sys.argv[sys.argv.index('--run')+1]
    reg_dir=lab/'out'/run_name/'align/reg'
    reg_fields={field.name for field in dataclasses.fields(RegResult)}
    cached={path.stem:RegResult.from_json({k:v for k,v in read_json(str(path)).items() if k in reg_fields}) for path in reg_dir.glob('*.json')}
    original_registration=register.register_pano
    def reused_registration(cam,cluster,dt,params):
        return cached[cam.pano_id] if cam.pano_id in cached else original_registration(cam,cluster,dt,params)
    register.register_pano=reused_registration
    register.register_cluster_global=lambda *args,**kwargs: None
    register._with_global=lambda reg,*args,**kwargs: reg


@functools.wraps(original)
def masked_crop(*args,**kwargs):
    crop=original(*args,**kwargs)
    invalid,_,_=mask(crop.rgb)
    crop.occl[invalid] |= OCC_SEG
    return crop


rectify.loose_crop=masked_crop

if __name__=='__main__':
    import run
    sys.exit(run.main())
