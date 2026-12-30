"""Segment cached roof samples and prepare the ten-building offline inspection catalog."""
import argparse
import math
from pathlib import Path
import shutil

import numpy as np
from shapely import contains_xy, union_all
from shapely.geometry import box, shape

from facade_area import OUT, ROOT, read, write
from world_pipeline_core import digest, fingerprint

DEST = OUT/"roof-segments"
ASSETS = ROOT/"godot/station_trial/assets/church_hill_facades"
COLORS = ["e7a748","66bbcc","c48bdd","7ec481","e58176","8e9ee0"]


def segment(cells, footprint, size=2.0, tolerance=.55):
    points = np.asarray(cells, dtype=float)
    if points.ndim!=2 or points.shape[1]!=3 or not len(points) or not np.isfinite(points).all():
        raise ValueError("Expected finite roof samples in X,Z,Y order")
    if not contains_xy(footprint.buffer(.01),points[:,0],points[:,1]).all():
        raise ValueError("Roof cell median falls outside the frozen footprint")
    grid = np.floor(points[:,:2]/size).astype(int)
    lookup = {tuple(key):index for index,key in enumerate(grid)}
    if len(lookup)!=len(points):
        raise ValueError("Multiple medians in the same roof grid cell")
    remaining = set(range(len(points)))
    groups = []
    while remaining:
        seed = min(remaining)
        remaining.remove(seed)
        connected = [seed]
        for index in connected:
            x,z = grid[index]
            for key in ((x-1,z),(x+1,z),(x,z-1),(x,z+1)):
                other = lookup.get(key)
                if other in remaining and abs(points[index,2]-points[other,2]) <= tolerance:
                    remaining.remove(other)
                    connected.append(other)
        groups.append(sorted(connected))
    groups.sort(key=lambda indices:(-len(indices),indices[0]))
    results = []
    for index,indices in enumerate(groups):
        sample = points[indices]
        origin = np.mean(sample[:,:2],axis=0)
        matrix = np.column_stack((sample[:,:2]-origin,np.ones(len(sample))))
        coefficients,_,rank,_ = np.linalg.lstsq(matrix,sample[:,2],rcond=None)
        residual = sample[:,2]-matrix@coefficients
        parity = grid[indices].sum(axis=1)%2
        split = [sample[parity==p,2] for p in (0,1)]
        spread = float(np.quantile(sample[:,2],.9)-np.quantile(sample[:,2],.1))
        mask = union_all([box(x*size,z*size,(x+1)*size,(z+1)*size) for x,z in grid[indices]]).intersection(footprint)
        useful = len(sample)>=8 and rank==3
        results.append({"id":index,"color":COLORS[index%len(COLORS)],"cells_xzy_m":sample.tolist(),
            "cell_count":len(sample),"sampled_area_m2":round(mask.area,3),
            "median_y_m":round(float(np.median(sample[:,2])),3),"p10_p90_spread_m":round(spread,3),
            "plane_origin_xz_m":origin.tolist(),"plane_coefficients":coefficients.tolist(),
            "slope_degrees":round(math.degrees(math.atan(np.linalg.norm(coefficients[:2]))),3) if rank==3 else None,
            "plane_residual_p90_m":round(float(np.quantile(abs(residual),.9)),3) if rank==3 else None,
            "split_median_delta_m":round(abs(float(np.median(split[0])-np.median(split[1]))),3) if min(map(len,split))>=3 else None,
            "status":"reviewable_samples" if useful else "sparse_samples"})
    covered = sum(group["sampled_area_m2"] for group in results)
    return {"groups":results,"sampled_fraction":round(min(1,covered/footprint.area),4),
            "uncovered_area_m2":round(max(0,footprint.area-covered),3)}


def build(residual_path=None, tobacco_study_path=None):
    report_path = OUT/"roof-evidence/roof-report.json"
    report = read(report_path)
    registry = read(OUT/"world-pipeline/registry.json")
    terrain = ROOT/"outputs/rva_gis/rva_gis_manifest.json"
    if report["scope"]!=sorted(registry["scope_building_ids"]) or report["terrain_manifest_sha256"]!=digest(terrain):
        raise ValueError("Roof survey scope or terrain is stale")
    buildings = {b["id"]:b for b in read(OUT/"buildings.json")}
    views = {v["building_id"]:v for v in read(OUT/"followups/baseline-views.json")}
    ledger = {row["building_id"]:row for row in read(OUT/"ten-building-batch/ledger.json")}
    reviews = {r["building_id"]:r for r in read(ASSETS/"visual_roofs.json")["decisions"]}
    residuals = read(residual_path) if residual_path else None
    residual_rows = {}
    if residuals:
        if (residuals["scope"] != report["scope"] or residuals["source"]["survey_sha256"] != digest(report_path)
                or residuals["source"]["plan_sha256"] != digest(ASSETS/"visual_roofs.json")):
            raise ValueError("Roof residuals are stale for this inspection catalog")
        residual_rows = {row["building_id"]: row for row in residuals["buildings"]}
    study = read(tobacco_study_path) if tobacco_study_path else None
    if study and (study.get("schema") != "rva-tobacco-roof-study/1" or study.get("status") != "review_only"
                  or residual_path is None or study["audit_sha256"] != digest(residual_path)
                  or study["roof_plan_sha256"] != digest(ASSETS/"visual_roofs.json")):
        raise ValueError("ATC review study is stale or is outside the inspection workflow")
    references = ASSETS/"review"
    references.mkdir(exist_ok=True)
    rows = []
    for observed in report["buildings"]:
        bid = observed["building_id"]
        building = buildings[bid]
        if observed["footprint_signature"]!=fingerprint(building["footprint_xz"]):
            raise ValueError("Roof survey footprint is stale for "+bid)
        result = segment(observed["registered_cells_xzy_m"],shape(building["footprint_xz"]))
        useful = [g for g in result["groups"] if g["status"]=="reviewable_samples"]
        from roof_plane_proposals import propose
        proposals = [propose(group,shape(building["footprint_xz"])) for group in result["groups"]]
        from fitted_roof_shells import fit, export_glb
        base_y = min(min(w["base_m"]) for w in building["walls"])-.10
        shells = [fit(group,proposal,shape(building["footprint_xz"]),base_y)
                  for group,proposal in zip(result["groups"],proposals,strict=True)]
        accepted = [shell for shell in shells if shell["status"]=="fitted_review"]
        model_dir = OUT/"fitted-roofs/models"
        model_dir.mkdir(parents=True,exist_ok=True)
        if accepted:
            center = shape(building["footprint_xz"]).centroid
            export_glb(model_dir/(bid.replace("/","_")+".glb"),accepted,[center.x,center.y])
        elif (model_dir/(bid.replace("/","_")+".glb")).exists():
            (model_dir/(bid.replace("/","_")+".glb")).unlink()
        source = ledger[bid]["candidates"]
        texture = ""
        attribution = {}
        if source:
            original = ROOT/source[0]["crop"]
            target = references/(bid.replace("/","_")+".jpg")
            shutil.copy2(original,target)
            texture = "res://"+target.relative_to(ROOT/"godot/station_trial").as_posix()
            camera = registry["cameras"][source[0]["source_id"]]
            creator = camera.get("creator",{}).get("username","Mapillary contributor")
            attribution = {"creator":creator,"image_id":source[0]["source_id"],"url":"https://www.mapillary.com/app/?pKey="+source[0]["source_id"],
                           "credit":creator+" via Mapillary, CC BY-SA 4.0","crop_sha256":digest(original)}
        label = "Bellevue School" if bid == "osm/way/266890325" else building["tags"].get(
            "name", building["tags"].get("addr:housenumber", "") + " " + building["tags"].get("addr:street", bid))
        rows.append({"building_id":bid,"label":label,
            "outline_xz":building["footprint_xz"]["coordinates"][0],"prior_roof_m":building["roof_m"],
            "registered_roof_m":observed["registered_median_roof_m"],"ground_control":observed["ground_control"],
            "geometry_status":reviews[bid]["status"],"whole_footprint_gate":observed["gate_reasons"],
            "review_priority":round(abs(observed["delta_above_base_shell_m"] or 0)*max(1,len(useful)),3),
            "fitted_shells":shells,"proposals":proposals,"useful_group_count":len(useful),"street_view":views[bid],"texture":texture,"attribution":attribution,**result})
        if residuals:
            measurement = residual_rows[bid]
            if measurement["footprint_signature"] != observed["footprint_signature"]:
                raise ValueError("Roof residual footprint is stale for " + bid)
            rows[-1]["residual_review"] = {key: measurement[key] for key in (
                "cell_counts", "ground_stable", "baseline", "playable", "patches", "preview_xzy_residual_m")}
        if study and study["candidate_patches"] and bid == study["building_id"]:
            if study["footprint_signature"] != observed["footprint_signature"]:
                raise ValueError("ATC review geometry diverged from the captured footprint")
            rows[-1]["plateau_review"] = {key: study[key] for key in (
                "candidate_patches", "hold_groups", "fit_in_proposed_patches", "patch_area_m2", "remaining_footprint_m2")}
    catalog = {"schema":"rva-roof-review/1","scope":report["scope"],"source":report["source"],"evidence_sha256":digest(report_path),
               "terrain_manifest_sha256":digest(terrain),"cell_size_m":2,"height_join_tolerance_m":.55,"buildings":rows,
               "limits":"Connected samples support inspection. Cell squares approximate sampled area. Roof edges, chimneys and exact planes require review."}
    if residuals:
        catalog["residual_review"] = {key: residuals[key] for key in (
            "schema", "cell_size_m", "tolerance_m", "edge_margin_m", "neighbor_margin_m", "source", "limits")}
        catalog["residual_review"]["audit_sha256"] = digest(residual_path)
    if study and study["candidate_patches"]:
        catalog["plateau_review"] = {"building_id": study["building_id"], "study_sha256": digest(tobacco_study_path),
                                     "status": study["status"], "limits": study["limits"]}
    write(ASSETS/"roof_review.json",catalog)
    write(DEST/"queue.json",[{"building_id":r["building_id"],"priority":r["review_priority"],"groups":r["useful_group_count"],
                             "status":r["geometry_status"]} for r in sorted(rows,key=lambda r:(r["geometry_status"]!="hold",-r["review_priority"],r["building_id"]))])
    return catalog


def sheet(catalog):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig,axes = plt.subplots(2,5,figsize=(17,8),layout="constrained")
    for ax,row in zip(axes.flat,catalog["buildings"],strict=True):
        ring=np.array(row["outline_xz"])
        ax.plot(*ring.T,color="#333333",lw=.8)
        for group in row["groups"]:
            points=np.array(group["cells_xzy_m"])
            ax.scatter(points[:,0],points[:,1],c="#"+group["color"],s=10 if group["status"]=="reviewable_samples" else 3)
        ax.set_title(row["building_id"]+"\n"+str(row["useful_group_count"])+" groups / "+str(round(row["sampled_fraction"]*100))+"% sampled",fontsize=9)
        ax.set_aspect("equal");ax.invert_yaxis();ax.tick_params(labelsize=6)
    fig.savefig(DEST/"ten-building-survey.png",dpi=145)
    plt.close(fig)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sheet",action="store_true")
    parser.add_argument("--residual-audit", type=Path, help="Join an existing compatible fine-roof audit")
    parser.add_argument("--tobacco-study", type=Path, help="Join the matching ATC roof proposal study")
    args=parser.parse_args()
    data=build(args.residual_audit, args.tobacco_study)
    if args.sheet:
        sheet(data)
    print("Prepared",len(data["buildings"]),"offline roof inspections")
