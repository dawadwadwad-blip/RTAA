"""Offline coverage tables, source/Godot gallery, and compact inspection sheets."""
import csv
import html
import statistics
from pathlib import Path
from PIL import Image,ImageDraw
from facade_area import ROOT,OUT,read,write,sha


def relative(path):
    import os
    return Path(os.path.relpath(path,OUT)).as_posix()


def image_cell(path,label):
    path=Path(path)
    if not path.exists():return '<td class="missing">'+html.escape(label)+'<br>Unavailable / fallback</td>'
    url=relative(path)
    return '<td><a href="'+html.escape(url)+'"><img loading="lazy" src="'+html.escape(url)+'" alt="'+html.escape(label)+'"></a></td>'


def contact(rows,path):
    width=1280;height=225*len(rows)
    sheet=Image.new('RGB',(width,max(225,height)),'#102126');draw=ImageDraw.Draw(sheet)
    for row_index,(label,images) in enumerate(rows):
        y=row_index*225
        draw.text((8,y+3),label,fill='white')
        for column,(name,file) in enumerate(images):
            x=column*256
            if Path(file).exists():
                picture=Image.open(file).convert('RGB');picture.thumbnail((252,182))
                sheet.paste(picture,(x,y+25))
            draw.text((x+5,y+207),name,fill='#e2c48d')
    sheet.save(path,quality=93)


def report():
    area=read(OUT/'area.json');buildings=read(OUT/'buildings.json')
    quality=read(OUT/'quality-report.json');acquisition=read(OUT/'acquisition-report.json')
    open_report=read(OUT/'openfacades-report.json')
    attributes=read(OUT/'openfacades-attributes.json') if (OUT/'openfacades-attributes.json').exists() else {'buildings':[]}
    assets=ROOT/'godot/station_trial/assets/church_hill_facades'
    manifest=read(assets/'manifest.json')
    photos=manifest['photographic_walls'];sample=set(area['sample_ids'])
    run=OUT/'lab/out'/manifest['upstream_run']
    upstream_walls=read(run/'geometry/walls.json')
    def identity(key):return ('osm/relation/' if key.startswith('r') else 'osm/way/')+key[1:]
    parsed_ids={identity(w['building_key']) for w in upstream_walls}
    textured_ids={row['building_id'] for row in quality['walls']}
    photo_ids={p['building_id'] for p in photos}
    sample_photo=sample&photo_ids
    street_photo={p['wall_id'] for p in photos if p['wall']['street_facing']}
    street_count=quality['street_facing_walls']
    data={'schema':'rva-facade-evaluation/1','date':'2026-11-26','area':area,
          'coverage':{'target_buildings':len(buildings),'sample_buildings':len(sample),
                      'buildings_with_any_accepted_photo_region':len(photo_ids),
                      'building_coverage_percent':100*len(photo_ids)/len(buildings),
                      'sample_buildings_with_any_photo_region':len(sample_photo),
                      'sample_photo_coverage_percent':100*len(sample_photo)/len(sample),
                      'street_facing_walls':street_count,'street_facing_walls_with_any_photo_region':len(street_photo),
                      'street_wall_region_coverage_percent':100*len(street_photo)/street_count,
                      'street_walls_needing_full_or_partial_fallback':street_count-sum(p['wall']['street_facing'] and p['quality']['status']=='photographic' for p in photos),
                      'openfacades_geometric_candidates':open_report['identified'],
                      'openfacades_cpu_inferred_appearance':sum(r['status']=='inferred' for r in attributes['buildings']),
                      'identity_accuracy':'Not measured against a complete independent ground-truth dataset. Only explicitly recorded visual reviews verify identity.'},
          'acquisition':acquisition,'quality':quality,
          'upstreams':read(ROOT/'data/facade_pilot.json')['upstreams'],
          'performance':{},'live_asset_bytes':0,
          'framework_comparison':{'shared_sample_ids':area['sample_ids'],
              'orthofacade':{'sample_parsed_footprints':len(sample&parsed_ids),'sample_with_raw_textures':len(sample&textured_ids),
                             'sample_with_accepted_photo_regions':len(sample_photo),'all_parsed_footprints':len(parsed_ids&{b['id'] for b in buildings}),
                             'targets_without_upstream_walls':sorted({b['id'] for b in buildings}-parsed_ids),
                             'alignment_summary':read(run/'align/summary.json')},
              'openfacades':{'geometry_crop_report':open_report,'cpu_attributes':attributes,
                             'perspective':'Heading-only pinhole crop; rig roll and wall perspective remain.',
                             'full_upstream_models_tested':False,'local_cpu_detector_adapter_tested':True},
              'matching_accuracy':'No independent labelled ground truth for all 16; geometric candidates and raw textures are not successful identification.',
              'classification_quality':'Candidate window/door detections; raw crop counts include neighbors and false doors. Only reviewed rectified windows produce shallow hybrid frames.'},
          'processing':{},'build_only_model_bytes':sum(p.stat().st_size for p in (ROOT/'outputs/facades/models').rglob('*') if p.is_file()),
          'recommendation':'Limited research foundation: Orthofacade projection plus independent masks/geometry gates and procedural fallback, with OpenFACADES view selection and CPU detector candidates. Full InternVL/ZenSVI superiority remains untested. Visual quality and sparse coverage do not justify citywide expansion.'}
    for name in ['process-32.json','process-rva32-adapted.json','process-rva8-adapted.json','fusion-report.json','runtime-verification.json']:
        if (OUT/name).exists():data['processing'][name]=read(OUT/name)
    data['implementation_sha256']={path.relative_to(ROOT).as_posix():sha(path) for path in [
        *sorted((ROOT/'tools').glob('facade_*.py')),ROOT/'tools/build_facades.py',ROOT/'data/facade_pilot.json',
        ROOT/'data/facade_visual_reviews.json',ROOT/'requirements-facades.txt',ROOT/'godot/station_trial/facade_runtime.gd',
        ROOT/'godot/station_trial/tools/bake_facades.gd',ROOT/'godot/station_trial/tools/capture_facades.gd',
        ROOT/'godot/station_trial/tools/facade_showcase.gd']}
    for name in ['hardware.json','dependency-licenses.json']:
        if (OUT/name).exists():data[name.removesuffix('.json')]=read(OUT/name)
    used={assets/'facades.tscn',assets/'manifest.json',assets/'index.json'}
    used|={assets/name for p in photos for name in (p['texture'],p.get('inferred_fill_texture')) if name}
    for entry in read(assets/'index.json')['chunks']:
        used.add(ROOT/'godot/station_trial'/entry['path'].removeprefix('res://'))
    data['live_asset_bytes']=sum(p.stat().st_size for p in used if p.exists())
    for mode in ['procedural','photographic','hybrid','openfacades']:
        path=OUT/'matched'/mode/'render-report.json'
        if path.exists():
            rows=read(path)
            fps=[r['short_stationary_fps'] for r in rows if r.get('short_stationary_fps')]
            data['performance'][mode]={'rows':rows,'median_short_stationary_fps':statistics.median(fps) if fps else None,
                                       'note':'Short stationary sample after warmup; not a driving or long-session performance claim.'}
    for path,expected in area['source_assets_unchanged'].items():
        if sha(ROOT/path)!=expected:raise ValueError('Original geographic asset changed: '+path)
    if (OUT/'resolution-report.json').exists():data['resolution']=read(OUT/'resolution-report.json')
    write(OUT/'evaluation.json',data)
    with (OUT/'coverage.csv').open('w',newline='',encoding='utf-8') as file:
        writer=csv.writer(file);writer.writerow(['building_id','sample','photo_walls','street_walls','height_source','height_m','photo_pixels_verified_not_entire_building'])
        for building in buildings:
            writer.writerow([building['id'],building['id'] in sample,sum(p['building_id']==building['id'] for p in photos),
                             sum(w['street_facing'] for w in building['walls']),building['height_source'],building['height_m'],building['id'] in photo_ids])
    header='''<!doctype html><meta charset="utf-8"><title>Church Hill facade pilot</title>
<style>body{font:16px system-ui;background:#102126;color:#e5eee8;margin:24px}a{color:#edc27a}table{border-collapse:collapse;width:100%;table-layout:fixed}td,th{border:1px solid #456;padding:6px;vertical-align:top}img{width:100%;height:180px;object-fit:contain}th{background:#29484c}.missing{color:#aaa}small{display:block}</style>
<h1>Church Hill facade pilot</h1><p>Actual local Godot renders. Photographic coverage is partial. Templates, window candidates and visual height corrections are inferred where labelled. No citywide expansion.</p>
<p>Photo sources: HKocen / RichmondVA via Mapillary, <a href="https://creativecommons.org/licenses/by-sa/4.0/">CC BY-SA 4.0</a>. Modified by projection, masking and exposure/fusion processing. OSM contributors, ODbL 1.0. Full provenance is in evaluation.json and the generated asset manifest.</p>
<p><a href="evaluation.json">Measured evaluation</a> · <a href="coverage.csv">Building coverage CSV</a> · <a href="../../../docs/Church_Hill_Facades.md">Handoff</a></p>'''
    headline=f'<p><strong>Result: {len(photo_ids)}/{len(buildings)} buildings have partial photo regions; zero complete photographic walls. Neighborhood recognition target not met.</strong></p><p>Same 16-building sample: {len(sample_photo)}/16 accepted photo regions, {open_report["identified"]}/16 OpenFACADES geometric candidates (not identification accuracy), five inferred color hints. Full InternVL/ZenSVI untested. Retain the limited Orthofacade + independent masks/CPU detector hybrid for further Church Hill research; no citywide expansion.</p>'
    parts=[header,headline,'<h2>Source-matched views</h2><table><tr><th>Original source photograph</th><th>Rectified photograph, before independent QA</th><th>A · Original Godot</th><th>B · Photo / fallback</th><th>C · Hybrid experiment</th><th>D · OpenFACADES crop-informed templates</th></tr>']
    contacts=[]
    for photo in photos:
        key=photo['quality']['upstream_wall']
        source=OUT/'source-comparisons'/(key+'.jpg')
        rectified=OUT/'lab/out'/manifest['upstream_run']/'texture/tex'/(key+'_tex.png')
        paths=[source,rectified,*[OUT/'matched'/mode/(key+'.png') for mode in ['procedural','photographic','hybrid','openfacades']]]
        parts.append('<tr><th colspan="6">'+html.escape(photo['building_id']+' · '+photo['quality']['status'])+'</th></tr><tr>')
        parts.extend(image_cell(path,key) for path in paths);parts.append('</tr>')
        contacts.append((photo['building_id']+' | partial photo regions; inferred hybrid',[(name,file) for name,file in zip(['Real source','Rectified','Godot A','Godot B','Godot C'],paths[:5])]))
    parts.append('</table><h2>Fixed 16-building comparison sample</h2><table><tr><th>Building / source candidate</th><th>A · Baseline</th><th>B · Photo / fallback</th><th>C · Hybrid</th><th>D · Crop-informed template</th></tr>')
    for building_id in area['sample_ids']:
        name=building_id.replace('/','_')
        item=next(b for b in open_report['buildings'] if b['building_id']==building_id)
        parts.append('<tr><td>'+html.escape(building_id)+'<br>Accepted photo regions: '+str(sum(p['building_id']==building_id for p in photos)))
        if item['views']:parts.append('<img src="'+relative(ROOT/item['views'][0]['path'])+'"><small>Geometric source candidate; identity may be obstructed or unverified.</small>')
        parts.append('</td>')
        parts.extend(image_cell(OUT/mode/(name+'.png'),name) for mode in ['procedural','photographic','hybrid','openfacades'])
        parts.append('</tr>')
    parts.append('</table><p>No complete architectural classification benchmark was performed. The full OpenFACADES CUDA model stack was not run. Its geometric candidate percentage is not matching accuracy.</p>')
    (OUT/'index.html').write_text('\n'.join(parts),encoding='utf-8')
    if contacts:contact(contacts,OUT/'comparison-contact.jpg')
    return data


if __name__=='__main__':
    data=report();print(data['coverage'])
