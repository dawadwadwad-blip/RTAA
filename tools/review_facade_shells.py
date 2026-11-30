"""Audit grade, gaps and competing facade hypotheses against the locked scene."""

import numpy as np
from PIL import Image, ImageDraw
from shapely.geometry import shape

from facade_area import OUT, ROOT, read, write
from review_facade_batch import image_points


def run(destination=None):
    batch=OUT/"ten-building-batch"
    dest=destination or batch/"shell-review"
    dest.mkdir(parents=True,exist_ok=True)
    inventory={b["id"]:b for b in read(OUT/"buildings.json")}
    polygons={key:shape(b["footprint_xz"]) for key,b in inventory.items()}
    fixture=read(batch/"camera-fixture/fixture.json")
    cameras=fixture["cameras"]
    views={r["building_id"]:r["views"] for r in read(OUT/"openfacades-report.json")["buildings"]}
    results=[]
    for row in fixture["buildings"]:
        key=row["building_id"]
        b=inventory[key]
        w=next(w for w in b["walls"] if w["id"]==row["target_wall"])
        grades=np.array(w["ground_profile"])[:,1]
        neighbor=min((k for k in polygons if k!=key),key=lambda k:polygons[key].distance(polygons[k]))
        results.append({"building":key,"tags":b["tags"],"wall":w["id"],
                        "ground_range_m":[min(grades),max(grades)],
                        "shared_walls_excluded":[v["id"] for v in b["walls"] if v["shared"]],
                        "nearest_building":neighbor,"footprint_gap_m":polygons[key].distance(polygons[neighbor])})
        if key.split("/")[-1] not in ("207771778","266890325","746447658"):
            continue
        for v in views[key]:
            wall=w
            if key.endswith("266890325"):
                wall=next(q for q in b["walls"] if q["edge"]==7 and q["ring"]==0)
            a,bb=np.array(wall["a_xz"]),np.array(wall["b_xz"])
            base=float(np.mean(wall["base_m"]))
            normal=np.array(wall["outward_xz"])
            cam=cameras[str(v["pid"])]["xz"]
            camera=(cam[0],base+1.65,cam[1])
            image=Image.open(ROOT/v["path"]).convert("RGB")
            draw=ImageDraw.Draw(image)
            def polyline(coords,color):
                points=image_points(coords,camera,v["crop_heading"],v["crop_fov"],image.size)
                if points:draw.line([tuple(pt) for pt in points],fill=color,width=3)
            def at(u,level,depth=0):
                x,z=a+(bb-a)*u+normal*depth
                return (x,base+level*(wall["roof_m"]-base),z)
            if key.endswith("746447658"):
                # Project a candidate bay onto the visible right-side extrusion.
                # The repeated outlines expose depth ambiguity in the two images.
                for d,color in [(0,"yellow"),(0.6,"cyan"),(1.2,"magenta")]:
                    polyline([at(u,h,d) for u,h in [(0.79,0),(0.79,0.72),(0.95,0.72),(0.95,0)]],color)
            else:
                bays,levels=(6,4) if key.endswith("207771778") else (3,2)
                for u in np.linspace(0,1,bays+1):
                    polyline([at(u,0),at(u,1)],"yellow")
                for level in np.linspace(0,1,levels+1):
                    polyline([at(0,level),at(1,level)],"cyan")
            image.save(dest/(str(v["pid"])+".jpg"),quality=92)
    write(dest/"ground-and-gaps.json",results)


if __name__=="__main__":
    run()
