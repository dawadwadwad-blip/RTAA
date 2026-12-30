"""Make a conservative visual roof volume from agreeing adjacent measured wall bands."""
import math

import numpy as np
from shapely import contains_xy
from shapely.geometry import Polygon, shape

from facade_area import OUT, ROOT, read
from world_pipeline_core import fingerprint, wall_signature

EVIDENCE = OUT/"roof-evidence/roof-report.json"
AUTHOR = ROOT/"data/church_hill_roof_reviews.json"


def largest_component(stations):
    remaining = {tuple(station) for station in stations}
    best = 0
    while remaining:
        reached = [remaining.pop()]
        for x,z in reached:
            for other in ((x+1,z),(x-1,z),(x,z+1),(x,z-1)):
                if other in remaining:
                    remaining.remove(other)
                    reached.append(other)
        best = max(best,len(reached))
    return best


def corner_faces(building, edges):
    by_number = {w["edge"]:w for w in building["walls"] if w["ring"]==0}
    if len(edges)!=2 or len(set(edges))!=2 or not set(edges)<=by_number.keys():
        raise ValueError("A roof corner requires two existing outer walls")
    incoming,outgoing = (by_number[edge] for edge in edges)
    if incoming["shared"] or outgoing["shared"] or math.dist(incoming["b_xz"],outgoing["a_xz"])>.06:
        raise ValueError("The roof faces must meet at a nonshared mapped corner")
    a,c,b = map(np.array,(incoming["a_xz"],incoming["b_xz"],outgoing["b_xz"]))
    u,v = a-c,b-c
    if abs(np.dot(u,v)/(np.linalg.norm(u)*np.linalg.norm(v)))>.06:
        raise ValueError("The front-block template requires a near right angle")
    return incoming,outgoing,Polygon([a,c,b,a+v])


def shorter_shell(building, evidence, review):
    band = evidence.get("roof_band") or {}
    ground = evidence.get("ground_control") or {}
    top = evidence.get("registered_median_roof_m")
    if (evidence["gate"] != "passes_single_band" or top is None or
            evidence["inset_cell_coverage_estimate"] < .70 or band.get("cell_count", 0) < 24 or
            band.get("spread_m", math.inf) > .40 or (band.get("split_delta_m") is None) or
            band["split_delta_m"] > .12 or ground.get("spread_m", math.inf) > .45 or
            abs(top - band["median_m"] - ground["dem_minus_lidar_m"]) > .002 or
            abs(evidence["baseline_roof_m"] - building["roof_m"]) > .002 or
            not 1.0 <= building["roof_m"] - top <= 12.0):
        return None
    footprint = shape(building["footprint_xz"])
    # The baseline uses a separate flat top for each polygon. Enable only
    # single-ring shells with enough headroom above all mapped wall bases.
    if (footprint.geom_type != "Polygon" or len(footprint.interiors) or not footprint.is_valid or
            any(wall["ring"] != 0 or top < max(wall["base_m"]) + 2.1 for wall in building["walls"])):
        return None
    shutter = [wall for wall in building["walls"] if wall["edge"] == review.get("shutter_edge")
               and wall.get("street_facing") and not wall["shared"] and wall["length_m"] >= 6]
    if "shutter_edge" in review and len(shutter) != 1:
        raise ValueError("Reviewed shutter must match a street-facing wall with clearance")
    return {
        "shutter_wall_id": shutter[0]["id"] if shutter else None,
        "building_id": building["id"], "footprint_signature": evidence["footprint_signature"],
        "outline_xz": [list(p) for p in footprint.exterior.coords[:-1]],
        "area_m2": round(footprint.area, 4), "roof_m": top, "prior_roof_m": building["roof_m"],
        "source_ids": review["source_ids"], "review_note": review["review_note"],
        "support": {"roof_band": band, "ground_control": ground,
                    "inset_cell_coverage_estimate": evidence["inset_cell_coverage_estimate"]}
    }


def plan(buildings, scope, observations, reviews, terrain_sha, blue_survey=None, school_survey=None, grace_survey=None,
         old_bellevue_survey=None):
    if observations.get("schema")!="rva-church-hill-roof-evidence/1" or reviews.get("schema")!="rva-church-hill-roof-reviews/1":
        raise ValueError("Unsupported roof evidence or review schema")
    if observations["scope"]!=sorted(scope) or observations["terrain_manifest_sha256"]!=terrain_sha:
        raise ValueError("Roof evidence does not match the frozen terrain and scope")
    observed = {row["building_id"]:row for row in observations["buildings"]}
    if len(observed)!=len(observations["buildings"]) or set(observed)!=set(scope):
        raise ValueError("Roof evidence must contain each frozen building once")
    inventory = {b["id"]:b for b in buildings if b["id"] in scope}
    assignments = {}
    decisions = []
    for review in reviews["reviews"]:
        bid = review["building_id"]
        if bid in assignments or bid not in inventory or len(set(review["source_ids"]))<2 or not review["review_note"]:
            raise ValueError("Roof plan requires a unique, in-scope, reviewed target")
        if review.get("visual_grid_rows") not in range(2,8) or not isinstance(review.get("short_base_glazing"),bool):
            raise ValueError("Roof frontage review requires the observed row pattern")
        assignments[bid] = review
    lower = {}
    for review in reviews.get("lower_reviews", []):
        bid = review["building_id"]
        if bid in assignments or bid in lower or bid not in inventory or not review["review_note"]:
            raise ValueError("Shorter roof requires a unique reviewed building inside the frozen scope")
        if not review["source_ids"]:
            raise ValueError("Shorter roof must record the street reference used for frontage review")
        lower[bid] = review
    split_reviews = {review["building_id"]:review for review in reviews.get("split_reviews",[])}
    if (len(split_reviews)!=len(reviews.get("split_reviews",[])) or
            not split_reviews.keys()<=inventory.keys() or split_reviews.keys() & (lower.keys()|assignments.keys())):
        raise ValueError("Split roof requires a unique building inside the frozen scope")
    blue_review = reviews.get("blue_roof_review")
    if blue_review:
        blue_id = blue_review["building_id"]
        if blue_survey is None or blue_id not in inventory or blue_id in lower or blue_id in assignments or blue_id in split_reviews:
            raise ValueError("Blue-house roof requires its frozen report and a unique review")
    school_review = reviews.get("school_roof_review")
    if school_review:
        from church_hill_school_roof import BUILDING_ID as school_id
        if (school_survey is None or school_review["building_id"] != school_id or school_id not in inventory
                or school_id in lower or school_id in assignments or school_id in split_reviews
                or len(set(school_review["source_ids"])) < 2):
            raise ValueError("School roof requires current evidence and a unique in-scope review")
    grace_review = reviews.get("grace_roof_review")
    if grace_review:
        from church_hill_grace_roof import BUILDING_ID as grace_id
        if (grace_survey is None or grace_review["building_id"] != grace_id or grace_id not in inventory
                or grace_id in lower or grace_id in assignments or grace_id in split_reviews
                or len(set(grace_review["source_ids"])) < 2):
            raise ValueError("East Grace roof requires current evidence and a unique in-scope review")
    old_bellevue_review = reviews.get("old_bellevue_roof_review")
    if old_bellevue_review:
        from church_hill_old_bellevue import BUILDING_ID as old_bellevue_id
        if (old_bellevue_survey is None or old_bellevue_review["building_id"] != old_bellevue_id
                or old_bellevue_id not in inventory or old_bellevue_id in (lower.keys() | assignments.keys() | split_reviews.keys())
                or len(set(old_bellevue_review["source_ids"])) < 2):
            raise ValueError("Old Bellevue roof requires current evidence and a unique in-scope review")
    additions = []
    replacements = []
    raises = []
    for bid, evidence in sorted(observed.items()):
        original = inventory[bid]
        if evidence["footprint_signature"]!=fingerprint(original["footprint_xz"]):
            decisions.append({"building_id":bid,"status":"hold","reason":"footprint_changed"})
            continue
        if old_bellevue_review and bid == old_bellevue_id:
            from church_hill_old_bellevue import plan as old_bellevue_plan
            record = old_bellevue_plan(original, evidence, old_bellevue_survey, old_bellevue_review)
            replacements.append(record)
            decisions.append({"building_id": bid, "status": "approved_hybrid_measured_three_level_roof",
                              "support": record["support"]})
            continue
        if grace_review and bid == grace_id:
            from church_hill_grace_roof import plan as grace_plan
            record = grace_plan(original, evidence, grace_survey, grace_review)
            raises.append(record)
            decisions.append({"building_id": bid, "status": "approved_hybrid_measured_hipped_roof",
                              "roof_delta_m": round(record["roof_m"] - original["roof_m"], 3),
                              "support": record["support"]})
            continue
        if school_review and bid == school_id:
            from church_hill_school_roof import plan as school_plan
            record = school_plan(original, evidence, school_survey, school_review)
            raises.append(record)
            decisions.append({"building_id": bid, "status": "approved_hybrid_measured_school_roof",
                              "roof_delta_m": round(record["roof_m"] - original["roof_m"], 3),
                              "support": record["support"]})
            continue
        if blue_review and bid == blue_id:
            from church_hill_blue_roof import BUILDING_ID, plan as blue_roof_plan
            if bid != BUILDING_ID or not blue_review["source_ids"]:
                raise ValueError("Blue-house roof review lacks matching attribution")
            record = blue_roof_plan(original,evidence,blue_survey,blue_review)
            replacements.append(record)
            decisions.append({"building_id":bid,"status":"approved_hybrid_four_section_replacement",
                              "support":record["support"],"end_roof_y_m":record["roof_m"]})
            continue
        if bid in split_reviews:
            from church_hill_apartment_roof import apartment_plan
            record = apartment_plan(original,evidence,split_reviews[bid])
            replacements.append(record)
            decisions.append({"building_id":bid,"status":"approved_hybrid_two_level_replacement",
                              "roof_delta_m":round(record["high_roof_m"]-original["roof_m"],3),
                              "lower_roof_y_m":record["roof_m"],"support":record["support"]})
            continue
        if bid in lower:
            replacement = shorter_shell(original, evidence, lower[bid])
            if replacement is None:
                decisions.append({"building_id": bid, "status": "hold", "reason": "shorter_shell_evidence_insufficient"})
            else:
                replacements.append(replacement)
                decisions.append({"building_id": bid, "status": "approved_hybrid_visual_replacement",
                                  "roof_delta_m": round(replacement["roof_m"] - original["roof_m"], 3)})
            continue
        review = assignments.get(bid)
        if review is None:
            reason = "downward_change_requires_new_shell" if evidence["gate"]=="passes_single_band" and (evidence["delta_above_base_shell_m"] or 0)<-.6 else "mixed_or_unreviewed_roof_geometry"
            decisions.append({"building_id":bid,"status":"hold","reason":reason,
                              "baseline_delta_m":evidence["delta_above_base_shell_m"],"evidence_gate":evidence["gate"]})
            continue
        first,second,footprint = corner_faces(original,review["front_edges"])
        expected = shape(original["footprint_xz"])
        if not footprint.is_valid or expected.buffer(.003).intersection(footprint).area < footprint.area*.998:
            decisions.append({"building_id":bid,"status":"hold","reason":"corner_volume_exceeds_mapped_footprint"})
            continue
        face_stats = [evidence["near_wall_roof_bands"].get(w["id"]) for w in (first,second)]
        if (not evidence["ground_control"] or evidence["ground_control"]["spread_m"]>.65 or
                any(not stat or stat["cell_count"]<18 or stat["spread_m"]>.85 or
                    stat["split_delta_m"] is None or stat["split_delta_m"]>.25 for stat in face_stats)):
            decisions.append({"building_id":bid,"status":"hold","reason":"near_wall_roof_bands_unstable"})
            continue
        medians = [stat["registered_median_m"] for stat in face_stats]
        if abs(medians[0]-medians[1])>.45:
            decisions.append({"building_id":bid,"status":"hold","reason":"corner_bands_disagree"})
            continue
        cells = np.asarray(evidence["registered_cells_xzy_m"])
        inside = contains_xy(footprint,cells[:,0],cells[:,1])
        roof_y = float(np.median(medians))
        supported = inside & (abs(cells[:,2]-roof_y)<=.75)
        support_fraction = int(supported.sum())/max(int(inside.sum()),1)
        connected = largest_component(np.floor(cells[supported,:2]/observations["roof_cell_m"]).astype(int))
        expected_cells = footprint.buffer(-.70).area / observations["roof_cell_m"]**2
        rear = (~inside)&(cells[:,2]<roof_y-.75)
        if (support_fraction<.84 or connected<expected_cells*.70 or
                int(rear.sum())<12 or not .8<=roof_y-original["roof_m"]<=16):
            decisions.append({"building_id":bid,"status":"hold","reason":"independent_front_block_support_insufficient",
                              "support_fraction":support_fraction,"connected_cells":connected,"expected_cells":expected_cells})
            continue
        audit = {"matching_fraction":round(support_fraction,4),"connected_cells":connected,
                 "sampled_cells":int(inside.sum()),"lower_rear_cells_outside_block":int(rear.sum()),
                 "area_m2":round(footprint.area,3),"near_wall_medians_m":medians}
        additions.append({"building_id":bid,"footprint_signature":evidence["footprint_signature"],
                          "boundary_xz":[list(p) for p in footprint.exterior.coords[:-1]],"roof_m":round(roof_y,3),
                          "prior_roof_m":original["roof_m"],"front_wall_ids":[first["id"],second["id"]],
                          "front_wall_signatures":[wall_signature(w) for w in (first,second)],
                          "source_ids":review["source_ids"],"support":audit,
                          "grid_base_m":round(max(*first["base_m"],*second["base_m"]),3),"visual_grid_rows":review["visual_grid_rows"],
                          "short_base_glazing":review["short_base_glazing"]})
        decisions.append({"building_id":bid,"status":"approved_hybrid_visual_corner","roof_delta_m":round(roof_y-original["roof_m"],3),
                          "review_note":review["review_note"],"support":audit})
    return {"schema":"rva-church-hill-visual-roofs/1","scope":sorted(scope),"visual_only":True,
            "additions":additions,"replacements":replacements,"raised_roofs":raises,"decisions":decisions,
            "source":observations["source"],"terrain_manifest_sha256":terrain_sha}


if __name__=="__main__":
    from facade_area import write
    registry = read(OUT/"world-pipeline/registry.json")
    evidence = read(EVIDENCE)
    reviews = read(AUTHOR)
    survey = read(OUT/"blue-roof/fine-cells.json") if reviews.get("blue_roof_review") else None
    school = read(OUT/"school-roof/fine-survey.json") if reviews.get("school_roof_review") else None
    grace = read(OUT/"grace-roof/fine-survey.json") if reviews.get("grace_roof_review") else None
    old_bellevue = read(OUT/"old-bellevue-roof/fine-survey.json") if reviews.get("old_bellevue_roof_review") else None
    planned = plan(read(OUT/"buildings.json"),registry["scope_building_ids"],evidence,reviews,
                   evidence["terrain_manifest_sha256"],survey,school,grace,old_bellevue)
    write(OUT/"roof-evidence/plan-preview.json",planned)
    for decision in planned["decisions"]:
        print(decision)
