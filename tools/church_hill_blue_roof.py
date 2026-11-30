"""Rebuild a measured stepped roof from cached LAZ and the existing wall footprint."""
import numpy as np
from shapely import constrained_delaunay_triangles, contains_xy, set_precision
from shapely.affinity import affine_transform
from shapely.geometry import box, shape, Polygon

from build_church_hill_roof_evidence import cells, decode, DEST
from facade_area import OUT, read
from world_pipeline_core import digest, fingerprint

BUILDING_ID = "osm/way/746447658"
GRID_M = .5


def frame(building):
    wall = building["walls"][0]
    origin = np.array(wall["a_xz"])
    axis = np.array(wall["b_xz"])-origin
    axis /= np.linalg.norm(axis)
    basis = np.stack((axis,[-axis[1],axis[0]]),axis=1)
    return origin,basis


def extract(building, observation):
    source = read(DEST/"source-lock.json")
    paths = [DEST/"noaa"/tile["file"] for tile in source["tiles"]]
    if not all(digest(path)==tile["sha256"] for path,tile in zip(paths,source["tiles"],strict=True)):
        raise ValueError("Blue-house source tiles differ from the NOAA lock")
    footprint = shape(building["footprint_xz"])
    point_cloud,_ = decode(paths,footprint.buffer(4).bounds,read(OUT/"area.json")["origin_grid_m_en"])
    roof = point_cloud[6]
    inside = contains_xy(footprint.buffer(-.30),roof[:,0],roof[:,1])
    raw = roof[inside]
    origin,basis = frame(building)
    offset = observation["ground_control"]["dem_minus_lidar_m"]
    cell_medians = cells(np.c_[(raw[:,:2]-origin)@basis,raw[:,2]+offset],GRID_M)
    return {"cells":np.round(cell_medians,4).tolist(),"raw_points":len(raw),"grid_m":GRID_M,
            "footprint_signature":fingerprint(building["footprint_xz"]),
            "source_hashes":[row["sha256"] for row in source["tiles"]]}


def fit_bands(points):
    # Intermediate heights at the three seams represent mixed returns.
    # The rear-most strip has a distinct high band with uncertain ownership.
    front = points[(points[:,1]>-2.25)&(points[:,1]<.8)]
    bands = [(34,36.4,0,4),(41.4,41.9,1,16),(41.95,42.75,11,26),(35,36,23,28)]
    support = [front[(front[:,2]>=y0)&(front[:,2]<=y1)&(front[:,0]>=x0)&(front[:,0]<=x1)]
               for y0,y1,x0,x1 in bands]
    # The shallow first roof includes higher returns at its back edge.
    # The exposed end datum comes from the coherent street-side surface.
    support[0] = support[0][support[0][:,1]>-1.70]
    if min(map(len,support))<12:
        raise ValueError("A blue-house roof band has too few occupied cells")
    seams = [(left[:,0].max()+right[:,0].min())/2 for left,right in zip(support,support[1:])]
    if not 1.8<seams[0]<3.3 or not 12<seams[1]<15 or not 23<seams[2]<26:
        raise ValueError("Roof seam falls outside the measured transition")
    fits=[]
    for index,band in enumerate(support):
        x = band[:,0]
        z = band[:,2]
        rate,intercept = np.polyfit(x,z,1) if index==2 else (0,float(np.median(z)))
        error = float(np.quantile(abs(z-rate*x-intercept),.9))
        if error>.21 or not 0<=rate<.09:
            raise ValueError("Blue-house roof band is too noisy")
        # Compare alternating along-wall stations so scan density cannot
        # support a seam from only one half of the station grid.
        parity = np.floor(x/GRID_M).astype(int)%2
        if min(int((parity==0).sum()),int((parity==1).sum()))<4:
            raise ValueError("Not enough alternating stations")
        delta = abs(float(np.median((z-rate*x)[parity==0])-np.median((z-rate*x)[parity==1])))
        if delta>.18:
            raise ValueError("Alternating blue-house stations disagree")
        fits.append({"rate":float(rate),"intercept":float(intercept),"p90_m":round(error,4),
                     "cells":len(band),"split_residual_delta_m":round(delta,4)})
    return seams,fits


def plan(building, evidence, survey, review):
    if survey["footprint_signature"]!=evidence["footprint_signature"]:
        raise ValueError("Stale blue-house fine evidence")
    origin,basis=frame(building)
    outline=building["footprint_xz"]["coordinates"][0]
    footprint=shape(building["footprint_xz"])
    local=Polygon((np.array(outline)-origin)@basis)
    points=np.asarray(survey["cells"])
    seams,fits=fit_bands(points)
    xmin,ymin,xmax,ymax=local.bounds
    cuts=[xmin-1,*seams,xmax+1]
    transform=[basis[0,0],basis[0,1],basis[1,0],basis[1,1],*origin]
    regions=[]
    for index,fit in enumerate(fits):
        region=local.intersection(box(cuts[index],ymin-1,cuts[index+1],ymax+1))
        if region.geom_type!="Polygon" or not region.is_valid or region.interiors:
            raise ValueError("Roof sections are not simple footprint polygons")
        regions.append(region)

    def height(index, station):
        return fits[index]["rate"]*station+fits[index]["intercept"]

    base = min(height(i,cuts[i]) for i in range(len(fits)))
    if not 2.1<base-max(max(w["base_m"]) for w in building["walls"]) or not 1<building["roof_m"]-base<12:
        raise ValueError("Blue-house end roof does not fit the base walls")

    def xyz(xz,y):
        world = np.asarray(xz) @ basis.T+origin
        return [round(float(world[0]),5),round(float(y),5),round(float(world[1]),5)]

    surfaces=[]
    eaves=[]
    for index,region in enumerate(regions):
        frozen=set_precision(affine_transform(region,transform),.00001)
        roof = []
        for triangle in constrained_delaunay_triangles(frozen).geoms:
            face=[]
            for x,z in list(triangle.exterior.coords)[:3]:
                station = ((np.array([x,z])-origin)@basis)[0]
                face.append([x,round(height(index,station),5),z])
            roof.append(face)
        walls=[]
        for a,b in zip(region.exterior.coords,list(region.exterior.coords)[1:]):
            if np.linalg.norm(np.asarray(a)-b)<.0001:
                continue
            neighbor = index-1 if index>0 and abs(a[0]-cuts[index])<.001 and abs(b[0]-cuts[index])<.001 else None
            if index<3 and abs(a[0]-cuts[index+1])<.001 and abs(b[0]-cuts[index+1])<.001:
                neighbor=index+1
            low_a,low_b=(base,base) if neighbor is None else (height(neighbor,a[0]),height(neighbor,b[0]))
            high_a,high_b=height(index,a[0]),height(index,b[0])
            if min(high_a-low_a,high_b-low_b)>.005:
                walls.append([xyz(a,low_a),xyz(a,high_a),xyz(b,high_b),xyz(b,low_b)])
        surfaces.append({"roof":roof,"walls":walls,"area_m2":round(region.area,5)})
        eaves.append([round(height(index,x),3) for x in (max(cuts[index],xmin),min(cuts[index+1],xmax))])
    if abs(sum(r.area for r in regions)-footprint.area)>.003:
        raise ValueError("Blue-house sections do not cover the frozen footprint")
    return {"building_id":building["id"],"outline_xz":outline[:-1],"roof_m":round(base,5),
            "prior_roof_m":building["roof_m"],"area_m2":round(footprint.area,4),"blue_surfaces":surfaces,
            "front_start_m":round(seams[0],5),"front_roof_m":round(height(1,0),5),
            "source_ids":review["source_ids"],"review_note":review["review_note"],
            "footprint_signature":survey["footprint_signature"],"raw_points":survey["raw_points"],
            "survey_hash":fingerprint(survey),"support":{"seams_m":seams,"bands":fits,"eaves_y_m":eaves,
                      "rear_strip_status":"higher_returns_held_as_unresolved"}}
