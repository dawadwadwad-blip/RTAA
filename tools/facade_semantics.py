"""Optional pinned, pretrained CPU masking. No training, network or remote code."""
from pathlib import Path
import hashlib
import time
import cv2
import numpy as np
from PIL import Image
from facade_area import ROOT, write, read

MODEL=ROOT/'outputs/facades/models/upernet-convnext-tiny'
_model=None
_processor=None


def segment(rgb):
    global _model,_processor
    cache=ROOT/'outputs/facades/semantic-cache'
    cache.mkdir(parents=True,exist_ok=True)
    signature=hashlib.sha256(rgb.tobytes()+str(rgb.shape).encode()+read(MODEL/'provenance.json')['revision'].encode()).hexdigest()
    path=cache/(signature+'.png')
    names={int(k):v for k,v in read(MODEL/'config.json')['id2label'].items()}
    if path.exists():
        return np.asarray(Image.open(path)),names
    import torch
    from transformers import AutoImageProcessor, UperNetForSemanticSegmentation
    if _model is None:
        torch.set_num_threads(4)
        _processor=AutoImageProcessor.from_pretrained(str(MODEL),local_files_only=True,use_fast=False)
        _model=UperNetForSemanticSegmentation.from_pretrained(str(MODEL),local_files_only=True).eval()
    image=Image.fromarray(rgb)
    with torch.inference_mode():
        inputs=_processor(images=image,return_tensors='pt')
        logits=_model(**inputs).logits
        # Resize labels rather than 150 probability planes at full resolution.
        labels=logits.argmax(1)[0].cpu().numpy().astype(np.uint8)
    result=cv2.resize(labels,(rgb.shape[1],rgb.shape[0]),interpolation=cv2.INTER_NEAREST)
    Image.fromarray(result).save(path)
    return result,_model.config.id2label


def mask(rgb):
    labels,names=segment(rgb)
    # Broad architectural classes are allowed. Everything else, including trees,
    # cars, people, sky and road, is excluded from the photographic asset.
    allowed=[int(key) for key,value in names.items() if value in
             ('wall','building','windowpane','door','house','awning','column','railing','fence')]
    valid=np.isin(labels,allowed)
    invalid=cv2.dilate((~valid).astype(np.uint8),np.ones((3,3),np.uint8))>0
    return invalid,labels,names


if __name__=='__main__':
    import sys
    source=Path(sys.argv[1])
    start=time.perf_counter()
    rgb=np.asarray(Image.open(source).convert('RGB'))
    invalid,labels,names=mask(rgb)
    Image.fromarray(labels).save(source.with_suffix('.classes.png'))
    output=rgb.copy();output[invalid]=(255,0,180)
    Image.fromarray(output).save(source.with_suffix('.masked.png'))
    print('CPU semantic mask',time.perf_counter()-start,'seconds;',float(invalid.mean()),'excluded;',
          {names[int(k)]:round(float((labels==k).mean()),3) for k in np.unique(labels)})
