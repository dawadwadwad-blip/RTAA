"""Local CPU GroundingDINO Tiny adapter for the OpenFACADES detector experiment.

Uses the same detector family through Transformers' CPU implementation, avoiding
the original package's compiled CUDA extensions. No training or remote inference.
"""
import hashlib
import os
import time
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw
from facade_area import ROOT,read,write

MODEL=ROOT/'outputs/facades/models/grounding-dino-tiny'
_processor=None
_model=None
PROMPT='a building. a window. a door. a porch. a person. a car. a truck. a tree. a street lamp. a utility pole.'


def detect(rgb):
    global _processor,_model
    cache = Path(os.environ.get("RVA_DETECTION_CACHE",ROOT/"outputs/facades/detection-cache"))
    cache.mkdir(parents=True,exist_ok=True)
    provenance=read(MODEL/'provenance.json')
    key=hashlib.sha256(rgb.tobytes()+str(rgb.shape).encode()+PROMPT.encode()+provenance['revision'].encode()+b'384-640-.22-.20').hexdigest()
    path=cache/(key+'.json')
    if path.exists():return read(path)
    import torch
    from transformers import AutoProcessor,AutoModelForZeroShotObjectDetection,AutoConfig
    if _model is None:
        torch.set_num_threads(4)
        _processor=AutoProcessor.from_pretrained(str(MODEL),local_files_only=True)
        config=AutoConfig.from_pretrained(str(MODEL),local_files_only=True)
        config.disable_custom_kernels=True
        _model=AutoModelForZeroShotObjectDetection.from_pretrained(str(MODEL),config=config,local_files_only=True).eval()
    start=time.perf_counter()
    inputs=_processor(images=Image.fromarray(rgb),text=PROMPT,return_tensors='pt',size={'shortest_edge':384,'longest_edge':640})
    with torch.inference_mode():
        outputs=_model(**inputs)
    output=_processor.post_process_grounded_object_detection(outputs,inputs.input_ids,box_threshold=.22,text_threshold=.20,target_sizes=[rgb.shape[:2]])[0]
    labels=output.get('text_labels',output.get('labels'))
    rows=[{'label':str(label),'score':float(score),'box':[float(v) for v in box]} for label,score,box in zip(labels,output['scores'],output['boxes'])]
    result={'model':provenance,'seconds':time.perf_counter()-start,'detections':rows,'prompt':PROMPT,'device':'cpu'}
    write(path,result)
    return result


def deduplicate(rows,threshold=.45):
    kept=[]
    for row in sorted(rows,key=lambda item:item['score'],reverse=True):
        box=np.array(row['box'])
        duplicate=False
        for previous in kept:
            if previous['label']!=row['label']:continue
            other=np.array(previous['box'])
            overlap=np.maximum(0,np.minimum(box[2:],other[2:])-np.maximum(box[:2],other[:2])).prod()
            union=np.maximum(0,box[2:]-box[:2]).prod()+np.maximum(0,other[2:]-other[:2]).prod()-overlap
            if overlap/max(union,1) > threshold:duplicate=True;break
        if not duplicate:kept.append(row)
    return kept


def obstruction_mask(rgb,result=None):
    result=result or detect(rgb)
    mask=np.zeros(rgb.shape[:2],dtype=bool)
    for item in result['detections']:
        if not any(word in item['label'] for word in ['person','car','truck','tree','lamp','pole']):continue
        x0,y0,x1,y1=item['box']
        margin=max(2,round(min(rgb.shape[:2])*.012))
        x0=max(0,int(x0)-margin);x1=min(rgb.shape[1],int(np.ceil(x1))+margin)
        y0=max(0,int(y0)-margin);y1=min(rgb.shape[0],int(np.ceil(y1))+margin)
        mask[y0:y1,x0:x1]=True
    return mask,result


if __name__=='__main__':
    import sys
    file=Path(sys.argv[1]);rgb=np.asarray(Image.open(file).convert('RGB'))
    result=detect(rgb)
    canvas=Image.fromarray(rgb);draw=ImageDraw.Draw(canvas)
    for item in result['detections']:
        draw.rectangle(item['box'],outline='magenta',width=2)
        draw.text(item['box'][:2],item['label'],fill='magenta')
    canvas.save(file.with_suffix('.detections.png'))
    print({'seconds':result['seconds'],'detections':result['detections']})
