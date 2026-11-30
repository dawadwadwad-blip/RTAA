"""Join the existing geographic snapshot, walls, cameras, and review identities."""
from shapely.geometry import LineString, Point
from shapely.ops import nearest_points

from world_pipeline_core import fingerprint, wall_signature


def build_registry(area, buildings, ledger, streets, fixture, profiles, photos):
    if area["axis_order"] != ["east", "up", "south"] or area["horizontal_epsg"] != 26918:
        raise ValueError("Expected the current Godot metre coordinate contract")
    selected = [r["building_id"] for r in ledger]
    if len(selected) != len(set(selected)):
        raise ValueError("Duplicate batch building")
    indexed = {b["id"]: b for b in buildings}
    if not set(selected) <= indexed.keys():
        raise ValueError("Batch contains a building outside the acquired inventory")
    nodes = {r["id"]: r["xz"] for r in streets["network"]["nodes"]}
    edges = [(e, LineString([nodes[e["a"]], nodes[e["b"]]])) for e in streets["network"]["edges"]]
    camera_rows = {r["building_id"]: r for r in fixture["buildings"]}
    photographed = {r["wall_id"]: r for r in photos}
    result, walls, frontages = {}, {}, {}
    for bid, building in sorted(indexed.items()):
        wall_ids = []
        for wall in building["walls"]:
            wid = wall["id"]
            if wid in walls:
                raise ValueError("Duplicate wall identity: " + wid)
            wall_ids.append(wid)
            groups = next((w["groups"] for w in camera_rows.get(bid, {}).get("walls", [])
                           if w["wall"]["id"] == wid), [])
            endpoints = sorted([wall["a_xz"], wall["b_xz"]])
            wall_record = dict(wall, building_id=bid, geometry_signature=wall_signature(wall),
                               physical_wall_key=fingerprint([bid, endpoints]),
                               source_image_ids=sorted({pid for g in groups for pid in [g["pid"],*g.get("near_duplicate_ids",[])]}),
                               view_groups=groups, profile=profiles.get(wid),
                               profile_signature=fingerprint(profiles.get(wid)),
                               photo_intervals=[photographed[wid]["s_clip"]] if wid in photographed else [])
            walls[wid] = wall_record
            if not wall["street_facing"] or wall["shared"]:
                continue
            line = LineString([wall["a_xz"], wall["b_xz"]])
            mid = line.interpolate(.5, normalized=True)
            candidates = []
            for edge, road in edges:
                point = nearest_points(mid, road)[1]
                direction = [point.x-mid.x, point.y-mid.y]
                if sum(v*n for v,n in zip(direction, wall["outward_xz"])) <= 0:
                    continue
                candidates.append((point.distance(mid), edge["id"], edge, point))
            if not candidates:
                continue
            distance, eid, edge, point = min(candidates, key=lambda x: x[:2])
            fid = wid + "/frontage"
            frontages[fid] = dict(id=fid, wall_id=wid, building_id=bid, street_edge_id=eid,
                                  street_name=edge["name"], road_width_m=edge["width_m"],
                                  road_center_near_xz=[point.x, point.y],
                                  centerline_distance_m=round(distance, 3),
                                  length_m=wall["length_m"], relation_status="inferred_from_existing_graph",
                                  entrance={"status":"unknown", "position_xz":None})
        result[bid] = dict(id=bid, in_batch=bid in selected, wall_ids=wall_ids,
                          footprint_signature=fingerprint(building["footprint_xz"]),
                          height_m=building["height_m"], height_source=building["height_source"],
                          height_status="inferred" if building["height_source"] == "district_default" else "source_tag",
                          address={k:v for k,v in building["tags"].items() if k.startswith("addr:")},
                          source_geometry=building["source_geometry"])
    return dict(schema="rva-world-registry/1", coordinate_contract={
        "horizontal_epsg":26918, "axis_order":["east","up","south"], "units":"metres",
        "origin_grid_m_en":area["origin_grid_m_en"], "origin_elevation_m":area["origin_elevation_m"],
        "vertical_reference":"saved GIS snapshot; no new datum transformation"},
        source_snapshot_sha256=area["source_manifest_sha256"], scope_building_ids=selected,
        buildings=result, walls=walls, frontages=frontages,
        cameras=fixture["cameras"], observations={r["building_id"]:r for r in ledger})
