"""Check every embedded source and Godot render using a moved, offline HTML copy."""
import base64,json,hashlib,re,sys,tempfile
from pathlib import Path
from io import BytesIO
from PIL import Image

def verify(viewer):
    with tempfile.TemporaryDirectory() as tmp:
        moved=Path(tmp)/'review.html'
        moved.write_bytes(viewer.read_bytes())
        page=moved.read_text(encoding='utf8')
        payload=json.JSONDecoder().raw_decode(page.split('const {sites,files}=',1)[1])[0]
        assert not re.search(r'\b(?:src|href)="(?:file:|https?:|\.{1,2}/)',page)
        files=payload['files']
        keys=set()
        for site in payload['sites']:
            for name in ('elevation','oblique','focused_old','focused_new'):
                keys.add(site[name])
            for p in site['views']:
                assert p['filename']==p['ref']
                assert p['old']==p['key']+'_old.jpg' and p['new']==p['key']+'_new.jpg'
                assert files[p['old']]!=files[p['new']]
                keys.update([p['ref'],p['old'],p['new']])
        assert keys==files.keys()
        for key,value in files.items():
            header,text=value.split(',',1)
            assert header=='data:image/jpeg;base64'
            with Image.open(BytesIO(base64.b64decode(text,validate=True))) as image:
                image.load()
                assert image.width>0 and image.height>0
                assert any(hi-lo>10 for lo,hi in image.getextrema()),key
        print(len(payload['sites']),'sites',sum(len(s['views']) for s in payload['sites']),'camera triplets',len(files),'decodable standalone images')
if __name__=='__main__':
    verify(Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]/'outputs/ch-reconstruction/index.html')
