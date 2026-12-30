"""Bounded shared camera fitting, with independent building/held-out gates."""
import copy
import math

import numpy as np
from scipy.optimize import least_squares
from pyproj import Transformer

from world_pipeline_core import wall_signature


def project(points, camera, delta=(0, 0, 0, 0)):
    xyz = np.asarray(points, dtype=float) - (np.asarray(camera["position_xyz"]) + np.asarray(delta[:3]))
    yaw = math.radians(camera["heading_deg"] + delta[3])
    pitch = math.radians(5)
    forward = np.array([math.sin(yaw), 0, -math.cos(yaw)])
    right = np.array([math.cos(yaw), 0, math.sin(yaw)])
    up = np.array([0, 1, 0])
    depth = xyz @ (forward*math.cos(pitch) + up*math.sin(pitch))
    if np.any(depth <= .1):
        raise ValueError("Anchor is behind the camera")
    width, height = camera["size_wh"]
    focal = width / (2*math.tan(math.radians(camera["fov_deg"])/2))
    return np.column_stack(((width-1)/2 + focal*(xyz@right)/depth,
                            (height-1)/2 - focal*(xyz@(up*math.cos(pitch)-forward*math.sin(pitch)))/depth))


def solve_camera(camera, anchors, config):
    train = [a for a in anchors if a["role"] == "train"]
    held = [a for a in anchors if a["role"] == "heldout"]
    training_ids = {a["wall_id"].split("/ring/")[0] for a in train}
    held_ids = {a["wall_id"].split("/ring/")[0] for a in held}
    rules, bounds = config["rules"], config["pose_bounds"]
    if (len(train) < rules["min_training_anchors"] or
            len(training_ids) < rules["min_independent_buildings"] or not training_ids <= held_ids):
        return dict(status="needs_evidence", reason="independent_building_anchors_and_heldout_controls_required",
                    training_anchors=len(train), training_buildings=len(training_ids), heldout_buildings=len(held_ids))
    observed = np.asarray([a["image_xy"] for a in train])
    def residual(delta):
        return (project([a["world_xyz"] for a in train], camera, delta)-observed).ravel()
    limits = [bounds["translation_m"]]*3 + [bounds["heading_deg"]]
    fit = least_squares(residual, np.zeros(4), bounds=(-np.array(limits), limits), loss="soft_l1")
    controls = []
    for bid in sorted(held_ids):
        group = [a for a in held if a["wall_id"].split("/ring/")[0] == bid]
        xyz = [a["world_xyz"] for a in group]
        xy = np.asarray([a["image_xy"] for a in group])
        before = np.linalg.norm(project(xyz, camera)-xy, axis=1)
        after = np.linalg.norm(project(xyz, camera, fit.x)-xy, axis=1)
        controls.append(dict(building_id=bid, before_max_px=float(max(before)), after_max_px=float(max(after))))
    rank = int(np.linalg.matrix_rank(fit.jac, tol=1e-5))
    accepted = bool(fit.success and rank == 4 and all(
        r["after_max_px"] <= bounds["max_heldout_error_px"] and
        r["after_max_px"] <= r["before_max_px"]+rules["max_neighbor_regression_px"] for r in controls))
    return dict(status="accepted" if accepted else "rejected", reason="heldout_controls_pass" if accepted else
                "underconstrained_camera" if rank < 4 else "heldout_regression_or_absolute_error",
                delta_xyz_heading=fit.x.tolist(), controls=controls,
                fitted_parameter_rank=rank,
                training_rms_px=float(np.sqrt(np.mean(residual(fit.x)**2))),
                correction_kind="shared_physical_camera_translation_and_heading")


def align_block(alignment, buildings, area, reports, anchor_document, config):
    if anchor_document.get("schema") != "rva-block-anchors/1" or set(anchor_document) != {"schema", "anchors"}:
        raise ValueError("Expected rva-block-anchors/1")
    walls = {w["id"]:w for b in buildings for w in b["walls"]}
    views = {(r["building_id"], str(v["pid"])):v for r in reports["buildings"] for v in r["views"]}
    anchors = anchor_document["anchors"]
    required = {"source_id", "view_path", "wall_id", "world_xyz", "image_xy", "role", "reviewer", "evidence", "geometry_signature"}
    seen = set()
    for a in anchors:
        if set(a) != required or a["wall_id"] not in walls or a["role"] not in ("train", "heldout"):
            raise ValueError("Invalid block anchor")
        if not a["reviewer"] or not a["evidence"] or a["geometry_signature"] != wall_signature(walls[a["wall_id"]]):
            raise ValueError("Unreviewed or stale block anchor")
        if len(a["world_xyz"]) != 3 or len(a["image_xy"]) != 2 or not all(math.isfinite(n) for n in a["world_xyz"]+a["image_xy"]):
            raise ValueError("Invalid anchor coordinates")
        identity = (a["source_id"], a["view_path"], tuple(a["world_xyz"]))
        if identity in seen:
            raise ValueError("Duplicate train/heldout anchor")
        seen.add(identity)
    projection = Transformer.from_crs(4326, area["horizontal_epsg"], always_xy=True)
    output = copy.deepcopy(alignment)
    decisions, cameras = {}, {}
    for row in alignment["buildings"]:
        wall = walls[row["wall_id"]]
        for v in row["views"]:
            pid = v["source_id"]
            source = views[(row["building_id"], pid)]
            key = pid + "|" + source["path"]
            if key in cameras:
                continue
            east, north = projection.transform(source["lng"], source["lat"])
            # This is the existing provisional camera initialization. The fit
            # can correct it only when independent surveyed controls support it.
            from PIL import Image
            from facade_area import ROOT
            with Image.open(ROOT/source["path"]) as image:
                size = list(image.size)
            cameras[key] = dict(position_xyz=[east-area["origin_grid_m_en"][0], sum(wall["base_m"])/2+1.65,
                                              area["origin_grid_m_en"][1]-north],
                                heading_deg=source["crop_heading"], fov_deg=source["crop_fov"], size_wh=size)
            decisions[key] = solve_camera(cameras[key], [a for a in anchors if a["source_id"] == pid and a["view_path"] == source["path"]], config)
    if {a["source_id"]+"|"+a["view_path"] for a in anchors} - cameras.keys():
        raise ValueError("Anchor names a camera outside the frozen review batch")
    for row in output["buildings"]:
        wall = walls[row["wall_id"]]
        a, b = wall["a_xz"], wall["b_xz"]
        points = [[a[0],wall["base_m"][0],a[1]], [a[0],wall["roof_m"],a[1]],
                  [b[0],wall["roof_m"],b[1]], [b[0],wall["base_m"][1],b[1]]]
        for view in row["views"]:
            key = view["source_id"] + "|" + views[(row["building_id"],view["source_id"])]["path"]
            decision = decisions[key]
            view["block_registration_status"] = decision["status"]
            if decision["status"] == "accepted":
                view["provisional_wall_outline_px"] = project(points, cameras[key], decision["delta_xyz_heading"]).tolist()
    return output, dict(schema="rva-block-alignment/1", cameras=decisions, reviewed_anchor_count=len(anchors),
                        accepted_cameras=sum(d["status"] == "accepted" for d in decisions.values()),
                        shell_height_sources={b["id"]:b["height_source"] for b in buildings})
