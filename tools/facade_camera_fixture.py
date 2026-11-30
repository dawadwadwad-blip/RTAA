"""Rank cached panoramas against individual walls of the frozen Church Hill batch."""
import hashlib
import json
import math

import numpy as np
from PIL import Image, ImageDraw, ImageOps
from pyproj import Transformer
from shapely.geometry import LineString, shape
from shapely.ops import transform

from facade_area import OUT, ROOT, read, sha, write
from facade_openfacades import module


def fingerprint(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()


def rank_wall(wall, cameras, footprints):
    a, b = np.array(wall["a_xz"]), np.array(wall["b_xz"])
    midpoint = (a + b) / 2
    candidates = []
    for pid, camera in cameras.items():
        at = np.array(camera["xz"])
        delta = at - midpoint
        distance = np.linalg.norm(delta)
        if distance < 2 or distance > 100:
            continue
        frontality = float(delta @ wall["outward_xz"]) / distance
        if frontality < 0.15:
            continue
        visibility = []
        for fraction in (0.1, 0.3, 0.5, 0.7, 0.9):
            target = a + (b - a) * fraction
            ray = LineString((at, target))
            visibility.append(not any(p.intersects(ray) and p.intersection(ray).length > 0.25
                                      for p in footprints))
        if not any(visibility):
            continue
        v, w = a - at, b - at
        angle = math.degrees(math.atan2(abs(v[0]*w[1]-v[1]*w[0]), v @ w))
        pixels = camera["width"] * angle / 360
        bearing = math.degrees(math.atan2(delta[0], -delta[1]))
        candidates.append(dict(pid=pid, frontality=round(frontality, 4), span_px=round(pixels, 1),
                               bearing=bearing, width_deg=angle, visibility=visibility,
                               score=pixels * frontality * sum(visibility)/len(visibility)))
    selected = []
    while candidates:
        for c in candidates:
            separation = min((abs((c["bearing"]-s["bearing"]+180)%360-180) for s in selected), default=30)
            c["rank_score"] = c["score"] * (0.4 + 0.6 * min(1, separation / 30))
        best = max(candidates, key=lambda c:(c["rank_score"],c["pid"]))
        selected.append(best)
        candidates.remove(best)
        pos = cameras[best["pid"]]["xz"]
        peers = [c for c in candidates if math.dist(pos,cameras[c["pid"]]["xz"]) < 2
                 and abs((best["bearing"]-c["bearing"]+180)%360-180) < 5]
        best["near_duplicate_ids"] = [c["pid"] for c in peers]
        for c in peers:
            candidates.remove(c)
    return selected


def build():
    batch = OUT / "ten-building-batch"
    dest = batch / "camera-fixture"
    dest.mkdir(exist_ok=True)
    area = read(OUT/"area.json")
    e0,n0 = area["origin_grid_m_en"]
    proj = Transformer.from_crs(4326, area["horizontal_epsg"], always_xy=True)
    def local(lon,lat):
        e,n = proj.transform(lon,lat)
        return e-e0,n0-n
    footprints = [transform(local, shape(r["geometry"])) for r in read(OUT/"context_buildings.json")]
    buildings = {b["id"]:b for b in read(OUT/"buildings.json")}
    poses = read(OUT/"lab/out/rva32-adapted/align/cameras.json")
    cameras = {}
    for p in sorted(read(OUT/"lab/cache/panos.json")["panos"],key=lambda x:str(x["id"])):
        pid = str(p["id"])
        raw = OUT/"lab/cache/panos"/(pid+".jpg")
        if raw.exists():
            xy = (p.get("computed_geometry") or p["geometry"])["coordinates"][:2]
            with Image.open(raw) as im:
                width = im.width
            cameras[pid] = dict(xz=local(*xy),width=width,sha256=sha(raw),sfm=poses.get(pid),
                                creator=p.get("creator"),compass=p.get("computed_compass_angle",p.get("compass_angle")) or 0)
    rows = []
    ledger = read(batch/"ledger.json")
    renderer = module("fixture_perspective", ROOT/"outputs/facades/vendor/OpenFACADES/src/openfacades/detection/pano2pers.py")
    sheet = Image.new("RGB",(960,len(ledger)*155),"#202328")
    draw = ImageDraw.Draw(sheet)
    for index,item in enumerate(ledger):
        building = buildings[item["building_id"]]
        old = [c["source_id"] for c in item["candidates"]]
        walls = []
        for wall in building["walls"]:
            if wall["shared"] or wall["ring"] != 0:
                continue
            ranked = rank_wall(wall,cameras,footprints)
            walls.append(dict(wall=wall,groups=ranked))
            if wall["id"] != item["camera_wall_id"]:
                continue
            if not ranked:
                draw.text((4,index*155+5),f"{wall['id']} | no unblocked cached camera",fill="white")
            for col,candidate in enumerate(ranked[:3]):
                pid = candidate["pid"]
                heading = (candidate["bearing"]+180)%360
                with Image.open(OUT/"lab/cache/panos"/(pid+".jpg")) as im:
                    im.thumbnail((3300,1650))
                    crop = renderer.get_perspective(np.array(im.convert("RGB")), min(115,max(28,candidate["width_deg"]*1.45)),
                                                    heading-cameras[pid]["compass"],8,240,400)
                sheet.paste(ImageOps.contain(crop,(315,130)),(col*320,index*155+20))
                draw.text((col*320,index*155+3),f"{building['id'].split('/')[-1]}  {pid}  {'prior' if pid in old else 'new'}",fill="white")
        rows.append(dict(building_id=building["id"],footprint_hash=fingerprint(building["footprint_xz"]),
                         previous_status=item["status"],prior_ids=old,target_wall=item["camera_wall_id"],walls=walls))
    write(dest/"fixture.json",dict(cameras=cameras,buildings=rows,context_hash=sha(OUT/"context_buildings.json")))
    sheet.save(dest/"ranked.jpg",quality=92)
    print(sha(dest/"fixture.json"),len(cameras),"cached cameras")


if __name__ == "__main__":
    build()
