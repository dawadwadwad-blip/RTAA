"""Adapt the locked GIS to Orthofacade, retaining upstream registration/rendering.

Never fetch replacement footprints. Negative node IDs in the adapter represent
snapshot coordinates, not invented OSM identities. Real building IDs survive.
"""
import os
import subprocess
import shutil
import sys
import time
from pathlib import Path

from facade_area import ROOT, OUT, read, write, sha


def bootstrap():
    config=read(ROOT/'data/facade_pilot.json')
    for name, info in config['upstreams'].items():
        folder=ROOT/'outputs/facades/vendor'/name
        if not folder.exists():
            subprocess.run(['git','clone','--no-checkout',info['url'],str(folder)],check=True)
            if name=='OpenFACADES':
                subprocess.run(['git','-C',str(folder),'sparse-checkout','init','--no-cone'],check=True)
                subprocess.run(['git','-C',str(folder),'sparse-checkout','set','/src/','/README.md','/LICENSE','/requirements.txt','/setup.py','/run*.py'],check=True)
            subprocess.run(['git','-C',str(folder),'checkout','--detach',info['revision']],check=True)
        revision=subprocess.check_output(['git','-C',str(folder),'rev-parse','HEAD'],text=True).strip()
        if revision!=info['revision']:
            raise ValueError(f'{name} revision differs from the locked revision; preserve checkout and inspect it.')
    return config


def osm_adapter():
    context=read(OUT/'context_buildings.json')
    buildings={b['id']:b for b in read(OUT/'buildings.json')}
    nodes={}
    elements=[]
    next_node=-1
    next_way=-1
    identities={}
    def ring_nodes(ring):
        nonlocal next_node
        ids=[]
        for lon,lat,*_ in ring:
            key=(round(lon,9),round(lat,9))
            if key not in nodes:
                nodes[key]=next_node
                next_node-=1
            ids.append(nodes[key])
        return ids
    for feature in context:
        geom=feature['geometry']
        if geom['type']!='Polygon':
            continue
        props=feature['properties']
        tags=dict(props['tags'])
        if feature['id'] in buildings:
            # Keep the exact existing shell height as the tag reference; upstream
            # cloud/sky estimates remain visible and do not replace game meshes.
            tags['height']=str(buildings[feature['id']]['height_m'])
        rings=geom['coordinates']
        is_relation=props['osm_type']=='relation' or len(rings)>1
        adapter_key=('r' if is_relation else 'w')+str(props['osm_id'])
        if adapter_key in identities and identities[adapter_key]!=feature['id']:
            raise ValueError('Adapter identity collision; route these footprints to fallback: '+adapter_key)
        identities[adapter_key]=feature['id']
        if is_relation:
            members=[]
            for i,ring in enumerate(rings):
                wid=next_way
                next_way-=1
                elements.append({'type':'way','id':wid,'nodes':ring_nodes(ring)})
                members.append({'type':'way','ref':wid,'role':'outer' if i==0 else 'inner'})
            # Hole-bearing OSM ways retain their source ID in our sidecar; the
            # upstream relation adapter is identified explicitly, never guessed.
            elements.append({'type':'relation','id':props['osm_id'],'members':members,'tags':tags})
        else:
            elements.append({'type':'way','id':props['osm_id'],'nodes':ring_nodes(rings[0]),'tags':tags})
    elements += [{'type':'node','id':node,'lon':point[0],'lat':point[1]} for point,node in nodes.items()]
    write(OUT/'lab/cache/osm.json',{'elements':elements,'source':'existing locked rva_buildings.geojson',
         'source_sha256':sha(ROOT/'outputs/rva_gis/rva_buildings.geojson'),'node_id_kind':'synthetic stable snapshot coordinate IDs'})
    write(OUT/'lab/cache/osm-identities.json',identities)


def process(ppm=32, workers=2, sample_only=True, building=None, stages='geometry,align,texture,sheet', run_name=None):
    config=bootstrap()
    osm_adapter()
    area=read(OUT/'area.json')
    targets=area['sample_ids'] if sample_only else [b['id'] for b in read(OUT/'buildings.json')]
    if building:
        if building not in [b['id'] for b in read(OUT/'buildings.json')]:
            raise ValueError('Building is outside the locked Church Hill area.')
        targets=[building]
    ways=','.join(('r' if '/relation/' in target else 'w')+target.rsplit('/',1)[1] for target in targets)
    vendor=ROOT/'outputs/facades/vendor/orthofacade'
    lab=OUT/'lab'
    run_name=run_name or f'rva{ppm}'
    log=OUT/f'orthofacade-{run_name}.log'
    command=[sys.executable,'-u',str(vendor/'run.py'),'--lab-dir',str(lab),'--run',run_name,
             '--stage',stages,'--ways',ways,'--param',f'tex_ppb={ppm}',
             '--param','split_wall_m=1000','--param','merge_deg=0',
             '--param','view_dist=4,80','--param','far_dist_m=85','--param','min_angwidth_deg=3','--param','max_incidence_deg=70',
             '--workers',str(workers),'--hires','on']
    start=time.perf_counter()
    env=dict(os.environ,PYTHONIOENCODING='utf-8',PYTHONPATH=str(vendor))
    with log.open('w',encoding='utf-8') as stream:
        completed=subprocess.run(command,stdout=stream,stderr=subprocess.STDOUT,env=env)
    report={'upstream':config['upstreams']['orthofacade'],'ppm':ppm,'sample_only':sample_only,
            'seconds':time.perf_counter()-start,'exit_code':completed.returncode,'log':str(log.relative_to(ROOT)),
            'target_ids':targets,'upstream_source_modified':False}
    write(OUT/f'process-{ppm}.json',report)
    print(report,flush=True)
    if completed.returncode:
        raise RuntimeError('Orthofacade failed; inspect '+str(log))
    for stage in ('texture','sheet'):
        summary=lab/'out'/run_name/stage/'summary.json'
        if summary.exists() and read(summary).get('errors'):
            raise RuntimeError('Orthofacade recorded per-wall errors in '+str(summary))
    return report


def masked_process(ppm=32, sample_only=True, building=None, workers=1, adapt_blur=True):
    area=read(OUT/'area.json')
    targets=area['sample_ids'] if sample_only else [b['id'] for b in read(OUT/'buildings.json')]
    if building:
        if building not in targets:
            raise ValueError('Building is outside the current locked target selection.')
        targets=[building]
    source=OUT/'lab/out/rva32'
    name=f'rva{ppm}-adapted' if adapt_blur else f'rva{ppm}-masked'
    destination=OUT/'lab/out'/name
    for stage in ('geometry','align'):
        shutil.copytree(source/stage,destination/stage,dirs_exist_ok=True)
    target_keys={('r' if '/relation/' in target else 'w')+target.rsplit('/',1)[1] for target in targets}
    wall_keys=[w['key'] for w in read(source/'geometry/walls.json') if w['building_key'] in target_keys]
    command=[sys.executable,'-u',str(ROOT/'tools/facade_orthofacade_worker.py'),
             '--lab-dir',str(OUT/'lab'),'--run',name,'--stage','align,texture,sheet' if adapt_blur else 'texture,sheet',
             '--ways',','.join(wall_keys),
             '--param',f'tex_ppb={ppm}','--param','split_wall_m=1000','--param','merge_deg=0',
             '--param','view_dist=4,80','--param','far_dist_m=85','--param','min_angwidth_deg=3',
             '--param','max_incidence_deg=70','--workers',str(workers),'--hires','on','--force','texture,sheet']
    start=time.perf_counter()
    with (OUT/f'orthofacade-{name}.log').open('w',encoding='utf-8') as log:
        result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,env=dict(os.environ,PYTHONIOENCODING='utf-8',RVA_REUSE_REGISTRATION='1'))
    if result.returncode:
        raise RuntimeError('Masked Orthofacade processing failed. See its log.')
    summary=read(destination/'texture/summary.json')
    if summary.get('errors'):
        raise RuntimeError('Masked processing recorded per-wall errors.')
    report={'run':name,'seconds':time.perf_counter()-start,'target_ids':targets,
            'ppm':ppm,'summary':summary,'wrapper_sha256':sha(ROOT/'tools/facade_orthofacade_worker.py'),
            'semantic_wrapper_sha256':sha(ROOT/'tools/facade_semantics.py'),
            'model':read(ROOT/'outputs/facades/models/upernet-convnext-tiny/provenance.json'),
            'upstream_source_modified':False}
    write(OUT/f'process-{name}.json',report)
    return report


if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser()
    parser.add_argument('--ppm',type=int,default=32)
    parser.add_argument('--workers',type=int,default=2)
    parser.add_argument('--all-buildings',action='store_true')
    parser.add_argument('--building')
    parser.add_argument('--stages',default='geometry,align,texture,sheet')
    args=parser.parse_args()
    process(args.ppm,args.workers,not args.all_buildings,args.building,args.stages)
