"""Verify that revisions and corrupt output touch only their dependent camera records."""
import shutil
import tempfile
from pathlib import Path
from unittest.mock import patch

from PIL import Image, ImageDraw

import evaluate_facade_openings as evaluation
from facade_area import OUT, ROOT, read, sha, write

BATCH = OUT/"ten-building-batch"
CAMERA = "3788059554801533"


def signatures(folder):
    return {p.name:read(p)["key"] for p in folder.glob("*-evaluation.json")}


def run():
    with tempfile.TemporaryDirectory(prefix="facade-dependencies-",dir=BATCH) as name:
        folder = Path(name)
        alignment = folder/"wall-alignment"
        shutil.copytree(BATCH/"wall-alignment",alignment)
        rasters = folder/"rectified-evaluation"
        shutil.copytree(BATCH/"rectified-evaluation",rasters)
        evaluation.run(batch=folder)
        expected = signatures(rasters)
        row_name = CAMERA+"-evaluation.json"
        mask = rasters/(CAMERA+"-mask.png")
        before = sha(mask)
        mask.write_bytes(b"invalid mask")
        evaluation.run(batch=folder)
        assert signatures(rasters)==expected and sha(mask)==before

        view_library = OUT/"openfacades-report.json"
        library = read(view_library)
        view = next(v for record in library["buildings"] for v in record["views"] if str(v["pid"])==CAMERA)
        cropped = folder/"revised-crop.png"
        with Image.open(ROOT/view["path"]) as im:
            image = im.convert("RGB")
            ImageDraw.Draw(image).rectangle((12,12,22,22),fill=(230,111,34))
            image.save(cropped)
        view["path"] = str(cropped)
        def temporary_library(path):
            return library if path==view_library else read(path)
        with patch.object(evaluation,"read",temporary_library):
            evaluation.run(batch=folder)
        crop_change = sorted(k for k,v in signatures(rasters).items() if v!=expected[k])
        assert crop_change==[row_name]

        restored = signatures(rasters)
        report_path = alignment/"report.json"
        report = read(report_path)
        alignment_view = next(v for row in report["buildings"] for v in row["views"] if v["source_id"]==CAMERA)
        alignment_view["provisional_wall_outline_px"][0][1] += 3
        write(report_path,report)
        with patch.object(evaluation,"read",temporary_library):
            evaluation.run(batch=folder)
        pose_change = sorted(k for k,v in signatures(rasters).items() if v!=restored[k])
        assert pose_change==[row_name]
        write(BATCH/"dependency-rebuild.json",dict(mask_hash_restored=True,pose_changed=pose_change,
             crop_changed=crop_change,unchanged_siblings=len(expected)-1))


if __name__=="__main__":
    run()
