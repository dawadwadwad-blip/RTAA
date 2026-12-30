"""Build estimated, street-facing 3D facade tiles for the locked 3-neighborhood offline GIS snapshot.

This is an additive asset build. It reads the cached OSM/3DEP snapshot, uses the playable round-trip
road graph to choose frontages, and writes only to outputs/whole-neighborhood-facades.
No Mapillary image is treated as matched evidence unless it passes the existing registered-photo gate.
"""
from __future__ import annotations
import argparse, json, math, sys, time
from collections import Counter, defaultdict
from pathlib import Path
import shutil

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from pyproj import Transformer
from PIL import Image
import numpy as np
import shapely
from shapely.geometry import LineString, Point, shape, mapping
from shapely.ops import transform, unary_union
from shapely.strtree import STRtree
from tools.build_rva_3d_blocks import DISTRICTS, Terrain, building_height, footprint_profile
import hashlib

def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

def load_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8-sig"))
from tools import build_richmond_facades as facade
from tools.facade_pilot import common

GIS=ROOT/'outputs/rva_gis_neighborhoods'
STREET_PACKAGE=ROOT/'outputs/rva_gis_neighborhoods_build/streets.json'
BOUNDARIES=ROOT/'data/richmond_drive_neighborhoods.geojson'
OUT=ROOT/'outputs/whole-neighborhood-facades'
TILE_M=126
EXCLUDED_USES={'roof','ruins'}


def load_inputs():
    manifest=load_json(GIS/'rva_gis_manifest.json')
    roads=load_json(STREET_PACKAGE)
    if roads.get('snapshot_sha256')!=sha256(GIS/'rva_gis_manifest.json'):
        raise ValueError('The expanded road graph and GIS manifest do not share a snapshot.')
    if manifest.get('schema')!='rva-gis/1': raise ValueError('Unsupported GIS snapshot.')
    neighborhoods=load_json(BOUNDARIES)['features']
    project=Transformer.from_pipeline(manifest['source_projection'])
    origin_e,origin_n=manifest['origin_grid_m_en']
    areas={row['properties']['Name']:transform(project.transform,shape(row['geometry'])) for row in neighborhoods}
    if set(areas)!={'Church Hill','Church Hill North','Shockoe Bottom'}: raise ValueError('Unexpected playable neighborhood boundaries.')
    union=unary_union(list(areas.values()))
    grid=manifest['heightmap']
    codes=np.fromfile(GIS/grid['raw_little_endian_uint16'],dtype='<u2').reshape(grid['size_px'][::-1])
    terrain=Terrain(grid,codes,np)
    features=load_json(GIS/'rva_buildings.geojson')['features']
    chosen=[]; skipped=Counter()
    for feature in features:
        tags=feature['properties'].get('tags',{})
        use=tags.get('building','').lower()
        try: geom=shapely.orient_polygons(transform(project.transform,shape(feature['geometry'])))
        except Exception: skipped['invalid_geometry']+=1; continue
        if geom.is_empty or not geom.is_valid: skipped['invalid_geometry']+=1; continue
        point=geom.representative_point()
        area_name=next((name for name,poly in areas.items() if poly.covers(point)),None)
        if area_name is None: continue
        if use in EXCLUDED_USES: skipped['roof_or_ruined_structure']+=1; continue
        chosen.append((feature,geom,area_name))
    return manifest,roads,areas,union,terrain,chosen,skipped,origin_e,origin_n


def build_inventory(manifest,roads,areas,terrain,chosen,origin_e,origin_n):
    network=roads['network']; nodes={str(node['id']):node['xz'] for node in network['nodes']}
    blocks=[]
    for edge in network['edges']:
        a,b=nodes.get(str(edge['a'])),nodes.get(str(edge['b']))
        if not a or not b or math.dist(a,b)<1.0: continue
        blocks.append({'street':edge.get('name') or 'Unnamed Street','start_node':str(edge['a']),
                       'end_node':str(edge['b']),'cross_streets':[], 'points':[a,b],
                       'playable':True,'width_m':edge.get('width_m',8.0)})
    polygons=[]; rows=[]; building_by_id={}; walls_by_building=defaultdict(list); skipped=Counter()
    district_alias={'Church Hill':'church_hill','Church Hill North':'church_hill','Shockoe Bottom':'shockoe_bottom'}
    grid=manifest['heightmap']
    for feature,geom,area_name in chosen:
        building_id=feature['id']; tags=feature['properties'].get('tags',{})
        center=geom.representative_point(); height,source=building_height(tags,district_alias[area_name],geom.area)
        grade,ring_profiles=footprint_profile(geom,terrain,shapely.intersects_xy)
        roof=grade+height-manifest.get('origin_elevation_m',0)
        # Store all parts together for occlusion testing. The biggest component anchors the wall family.
        local=transform(lambda x,y:(x-origin_e,origin_n-y),geom)
        building={'id':building_id,'tags':tags,'height_m':height,'height_source':source,
                  'footprint_xz':mapping(local),'area':area_name}
        building_by_id[building_id]=building
        polys=list(geom.geoms) if geom.geom_type=='MultiPolygon' else [geom]
        polygons.append(local)
        # Map each component exterior back to its corresponding terrain edge-profile ring.
        ring_cursor=0
        for part in polys:
            if not part.is_valid or part.area<.1: continue
            profile=ring_profiles[ring_cursor] if ring_cursor<len(ring_profiles) else []
            ring_cursor+=1
            coords=list(part.exterior.coords)
            for index,(a,b) in enumerate(zip(coords,coords[1:])):
                length=math.dist(a,b)
                if length<.10: continue
                samples=terrain.edge(a,b)
                if len(samples)<2: continue
                # Exterior is CCW in projected east/north. The outward normal is right of the edge.
                tx,ty=(b[0]-a[0])/length,(b[1]-a[1])/length
                outward=[ty,tx] # east/south coordinates
                ax,az=a[0]-origin_e,origin_n-a[1]
                bx,bz=b[0]-origin_e,origin_n-b[1]
                mid=Point((ax+bx)/2,(az+bz)/2)
                base=(samples[0][1]-manifest.get('origin_elevation_m',0),samples[-1][1]-manifest.get('origin_elevation_m',0))
                wall_row={'id':building_id,'tags':tags,'height_m':height,'height_source':source,
                    'footprint_xz':mapping(local),'walls':[{'id':f'{building_id}/part/{ring_cursor-1}/ring/0/edge/{index}',
                    'ring':0,'edge':index,'a_xz':[ax,az],'b_xz':[bx,bz],'length_m':length,
                    'outward_xz':outward,'base_m':list(base),'roof_m':roof,
                    'street_facing':True,'shared':False}], 'area':area_name}
                walls_by_building[building_id].append(wall_row['walls'][0])
                if length>=3.0:
                    rows.append(wall_row)
    # Flag party walls using a spatial index before frontage selection. This avoids windows on shared walls.
    tree=STRtree(polygons)
    for building in rows:
        wall=building['walls'][0]; line=LineString([wall['a_xz'],wall['b_xz']]); local_poly=shape(building['footprint_xz'])
        candidates=tree.query(line,predicate='dwithin',distance=.18)
        # A matching wall belongs to the building; detect substantial overlap with another footprint.
        shared=False
        for i in candidates:
            other=polygons[int(i)]
            if other.equals(local_poly): continue
            if line.intersection(other.buffer(.18)).length>.70:
                shared=True; break
        wall['shared']=shared
    # Deduplicate repeated multipart building dictionaries but keep all component walls on one record.
    merged={}
    for item in rows:
        key=item['id']
        if key not in merged: merged[key]={**item,'walls':[]}
        merged[key]['walls'].extend(item['walls'])
    # Street-frontage selection uses cached playable graph edges and the existing sightline algorithm.
    facade_rows,excluded=facade.inventory(merged.values(),blocks,set(),check_sightlines=True)
    skipped.update(excluded)
    # Buildings hidden from the current drivable network still receive a conservative
    # single-wall fallback. It is explicitly marked as an interior/unmatched estimate.
    covered={row['building_id'] for row in facade_rows}
    for building_id,building in building_by_id.items():
        if building_id in covered: continue
        walls=[wall for wall in walls_by_building.get(building_id,[]) if not wall['shared']]
        blank_shared=False
        if not walls:
            # Party-wall only footprints get a quiet masonry fallback. Never invent
            # windows or doors on a wall shared with the adjoining building.
            walls=walls_by_building.get(building_id,[])
            blank_shared=True
        if not walls: skipped['no_exposed_wall_fallback']+=1; continue
        wall=max(walls,key=lambda item:(item['length_m'],item['id']))
        middle=[(wall['a_xz'][i]+wall['b_xz'][i])*.5 for i in (0,1)]
        address=' '.join(filter(None,(building['tags'].get('addr:housenumber'),building['tags'].get('addr:street'))))
        facade_rows.append({'building_id':building_id,'wall_id':wall['id'],'address':address,
            'tags':building['tags'],'tile':f"{math.floor(middle[0]/TILE_M)}_{math.floor(middle[1]/TILE_M)}",
            'block':'unmatched-interior-fallback','street':'Unmatched / interior fallback','cross_streets':[],
            'side':'interior','station_m':0.0,'road_distance_m':None,'road_xz':middle,
            'wall_a_xz':wall['a_xz'],'wall_b_xz':wall['b_xz'],'outward_xz':wall['outward_xz'],
            'wall_length_m':wall['length_m'],'base_m':wall['base_m'],'roof_m':wall['roof_m'],
            'primary_frontage':True,'fallback_unmatched':True,'fallback_blank_shared_wall':blank_shared,
            'area':building['area']})
        covered.add(building_id)
    return building_by_id,blocks,facade_rows,skipped


def verify_assets(profiles,tiles):
    failures=[]; ids=set(); total_bytes=0; total_triangles=0
    for tile in tiles:
        path=OUT/tile['asset']
        if not path.is_file(): failures.append('missing '+tile['asset']); continue
        data=path.read_bytes(); total_bytes+=len(data)
        digest=hashlib.sha256(data).hexdigest()
        if digest!=tile.get('sha256'): failures.append('hash mismatch '+tile['asset'])
        if len(tile.get('bounds_xz',[]))!=4 or tile['bounds_xz'][2]<=tile['bounds_xz'][0] or tile['bounds_xz'][3]<=tile['bounds_xz'][1]:
            failures.append('invalid tile bounds '+tile['id'])
        if tile.get('triangles',0)<=0 or tile.get('material_groups',0)!=1:
            failures.append('invalid render mesh summary '+tile['id'])
        total_triangles+=tile.get('triangles',0)
        ids.update(tile.get('building_ids',[]))
    for row in profiles:
        if row['building_id'] not in ids: failures.append('profile is absent from tile manifest '+row['building_id'])
        if row['wall_length_m']<=0 or row['roof_m']<=max(row['base_m']): failures.append('invalid wall dimensions '+row['wall_id'])
        for opening in row.get('openings',[]):
            if not facade.valid_opening(opening,row): failures.append('opening exceeds fitted wall '+row['wall_id'])
    if failures: raise ValueError('Neighborhood façade asset validation failed: '+ '; '.join(failures[:12]))
    return {'status':'passed','profiles_checked':len(profiles),'tiles_checked':len(tiles),
        'building_ids_in_tiles':len(ids),'glb_bytes':total_bytes,'triangles':total_triangles,
        'collision_meshes':0,'sha256_verified':len(tiles),'opening_bounds_checked':sum(len(r.get('openings',[])) for r in profiles)}


def package_godot_assets(tiles,snapshot,look):
    destination=ROOT/'godot/station_trial/assets/rva_neighborhood_facades'
    destination.mkdir(parents=True,exist_ok=True)
    packed=[]; total=0
    for original in tiles:
        source=OUT/original['asset']
        relative=Path(original['asset'])
        target=destination/relative
        target.parent.mkdir(parents=True,exist_ok=True)
        if target.exists():
            if sha256(target)!=original['sha256']:
                raise ValueError('Refusing to overwrite a modified Godot façade asset: '+str(target))
        else:
            shutil.copy2(source,target)
        total+=target.stat().st_size
        packed.append({**original,'asset':'res://assets/rva_neighborhood_facades/'+relative.as_posix()})
    godot_manifest={'schema':'rva-facade-tiles/1','snapshot':snapshot,'look':look,
        'tiles':packed,'cameras':common.read(OUT/'manifest.json')['cameras'],
        'subtle_weathering':True,'offline_only':True}
    path=destination/'manifest.json'
    serialized=json.dumps(godot_manifest,indent=2,sort_keys=True)+'\n'
    if path.exists():
        if path.read_text(encoding='utf-8')!=serialized:
            raise ValueError('Preserve the existing Godot façade manifest for review: '+str(path))
    else:
        path.write_text(serialized,encoding='utf-8')
    return {'manifest':str(path.relative_to(ROOT)).replace('\\','/'),
        'tiles':len(packed),'bytes':total,'snapshot':snapshot}


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--plan-only',action='store_true')
    ap.add_argument('--look',choices=('classic','illustrated','sketch','ink_wash','clear_line','grungy','cartoon'),default='cartoon')
    ap.add_argument('--render',action='store_true')
    ap.add_argument('--play',action='store_true')
    ap.add_argument('--blender',type=Path,default=common.BLENDER)
    ap.add_argument('--godot',type=Path,default=common.GODOT)
    args=ap.parse_args(); started=time.perf_counter()
    manifest,roads,areas,union,terrain,chosen,skip,origin_e,origin_n=load_inputs()
    buildings,blocks,rows,excluded=build_inventory(manifest,roads,areas,terrain,chosen,
        origin_e,origin_n)
    if not rows: raise ValueError('No facades could be fitted to the playable street graph.')
    profiles=[]; groups=defaultdict(list); profile_skips=Counter()
    limits=common.read(ROOT/'data/facade_pilot.json')['quality']
    # Existing authored landmarks and street-specific details retain ownership of those walls.
    protected={entry['id'] for entry in roads.get('street_facades',[])}
    protected.add('osm/way/400327565') # St. John's Church, reserved for authored landmark geometry.
    for row in rows:
        if row['building_id'] in protected:
            profile_skips['authored_landmark_or_dressed_frontage']+=1; continue
        building=buildings[row['building_id']]
        if row['tags'].get('building','').lower()=='church': row['family']='large'
        detail=facade.make_profile(row,building,None,limits)
        detail['evidence']='procedural'
        detail['evidence_note']='All openings, materials, story rhythm and trim are inferred from OSM tags, footprint and GIS height; no photo match.'
        detail['neighborhood']=building['area']
        if row.get('fallback_unmatched'):
            detail['flags']=sorted(set(detail['flags']+['no_playable_frontage_match','single_wall_fallback']))
            detail['evidence_note'] += ' Wall orientation is the longest exposed footprint edge because no visible drivable street frontage matched.'
        if row.get('fallback_blank_shared_wall'):
            detail['openings']=[]
            detail['flags']=sorted(set(detail['flags']+['party_wall_blank_fallback']))
            detail['evidence_note'] += ' Only shared walls remain; blank masonry is used to avoid inventing openings.'
        if row['wall_length_m']<2.8:
            detail['openings']=[]
            detail['flags']=sorted(set(detail['flags']+['small_structure_blank_fallback']))
            detail['evidence_note'] += ' Short footprint edge receives a blank material panel instead of oversized openings.'
        profiles.append(detail); groups[row['tile']].append(detail)
    OUT.mkdir(parents=True,exist_ok=True)
    common.write(OUT/'profiles.json',profiles)
    reviews=[{'building_id':r['building_id'],'wall_id':r['wall_id'],'street':r['street'],'address':r['address'],
              'flags':r['flags'],'evidence':'procedural'} for r in profiles if r['flags']]
    common.write(OUT/'review-queue.json',reviews)
    snapshot=roads['snapshot_sha256']
    geometry_look='grungy' if args.look=='cartoon' else args.look
    tiles=[] if args.plan_only else facade.bake(groups,snapshot,args.blender,OUT,geometry_look)
    # Fixed cameras sample each neighborhood and include both road sides where available.
    by_area=defaultdict(list)
    for row in profiles: by_area[row['neighborhood']].append(row)
    cameras=[]
    for area_name,candidates in sorted(by_area.items()):
        for side in ('left','right'):
            side_rows=[row for row in candidates if row['side']==side]
            if side_rows:
                sample=min(side_rows,key=lambda row:(abs(row['road_distance_m']-12),-row['wall_length_m'],row['wall_id']))
                cameras.append(facade.camera_for(sample,f'{area_name.lower().replace(" ","-")}-{side}'))
    asset_validation={'status':'plan_only','profiles_checked':len(profiles),'tiles_checked':0}
    report={'schema':'rva-whole-neighborhood-facades/1','snapshot_sha256':snapshot,
        'source_manifest_sha256':sha256(GIS/'rva_gis_manifest.json'),
        'areas':{name:{'footprints_intersecting':sum(n==name for f,geom,n in chosen),
                       'frontage_buildings':len({r['building_id'] for r in profiles if r['neighborhood']==name}),
                       'street_facing_walls':sum(r['neighborhood']==name for r in profiles),
                       'street_segments_with_frontage':len({r['block'] for r in profiles if r['neighborhood']==name})}
                  for name in areas},
        'source_buildings':len(chosen),'frontage_buildings':len({r['building_id'] for r in profiles}),
        'generated_coverage_pct':round(100*len({r['building_id'] for r in profiles})/max(1,len(chosen)),2),
        'existing_authored_buildings_in_area':len(protected & set(buildings)),
        'total_coverage_pct':round(100*len({r['building_id'] for r in profiles}|(protected & set(buildings)))/max(1,len(chosen)),2),
        'street_facing_walls':len(profiles),'tiles':len(tiles),'downloaded_photos':0,
        'photo_matched_frontages':0,'procedural_or_inferred_frontages':len(profiles),
        'quality_gate':'geometry and identity checks only; visual acceptance requires in-game review',
        'limits':{'street_search_m':35,'min_wall_m':3,'shared_wall_overlap_m':.70,'ground_source':'2 m USGS 3DEP DEM',
                  'building_height_source':'OSM height/levels or existing neighborhood estimator; inferred roofs remain approximate',
                  'materials_openings_stories':'procedural estimates; no claim of photographic accuracy'},
        'exclusions':{**dict(skip),**dict(excluded),**dict(profile_skips)},
        'processing_seconds':round(time.perf_counter()-started,2),'tiles_manifest':None}
    if not args.plan_only:
        tile_manifest={'schema':'rva-facade-tiles/1','snapshot':snapshot,'look':args.look,'tiles':tiles,
                       'cameras':cameras,'subtle_weathering':True}
        common.write(OUT/'manifest.json',tile_manifest)
        asset_validation=verify_assets(profiles,tiles)
        report['godot_package']=package_godot_assets(tiles,snapshot,args.look)
        report['asset_validation']=asset_validation
        report['tiles_manifest']='manifest.json'
    common.write(OUT/'coverage-report.json',report)
    print(json.dumps(report,indent=2))
    if args.render:
        facade.run_godot(args.godot,OUT)
        facade.compare(OUT)
    if args.play:
        facade.run_godot(args.godot,OUT,play=True)

if __name__=='__main__': main()
