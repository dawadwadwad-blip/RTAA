"""Keep repeatable wall-review cameras above the cooked terrain and outside buildings."""
import math

import numpy as np
from shapely.geometry import LineString, Point, shape


EYE_HEIGHT_M = 1.65
CAMERA_CLEARANCE_M = 0.45


def prepare_review_views(views, ledger, buildings, surface):
    polygons = {row["id"]:shape(row["footprint_xz"]) for row in buildings}
    shells = {row["id"]:row for row in buildings}
    collision = {key:polygon.buffer(CAMERA_CLEARANCE_M) for key,polygon in polygons.items()}
    walls = {row["building_id"]:row["camera_wall_id"] for row in ledger}
    repaired = []
    for original in views:
        view = dict(original)
        x,y,z = original["position"]
        original_ground = float(surface.height(x,-z))
        inside = sorted(key for key,p in collision.items() if p.covers(Point(x,z)))
        issues = []
        if y-original_ground < 1.0:
            issues.append("below pedestrian height")
        if inside:
            issues.append("inside footprint clearance")
        if not issues:
            repaired.append(view | {"camera_review":"retained","ground_clearance_m":y-original_ground})
            continue
        key = original["building_id"]
        wall = next(w for w in shells[key]["walls"] if w["id"]==walls[key])
        center = (np.asarray(wall["a_xz"])+wall["b_xz"])*0.5
        normal = np.asarray(wall["outward_xz"])
        tangent = np.array([normal[1],-normal[0]])
        neighbors = [p for bid,p in polygons.items() if bid!=key and p.distance(Point(center))<60]
        preferred = np.array([x,z])
        sight_end = center+normal*0.05
        half_fov = math.radians(view.get("fov",67)/2)
        horizontal_tan = math.tan(half_fov)
        if not view.get("horizontal_fov",False):
            horizontal_tan *= 16/9
        minimum_depth = min(48,0.60*wall["length_m"]/horizontal_tan)
        desired = max(float(np.linalg.norm(preferred-center)),minimum_depth)
        candidates = []
        for depth in sorted({8.,12.,16.,20.,25.,30.,38.,48.,float(np.clip(desired,8,48))}):
            for sideways in (0.,-0.35,0.35,-0.7,0.7,-1.0,1.0):
                pos = center+(normal+sideways*tangent)*depth
                if any(p.covers(Point(pos)) for p in collision.values()):
                    continue
                # A clear plan-view ray is conservative about low fences and vegetation.
                ray = LineString([pos,sight_end])
                if any(p.intersection(ray).length>0.1 for p in neighbors):
                    continue
                tight_framing = max(0,minimum_depth-depth)
                move_cost = np.linalg.norm(pos-preferred)
                candidates.append((move_cost+abs(depth-desired)*0.35+tight_framing*3,pos))
        if not candidates:
            repaired.append(view | {"camera_review":"blocked","original_issues":issues,
                                     "original_footprints":inside})
            continue
        _, pos = min(candidates,key=lambda row:row[0])
        elevation = float(surface.height(pos[0],-pos[1]))
        target_y = float(wall["roof_m"]-0.46*(wall["roof_m"]-max(wall["base_m"])))
        repaired.append(view | {"position":[float(pos[0]),elevation+EYE_HEIGHT_M,float(pos[1])],
                                "target":[float(center[0]),target_y,float(center[1])],
                                "camera_review":"repositioned_on_visible_side",
                                "ground_clearance_m":EYE_HEIGHT_M,"original_issues":issues,
                                "original_footprints":inside,"original_position":original["position"]})
    return repaired
