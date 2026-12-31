from pathlib import Path
import os,shutil,subprocess
root=Path(__file__).resolve().parent
from alpha_inputs import check
check(root)
s=root/'godot/station_trial'
out=root.parent/'Pilot-Alpha-Windows'
out.mkdir(exist_ok=True)
stage=out/'staging'
stage.mkdir(exist_ok=True)
tool=root.parent/'.tools/godot-4.7.2'
exe=next(tool.glob('*win64.exe'))
files=[]
for p in s.rglob('*'):
 r=p.relative_to(s).as_posix()
 if not p.is_file() or r.startswith(('outputs/','.godot/editor/','.godot/shader_cache/','compare_tmp','override.cfg','export_presets.cfg')):continue
 if r.endswith(('street_completion_inputs.json','.tmp','.log','_tmp.gd')):continue
 files.append(r)
(stage/'contents.txt').write_bytes(('\n'.join(sorted(files))).encode())
shutil.copy2(exe,stage/'The-Pilot-Alpha.exe')
subprocess.run([next(tool.glob('*console.exe')),'--headless','--log-file',out/'pack.log','--path',s,'-s','res://tools/pack_alpha.gd'],env=dict(os.environ,ALPHA_OUT=str(stage),APPDATA=str(stage)),check=True)

for file in ['contents.txt','The-Pilot-Alpha.exe','The-Pilot-Alpha.pck']:
    (stage/file).replace(out/file)
print('Windows development pack ready',out)
