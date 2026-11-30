"""Bound roof regions, close measured plane volumes and export review GLBs."""
from collections import Counter
import json
import math
import struct

import numpy as np
from shapely import constrained_delaunay_triangles, union_all
from shapely.geometry import Polygon, box
from shapely.geometry.polygon import orient


def audit(triangles):
    edges=Counter()
    directed=Counter()
    volume=0.
    for face in triangles:
        a,b,c=np.asarray(face)
        if np.linalg.norm(np.cross(b-a,c-a))<1e-7:
            raise ValueError("Degenerate fitted shell triangle")
        volume+=np.dot(a,np.cross(b,c))/6
        keys=[tuple(np.round(p,6)) for p in face]
        for i in range(3):
            a,b=keys[i],keys[(i+1)%3]
            edges[tuple(sorted((a,b)))]+=1
            directed[(a,b)]+=1
    return {"watertight":bool(edges) and all(count==2 for count in edges.values()),
            "consistent_winding":all(directed[(b,a)]==count for (a,b),count in directed.items()),
            "volume_m3":round(abs(float(volume)),4),"triangles":len(triangles)}


def fit(group, proposal, footprint, base_y, allow_envelope=True):
    if proposal["status"]!="preview":
        return {"group_id":group["id"],"status":"hold","reason":"plane_gate"}
    points=np.asarray(group["cells_xzy_m"])
    cells=np.floor(points[:,:2]/2).astype(int)
    mask=union_all([box(x*2,z*2,(x+1)*2,(z+1)*2) for x,z in cells]).intersection(footprint)
    # A bounded simplification removes sub-metre turns. Retain holes and compare
    # the candidate against the measured mask before generating geometry.
    region=mask.simplify(.35,preserve_topology=True).intersection(footprint)
    basis="simplified_sample_mask"
    # A convex envelope can replace scan-grid teeth when its displacement and
    # unsupported area stay bounded. Keep observed interior holes.
    envelope=mask.convex_hull.intersection(footprint)
    original_parts=list(mask.geoms) if mask.geom_type=="MultiPolygon" else [mask]
    holes=[Polygon(ring) for part in original_parts for ring in part.interiors]
    if holes:
        envelope=envelope.difference(union_all(holes))
    envelope_error=envelope.symmetric_difference(mask).area/max(mask.area,1)
    if allow_envelope and envelope_error<=.30 and envelope.hausdorff_distance(mask)<=2.5:
        region=envelope
        basis="bounded_convex_envelope"
    error=region.symmetric_difference(mask).area/max(mask.area,1)
    if error>.30 or region.hausdorff_distance(mask)>2.5:
        return {"group_id":group["id"],"status":"hold","reason":"boundary_drift"}
    origin=np.asarray(group["plane_origin_xz_m"])
    plane=np.asarray(group["plane_coefficients"])
    def height(xz):
        return float(np.dot(np.r_[np.asarray(xz)-origin,1],plane))
    pieces=list(region.geoms) if region.geom_type=="MultiPolygon" else [region]
    surfaces={"roof":[],"walls":[],"base":[]}
    for piece in pieces:
        if not isinstance(piece,Polygon) or not piece.is_valid:
            return {"group_id":group["id"],"status":"hold","reason":"invalid_region"}
        piece=orient(piece,sign=1)
        for tri in constrained_delaunay_triangles(piece).geoms:
            coords=list(orient(tri,sign=1).exterior.coords)[:3]
            roof=[[x,height([x,z]),z] for x,z in coords]
            if min(v[1] for v in roof)<base_y+2:
                return {"group_id":group["id"],"status":"hold","reason":"insufficient_headroom"}
            # CCW in XZ has downward world normal. Reverse the roof winding.
            surfaces["roof"].append(roof[::-1])
            surfaces["base"].append([[x,base_y,z] for x,z in coords])
        for ring in [piece.exterior,*piece.interiors]:
            coords=list(ring.coords)
            for a,b in zip(coords,coords[1:]):
                top_a=[a[0],height(a),a[1]];top_b=[b[0],height(b),b[1]]
                low_a=[a[0],base_y,a[1]];low_b=[b[0],base_y,b[1]]
                surfaces["walls"].extend([[low_a,top_a,top_b],[low_a,top_b,low_b]])
    try:
        quality=audit([face for faces in surfaces.values() for face in faces])
    except ValueError:
        if basis=="bounded_convex_envelope":
            return fit(group,proposal,footprint,base_y,False)
        return {"group_id":group["id"],"status":"hold","reason":"degenerate_boundary"}
    if not quality["watertight"] or not quality["consistent_winding"]:
        if basis=="bounded_convex_envelope":
            return fit(group,proposal,footprint,base_y,False)
        return {"group_id":group["id"],"status":"hold","reason":"open_edges"}
    return {"group_id":group["id"],"status":"fitted_review","color":group["color"],"surfaces":surfaces,
            "area_m2":round(region.area,3),"base_y_m":base_y,
            "boundary_area_error_fraction":round(error,6),"boundary_hausdorff_m":round(region.hausdorff_distance(mask),6),
            "quality":quality,"boundary_basis":basis,"gameplay_approved":False}


def export_glb(path, shells, origin_xz):
    blob=bytearray();views=[];accessors=[];primitives=[]
    for material,key in enumerate(("roof","walls","base")):
        faces=[face for shell in shells for face in shell["surfaces"][key]]
        if not faces:
            continue
        positions=np.asarray(faces,dtype=np.float32).reshape(-1,3)
        positions[:,0]-=origin_xz[0];positions[:,2]-=origin_xz[1]
        triangles=positions.reshape(-1,3,3)
        normal=np.cross(triangles[:,1]-triangles[:,0],triangles[:,2]-triangles[:,0])
        normal/=np.linalg.norm(normal,axis=1)[:,None]
        normals=np.repeat(normal,3,axis=0).astype("<f4")
        attributes={}
        for name,values in (("POSITION",positions.astype("<f4")),("NORMAL",normals)):
            start=len(blob);blob.extend(values.tobytes())
            views.append({"buffer":0,"byteOffset":start,"byteLength":values.nbytes,"target":34962})
            accessor={"bufferView":len(views)-1,"componentType":5126,"count":len(values),"type":"VEC3"}
            if name=="POSITION":
                accessor.update(min=values.min(0).tolist(),max=values.max(0).tolist())
            accessors.append(accessor);attributes[name]=len(accessors)-1
        primitives.append({"attributes":attributes,"material":material})
    colors=[[.24,.27,.28,1],[.50,.30,.23,1],[.2,.2,.2,1]]
    doc={"asset":{"version":"2.0","generator":"RVA measured roof review"},
         "buffers":[{"byteLength":len(blob)}],"bufferViews":views,"accessors":accessors,
         "materials":[{"pbrMetallicRoughness":{"baseColorFactor":c,"metallicFactor":0,"roughnessFactor":.85}} for c in colors],
         "meshes":[{"primitives":primitives}],"nodes":[{"mesh":0,"translation":[origin_xz[0],0,origin_xz[1]]}],
         "scenes":[{"nodes":[0]}],"scene":0,"extras":{"review_only":True,"units":"metres","axes":"east_up_south"}}
    header=json.dumps(doc,separators=(",",":")).encode()
    header+=b" "*((-len(header))%4);blob+=b"\0"*((-len(blob))%4)
    path.write_bytes(struct.pack("<III",0x46546c67,2,28+len(header)+len(blob))+
                     struct.pack("<I4s",len(header),b"JSON")+header+
                     struct.pack("<I4s",len(blob),b"BIN\0")+blob)
