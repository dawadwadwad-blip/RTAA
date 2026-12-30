"""Camera metadata bridge for the GIS interpreter. No network access."""
import json
import math
import sys

from PIL import Image
from ch_source_viewer import SOURCE, CALIBRATION, read, terrain_camera


def camera_job(name):
    rows = [r for r in read(SOURCE / "manifest.json") if r["filename"] == name]
    if len(rows) != 1:
        raise ValueError("Expected one matching camera record")
    offsets = read(CALIBRATION).get(name, {})
    pose = terrain_camera()(rows[0], offsets)
    with Image.open(SOURCE / name) as photo:
        w, h = photo.size
        photo.verify()
    if not (320 <= w <= 4096 and 320 <= h <= 4096):
        raise ValueError("Unsupported source dimensions")
    # Original cameras use horizontal FOV. The Free Drive camera retains vertical FOV.
    vertical = math.degrees(2 * math.atan(math.tan(math.radians(pose["fov"])/2) * h/w))
    return {"source_pose": pose, "camera": dict(x=pose["x"], z=pose["z"], y=pose["y"],
            heading=pose["grid_yaw"], pitch=pose["pitch"], roll=pose["roll"],
            fov=vertical, width=w, height=h)}


if __name__ == "__main__":
    print(json.dumps(camera_job(sys.argv[1]), allow_nan=False))
