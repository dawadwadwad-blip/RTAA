"""Update the local index while preserving the reviewed camera and baked models."""
from match_church_hill_sites import *
import shutil, subprocess, sys
def main():
    pending=root/'outputs/church-hill-refresh'
    subprocess.run([sys.executable,str(root/'tools/match_church_hill_sites.py')],env={**os.environ,'CH_REVIEW_DIR':pending.name},check=True)
    cameras=read(pending/'cameras.json')
    new={c['filename']:c for c in cameras}
    if any(new.get(c['filename'])!=c for c in read(out/'cameras.json')):
        raise ValueError('Previous frames or calibration changed. Review before merging.')
    prior={r['id']:r for r in read(out/'sites.json')}
    current=read(pending/'sites.json')
    screened=read(root/'data/church_hill_site_screen.json')
    for r in current:
        old=prior.get(r['id'])
        if not old or not old['views'] or r['id'] not in screened:continue
        selected=screened[r['id']][1]
        v=next(t for t in old['views'] if t['filename']==selected)
        r['views']=[v]+[t for t in r['views'] if t['filename']!=selected][:3]
    if not set(screened).issubset(r['id'] for r in current if r['views']):
        raise ValueError('Reviewed coverage disappeared')
    save('sites.json',current)
    for name in ('cameras.json','unassigned_frames.json'):
        shutil.copyfile(pending/name,out/name)
    for script in ('build_church_hill_screen.py','church_hill_site_gallery.py'):
        subprocess.run([sys.executable,str(root/'tools'/script)],check=True)
if __name__=='__main__':main()
