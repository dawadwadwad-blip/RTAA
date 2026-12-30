"""Score wall-pose variants against annotated corners and held-out lines."""
import math
import sys

import cv2
import numpy as np
from PIL import Image, ImageDraw
from pyproj import Transformer

from build_rva_3d_blocks import Terrain
from facade_area import OUT, ROOT, read, write
from fit_facade_openings import ANNOTATIONS
from review_facade_batch import image_points


# Corner pairs are ordered from the mapped A endpoint towards B. The right
# endpoint is hidden. The held-out inputs are samples on observed edge lines.
REFERENCES = {
    "3788059554801533": {"corner":[34,82],"roof":[332,42],"side":[48,360],"visible":[48,750]},
    "1970510093416374": {"corner":[60,21],"roof":[700,7],"side":[75,360],"visible":[75,715]},
    "1224731928777903": {"corner":[181,110],"roof":[497,19],"side":[153,357]},
    "1556557608567990": {"corner":[181,110],"roof":[497,19],"side":[153,357]},
}


def score(quad,reference):
    a,b,c,_ = quad
    def residual(point,start,end):
        delta, offset = end-start, point-start
        return abs(float(delta[0]*offset[1]-delta[1]*offset[0]))/np.linalg.norm(delta)
    return dict(corner_px=float(np.linalg.norm(b-reference["corner"])),
                held_roof_px=residual(np.array(reference["roof"]),b,c),
                held_side_px=residual(np.array(reference["side"]),a,b))


def run():
    sys.path.insert(0,str(ROOT/"outputs/facades/vendor/orthofacade"))
    from common import Frame, Camera
    from pose import project_depth
    batch=OUT/"ten-building-batch"
    dest=batch/"pose-trials"
    dest.mkdir(exist_ok=True)
    area=read(OUT/"area.json")
    origin=np.array(area["origin_grid_m_en"])
    en=Transformer.from_crs(4326,26918,always_xy=True)
    ll=Transformer.from_crs(26918,4326,always_xy=True)
    gis=ROOT/"outputs/rva_gis"
    grid=read(gis/"rva_gis_manifest.json")["heightmap"]
    terrain=Terrain(grid,np.fromfile(gis/grid["raw_little_endian_uint16"],dtype="<u2").reshape(grid["size_px"][::-1]),np)
    upstream=OUT/"lab/out/rva32-adapted"
    frame=Frame.from_json(read(upstream/"geometry/frame.json"))
    cameras=read(upstream/"align/cameras.json")
    records={r["building_id"]:r for r in read(OUT/"openfacades-report.json")["buildings"]}
    inventory={b["id"]:b for b in read(OUT/"buildings.json")}
    results={}
    for item in read(batch/"ledger.json"):
        building=inventory[item["building_id"]]
        wall=next(w for w in building["walls"] if w["id"]==item["camera_wall_id"])
        a,b=wall["a_xz"],wall["b_xz"]
        heights=[wall["base_m"][0],wall["roof_m"],wall["roof_m"],wall["base_m"][1]]
        points=np.array([[xz[0],z,xz[1]] for xz,z in zip((a,a,b,b),heights)])
        for v in records[building["id"]]["views"]:
            pid=str(v["pid"])
            if pid not in REFERENCES:
                continue
            reference=REFERENCES[pid]
            cam=Camera.from_json(cameras[pid])
            e,n=en.transform(v["lng"],v["lat"])
            ground=terrain.sample(*terrain.pixels(e,n))
            x,z=e-origin[0],origin[1]-n
            rgb=Image.open(ROOT/v["path"]).convert("RGB")
            size=rgb.size
            def project(h):
                return np.array(image_points(points,(x,h,z),v["crop_heading"],v["crop_fov"],size))
            raw=project(sum(wall["base_m"])/2+1.65)
            corrected=project(ground+cameras[pid]["cam_height_m"])
            rot=cv2.getRotationMatrix2D(tuple((np.array(size)-1)/2),-cam.roll_deg,1)
            variants={"raw":raw,"terrain_height":corrected,"roll_trial":cv2.transform(corrected[None],rot)[0]}
            # Use the upstream ENU and camera vertical datum. Anchor the camera
            # elevation to sampled project terrain plus its local SfM rig height.
            lon,lat=ll.transform(origin[0]+points[:,0],origin[1]-points[:,2])
            cam_ground_xy=frame.to_lonlat(cam.C[:2])
            eg,ng=en.transform(*cam_ground_xy)
            sfm_alt=terrain.sample(*terrain.pixels(eg,ng))+cameras[pid]["cam_height_m"]
            cloud=np.column_stack((frame.to_enu(lon,lat),points[:,1]-sfm_alt+cam.C[2]))
            u,w,_=project_depth(cam,cloud)
            az=(u-.5)*2*math.pi
            el=(w-.5)*math.pi
            rays=np.column_stack((np.sin(az)*np.cos(el),np.sin(el),np.cos(az)*np.cos(el)))
            yaw=math.radians(v["crop_heading"]-v["compass_angle"])
            rotation=cv2.Rodrigues(np.array([0,yaw,0.]))[0] @ cv2.Rodrigues(np.array([math.radians(5),0,0.]))[0]
            local=rays@rotation
            focal=size[0]/(2*math.tan(math.radians(v["crop_fov"])/2))
            variants["sfm"]=local[:,:2]/local[:,2,None]*focal+(np.array(size)-1)/2
            shift=np.clip(reference["corner"]-raw[1],-50,50)
            variants["bounded_shift"]=raw+shift
            metrics={name:score(quad,reference) for name,quad in variants.items()}
            draw=ImageDraw.Draw(rgb)
            for name,color in (("raw","yellow"),("sfm","cyan"),("bounded_shift","magenta")):
                path=[tuple(p) for p in variants[name]]
                draw.line(path+path[:1],fill=color,width=2)
            record=dict(wall=wall["id"],reference=reference,terrain_m=ground,scores=metrics,
                        height_inputs={"mapped_terrain_range_m":[min(p[1] for p in wall["ground_profile"]),max(p[1] for p in wall["ground_profile"])],
                                       "camera_raw_y_m":sum(wall["base_m"])/2+1.65,
                                       "camera_terrain_plus_sfm_rig_y_m":ground+cameras[pid]["cam_height_m"]},
                        diagnostic_best=min(metrics,key=lambda k:metrics[k]["held_roof_px"]+metrics[k]["held_side_px"]))
            if pid == "3788059554801533":
                # The red neighbor masks the right hand endpoint in this view.
                # Freeze its nearest mapped corner under the raw pose before
                # testing the same corner against the translated projection.
                neighbor = inventory["osm/way/746447567"]
                control = np.array([727.0,360.0])
                corners = []
                default_y = sum(wall["base_m"])/2+1.65
                for edge in neighbor["walls"]:
                    nx,nz = edge["a_xz"]
                    segment = image_points([(nx,edge["base_m"][0],nz),(nx,edge["roof_m"],nz)],
                                           (x,default_y,z),v["crop_heading"],v["crop_fov"],size)
                    if not segment:
                        continue
                    a,b = np.array(segment)
                    if min(a[1],b[1]) <= control[1] <= max(a[1],b[1]):
                        apparent = a[0]+(b[0]-a[0])*(control[1]-a[1])/(b[1]-a[1])
                        corners.append((abs(apparent-control[0]),edge["id"],np.array(segment)))
                if corners:
                    delta,corner,seg = min(corners,key=lambda row:row[0])
                    corrected = seg+shift
                    qa = {"wall_corner":corner,"observed_px":control.tolist(),"raw_horizontal_error_px":float(delta)}
                    a,b = corrected
                    if min(a[1],b[1]) <= control[1] <= max(a[1],b[1]):
                        apparent = a[0]+(b[0]-a[0])*(control[1]-a[1])/(b[1]-a[1])
                        qa["translated_horizontal_error_px"] = abs(float(apparent-control[0]))
                    record["neighbor_control"] = qa
                    draw.line([tuple(p) for p in seg],fill="orange",width=2)
                    draw.line([tuple(p) for p in corrected],fill="purple",width=2)
                    draw.ellipse((control[0]-3,control[1]-3,control[0]+3,control[1]+3),fill="white")
            if "visible" in reference:
                lower = np.float32([[
                    ANNOTATIONS["746447658"]["sources"][pid][4],
                    ANNOTATIONS["746447658"]["sources"][pid][7],
                ]])
                unit = np.float32([[0,0],[0,1],[1,1],[1,0]])
                levels = {}
                for name in ("raw","terrain_height","roll_trial"):
                    transform = cv2.getPerspectiveTransform(variants[name].astype("f"),unit)
                    xy = cv2.perspectiveTransform(lower,transform)[0]
                    heights = [float(y*(wall["roof_m"]-np.interp(x,[0,1],wall["base_m"]))) for x,y in xy]
                    levels[name] = heights
                record["lower_sash_center_above_mapped_grade_m"] = levels
                ends=np.float32([[[p,360] for p in reference["visible"]]])
                transform=cv2.getPerspectiveTransform(raw.astype('f'),np.float32([[0,0],[0,1],[1,1],[1,0]]))
                interval=cv2.perspectiveTransform(ends,transform)[0,:,0]*wall["length_m"]
                record["apparent_visible_interval_m"]=interval.tolist()
                draw.line([tuple(pt) for pt in ends[0]],fill="lime",width=5)
            results[pid]=record
            rgb.save(dest/(pid+".jpg"))
    write(dest/"report.json",results)


if __name__=="__main__":
    run()
