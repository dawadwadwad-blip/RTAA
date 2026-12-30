"""Fit candidate opening centers from hand-read anchors in cached street crops."""
import argparse

import cv2
import numpy as np

from facade_area import OUT, ROOT, read, write


OBSERVATIONS = read(ROOT / "data/facade_observations.json")
if OBSERVATIONS.get("schema") != "rva-facade-observations/1":
    raise ValueError("Expected the versioned facade observation library")
for key, observation in OBSERVATIONS["buildings"].items():
    count = len(observation["row_fractions"])
    if (not count or observation["family"] not in ("siding", "metal_upper") or
            len(observation["sizes_m"]) != count or not observation["sources"] or
            any(len(points) != count for points in observation["sources"].values())):
        raise ValueError("Inconsistent facade observations: " + key)
    for points in observation["sources"].values():
        if np.asarray(points).shape != (count,2) or not np.isfinite(points).all():
            raise ValueError("Invalid source pixel anchors: " + key)
    if (not all(0 < y < 1 for y in observation["row_fractions"]) or
            np.asarray(observation["sizes_m"]).shape != (count,2) or
            not np.isfinite(observation["sizes_m"]).all() or np.min(observation["sizes_m"]) <= .14):
        raise ValueError("Invalid template dimensions: " + key)
    for group in observation.get("stack_groups",[]) + observation.get("size_groups",[]):
        if not group or any(not isinstance(index,int) or not 0 <= index < count for index in group):
            raise ValueError("Invalid opening group: " + key)
ANNOTATIONS = {key.split("/")[-1]: value for key,value in OBSERVATIONS["buildings"].items()}
if len(ANNOTATIONS) != len(OBSERVATIONS["buildings"]):
    raise ValueError("Ambiguous OSM way/relation IDs in facade observations")
DETAIL_LINES = OBSERVATIONS["detail_lines"]


def profile_evidence(profile, views):
    intervals, pipes, evidence = [], [], {}
    for view in views:
        pid = view["source_id"]
        lines = DETAIL_LINES.get(pid, {})
        if not lines:
            continue
        matrix = np.array(view["matrix"])
        scale = np.array([view["width_m"],view["height_m"]])/(np.array(view["raster_wh"])-1)
        measured = {}
        for key,pixels in lines.items():
            xy = cv2.perspectiveTransform(np.float32([pixels]),matrix)[0]*scale
            xy[:,1] = view["height_m"]-xy[:,1]
            measured[key] = xy.round(3).tolist()
        if "downspout" in measured:
            intervals.append([p[0] for p in measured["visible"]])
            pipes.append(np.mean([p[0] for p in measured["downspout"]])-view["width_m"]/2)
        elif "band_base" in measured and "cornice" in measured:
            left,right = measured["band_base"]
            # The crop cuts the next opening. The supported run stops at the
            # last measured masonry transition point, not the footprint end.
            intervals.append([min(left[0],measured["cornice"][0][0]),right[0]])
        vertical = []
        for item in view["rectified"]["matches"]:
            x0,y0,x1,y1 = item["box"]
            vertical.append({"opening":item["reference"],"sill_m":round(view["height_m"]-y1*scale[1],3),
                             "lintel_m":round(view["height_m"]-y0*scale[1],3)})
        evidence[pid] = {"lines_from_wall_a_m":measured,"apparent_opening_levels":vertical}
    if intervals:
        profile["visible_interval_from_a_m"] = [round(max(0,max(a for a,b in intervals)),3),
                                                round(min(view["width_m"],min(b for a,b in intervals)),3)]
        profile["confidence"] = {"opening_order":"reviewed","metric_dimensions":"inferred",
                                 "independent_viewpoints":2 if pipes else 1,"far_endpoint":"unresolved"}
        profile["roof_treatment"] = "visible_level_cornice" if pipes else "metal_band"
    if pipes:
        profile["downspout_x_m"] = round(float(np.median(pipes)),3)
        profile["downspout_cross_view_spread_m"] = round(float(np.ptp(pipes)),3)
    return evidence


def fit(report, evaluation=(), building=None):
    profiles = {}
    observations = {}
    for row in report["buildings"]:
        if building and row["building_id"] != building:
            continue
        annotation = ANNOTATIONS.get(row["building_id"].split("/")[-1])
        if not annotation:
            continue
        estimates = []
        used_sources = []
        for view in row["views"]:
            source = view["source_id"]
            if source not in annotation["sources"]:
                continue
            projected = np.float32(view["provisional_wall_outline_px"])
            unit_wall = np.float32([[0, 0], [0, 1], [1, 1], [1, 0]])
            matrix = cv2.getPerspectiveTransform(projected, unit_wall)
            anchors = np.float32([annotation["sources"][source]])
            estimates.append(cv2.perspectiveTransform(anchors, matrix)[0])
            used_sources.append(source)
        if len(estimates) != len(annotation["sources"]):
            raise ValueError(f"Missing annotated camera for {row['wall_id']}")
        samples = np.asarray(estimates)
        x = np.median(samples[:, :, 0], axis=0)
        spread = np.ptp(samples[:, :, 0], axis=0) * row["mapped_width_m"]
        if min(x) <= 0 or max(x) >= 1:
            raise ValueError(f"Anchor outside mapped wall: {row['wall_id']}")
        # Template dimensions and reviewed grouping live beside source anchors,
        # so another supported house is a data change, not another code branch.
        heights = annotation["row_fractions"]
        sizes = annotation["sizes_m"]
        profiles[row["wall_id"]] = {
            "family": annotation["family"],
            "source_ids": used_sources,
            "dimension_status": "inferred",
            "openings": [
                {"x_m": round(float((fraction - 0.5) * row["mapped_width_m"]), 3),
                 "row_fraction": height, "size_m": list(size),
                 "cross_view_x_spread_m": round(float(delta), 3)}
                for fraction, height, size, delta in zip(x, heights, sizes, spread, strict=True)
            ],
        }
        observations[row["wall_id"]] = {
            "source_anchor_px": annotation["sources"],
            "projected_anchor_uv": np.round(samples, 4).tolist(),
            "source_limit": ("Near-duplicate views; spread cannot establish accuracy."
                             if annotation["family"] == "metal_upper"
                             else "Relative x constrained by two views; far edge and return remain occluded."),
        }
        for index, opening in enumerate(profiles[row["wall_id"]]["openings"]):
            measurements = []
            for view in evaluation:
                if view["wall_id"] != row["wall_id"] or view["source_id"] not in used_sources:
                    continue
                w,h = view["raster_wh"]
                for match in view["rectified"]["matches"]:
                    if match["reference"] != index:
                        continue
                    left,top,right,bottom = match["box"]
                    if min(left,top,w-right,h-bottom) < 3:
                        continue
                    measurements.append([(right-left)*view["width_m"]/w,(bottom-top)*view["height_m"]/h])
            if len(measurements) < 2:
                continue
            samples_m = np.asarray(measurements)
            for axis in (0,1):
                median = float(np.median(samples_m[:,axis]))
                if np.ptp(samples_m[:,axis]) <= 0.15 * median and 0.25 <= median <= 2.6:
                    opening["size_m"][axis] = round(median,3)
                    opening.setdefault("detector_supported_axes",[]).append(("width","height")[axis])
            opening["detector_size_estimates_m"] = samples_m.round(3).tolist()
        if annotation["family"] == "metal_upper":
            profiles[row["wall_id"]]["corner_treatment"] = {
                "frontage": row["wall_id"].rsplit("/",1)[0]+"/0",
                "return": row["wall_id"].rsplit("/",1)[0]+"/4",
                "visual_reference": "User street reference, July 2023 and August 2021",
                "dimension_status": "Inferred modules, existing OSM shell and terrain",
            }
        if annotation["family"] == "siding":
            openings = profiles[row["wall_id"]]["openings"]
            # A planar fit routinely exaggerates vertical taper. The same sash
            # style recurs at all five tall openings and at both square openings.
            for indices in annotation.get("stack_groups", []):
                center = float(np.median([openings[i]["x_m"] for i in indices]))
                for index in indices:
                    opening = openings[index]
                    opening["uncorrected_x_m"] = opening["x_m"]
                    opening["x_m"] = round(center,3)
            for indices in annotation.get("size_groups", []):
                template = np.array(sizes[indices[0]])
                detected = np.median([o["size_m"] for o in (openings[i] for i in indices)],axis=0)
                dimensions = np.clip(detected,template * 0.90,template * 1.15)
                if indices in annotation.get("square_groups", []):
                    dimensions = np.repeat(np.mean(dimensions),2)
                for index in indices:
                    openings[index]["size_m"] = dimensions.round(3).tolist()
                    openings[index]["size_fit"] = "shared_style_with_template_bounds"
            if "foundation" in annotation:
                profiles[row["wall_id"]]["foundation"] = annotation["foundation"]
        evidence = profile_evidence(profiles[row["wall_id"]], [v for v in evaluation if v["wall_id"]==row["wall_id"]])
        if evidence:
            profiles[row["wall_id"]]["view_registration"] = [
                {"source_id":v["source_id"],"crop_to_rectified_pixels":v["matrix"],"raster_wh":v["raster_wh"],
                 "wall_size_m":[v["width_m"],v["height_m"]],"projection_status":"provisional"}
                for v in evaluation if v["wall_id"]==row["wall_id"]
            ]
            observations[row["wall_id"]]["architectural_measurements"] = evidence
        profiles[row["wall_id"]]["source_credits"] = [
            {"source_id":v["source_id"],"creator":v["creator"],"url":v["source_url"],"license":v["license"]}
            for v in row["views"] if v["source_id"] in used_sources
        ]
    expected = sum(1 for row in report["buildings"] if row["building_id"].split("/")[-1] in ANNOTATIONS
                   and (not building or row["building_id"] == building))
    if len(profiles) != expected:
        raise ValueError("Some annotated walls were absent from the alignment report")
    return profiles, observations


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--update-profiles", action="store_true", help="Write the profiles consumed by Godot")
    parser.add_argument("--detector-report", help="Use the evaluated rectified detections from this run")
    args = parser.parse_args()
    batch = OUT / "ten-building-batch"
    report = read(batch / "wall-alignment/report.json")
    profiles, observations = fit(report, read(args.detector_report) if args.detector_report else ())
    write(batch / "opening-fit.json", {"profiles": profiles, "observations": observations})
    if args.update_profiles:
        write(ROOT / "godot/station_trial/tools/facade_opening_profiles.json", profiles)
