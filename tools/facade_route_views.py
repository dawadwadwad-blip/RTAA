"""Choose short, reproducible camera traversals on the local road network."""
import argparse

import numpy as np
from shapely.geometry import LineString, Point, shape

from build_rva_3d_blocks import Terrain
from facade_area import OUT, ROOT, read, write
from prepare_richmond_free_drive import shortest_path


def prepare(cold_approach=False, *, building_ids=None, output=None):
    network = read(ROOT/"outputs/development/cache/streets.json")["network"]
    nodes = {n["id"]: np.array(n["xz"]) for n in network["nodes"]}
    inventory = {b["id"]: b for b in read(OUT/"buildings.json")}
    batch = OUT/"ten-building-batch"
    origin = read(OUT/"area.json")["origin_grid_m_en"]
    gis = ROOT/"outputs/rva_gis"
    grid = read(gis/"rva_gis_manifest.json")["heightmap"]
    terrain = Terrain(grid,np.fromfile(gis/grid["raw_little_endian_uint16"],dtype="<u2").reshape(grid["size_px"][::-1]),np)
    roads = [e for e in network["edges"] if e["forward"] or e["backward"]]
    polygons = {key: shape(b["footprint_xz"]) for key,b in inventory.items()}
    routes=[]
    selected = {"746447658", "252837453", "266890325"} if building_ids is None else set(building_ids)
    for item in read(batch/"ledger.json"):
        key=item["building_id"]
        if key.split("/")[-1] not in selected:
            continue
        wall=next(w for w in inventory[key]["walls"] if w["id"]==item["camera_wall_id"])
        middle=(np.array(wall["a_xz"])+wall["b_xz"])/2
        normal=np.array(wall["outward_xz"])
        focus = middle + normal * 0.25
        obstacles = [p for k,p in polygons.items() if k != key and p.distance(Point(middle)) < 90]
        for mode in ("walk","drive"):
            options = []
            for edge in roads:
                a,b = nodes[edge["a"]],nodes[edge["b"]]
                if LineString([a,b]).distance(Point(middle)) > 65:
                    continue
                for direction,permitted in ((1,edge["forward"]),(-1,edge["backward"])):
                    if not permitted:
                        continue
                    origin_xz,destination = (a,b) if direction==1 else (b,a)
                    length = np.linalg.norm(destination-origin_xz)
                    if length < 8:
                        continue
                    tangent = (destination-origin_xz)/length
                    right = np.array([-tangent[1],tangent[0]])
                    distance = np.clip((middle-origin_xz)@tangent,0,length)
                    start,end = max(0,distance-18),min(length,distance+18)
                    offsets = [-edge["width_m"]/2-1.1,edge["width_m"]/2+1.1] if mode=="walk" else [edge["width_m"]*0.22]
                    for offset in offsets:
                        qualities = []
                        for station in np.linspace(start,end,9):
                            pos = origin_xz+tangent*station+right*offset
                            ray = LineString([pos,focus])
                            dist = max(ray.length,1)
                            facing = (pos-middle)@normal/dist
                            clear = facing>0 and not any(p.intersects(ray) for p in obstacles)
                            qualities.append(max(0,facing)/(1+abs(dist-18)/25) if clear else 0)
                        options.append((np.mean(qualities),edge,origin_xz,tangent,right,start,end,offset))
            if not options:
                continue
            score,edge,a,tangent,right,start,end,offset = max(options,key=lambda opt:opt[0])
            samples=[]
            for s in np.linspace(start,end,17):
                x,z=a+tangent*s+right*offset
                y=terrain.sample(*terrain.pixels(origin[0]+x,origin[1]-z))
                samples.append([x,y+(1.65 if mode=="walk" else 1.85),z])
            routes.append(dict(name=f"{key.split('/')[-1]}-{mode}",edge=edge["id"],street=edge["name"],
                               samples=samples,target=[middle[0],wall["roof_m"]-1.1 if key.endswith("252837453") else np.mean(wall["base_m"])+4,middle[1]],
                               visibility_score=score,speed_mps=2 if mode=="walk" else 8,length_m=end-start))
    if cold_approach:
        target_route = next(r for r in routes if r["name"]=="252837453-drive")
        target_edge = next(edge for edge in roads if edge["id"]==target_route["edge"])
        waypoint = target_edge["a"] if np.linalg.norm(nodes[target_edge["a"]]-target_route["samples"][0][::2]) < np.linalg.norm(nodes[target_edge["b"]]-target_route["samples"][0][::2]) else target_edge["b"]
        facade_index = read(ROOT/"godot/station_trial/assets/church_hill_facades/index.json")["chunks"]
        target = np.array(target_route["target"])[[0,2]]
        bounds = min((entry["bounds_xz"] for entry in facade_index if entry["variant"]=="Hybrid"),
                     key=lambda rect:np.linalg.norm(np.array(rect[:2])+np.array(rect[2:])/2-target))
        lo,hi = np.array(bounds[:2]),np.array(bounds[:2])+np.array(bounds[2:])
        alternatives = []
        for node,xz in nodes.items():
            if not 250 <= np.linalg.norm(xz-xz.clip(lo,hi)) <= 340:
                continue
            try:
                path = shortest_path(nodes,roads,node,waypoint)
            except ValueError:
                continue
            line = LineString([nodes[k] for k in path] + [p[::2] for p in target_route["samples"]])
            alternatives.append((line.length,node,path,line))
        distance,start,path,route = min(alternatives,key=lambda item:(item[0],item[1]))
        samples = []
        for step in np.linspace(0,1,181):
            pos = route.interpolate(float(step),normalized=True)
            y = terrain.sample(*terrain.pixels(origin[0]+pos.x,origin[1]-pos.y))
            samples.append([pos.x,y+1.85,pos.y])
        path_file = batch/"cold-approach-views.json"
        write(path_file,[dict(target_route,name="252837453-cold-approach",length_m=distance,
                                   samples=samples,start_node=start,waypoints=path)])
        return path_file
    path_file = output or batch/"route-views.json"
    write(path_file,routes)
    return path_file



if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture",choices=["procedural","photographic","hybrid"])
    parser.add_argument("--repeat",type=int,default=1)
    parser.add_argument("--fallback-range", type=float, help="Trial maximum fallback mesh range in metres")
    parser.add_argument("--label", default="sightline-routes")
    parser.add_argument("--cold-approach",action="store_true")
    args=parser.parse_args()
    view_file = prepare(args.cold_approach)
    if args.capture:
        from build_facades import godot
        for iteration in range(1,args.repeat+1):
            label=f"ten-building-batch/{args.label}-{args.capture}-{iteration}"
            godot(["--resolution","1280x720","--script","res://tools/capture_facade_routes.gd"],label,True,
                  {"RVA_FACADE_VIEWS":str(view_file),
                   "RVA_FACADE_MODE":args.capture,"RVA_FACADE_CAPTURE":str(OUT/label),
                   "RVA_FACADE_FALLBACK_RANGE":str(args.fallback_range or 0)})

