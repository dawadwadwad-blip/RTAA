"""Review crop detections for openings and individual obstruction classes."""
import time

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageOps

from facade_area import OUT, ROOT, read, write
from facade_detection import detect,deduplicate
from evaluate_facade_openings import cache_stem

CLASSES = {
    "vegetation":({"tree"},(79,191,99)),
    "vehicles":({"car","truck"},(252,153,51)),
    "porches":({"porch"},(166,114,255)),
    "street_objects":({"utility pole","street lamp","person"},(234,85,111)),
}


def run():
    batch = OUT/"ten-building-batch"
    align = read(batch/"wall-alignment/report.json")["buildings"]
    rectified = {(r["wall_id"],r["source_id"]):r for r in read(batch/"rectified-evaluation/report.json")}
    reports = {r["building_id"]:r["views"] for r in read(OUT/"openfacades-report.json")["buildings"]}
    dest = batch/"obstruction-review"
    dest.mkdir(exist_ok=True)
    rows = []
    started = time.perf_counter()
    for row in align:
        for projection in row["views"]:
            pid = projection["source_id"]
            view = next(v for v in reports[row["building_id"]] if str(v["pid"])==pid)
            quad = projection["provisional_wall_outline_px"]
            if quad is None:
                continue
            with Image.open(ROOT/view["path"]) as source:
                image = source.convert("RGB")
            pixels = np.asarray(image)
            observations = deduplicate(detect(pixels)["detections"])
            crop_w,crop_h = image.size
            masks = np.zeros((len(CLASSES),crop_h,crop_w),np.uint8)
            canvas = image.copy()
            draw = ImageDraw.Draw(canvas)
            draw.line([tuple(p) for p in quad+[quad[0]]],fill="yellow",width=3)
            candidates = []
            for detection in observations:
                label = detection["label"]
                box = detection["box"]
                if any(feature in label for feature in ("window","door","porch")):
                    candidates.append(detection)
                for index,(keywords,color) in enumerate(CLASSES.values()):
                    if any(word in label for word in keywords):
                        x0,y0,x1,y1 = np.round(box).astype(int)
                        masks[index,max(0,y0):min(crop_h,y1),max(0,x0):min(crop_w,x1)] = 1
                        draw.rectangle(box,outline=color,width=3)
            restore = rectified.get((row["wall_id"],pid))
            if restore is not None and restore["wall_id"]==row["wall_id"]:
                dims = tuple(restore["raster_wh"])
                matrix = np.asarray(restore["matrix"])
                stem = cache_stem(row["building_id"],pid)
                with Image.open(batch/"rectified-evaluation"/(stem+".jpg")) as image_file:
                    pixels = image_file.convert("RGB")
            else:
                dims = (640,480)
                matrix = cv2.getPerspectiveTransform(np.float32(quad),np.float32([[0,479],[0,0],[639,0],[639,479]]))
                pixels = Image.fromarray(cv2.warpPerspective(np.asarray(image),matrix,dims))
            valid = cv2.warpPerspective(np.ones((crop_h,crop_w),np.uint8),matrix,dims,flags=cv2.INTER_NEAREST)>0
            warped = [cv2.warpPerspective(m, matrix,dims,flags=cv2.INTER_NEAREST)>0 for m in masks]
            composite = np.asarray(pixels).copy()
            ratios = {}
            for mask,(label,(_,color)) in zip(warped,CLASSES.items(),strict=True):
                composite[mask] = np.round(0.52*composite[mask]+0.48*np.array(color)).astype(np.uint8)
                ratios[label] = round(float(mask.sum()/max(1,valid.sum())),4)
            card = Image.new("RGB",(840,308),"#23242a")
            draw = ImageDraw.Draw(card)
            draw.text((5,4),f"{row['wall_id']} / {pid} / source and projected detections",fill="white")
            draw.text((5,282),"Tree green / vehicle orange / porch purple / street object pink",fill="white")
            card.paste(ImageOps.contain(canvas,(416,250)),(0,25))
            card.paste(ImageOps.contain(Image.fromarray(composite),(416,250)),(420,25))
            name = row["wall_id"].replace("/","_")+"-"+pid+".jpg"
            card.save(dest/name,quality=92)
            covered = np.logical_or.reduce(warped) & valid
            rows.append(dict(wall_id=row["wall_id"],source_id=pid,review_image=name,
                             projected_available_fraction=round(float(valid.mean()),4),
                             union_bbox_fraction_of_available_pixels=round(float(covered.sum()/max(1,valid.sum())),4),
                             class_bbox_fraction_of_available_pixels=ratios,opening_and_porch_candidates=candidates))
    write(dest/"report.json",dict(seconds=time.perf_counter()-started,views=rows,
          limits="Box masks are candidate regions. Nearby doors, porches and windows may be on a neighboring wall."))
    print(len(rows),"obstruction reviews")


if __name__=="__main__":
    run()
