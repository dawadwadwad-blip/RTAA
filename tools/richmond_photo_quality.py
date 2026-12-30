"""Rank cached façade crops for human review with local image statistics."""
import json

import cv2
import numpy as np
from PIL import Image

from atomic_output import write_json
from facade_area import OUT, ROOT


def features(path):
    with Image.open(path) as image:
        rgb = np.asarray(image.convert("RGB"))
    small = cv2.resize(rgb,(256,256),interpolation=cv2.INTER_AREA)
    gray = cv2.cvtColor(small,cv2.COLOR_RGB2GRAY)
    dct = cv2.dct(cv2.resize(gray,(32,32)).astype(np.float32))[:8,:8].ravel()[1:]
    bits = dct > np.median(dct)
    digest = sum(int(bit)<<i for i,bit in enumerate(bits))
    return {"width":rgb.shape[1],"height":rgb.shape[0],
            "sharpness":round(float(cv2.Laplacian(gray,cv2.CV_32F).var()),2),
            "median_rgb":np.median(small.reshape(-1,3),axis=0).astype(int).tolist(),
            "perceptual_hash":f"{digest:016x}"}


def main():
    ledger = json.loads((OUT/"ten-building-batch/ledger.json").read_bytes())
    rows=[]
    for building in ledger:
        prior=[]
        for photo in building["candidates"]:
            path=ROOT/photo["crop"]
            info=features(path)
            code=int(info["perceptual_hash"],16)
            duplicate=next((older["source_id"] for key,older in prior if (key^code).bit_count()<=6),None)
            flags=[]
            if duplicate:
                flags.append("similar_crop")
            if info["sharpness"]<45:
                flags.append("low_sharpness")
            rows.append(info | {"building_id":building["building_id"],"source_id":photo["source_id"],
                               "crop":photo["crop"],"possible_duplicate":duplicate,"flags":flags})
            prior.append((code,photo))
    target=ROOT/"outputs/automation/photo-quality.json"
    write_json(target,{"schema":"rva-photo-quality/1","photos":rows,
                       "limits":"Perceptual similarity and image sharpness aid review. They cannot identify architectural accuracy."})
    print(f"Scanned {len(rows)} local crops, {sum(bool(row['flags']) for row in rows)} flagged")
    return 0


if __name__=="__main__":
    raise SystemExit(main())
