"""Measure roof-return bands for the existing Church Hill pilot from cached NOAA LAZ."""
import re
import sys
from pathlib import Path

import numpy as np
from pyproj import Transformer
from shapely import contains_xy, union_all
from shapely.geometry import box, shape
from shapely.ops import transform

from facade_area import OUT, ROOT, read, write
from prepare_richmond_free_drive import read_surface
from world_pipeline_core import digest, fingerprint

DEST = OUT/"roof-evidence"
BASE_URL = "https://noaa-nos-coastal-lidar-pds.s3.amazonaws.com/laz/geoid18/14835/"
INDEX_NAME = "minmax_va2025_richmond_m14835.csv"
HORIZONTAL_EPSG, VERTICAL_EPSG = 3748, 5703
ALLOWED_BYTES = 160 * 1024**2
TILE = re.compile(r"^(\d{8}_\d{4}_\d{2}(?:NE|NW|SE|SW)\.copc\.laz),\s*([\d.]+),\s*([\d.]+),\s*([\d.]+),\s*(?:\(np\.float64\()?([\d.]+)")


def select_tiles(index, boundary):
    rows = []
    for line in index.read_text(encoding="utf-8-sig").splitlines()[1:]:
        if not line.strip():
            continue
        match = TILE.match(line)
        if not match:
            raise ValueError("Unexpected NOAA tile row: " + line[:90])
        name, *values = match.groups()
        min_x, max_x, min_y, max_y = map(float, values)
        if min_x >= max_x or min_y >= max_y:
            raise ValueError("Inverted tile extent: " + name)
        if boundary.intersects(box(min_x, min_y, max_x, max_y)):
            rows.append(name)
    return sorted(set(rows))


def to_project(transformer, origin, x, y):
    e, n = transformer.transform(x, y, errcheck=True)
    return e-origin[0], origin[1]-n


def decode(paths, bounds, origin):
    # The pinned readers live in an isolated, optional authoring folder.
    dependencies = DEST/"python-deps"
    if dependencies.is_dir():
        sys.path.insert(0,str(dependencies))
    import laspy

    convert = Transformer.from_crs(HORIZONTAL_EPSG, 26918, always_xy=True)
    groups = {2: [], 6: []}
    headers = []
    xmin, zmin, xmax, zmax = bounds
    native = Transformer.from_crs(26918, HORIZONTAL_EPSG, always_xy=True).transform_bounds(
        xmin+origin[0], origin[1]-zmax, xmax+origin[0], origin[1]-zmin, densify_pts=21)
    for path in paths:
        with laspy.open(path) as reader:
            crs = reader.header.parse_crs()
            codes = [part.to_epsg() for part in crs.sub_crs_list] if crs else []
            if codes != [HORIZONTAL_EPSG, VERTICAL_EPSG]:
                raise ValueError(f"Unexpected LAS compound CRS for {path.name}: {codes}")
            if any(abs(axis.unit_conversion_factor-1)>1e-8 for part in crs.sub_crs_list for axis in part.axis_info):
                raise ValueError("Expected metre units for the selected orthometric tiles")
            counts = {kind:0 for kind in groups}
            for chunk in reader.chunk_iterator(300_000):
                cls = np.asarray(chunk.classification)
                src_x, src_y = np.asarray(chunk.x), np.asarray(chunk.y)
                valid = (~np.asarray(chunk.withheld, dtype=bool) & np.isin(cls, list(groups)) &
                         (src_x>=native[0]-.5)&(src_x<=native[2]+.5)&(src_y>=native[1]-.5)&(src_y<=native[3]+.5))
                if not np.any(valid):
                    continue
                x,z = to_project(convert,origin,src_x[valid],src_y[valid])
                y = np.asarray(chunk.z)[valid]
                retained = np.isfinite(y)&(x>=xmin)&(x<=xmax)&(z>=zmin)&(z<=zmax)
                for kind in groups:
                    selected = retained & (cls[valid]==kind)
                    counts[kind] += int(selected.sum())
                    if np.any(selected):
                        groups[kind].append(np.column_stack((x[selected],z[selected],y[selected])))
            headers.append({"file":path.name,"points":reader.header.point_count,"retained":counts,
                            "crs_epsg":codes,"header_scale":reader.header.scales.tolist()})
    if not all(groups.values()):
        raise ValueError("No usable class-2 ground or class-6 building returns in the pilot")
    return {kind:np.concatenate(values) for kind,values in groups.items()}, headers


def cells(points, size):
    """Return one XYZ median per grid cell to limit scan density bias."""
    if len(points)==0:
        return np.empty((0,3))
    stations = np.floor(points[:,:2]/size).astype(int)
    _, inverse = np.unique(stations,axis=0,return_inverse=True)
    order = np.argsort(inverse,kind="stable")
    splits = np.flatnonzero(np.diff(inverse[order]))+1
    return np.array([np.median(bucket,axis=0) for bucket in np.split(points[order],splits)])


def band(points):
    if len(points)<6:
        return None
    q = np.quantile(points[:,2],[.10,.50,.90])
    parity = np.floor(points[:,:2]/2).astype(int).sum(axis=1)%2
    branches = [points[parity==index,2] for index in (0,1)]
    split = abs(np.median(branches[0])-np.median(branches[1])) if min(map(len,branches))>=3 else None
    return {"cell_count":len(points),"p10_m":round(float(q[0]),3),"median_m":round(float(q[1]),3),
            "p90_m":round(float(q[2]),3),"spread_m":round(float(q[2]-q[0]),3),
            "split_delta_m":round(float(split),3) if split is not None else None}


def ground_control(ground, terrain):
    ground_grid = cells(ground,2)
    if len(ground_grid)<8:
        return None
    differences = np.array([terrain.height(x,-z)-y for x,z,y in ground_grid])
    p10,offset,p90 = np.quantile(differences,[.1,.5,.9])
    return {"cells":len(ground_grid),"dem_minus_lidar_m":round(float(offset),3),
            "spread_m":round(float(p90-p10),3),"mad_m":round(float(np.median(abs(differences-offset))),3)}


def wall_bands(building, occupied, offset):
    out = {}
    for wall in building["walls"]:
        if wall["ring"]!=0 or wall["shared"] or wall["length_m"]<3:
            continue
        a,b,n = [np.array(wall[k]) for k in ("a_xz","b_xz","outward_xz")]
        horizontal = occupied[:,:2]-a
        along = horizontal@((b-a)/wall["length_m"])
        depth = -(horizontal@n)
        accepted = (along>=.65)&(along<=wall["length_m"]-.65)&(depth>=.7)&(depth<=8)
        stats = band(occupied[accepted])
        if stats:
            out[wall["id"]] = stats | {"registered_median_m":round(stats["median_m"]+offset,3) if offset is not None else None}
    return out


def inspect_building(building, footprint, roof, ground, context, terrain):
    inset = footprint.buffer(-.70)
    occupied = cells(roof[contains_xy(inset,roof[:,0],roof[:,1])],2)
    complete = band(occupied)
    ground_zone = footprint.buffer(8).difference(footprint.buffer(.50))
    local = contains_xy(ground_zone,ground[:,0],ground[:,1]) & ~contains_xy(context,ground[:,0],ground[:,1])
    conversion = ground_control(ground[local],terrain)
    reasons = []
    occupancy = min(1.0,len(occupied)*4/max(footprint.area,1))
    if not complete or occupancy<.50 or len(occupied)<12:
        reasons.append("sparse_inset_roof")
    if not conversion or conversion["spread_m"]>.90:
        reasons.append("unstable_ground_registration")
    if not complete or complete["split_delta_m"] is None or complete["split_delta_m"]>.40:
        reasons.append("inconsistent_roof_cell_splits")
    if complete and complete["spread_m"]>1.70:
        reasons.append("mixed_roof_levels")
    offset = conversion["dem_minus_lidar_m"] if conversion else None
    roof_y = round(complete["median_m"]+offset,3) if complete and offset is not None else None
    wall_depths = {}
    for wall in building["walls"]:
        if wall["ring"]!=0 or wall["shared"] or wall["length_m"]<3:
            continue
        a,b,n = [np.array(wall[key]) for key in ("a_xz","b_xz","outward_xz")]
        along = (occupied[:,:2]-a) @ ((b-a)/wall["length_m"])
        depth = -((occupied[:,:2]-a)@n)
        slices = []
        for start in (1,4,7,10,13,16,19,22,25):
            mask = (along>=.65)&(along<=wall["length_m"]-.65)&(depth>=start)&(depth<start+3)
            sample = band(occupied[mask])
            if sample and offset is not None:
                slices.append({"depth_m":[start,start+3]} | sample |
                              {"registered_median_m":round(sample["median_m"]+offset,3)})
        if slices:
            wall_depths[wall["id"]] = slices
    return {"building_id":building["id"],"footprint_signature":fingerprint(building["footprint_xz"]),
            "baseline_roof_m":round(building["roof_m"],3),"baseline_height_source":building["height_source"],
            "inset_cell_coverage_estimate":round(occupancy,3),"roof_band":complete,"ground_control":conversion,
            "registered_median_roof_m":roof_y,"delta_above_base_shell_m":round(roof_y-building["roof_m"],3) if roof_y is not None else None,
            "gate":"passes_single_band" if not reasons else "needs_review","gate_reasons":reasons,
             "near_wall_roof_bands":wall_bands(building,occupied,offset),"wall_depth_bands":wall_depths,
            "registered_cells_xzy_m":np.round(occupied+np.array([0,0,offset]),3).tolist() if offset is not None else []}


def run():
    area = read(OUT/"area.json")
    registry = read(OUT/"world-pipeline/registry.json")
    scope = set(registry["scope_building_ids"])
    buildings = read(OUT/"buildings.json")
    subset = [building for building in buildings if building["id"] in scope]
    assert {b["id"] for b in subset}==scope
    footprints = {row["id"]:shape(row["footprint_xz"]) for row in buildings}
    union = union_all([footprints[b["id"]] for b in subset]).buffer(8)
    origin = area["origin_grid_m_en"]
    native = Transformer.from_crs(26918,HORIZONTAL_EPSG,always_xy=True)
    bounds_check = np.array([[p.representative_point().x,p.representative_point().y]
                             for p in (footprints[b["id"]] for b in subset)])
    projected_points = native.transform(bounds_check[:,0]+origin[0],origin[1]-bounds_check[:,1],errcheck=True)
    back = np.column_stack(to_project(Transformer.from_crs(HORIZONTAL_EPSG,26918,always_xy=True),
                                      origin,*projected_points))
    round_trip = float(np.max(np.linalg.norm(back-bounds_check,axis=1)))
    if round_trip>.002:
        raise ValueError("Roof source XY does not round-trip to the frozen Godot coordinates")
    index = DEST/"noaa/tile-extents.csv"
    selected = select_tiles(index,transform(lambda x,z:native.transform(x+origin[0],origin[1]-z),union))
    paths = [index.parent/name for name in selected]
    if not paths or any(not p.is_file() for p in paths):
        raise FileNotFoundError("Cache the underset from NOAA: "+", ".join(selected))
    total = sum(p.stat().st_size for p in paths)
    if total>ALLOWED_BYTES:
        raise ValueError("Selected LAZ subset exceeds the pilot analysis budget")
    source = {"publisher":"City of Richmond and NOAA Digital Coast","collection":"14835","delivery":"orthometric GEOID18",
              "tile_index_url":BASE_URL+INDEX_NAME,"tile_index_sha256":digest(index),
              "tiles":[{"file":p.name,"url":BASE_URL+p.name,"sha256":digest(p),"bytes":p.stat().st_size} for p in paths]}
    source_path = DEST/"source-lock.json"
    if source_path.exists() and read(source_path)!=source:
        raise ValueError("LiDAR cache differs from the local source lock")
    points, headers = decode(paths,union.bounds,origin)
    write(source_path,source)
    gis = ROOT/"outputs/rva_gis"
    terrain = read_surface(gis,read(gis/"rva_gis_manifest.json"))
    context = union_all(list(footprints.values()))
    evidence = [inspect_building(row,footprints[row["id"]],points[6],points[2],context,terrain) for row in subset]
    write(DEST/"roof-report.json",{"schema":"rva-church-hill-roof-evidence/1","scope":sorted(scope),
        "source":source,"headers":headers,"roof_cell_m":2,
        "xy_check":{"native_epsg":HORIZONTAL_EPSG,"project_epsg":26918,"axis_order":area["axis_order"],
                    "origin_grid_m_en":origin,"sample_buildings":len(bounds_check),"max_round_trip_m":round_trip,
                    "operation":native.get_last_used_operation().description},"footprint_inset_m":.70,
        "terrain_manifest_sha256":digest(gis/"rva_gis_manifest.json"),"buildings":evidence,
        "limits":"Class 6 represents building surfaces. Inset grid medians estimate a roof band. Matched nearby class-2 returns align it to the existing DEM. Step, parapet and roof-edge heights require separate evidence."})
    for row in evidence:
        print(row["building_id"],row["gate"],row["delta_above_base_shell_m"],row["gate_reasons"])


if __name__=="__main__":
    run()
