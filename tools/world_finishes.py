"""Resolve reviewed facade finishes against the current model and adjacent shells."""
from church_hill_followup_evidence import Footprints, evaluate_gap

STYLES = {"plain_brick","painted_block","siding_return","commercial_grid"}


def plan_finishes(registry, buildings, document):
    if document.get("schema") != "rva-church-hill-finish-review/1":
        raise ValueError("Unsupported finish review schema")
    scope = set(registry["scope_building_ids"])
    reviews = document["reviews"]
    identities = [r["building_id"] for r in reviews]
    if len(identities) != len(scope) or set(identities) != scope:
        raise ValueError("Finish reviews must cover exactly the frozen Church Hill batch")
    footprints = Footprints(buildings)
    decisions, held = {}, []
    for review in reviews:
        building = registry["buildings"][review["building_id"]]
        if not review["basis"] or not review["review"] or not set(review["source_ids"]) <= registry["cameras"].keys():
            raise ValueError("Finish review lacks available evidence")
        for edge, choice in review["walls"].items():
            style = choice["style"]
            wall_id = building["id"]+"/ring/0/edge/"+edge
            if style not in STYLES or wall_id not in building["wall_ids"]:
                raise ValueError("Unsupported finish or wall: "+wall_id)
            wall = registry["walls"][wall_id]
            if choice["geometry_signature"] != wall["geometry_signature"]:
                held.append({"wall_id":wall_id,"reason":"mapped_wall_changed"})
                continue
            if wall["shared"]:
                raise ValueError("Cannot add a finish on shared wall: "+wall_id)
            if style=="commercial_grid" and len(review["source_ids"])<2:
                raise ValueError("Commercial grid requires reviewed corner evidence")
            if "dark_coping" in choice and (choice["dark_coping"] is not True or style != "painted_block"
                                            or not review["source_ids"]):
                raise ValueError("Dark coping requires a reviewed painted masonry wall: "+wall_id)
            gap = evaluate_gap(wall,footprints)
            budget = min(.18, gap["shallow_finish_budget_m"])
            decisions[wall_id] = {"style":style,"projection_budget_m":budget,"minimum_sampled_gap_m":gap["minimum_sampled_gap_m"],
                                  "geometry_signature":wall["geometry_signature"],"source_ids":review["source_ids"],
                                  "basis":review["basis"],"dimensions":"inferred"}
            if choice.get("dark_coping"):
                decisions[wall_id]["dark_coping"] = True
    return {"schema":"rva-church-hill-finishes/1","scope":sorted(scope),"decisions":decisions,"held":held,"reviews":reviews}
