"""Measure camera and neighbor evidence for the existing Church Hill scope."""
import math

import numpy as np
from shapely.geometry import LineString, Point, shape
from shapely.ops import nearest_points
from shapely.strtree import STRtree

from facade_area import OUT, ROOT, read, write
from prepare_richmond_free_drive import read_surface
from world_pipeline_core import wall_signature

WORLD = OUT/"world-pipeline"
BATCH = OUT/"ten-building-batch"
RESULTS = OUT/"followups"


def first_overlap(ray, polygon):
    hit = ray.intersection(polygon)
    if hit.is_empty or hit.length < 0.02:
        return None
    origin = Point(ray.coords[0])
    return origin.distance(nearest_points(origin,hit)[1])


class Footprints:
    def __init__(self, buildings):
        self.buildings = buildings
        self.polygons = [shape(building["footprint_xz"]) for building in buildings]
        self.spatial = STRtree(self.polygons)

    def overlap(self, ray, ignore=None):
        for index in self.spatial.query(ray,predicate="intersects"):
            building = self.buildings[index]
            if building["id"] == ignore:
                continue
            distance = first_overlap(ray,self.polygons[index])
            if distance is not None:
                yield (building,distance)


def evaluate_gap(wall, footprints):
    a,b,normal = (np.array(wall[k]) for k in ("a_xz","b_xz","outward_xz"))
    samples = []
    for station in np.linspace(.06,.94,12):
        point = a+(b-a)*station+normal*.003
        ray = LineString([point,point+normal*4])
        neighbor = min(footprints.overlap(ray,wall["building_id"]),key=lambda row:row[1],default=None)
        if neighbor is not None:
            building,distance = neighbor
            samples.append({"fraction":round(float(station),3),"gap_m":round(distance,4),"neighbor":building["id"]})
    gap = min((row["gap_m"] for row in samples),default=None)
    # Leave the majority of the mapped gap clear for the opposite facade and
    # its finish. A zero gap means the segment receives no added projection.
    return {"samples":samples,"minimum_sampled_gap_m":gap,
            "shallow_finish_budget_m":round(min(.4,gap*.35),4) if gap is not None else .4}


def road_visibility(wall, roads, footprints, terrain):
    a,b,n = (np.array(wall[k]) for k in ("a_xz","b_xz","outward_xz"))
    center = (a+b)*.5
    closest = []
    for edge,line in roads:
        if line.distance(Point(center)) > 65:
            continue
        for point in (line.interpolate(f,normalized=True) for f in np.linspace(0,1,max(2,math.ceil(line.length/8)+1))):
            at = np.array([point.x,point.y])
            distance = np.linalg.norm(at-center)
            if distance < 3 or distance > 65:
                continue
            frontality = (at-center)@n/distance
            if frontality < .15:
                continue
            eye = terrain.height(point.x,-point.y)+1.70
            station_y = max(wall["base_m"])
            levels = [station_y+(wall["roof_m"]-station_y)*row for row in (.3,.7)]
            views = []
            for fraction in (.14,.5,.86):
                target = a+(b-a)*fraction+n*.04
                ray = LineString([at,target])
                blockers = list(footprints.overlap(ray))
                for level in levels:
                    visible = True
                    for building,span in blockers:
                        entry = ray.interpolate(span)
                        elevation = eye+(level-eye)*(span/ray.length)
                        if terrain.height(entry.x,-entry.y)-.2 <= elevation <= building["roof_m"]+.1:
                            visible = False
                            break
                    views.append(visible)
            ratio = sum(views)/len(views)
            score = ratio*frontality/(1+abs(distance-21)/34)
            closest.append({"score":round(float(score),5),"rays_clear":sum(views),"rays":len(views),
                            "distance_m":round(float(distance),2),"road":edge["name"],"edge_id":edge["id"],
                            "position":[point.x,eye,point.y]})
    return {"candidate_positions":len(closest),"positions_with_clear_ray":sum(r["rays_clear"]>0 for r in closest),
            "best":sorted(closest,key=lambda c:(-c["score"],c["edge_id"],c["position"]))[:3]}


def run():
    registry = read(WORLD/"registry.json")
    buildings = read(OUT/"buildings.json")
    footprints = Footprints(buildings)
    network = read(ROOT/"outputs/development/cache/streets.json")["network"]
    nodes = {r["id"]:r["xz"] for r in network["nodes"]}
    roads = [(e,LineString([nodes[e["a"]],nodes[e["b"]]])) for e in network["edges"] if e["forward"] or e["backward"]]
    gis = ROOT/"outputs/rva_gis"
    terrain = read_surface(gis,read(gis/"rva_gis_manifest.json"))
    alignments = {r["wall_id"]:r for r in read(WORLD/"aligned-walls.json")["buildings"]}
    obstruction = read(BATCH/"obstruction-review/report.json")["views"]
    results = {}
    for key,wall in registry["walls"].items():
        if wall["building_id"] not in registry["scope_building_ids"] or wall["ring"]!=0:
            continue
        row = {"building_id":wall["building_id"],"length_m":wall["length_m"],"shared":wall["shared"],
               "street_facing":wall["street_facing"],"height_source":registry["buildings"][wall["building_id"]]["height_source"],
               "mapped_clearance":evaluate_gap(wall,footprints),"geometry_signature":wall_signature(wall)}
        if wall["street_facing"] and not wall["shared"]:
            row["roadside_visibility"] = road_visibility(wall,roads,footprints,terrain)
            row["candidate_groups"] = [
                {"source_id":v["pid"],"duplicate_ids":v["near_duplicate_ids"],"plan_clear_rays":sum(v["visibility"]),
                 "angular_samples_per_m":round(v["span_px"]/wall["length_m"],2),"frontality":v["frontality"]}
                for v in wall["view_groups"]
            ]
            row["reviewed_projections"] = [
                {"source_id":v["source_id"],"source_lists_mapped_edge":v["candidate_lists_wall"],
                 "overlay":v["overlay"],"obstruction_review":next(({
                     field:q[field] for field in ("class_bbox_fraction_of_available_pixels","projected_available_fraction",
                                                   "union_bbox_fraction_of_available_pixels") if field in q}
                     for q in obstruction if q["source_id"]==v["source_id"] and q["wall_id"]==key),None)}
                for v in alignments.get(key,{}).get("views",[])
            ]
            row["existing_treatment"] = "fitted" if wall["profile"] else "partial_photo" if wall["photo_intervals"] else "procedural"
        results[key] = row
    summary = {"schema":"rva-church-hill-wall-evidence/1","scope":registry["scope_building_ids"],"walls":results,
               "visibility_limits":"Sampled positions on the saved road graph, with mapped roof prisms. Foliage, cars and real roof elevation are unmeasured.",
               "pixel_limits":"Angular panorama samples per mapped metre. Image blur, occlusion and pose may reduce recoverable detail.",
               "street_walls":sum(w["street_facing"] and not w["shared"] for w in results.values())}
    write(RESULTS/"wall-evidence.json",summary)
    print(len(results),"outer walls,",summary["street_walls"],"street walls")

if __name__=="__main__":
    run()
