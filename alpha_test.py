"""Run with the project's GIS Python. Every invocation uses new test profiles."""
from pathlib import Path
import os, subprocess, sys, time

ROOT = Path(__file__).resolve().parent
PROJECT = ROOT / 'godot/station_trial'
ENGINE = next((ROOT.parent/'.tools/godot-4.7.2').glob('*console.exe'))
BUILD = ROOT.parent/'Pilot-Alpha-Windows'
SUITE = """
verify_graphics_settings verify_input_settings verify_input_world_integration
verify_pause_controller verify_pause_menus verify_world_interaction verify_wilson_motion
test_gps_router verify_gps_navigation test_expanded_traffic test_pilot_recovery
verify_pilot_recovery verify_vehicle_interaction verify_pilot_story
verify_pilot_story:RVA_PERMIT_RELOAD=1 verify_alpha verify_alpha:RVA_ALPHA_RELOAD=1
verify_freeways verify_pilot_rc verify_alpha_corridor verify_alpha_probes
verify_street_completion bench_graphics_presets alpha_soak
""".split()

def run(spec, folder, packaged=False):
    name, _, setting = spec.partition(':')
    work = folder/name
    work.mkdir(parents=True, exist_ok=True)
    env = {k:v for k,v in os.environ.items() if not k.startswith('RVA_')}
    env.update(APPDATA=str(work), RVA_COMPLETION_REPORT=str(work/'roads.json'), RVA_TRAFFIC_TRIAL='0')
    if setting:
        key, value = setting.split('=',1)
        env[key] = value
    args = ['--headless','--fixed-fps','60']
    if name in ('bench_graphics_presets','alpha_soak','verify_alpha_stream'):
        env.update(RVA_GFX_PRESET='balanced',RVA_GFX_VIEW_FRAMES='180',RVA_GFX_ROUTE_FRAMES='1500')
        args = ['--disable-vsync','--rendering-method','gl_compatibility','--resolution','1280x720']
        if name == 'alpha_soak':
            args += ['--max-fps','60']
    if name in ('bench_graphics_presets','alpha_soak','verify_pilot_rc','verify_alpha','verify_alpha_stream'):
        env.update(RVA_TRAFFIC_TRIAL='1', RVA_TRAFFIC_CONFIG='res://data/richmond_expanded_traffic.json')
    log = work/('reload.log' if 'RELOAD' in spec else 'run.log')
    cmd = [BUILD/'The-Pilot-Alpha.exe'] if packaged else [ENGINE,'--path',PROJECT]
    cmd += args + ['--log-file',log,'--script','res://tools/'+name+'.gd']
    with log.with_suffix('.txt').open('w') as f:
        proc = subprocess.run(cmd,cwd=BUILD if packaged else ROOT,stdout=f,stderr=subprocess.STDOUT,env=env)
    output = log.read_text(errors='replace') if log.exists() else ''
    ok = proc.returncode == 0 and 'SCRIPT ERROR:' not in output and bool(output)
    if name == 'verify_alpha_stream':
        ok &= 'STREAM_RESULT true' in output and 'ERROR:' not in output
    if name in ('verify_alpha','alpha_soak'):
        ok &= ('PASS:' if name == 'verify_alpha' else 'SOAK_RESULT') in output and 'ERROR:' not in output
    print(spec, 'PASS' if ok else 'FAIL', log, flush=True)
    return ok

if __name__=='__main__':
    from alpha_inputs import check
    check(ROOT)
    folder = ROOT/'logs'/time.strftime('%Y%m%d-%H%M%S')
    packed = '--packed' in sys.argv
    cases = [x for x in sys.argv[1:] if x!='--packed'] or (
        ['verify_alpha','verify_alpha:RVA_ALPHA_RELOAD=1'] if packed else SUITE)
    failed = [case for case in cases if not run(case,folder,packed)]
    print('Failures',failed)
    sys.exit(int(bool(failed)))
