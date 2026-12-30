"""Fit a footprint-aligned L-shaped lower roof against two measured plateaus."""
import numpy as np
from shapely import constrained_delaunay_triangles, set_precision
from shapely.affinity import affine_transform
from shapely.geometry import Polygon, box
from shapely.geometry.polygon import orient

from world_pipeline_core import fingerprint


def classify(points, stations):
    start, end, cross = stations
    x, y = points.T
    return (x >= end) | ((x >= start) & (y >= cross))


def score(prediction, lower):
    return [float(np.mean(prediction[lower])),
            float(np.mean(~prediction[~lower]))]


def fit_stations(points, lower):
    """Search half-metre stations, maximizing the poorer of the two recalls."""
    observed = points[lower]
    starts = np.arange(np.floor(observed[:,0].min())-2, np.median(observed[:,0]), .5)
    ends = np.arange(np.median(observed[:,0]), np.ceil(observed[:,0].max())+.5, .5)
    crosses = np.arange(np.floor(observed[:,1].min()), np.ceil(observed[:,1].max())+.5, .5)
    best = (-1., -1.)
    selected = None
    x, y = points.T
    cross_masks = y[None,:] >= crosses[:,None]
    for start in starts:
        for end in ends:
            predictions = (x>=end) | ((x>=start) & cross_masks)
            recalls = np.column_stack((predictions[:,lower].mean(1), (~predictions[:,~lower]).mean(1)))
            for index, values in enumerate(recalls):
                merit = (float(min(values)), float(values.mean()))
                if merit > best:
                    best, selected = merit, (float(start),float(end),float(crosses[index]))
    if selected is None:
        raise ValueError("No footprint-aligned roof seam fits the measured support")
    return selected


def apartment_plan(building, evidence, review):
    from church_hill_roof_segments import segment
    from roof_plane_proposals import propose

    footprint = Polygon(building["footprint_xz"]["coordinates"][0])
    if not footprint.is_valid or footprint.interiors:
        raise ValueError("Apartment roof review requires a valid single-ring footprint")
    a, b = [np.array(building["walls"][review["axis_edge"]][key]) for key in ("a_xz","b_xz")]
    axis = (b-a) / np.linalg.norm(b-a)
    across = np.array([-axis[1],axis[0]])
    basis = np.stack([axis, across],axis=1)
    origin = a
    groups = segment(evidence["registered_cells_xzy_m"],footprint)["groups"]
    high, low = groups[:2]
    if (min(high["cell_count"],low["cell_count"])<50 or
            any(g["slope_degrees"]>.5 or propose(g,footprint)["status"]!="preview" for g in (high,low))):
        raise ValueError("Apartment roof requires two well-supported level groups")
    floor, ceiling = low["median_y_m"],high["median_y_m"]
    if not (1.5 < ceiling-floor < 5 and 1 < building["roof_m"]-ceiling < 4 and
            floor > max(max(w["base_m"]) for w in building["walls"])+3):
        raise ValueError("Apartment plateau heights disagree with the reviewed shell")
    samples = np.asarray(high["cells_xzy_m"]+low["cells_xzy_m"])
    local = (samples[:,:2]-origin) @ basis
    is_low = np.arange(len(samples))>=high["cell_count"]
    parity = np.floor(samples[:,:2]/2).astype(int).sum(1)%2
    stations = fit_stations(local,is_low)
    holdouts = []
    for part in (0,1):
        train = parity==part
        held = fit_stations(local[train],is_low[train])
        recalls = score(classify(local[~train],held),is_low[~train])
        holdouts.append({"trained_on":part,"stations_m":held,"recall":recalls})
    recalls = score(classify(local,stations),is_low)
    if min(recalls)<.92 or min(min(row["recall"]) for row in holdouts)<.89:
        raise ValueError(f"Apartment split failed class recall: {recalls}, held-outs {holdouts}")
    if max(abs(holdouts[0]["stations_m"][i]-holdouts[1]["stations_m"][i]) for i in range(3))>4:
        raise ValueError("Apartment split exceeds 4 m alternating-cell disagreement")
    local_footprint = Polygon((np.array(footprint.exterior.coords)-origin)@basis)
    xmin,ymin,xmax,ymax = local_footprint.bounds
    start,end,cross = stations
    low_local = local_footprint.intersection(
        box(end,ymin-1,xmax+1,ymax+1).union(box(start,cross,end,ymax+1)))
    # Subtraction in the local frame avoids transform roundoff along the exterior.
    high_local = local_footprint.difference(low_local)
    if any(region.geom_type!="Polygon" or not region.is_valid or region.interiors
           for region in (high_local,low_local)):
        raise ValueError("Apartment seam produced disconnected or invalid roof")
    transform = [basis[0,0],basis[0,1],basis[1,0],basis[1,1],*origin]
    high_region = orient(set_precision(affine_transform(high_local,transform),.0001))
    low_region = orient(set_precision(affine_transform(low_local,transform),.0001))
    if not .12 <= low_region.area/footprint.area <= .55:
        raise ValueError("Apartment lower region area is implausible")
    if high_region.union(low_region).symmetric_difference(footprint).area>.003:
        raise ValueError("Roof plateaus do not tile the frozen footprint")
    # The photo-derived upper band's two street returns must remain fully high.
    from shapely.geometry import LineString
    front_edges = review["high_front_edges"]
    for edge in front_edges:
        wall = building["walls"][edge]
        if not high_region.buffer(.01).covers(LineString([wall["a_xz"],wall["b_xz"]])):
            raise ValueError("New roof seam would cut a reviewed street face")
    high_triangles = [list(part.exterior.coords)[:-1] for part in constrained_delaunay_triangles(high_region).geoms]
    if not high_triangles or abs(sum(Polygon(part).area for part in high_triangles)-high_region.area)>.003:
        raise ValueError("Upper cap triangulation failed")
    return {"high_triangles_xz":high_triangles,"building_id":building["id"],"prior_roof_m":building["roof_m"],"roof_m":floor,
            "high_roof_m":ceiling,"outline_xz":list(footprint.exterior.coords)[:-1],
            "high_boundary_xz":list(high_region.exterior.coords)[:-1],
            "low_boundary_xz":list(low_region.exterior.coords)[:-1],
            "area_m2":round(footprint.area,4),"high_area_m2":round(high_region.area,4),
            "source_ids":review["source_ids"],"review_note":review["review_note"],
            "high_front_edges":front_edges,"footprint_signature":fingerprint(building["footprint_xz"]),
            "support":{"stations_m":stations,"class_recall":recalls,"alternating_cells":holdouts,
                       "high_cells":high["cell_count"],"low_cells":low["cell_count"],
                       "all_roof_cells":len(evidence["registered_cells_xzy_m"]),
                       "low_area_m2":round(low_region.area,4)}}
