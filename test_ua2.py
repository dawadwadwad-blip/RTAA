"""Exercise the installed EXE and its adjacent PCK in disposable profiles."""
import os,subprocess,time,sys
from pathlib import Path
root=Path(__file__).resolve().parent
exe=root.parent/'Pilot-UA2/The-Pilot-UA2.exe'
work=root/'logs'/time.strftime('packed-%Y%m%d-%H%M%S')
work.mkdir(parents=True)
print(work,flush=True)
def run(name,script='',render=False,extra=None):
    profile=work/('campaign' if name in ('opening','resume') else name)
    profile.mkdir(exist_ok=True)
    log=work/(name+'.log')
    env={k:v for k,v in os.environ.items() if not k.startswith('RVA_')}
    env.update(APPDATA=str(profile),RVA_LANDMARKS_OUT_DIR=profile.as_posix(),**(extra or {}))
    args=['--log-file',str(log)]
    if not render: args+=['--headless','--fixed-fps','60']
    else: args+=['--disable-vsync','--resolution','1920x1080']
    if script: args+=['--script',script if ':' in script else 'res://tools/'+script+'.gd']
    else: args+=['--quit-after','30']
    start=time.monotonic()
    p=subprocess.run([exe,*args],cwd=exe.parent,env=env,timeout=600)
    out=log.read_text(errors='replace') if log.exists() else ''
    if name=='test_gps_router' and 'GPS_ROUTER_FIXTURE_SUMMARY passed=139 failed=0' in out and out.count('ERROR: Parse JSON failed. Error at line 0: Expected key')==2:
        out=out.replace('ERROR: Parse JSON failed. Error at line 0: Expected key','expected malformed fixture')
    ok=p.returncode==0 and bool(out) and 'ERROR:' not in out and 'FAIL:' not in out and 'missing data:' not in out and '[FAIL]' not in out
    if name in ('opening','resume'):ok &= 'PASS:' in out
    if name=='opening':ok &= 'VCU_HEALTH_CAMPUS_BUILT buildings=87 skybridges=5' in out
    if name=='landmarks':ok &= '67 passed, 0 failed' in out and 'fell_through_terrain' not in out
    if name=='districts':ok &= out.count('SWEEP ')==5 and out.count('failed=0')>=5
    if name=='profile':ok &= 'PASS:' in out
    print(name,p.returncode,round(time.monotonic()-start,1),ok,out[-200:],flush=True)
    return ok
if __name__=='__main__':
    if 'districts' in sys.argv:sys.exit(not run('districts',str(root/'profile_districts.gd'),True))
    if 'roads' in sys.argv:sys.exit(not run('roads',str(root/'profile_roads.gd'),True))
    if 'landmarks' in sys.argv:sys.exit(not run('landmarks',str(root/'profile_landmarks.gd'),True))
    if 'profile' in sys.argv:sys.exit(not run('profile',str(root/'profile_opening.gd'),True))
    ok=run('menu',render=True)
    ok &= run('opening','verify_alpha')
    ok &= run('resume','verify_alpha',extra={'RVA_ALPHA_RELOAD':'1'})
    for test in ['verify_wilson_motion','test_traffic_reservations_and_crossings','verify_audio_settings','verify_graphics_settings','test_gps_router','test_pilot_recovery','verify_gps_navigation']:
        ok &= run(test,test)
    sys.exit(not ok)
