"""Compare local detection in perspective crops and directly sampled metric wall views."""
import hashlib
import json
import math
import time

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageOps
from scipy.optimize import linear_sum_assignment

from facade_area import OUT, ROOT, read, write, sha
from facade_detection import detect, deduplicate, obstruction_mask
from fit_facade_openings import ANNOTATIONS


def rectify(original, view, outline, width_m, height_m, source_size):
    # Match OpenFACADES' positive-down camera coordinates and its 5 degree pitch.
    crop_w,crop_h = source_size
    quad = np.float32(outline)
    pixels_per_m = min(64, max(1, int(original.width * math.radians(view["crop_fov"]) /
                                         (2 * math.pi * width_m))))
    w,h = max(2,round(width_m*pixels_per_m)),max(2,round(height_m*pixels_per_m))
    dst = np.float32([[0,h-1],[0,0],[w-1,0],[w-1,h-1]])
    matrix = cv2.getPerspectiveTransform(quad,dst)
    grid = np.indices((h,w),dtype=np.float32)[::-1].transpose(1,2,0).copy()
    xy = cv2.perspectiveTransform(grid,np.linalg.inv(matrix))
    focal = 0.5*crop_w/math.tan(math.radians(view["crop_fov"])/2)
    rays = np.dstack(((xy[:,:,0]-(crop_w-1)/2)/focal,(xy[:,:,1]-(crop_h-1)/2)/focal,np.ones((h,w))))
    yaw = math.radians(view["crop_heading"]-view["compass_angle"])
    pitch = math.radians(5)
    rotation = cv2.Rodrigues(np.array([0,yaw,0.]))[0] @ cv2.Rodrigues(np.array([pitch,0,0.]))[0]
    rays = rays @ rotation.T
    longitude = np.arctan2(rays[:,:,0],rays[:,:,2])
    latitude = np.arctan2(rays[:,:,1],np.hypot(rays[:,:,0],rays[:,:,2]))
    px = (longitude/(2*np.pi)+0.5)*(original.width-1)
    py = (latitude/np.pi+0.5)*(original.height-1)
    rect = cv2.remap(np.asarray(original),px.astype('f'),py.astype('f'),cv2.INTER_LINEAR,borderMode=cv2.BORDER_WRAP)
    returned = cv2.perspectiveTransform(dst[None],np.linalg.inv(matrix))[0]
    return rect,matrix,float(np.max(np.linalg.norm(returned-quad,axis=1)))


def evaluate(rgb,reference):
    start = time.perf_counter()
    result = detect(rgb)
    candidates = [r for r in result["detections"] if "window" in r["label"]]
    windows = deduplicate(candidates)
    boxes = np.array([r["box"] for r in windows]).reshape(-1,4)
    centers = (boxes[:,:2]+boxes[:,2:])/2
    matches = []
    if len(centers):
        distances = np.linalg.norm(reference[:,None]-centers[None,:],axis=2)
        sizes = np.maximum(1,np.min(boxes[:,2:]-boxes[:,:2],axis=1))
        normalized = distances/sizes
        for i,j in zip(*linear_sum_assignment(np.where(normalized<=0.6,normalized,1000))):
            if normalized[i,j]<=0.6:
                matches.append({"reference":int(i),"box":boxes[j].tolist(),"center_error_px":float(distances[i,j])})
    mask,_ = obstruction_mask(rgb,result)
    return {"seconds":time.perf_counter()-start,"candidate_count":len(candidates),"duplicates":len(candidates)-len(boxes),
            "matches":matches,"missed":len(reference)-len(matches)},mask


def cache_stem(building, pid):
    count = sum(pid in a["sources"] for a in ANNOTATIONS.values())
    return building.replace("/", "_")+"__"+pid if count > 1 else pid


def run(building=None, batch=None, force=False, alignment_path=None, cache_events=None):
    batch = batch or OUT/"ten-building-batch"
    dest = batch/"rectified-evaluation"
    dest.mkdir(exist_ok=True)
    reports = {b["building_id"]:b for b in read(OUT/"openfacades-report.json")["buildings"]}
    buildings = {b["id"]:b for b in read(OUT/"buildings.json")}
    dependencies = [ROOT/"tools"/f for f in ("evaluate_facade_openings.py","facade_detection.py")]
    dependencies.append(ROOT/"outputs/facades/models/grounding-dino-tiny/provenance.json")
    implementation = [sha(f) for f in dependencies]
    rows = []
    sheet = Image.new("RGB",(1000,4*230),"#202328")
    draw = ImageDraw.Draw(sheet)
    for item in read(alignment_path or batch/"wall-alignment/report.json")["buildings"]:
        key = item["building_id"]
        if building and key != building:
            continue
        annotation = ANNOTATIONS.get(key.split("/")[-1])
        if not annotation:
            continue
        wall = next(w for w in buildings[key]["walls"] if w["id"]==item["wall_id"])
        height = wall["roof_m"]-max(wall["base_m"])
        for view in reports[key]["views"]:
            pid = str(view["pid"])
            if pid not in annotation["sources"]:
                continue
            points = np.float32(annotation["sources"][pid])
            outline = next(v["provisional_wall_outline_px"] for v in item["views"] if v["source_id"]==pid)
            original_path = OUT/"lab/cache/panos"/(pid+".jpg")
            crop_path = ROOT/view["path"]
            signature = hashlib.sha256(json.dumps(
                [implementation,sha(original_path),sha(crop_path),view,outline,points.tolist(),wall["length_m"],height],
                sort_keys=True).encode()).hexdigest()
            stem = cache_stem(key,pid)
            cache = dest/(stem+"-evaluation.json")
            artifacts = [dest/(stem+suffix) for suffix in (".jpg","-mask.png")]
            try:
                saved = read(cache) if cache.exists() and not force else {}
            except (json.JSONDecodeError, UnicodeDecodeError):
                saved = {}
            if not isinstance(saved,dict):
                saved = {}
            cached = (saved.get("key")==signature and "row" in saved and len(saved.get("artifact_hashes",[]))==len(artifacts)
                      and all(path.exists() and sha(path)==digest for path,digest in zip(artifacts,saved["artifact_hashes"])))
            if cache_events is not None:
                cache_events.append(dict(name="detect-"+key.replace("/","_")+"-"+pid,
                                         status="cached" if cached else "rebuilt"))
            if cached:
                rows.append(saved["row"])
                continue
            with Image.open(ROOT/view["path"]) as im:
                raw = np.array(im.convert("RGB"))
            with Image.open(OUT/"lab/cache/panos"/(pid+".jpg")) as pano:
                rect,matrix,error = rectify(pano,view,outline,wall["length_m"],height,(raw.shape[1],raw.shape[0]))
            raw_score,mask = evaluate(raw,points)
            targets = cv2.perspectiveTransform(points[None],matrix)[0]
            rect_score,_ = evaluate(rect,targets)
            mask = cv2.warpPerspective(mask.astype('uint8'),matrix,(rect.shape[1],rect.shape[0]),flags=cv2.INTER_NEAREST)
            cv2.imwrite(str(dest/(stem+"-mask.png")),mask*255)
            Image.fromarray(rect).save(dest/(stem+".jpg"),quality=94)
            rows.append(dict(building_id=key,source_id=pid,wall_id=wall["id"],matrix=matrix.tolist(),
                             width_m=wall["length_m"],height_m=height,raster_wh=[rect.shape[1],rect.shape[0]],
                             inverse_corner_error_px=error,rectified_reference_px=targets.tolist(),
                             raw=raw_score,rectified=rect_score))
            print(key,pid,raw_score['missed'],rect_score['missed'],flush=True)
            write(cache,{"key":signature,"artifact_hashes":[sha(path) for path in artifacts],"row":rows[-1]})
    for index,row in enumerate(rows):
        key,pid=row["building_id"],row["source_id"]
        view=next(v for v in reports[key]["views"] if str(v["pid"])==pid)
        with Image.open(ROOT/view["path"]) as im:
            raw=np.array(im.convert("RGB"))
        stem=cache_stem(key,pid)
        with Image.open(dest/(stem+".jpg")) as im:
            rect=np.array(im.convert("RGB"))
        with Image.open(dest/(stem+"-mask.png")) as im:
            mask=np.array(im)!=0
        marked=rect.copy()
        marked[mask]=marked[mask]*0.45+np.array([120,0,55])
        y=index*230
        draw.text((5,y+4),f"{key} | {pid} | Original, rectified, candidate obstructions",fill="white")
        for col,arr in enumerate((raw,rect,marked)):
            sheet.paste(ImageOps.contain(Image.fromarray(arr),(325,202)),(col*333,y+24))
    if not rows:
        raise ValueError("No annotated walls for the requested building")
    stem = building.replace("/","_")+"-" if building else ""
    write(dest/(stem+"report.json"),rows)
    sheet.crop((0,0,1000,len(rows)*230)).save(dest/(stem+"comparison.jpg"),quality=93)
    return rows


if __name__=="__main__":
    run()
