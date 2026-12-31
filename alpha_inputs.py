from pathlib import Path
import hashlib,json,re

def check(root):
    m=json.loads((root/'integration.json').read_text())
    s=root/m['project']
    for f,digest in m['sha256'].items():
        if hashlib.sha256((s/f).read_bytes()).hexdigest()!=digest:
            raise ValueError('Unpinned input '+f)
    a=s/'assets/rva_gis/pilot'
    scene=(a/'richmond_free_drive.tscn').read_text(encoding='utf8')
    if set(re.findall('free_drive_[a-f0-9]{16}',scene))!={m['generation']}:
        raise ValueError('Mixed world generations')
    if len(list((a/m['generation']).rglob('*.scn')))!=m['generation_files']:
        raise ValueError('Cell count changed')
    paths=set(re.findall('res://[^"\\n]+?\\.scn',scene))
    for x in paths:
        if not (s/x[6:]).is_file():raise FileNotFoundError(x)
    for f in ('ch_photo','rva_gis/hill_cache','rva_gis/terrain_cache'):
        cache=json.loads((s/'assets'/f/'manifest.json').read_text())
        if f!='ch_photo':
            for path,expected in cache['sources'].items():
                if hashlib.md5((s/path[6:]).read_bytes()).hexdigest()!=expected:
                    raise ValueError('Stale '+f+' input '+path)
        for name,cell in cache['cells'].items():
            if not (s/name[6:]).exists():raise FileNotFoundError(name)
            for x in ([cell] if isinstance(cell,str) else [cell['cut'],*cell['chunks']]):
                if not (s/x[6:]).is_file():raise FileNotFoundError(x)
    print('Alpha inputs pinned',len(paths),'referenced scenes',flush=True)
if __name__=='__main__':check(Path(__file__).resolve().parent)
