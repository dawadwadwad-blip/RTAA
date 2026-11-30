"""Capture GIS-anchored aerial reviews and reversible, source-camera shell trials."""
import argparse
import math

import numpy as np
from PIL import Image, ImageDraw, ImageOps
from pyproj import Transformer
from shapely.geometry import shape

from build_facades import capture
from facade_area import OUT, ROOT, read, write


def grid(wall,bays,stories):
    a,b=np.array(wall["a_xz"]),np.array(wall["b_xz"])
    n=np.array(wall["outward_xz"])
    w=wall["length_m"]
    base=max(wall["base_m"])
    h=wall["roof_m"]-base
    yaw=math.atan2(n[0],n[1])
    panels=[]
    def bar(u,level,sx,sy,sz,color,offset):
        x,z=a+(b-a)*u+n*offset
        panels.append(dict(center=[x,base+h*level,z],size=[sx,sy,sz],yaw=yaw,color=color))
    for k in range(bays):
        for floor in range(stories):
            bar((k+0.5)/bays,(floor+0.5)/stories,w/bays*0.74,h/stories*0.68,0.07,"46525a",0.35)
    for k in range(bays+1):
        bar(k/bays,0.5,0.18,h,0.12,"c9bcab",0.40)
    return panels


def run(render):
    batch=OUT/"ten-building-batch"
    buildings={b["id"]:b for b in read(OUT/"buildings.json")}
    targets={r["building_id"]:r["camera_wall_id"] for r in read(batch/"ledger.json")}
    views={r["building_id"]:r["views"] for r in read(OUT/"openfacades-report.json")["buildings"]}
    fixture=read(batch/"camera-fixture/fixture.json")
    shots=[]
    gallery=[]
    for key,edges,bays,levels in [("osm/way/207771778",[7,8],6,4),("osm/way/266890325",[7],3,2)]:
        walls=[w for w in buildings[key]["walls"] if w["ring"]==0 and w["edge"] in edges]
        panels=sum((grid(w,bays,levels) for w in walls),[])
        wall=next(w for w in buildings[key]["walls"] if w["id"]==targets[key])
        for v in views[key]:
            pid=str(v["pid"])
            x,z=fixture["cameras"][pid]["xz"]
            y=np.mean(wall["base_m"])+1.65
            yaw=math.radians(v["crop_heading"])
            view=dict(position=[x,y,z],target=[x+math.sin(yaw),y+math.tan(math.radians(5)),z-math.cos(yaw)],
                      fov=v["crop_fov"],horizontal_fov=True)
            for mode in ("retained","trial"):
                shots.append(dict(**view,name=pid+"-"+mode,trial_panels=panels if mode=="trial" else []))
            gallery.append((pid,[ROOT/v["path"],batch/"review-renders"/(pid+"-retained.png"),batch/"review-renders"/(pid+"-trial.png")]))
    gis=ROOT/"outputs/rva_gis"
    metadata=read(gis/"rva_gis_manifest.json")
    station=next(f for f in read(gis/"rva_buildings.geojson")["features"] if f["id"]=="osm/way/113030476" or f["properties"].get("osm_id")==113030476)
    pos=shape(station["geometry"]).centroid
    e,n=Transformer.from_crs(4326,26918,always_xy=True).transform(pos.x,pos.y)
    origin=metadata["origin_grid_m_en"]
    points=[("station-market",[e-origin[0]+45,20,origin[1]-n-5],145)]
    for key in ("osm/way/746447658","osm/way/746447813"):
        b=buildings[key]
        center=shape(b["footprint_xz"]).centroid
        points.append((key.split("/")[-1],[center.x,b["walls"][0]["roof_m"]-1,center.y],45))
    for label,center,radius in points:
        for side in (-1,1):
            position=np.array(center)+np.array([side*radius,0.78*radius,0.65*radius])
            shots.append(dict(name=f"{label}-aerial-{side}",position=position.tolist(),target=center,fov=58))
    path=batch/"review-views.json"
    write(path,shots)
    if render:
        capture("hybrid","ten-building-batch/review-renders",path)
    dest=batch/"review-renders"
    if (dest/"render-report.json").exists():
        for title,rows in [("grid-trials",gallery),("aerial-review",[(k,[dest/f"{k}-aerial-{side}.png" for side in (-1,1)]) for k,_,_ in points])]:
            cols=len(rows[0][1]); sheet=Image.new("RGB",(cols*385,len(rows)*233),"#20242a")
            draw=ImageDraw.Draw(sheet)
            for i,(key,paths) in enumerate(rows):
                for j,file in enumerate(paths):
                    draw.text((385*j+4,233*i+2),key+"  "+file.stem,fill="white")
                    with Image.open(file) as im:
                        sheet.paste(ImageOps.contain(im,(381,208)),(385*j,233*i+21))
            sheet.save(dest/(title+".jpg"),quality=93)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--render",action="store_true")
    run(parser.parse_args().render)
