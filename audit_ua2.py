"""Audit the unencrypted Godot 4.7 pack and bind the artifact to its inputs."""
import hashlib,json,struct
from pathlib import Path
root=Path(__file__).resolve().parent
m=json.loads((root/'integration.json').read_text())
exe=(root/m['windows']).resolve()
pck=exe.with_suffix('.pck')
def digest(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
with pck.open('rb') as f:
    assert f.read(8)==b'GDPC'+struct.pack('<I',4)
    f.seek(24)
    base,index=struct.unpack('<QQ',f.read(16))
    f.seek(index)
    def num():return struct.unpack('<I',f.read(4))[0]
    count=num()
    entries={}
    for _ in range(count):
        path=f.read(num()).rstrip(bytes(1)).decode()
        entries[path]=struct.unpack('<QQ16sI',f.read(36))
    assert count==len(entries) and sorted(entries)==(exe.parent/'contents.txt').read_text().splitlines()
    differences=[]
    for name,(offset,size,md5,flags) in entries.items():
        if name in m['sha256'] or name.endswith(('.gd','.godot','.gdshader')):
            f.seek(base+offset)
            data=f.read(size)
            assert hashlib.md5(data).digest()==md5,name
            if name in m['sha256']:assert hashlib.sha256(data).hexdigest()==m['sha256'][name],name
            if data!=(root/m['project']/name).read_bytes():differences.append(name)
    assert set(m['sha256'])<=entries.keys()
    print('Differences',differences,flush=True)
    assert not differences, differences
    info=dict(runtime='f80fcc0',files=count,test_script_differences=differences,sha256={p.name:digest(p) for p in [exe,pck,exe.parent/'contents.txt']},inputs=m['sha256'])
    (root/'ua2-build.json').write_text(json.dumps(info,indent=2))
