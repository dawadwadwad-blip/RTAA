"""Matched capture groups for the Church Hill fallback and material comparisons."""
import argparse

import numpy as np
from shapely.geometry import LineString, Point, shape

from build_facades import capture
from facade_area import OUT, ROOT, read, write
from facade_batch_delivery import sheet
from prepare_richmond_free_drive import read_surface

DEST = OUT/"followups"
BATCH = OUT/"ten-building-batch"


def viewpoint(name, wall, side, footprints, terrain):
    a,b,n = [np.asarray(wall[key]) for key in ("a_xz","b_xz","outward_xz")]
    middle = (a+b)/2
    direction = (b-a)/np.linalg.norm(b-a)
    candidates = []
    for distance in (6,9,13,17,23,31):
        for obliqueness in (.9,.6,.3):
            at = middle+n*distance+direction*distance*side*obliqueness
            if any(p.distance(Point(at))<.7 for p in footprints):
                continue
            rays = [LineString([at,a+(b-a)*f+n*.05]) for f in (.1,.3,.5,.7,.9)]
            clear = sum(not any(poly.intersection(ray).length>.15 for poly in footprints) for ray in rays)
            width_cost = abs(distance-max(9,min(21,wall["length_m"]*.56)))*.17
            score = clear*2+obliqueness-width_cost
            candidates.append((score,at,clear))
    if not candidates:
        raise RuntimeError("No review position outside footprints for "+wall["id"])
    _,at,clear = max(candidates,key=lambda row:row[0])
    ground = terrain.height(at[0],-at[1])
    center_y = .58*max(wall["base_m"])+.42*wall["roof_m"]
    return {"name":name,"position":[float(at[0]),float(ground+1.65),float(at[1])],
            "target":[float(middle[0]),center_y,float(middle[1])],"fov":70,
            "wall_id":wall["id"],"shell_clear_rays":clear,"requested_side":side}


def build_views():
    registry = read(OUT/"world-pipeline/registry.json")
    gis = ROOT/"outputs/rva_gis"
    terrain = read_surface(gis,read(gis/"rva_gis_manifest.json"))
    polygons = [shape(r["footprint_xz"]) for r in read(OUT/"buildings.json")]
    def wall(bid,edge):
        return registry["walls"][f"osm/way/{bid}/ring/0/edge/{edge}"]
    blue = wall("746447658",0)
    painted = wall("371544517",2)
    brick = wall("252837453",5)
    commercial = wall("207771778",8)
    details = []
    for label,target in (("blue",blue),("commerce",commercial),("painted",painted),("brick",brick)):
        sides = (-1,1) if label in ("blue","commerce") else (1,)
        obliques = [viewpoint(f"{label}-side-{side}",target,side,polygons,terrain) for side in sides]
        details.extend(obliques)
        normal = target["outward_xz"]
        for variant,sign in (("sun",1),("shade",-1)):
            details.append(obliques[-1] | {"name":f"{label}-{variant}",
                                        "light_from":[sign*normal[0],.85,sign*normal[1]]})
    # Stand outside the two photographed faces of the commercial corner.
    corner = np.asarray(commercial["a_xz"])
    flank = wall("207771778",7)
    for index,scale in enumerate((.6,1.5)):
        offset = np.asarray(commercial["outward_xz"]) + np.asarray(flank["outward_xz"])*scale
        at = corner + offset/np.linalg.norm(offset)*23
        if any(p.distance(Point(at))<.5 for p in polygons):
            continue
        target = corner-offset*2.5
        details.append({"name":f"commerce-corner-{index+1}","position":[float(at[0]),terrain.height(at[0],-at[1])+1.65,float(at[1])],
                        "target":[float(target[0]),commercial["roof_m"]-3,float(target[1])],"fov":68})
    known = read(BATCH/"corner-review-views.json")
    details.extend(known)
    details.extend(row for row in read(BATCH/"fitted-oblique-views.json") if row["name"]=="roof-street")
    write(DEST/"details.json",details)
    return details


def run(render):
    views = build_views()
    if not render:
        return
    capture("hybrid","followups/after",DEST/"baseline-views.json")
    capture("photographic","followups/photo-mode",DEST/"baseline-views.json")
    capture("hybrid","followups/detail-hybrid",DEST/"details.json")
    capture("photographic","followups/detail-photo",DEST/"details.json")
    compose(views)


def compose(views):
    gallery = []
    original_sources = {r["building_id"]:r["candidates"] for r in read(BATCH/"ledger.json")}
    for view in read(DEST/"baseline-views.json"):
        file = view["name"]+".png"
        row = original_sources[view["building_id"]]
        gallery.append([(view["name"]+" | Mapillary",ROOT/row[0]["crop"] if row else None),
                        ("Start of batch",DEST/"before"/file),("Photo mode",DEST/"photo-mode"/file),
                        ("Updated hybrid",DEST/"after"/file)])
    sheet(gallery,DEST/"ten-building-comparison.jpg")
    material_sources = {
        "blue":"osm_way_746447658_1.jpg",
        "painted":"osm_way_371544517_0.jpg",
        "brick":"osm_way_252837453_0.jpg",
        "commerce":"osm_way_207771778_1.jpg",
    }
    light_rows = []
    for label,source in material_sources.items():
        row = [(f"{label} | cached source",OUT/"openfacades"/source)]
        row += [(key,DEST/"detail-hybrid"/f"{label}-{key}.png") for key in ("sun","shade")]
        light_rows.append(row)
    sheet(light_rows,DEST/"materials-light-and-shade.jpg")
    corners = [[(v["name"]+" | Photo mode",DEST/"detail-photo"/(v["name"]+".png")),
                ("Updated Hybrid",DEST/"detail-hybrid"/(v["name"]+".png"))]
               for v in views if v["name"].startswith(("commerce-side","commerce-corner","blue-side"))]
    sheet(corners,DEST/"oblique-comparisons.jpg")

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--render",action="store_true")
    run(parser.parse_args().render)
