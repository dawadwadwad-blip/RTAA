"""Make bounded roof-plane previews from measured cell groups."""
import math
import numpy as np
from shapely import constrained_delaunay_triangles, union_all
from shapely.geometry import box


def propose(group, footprint, size=2):
    samples=np.asarray(group["cells_xzy_m"],dtype=float)
    if samples.ndim!=2 or samples.shape[1]!=3 or not np.isfinite(samples).all():
        raise ValueError("Invalid candidate roof samples")
    reasons=[]
    if len(samples)<12:
        reasons.append("fewer_than_12_cells")
    if group["plane_residual_p90_m"] is None or group["plane_residual_p90_m"]>.25:
        reasons.append("plane_residual_above_0.25m")
    if group["slope_degrees"] is None or group["slope_degrees"]>8:
        reasons.append("slope_above_8_degrees")
    grid=np.floor(samples[:,:2]/size).astype(int)
    parity=grid.sum(axis=1)%2
    fitted=[]
    for value in (0,1):
        branch=samples[parity==value]
        matrix=np.column_stack((branch[:,:2]-group["plane_origin_xz_m"],np.ones(len(branch))))
        plane,_,rank,_=np.linalg.lstsq(matrix,branch[:,2],rcond=None)
        if len(branch)<5 or rank<3:
            reasons.append("insufficient_split_support")
            break
        fitted.append(plane)
    disagreement=None
    if len(fitted)==2:
        all_points=np.column_stack((samples[:,:2]-group["plane_origin_xz_m"],np.ones(len(samples))))
        disagreement=float(np.quantile(abs(all_points@(fitted[0]-fitted[1])),.9))
        if disagreement>.25:
            reasons.append("split_planes_disagree")
    mask=union_all([box(x*size,z*size,(x+1)*size,(z+1)*size) for x,z in grid]).intersection(footprint)
    faces=[]
    if not reasons:
        origin=np.array(group["plane_origin_xz_m"])
        plane=np.array(group["plane_coefficients"])
        for triangle in constrained_delaunay_triangles(mask).geoms:
            coords=np.array(triangle.exterior.coords[:-1])
            heights=np.column_stack((coords-origin,np.ones(3)))@plane
            faces.append([[float(x),float(y),float(z)] for (x,z),y in zip(coords,heights,strict=True)])
        area=sum(abs(np.cross(np.subtract(t[1],t[0]),np.subtract(t[2],t[0]))[1])*.5 for t in np.array(faces))
        if not math.isclose(area,mask.area,abs_tol=.002):
            raise ValueError("Proposal triangles do not cover the sampled mask")
    return {"group_id":group["id"],"color":group["color"],"status":"preview" if not reasons else "hold",
            "reasons":sorted(set(reasons)),"area_m2":round(mask.area,3),
            "split_plane_p90_m":round(disagreement,4) if disagreement is not None else None,
            "triangles_xyz":faces,"boundary_status":"sample_cell_mask","gameplay_approved":False}
