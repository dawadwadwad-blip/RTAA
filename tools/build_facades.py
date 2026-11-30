"""Reproducible Church Hill facade research pilot. All gameplay resources are local.

Example: python tools/build_facades.py --area church_hill --mode photographic
Use --setup once, then --stage to acquire/process/integrate/render independently.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

ROOT=Path(__file__).resolve().parents[1]
BASE=ROOT/'outputs/facades'
PYTHON=BASE/'venv/Scripts/python.exe'
MODES = ("procedural", "photographic", "hybrid", "openfacades")
GODOT=ROOT.parent/'.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe'


def setup():
    if not PYTHON.exists():
        subprocess.run([sys.executable,'-m','venv',str(BASE/'venv')],check=True)
    subprocess.run([str(PYTHON),'-m','pip','install','-r',str(ROOT/'requirements-facades.txt')],check=True)
    subprocess.run([str(PYTHON),'-m','pip','install','torch==2.6.0','--index-url','https://download.pytorch.org/whl/cpu'],check=True)
    subprocess.run([str(PYTHON),str(__file__),'--stage','setup-model'],check=True)


def model_setup():
    import requests
    from facade_area import read,write,sha
    config=read(ROOT/'data/facade_pilot.json')
    for key,local_name,files in [
        ('semantic_model','upernet-convnext-tiny',['config.json','preprocessor_config.json','pytorch_model.bin','README.md']),
        ('detection_model','grounding-dino-tiny',['config.json','preprocessor_config.json','model.safetensors','tokenizer.json','tokenizer_config.json','special_tokens_map.json','vocab.txt','README.md'])]:
        info=config[key]
        folder=BASE/'models'/local_name
        folder.mkdir(parents=True,exist_ok=True)
        previous=read(folder/'provenance.json') if (folder/'provenance.json').exists() else {}
        if previous and previous['revision']!=info['revision']:
            raise ValueError('Preserve and inspect a model folder with a different revision: '+str(folder))
        for name in files:
            target=folder/name
            if target.exists():
                expected=previous.get('files_sha256',{}).get(name)
                if expected and sha(target)!=expected:raise ValueError('Model checksum mismatch: '+str(target))
                continue
            url=f"https://huggingface.co/{info['id']}/resolve/{info['revision']}/{name}"
            with requests.get(url,stream=True,timeout=90) as response:
                response.raise_for_status()
                temporary=target.with_suffix(target.suffix+'.part')
                with temporary.open('wb') as file:
                    for chunk in response.iter_content(1<<20):file.write(chunk)
                from facade_area import replace
                replace(temporary,target)
        write(folder/'provenance.json',{'model':info['id'],'revision':info['revision'],
              'license':info['license'],'files_sha256':{name:sha(folder/name) for name in files}})



def godot(args, name, graphical=False, env=None):
    from facade_area import OUT
    settings=dict(os.environ,APPDATA=str(BASE/('user-'+name)),PYTHONIOENCODING='utf-8')
    settings.update(env or {})
    log=OUT/(name+'.log')
    log.parent.mkdir(parents=True,exist_ok=True)
    command=[str(GODOT),* ([] if graphical else ['--headless']),'--path',str(ROOT/'godot/station_trial'),*args]
    with log.open('w',encoding='utf-8') as stream:
        result=subprocess.run(command,cwd=ROOT,env=settings,stdout=stream,stderr=subprocess.STDOUT,timeout=600)
    text=log.read_text(encoding='utf-8',errors='replace')
    if result.returncode or any(line.startswith(('ERROR:','SCRIPT ERROR:')) for line in text.splitlines()):
        raise RuntimeError('Godot stage failed. Inspect '+str(log))


def capture(mode, label, views=None, benchmark=False):
    from facade_area import OUT
    output=OUT/label
    godot(['--resolution','1280x720','--script','res://tools/capture_facades.gd'],label,True,
          {'RVA_FACADE_MODE':mode,'RVA_FACADE_VIEWS':str(views or OUT/'baseline_views.json'),'RVA_FACADE_CAPTURE':str(output),
           'RVA_FACADE_BENCHMARK':'1' if benchmark else '0'})



def capture_comparison(modes, source, benchmark):
    from facade_area import OUT, read, write

    poses = read(source or OUT / 'baseline_views.json')
    names = [pose['name'] for pose in poses]
    if not names or len(names) != len(set(names)):
        raise ValueError('Comparison needs a nonempty set of unique camera names')
    folder = OUT / 'mode-comparison'
    plan = folder / 'views.json'
    write(plan, [
        {**pose, 'name': f"{mode}-{pose['name']}", 'facade_mode': MODES.index(mode)}
        for mode in modes for pose in poses
    ])
    capture(modes[0], folder.name, plan, benchmark)
    print('Comparison: ' + str(folder / 'render-report.json'))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--area',default='church_hill',choices=['church_hill'])
    parser.add_argument('--mode',default='photographic',choices=MODES)
    parser.add_argument('--stage',default='all',choices=['all','inventory','baseline','acquire','orthofacade','openfacades','quality','integrate','render','report','setup-model','fit-batch','world-build'])
    parser.add_argument('--texture-ppm',type=int,choices=[8,32,64,128],default=32)
    parser.add_argument('--max-download-gb',type=float,default=1.5)
    parser.add_argument('--max-panos',type=int,default=80)
    parser.add_argument('--workers',type=int,default=2)
    parser.add_argument('--sample-only',action='store_true',help='Use the SAME fixed 16 IDs for framework comparison')
    parser.add_argument('--building',help='Regenerate one existing osm/way/ID or osm/relation/ID')
    parser.add_argument('--no-cache',action='store_true',help='Refresh discovery metadata; verified raw files are still reused')
    parser.add_argument('--screenshots',action='store_true')
    parser.add_argument('--benchmark',action='store_true',help='Short stationary rendered timings; not a driving performance claim')
    parser.add_argument('--compare-modes', nargs='+', choices=MODES,
                        help='Render multiple modes in one offline session of the existing bake')
    parser.add_argument('--view-file',type=Path,help='Prepared baseline or source-matched camera JSON')
    parser.add_argument('--quality-thresholds',type=Path,help='JSON overrides of the named thresholds in data/facade_pilot.json')
    parser.add_argument('--godot-export',action='store_true')
    parser.add_argument('--allow-demo-token',action='store_true',help='Use only the upstream published demo access when no environment token exists')
    parser.add_argument('--setup',action='store_true')
    parser.add_argument('--no-bake',action='store_true',help='Prepare world data/review without updating Godot chunks')
    parser.add_argument('--usage-file',type=Path,help='Actual token usage record for the world review metrics')
    parser.add_argument('--extent',help='Optional W,S,E,N restriction inside the locked acquisition bbox; cannot expand territory')
    args=parser.parse_args()
    if args.setup:
        setup();return 0
    if PYTHON.exists() and Path(sys.executable).resolve()!=PYTHON.resolve():
        return subprocess.call([str(PYTHON),str(__file__),*sys.argv[1:]])
    if args.compare_modes:
        if args.stage != 'render' or len(set(args.compare_modes)) != len(args.compare_modes) or len(args.compare_modes) < 2:
            parser.error('--compare-modes requires --stage render and at least two distinct modes')
        if args.extent or args.building or args.godot_export:
            parser.error('--compare-modes uses the existing bake without extent, building or export changes')
        capture_comparison(args.compare_modes, args.view_file, args.benchmark)
        return 0
    if args.stage in ('fit-batch','world-build'):
        if args.extent:
            parser.error('The world build uses the frozen ten-building extent')
        from world_pipeline import run
        run(args.building,args.no_cache,args.screenshots,not args.no_bake,args.usage_file)
        return 0
    from facade_area import OUT,inventory,read,write,sha
    from facade_process import bootstrap,process,masked_process
    OUT.mkdir(parents=True,exist_ok=True)
    bootstrap()
    if args.stage=='setup-model':
        model_setup();return 0
    started=time.perf_counter()
    stages=['inventory','baseline','acquire','orthofacade','openfacades','quality','integrate','render','report'] if args.stage=='all' else [args.stage]
    for stage in stages:
        print('Facade stage '+stage,flush=True)
        if stage=='inventory':
            inventory()
        if args.extent:
            bounds=list(map(float,args.extent.split(',')))
            locked=read(OUT/'area.json')['imagery_bbox_wsen']
            if len(bounds)!=4 or not (locked[0]<=bounds[0]<bounds[2]<=locked[2] and locked[1]<=bounds[1]<bounds[3]<=locked[3]):
                raise ValueError('Custom extent must be a restriction inside the existing Church Hill area.')
            # Current experiment deliberately accepts only a single-building
            # crop, avoiding silently changing the fixed comparison sample.
            if not args.building:
                raise ValueError('Use --building with an extent restriction so the fixed comparison sample is preserved.')
        if stage=='baseline':
            if not (OUT/'baseline/render-report.json').exists():capture('procedural','baseline')
        elif stage=='acquire':
            from facade_acquire import acquire
            acquire(args.max_download_gb,args.max_panos,args.sample_only,args.allow_demo_token,not args.no_cache)
        elif stage=='orthofacade':
            process(32,args.workers,args.sample_only,args.building,stages='geometry,align')
            masked_process(args.texture_ppm,args.sample_only,args.building,workers=1)
        elif stage=='openfacades':
            from facade_openfacades import evaluate,attributes
            evaluate()
            attributes()
        elif stage=='quality':
            from facade_quality import prepare
            prepare(f'rva{args.texture_ppm}-adapted',quality_overrides=read(args.quality_thresholds) if args.quality_thresholds else None)
        elif stage=='integrate':
            godot(['--import'],'import')
            folder=ROOT/'godot/station_trial/assets/church_hill_facades'
            changed=False
            for photo in read(folder/'manifest.json')['photographic_walls']:
                for name in (photo['texture'],photo.get('inferred_fill_texture')):
                    if not name:continue
                    path=folder/(name+'.import')
                    text=path.read_text(encoding='utf-8')
                    updated=text.replace('mipmaps/generate=false','mipmaps/generate=true')
                    if updated!=text:path.write_text(updated,encoding='utf-8');changed=True
            if changed:godot(['--import'],'import-mipmaps')
            godot(['--script','res://tools/bake_facades.gd'],'bake')
        elif stage=='render' and (args.screenshots or args.stage=='render'):
            capture(args.mode,args.mode,args.view_file,args.benchmark)
        elif stage=='report':
            from facade_report import report
            report()
    if args.godot_export:
        godot(['--check-only','--script','res://free_drive.gd'],'parse-export')
        subprocess.run([str(PYTHON),str(ROOT/'tools/package_richmond_free_drive.py'),'--godot',str(GODOT),
                        '--godot-notices',str(GODOT.parent/'licenses'),
                        '--output',str(OUT/'RVA-Church-Hill-Facade-Pilot-Windows.zip')],check=True)
    write(OUT/'last-command.json',{'arguments':{k:str(v) if isinstance(v,Path) else v for k,v in vars(args).items()},'seconds':time.perf_counter()-started})
    return 0


if __name__=='__main__':
    try:
        sys.exit(main())
    except (OSError,ValueError,RuntimeError,subprocess.SubprocessError) as error:
        print('Facade pilot stopped: '+str(error),file=sys.stderr)
        sys.exit(1)
