from pathlib import Path
import subprocess,sys
video = Path('reports/roads')
ff = Path('../.tools/ffmpeg/bin/ffmpeg.exe')
def encode(folder,pattern,name,fps):
    path = video / (name+'.mp4')
    src=Path('evidence')/folder
    frames=sorted(src.glob(pattern.split('%')[0]+'*.jpg'))
    assert frames and all(frame.name==pattern%i for i,frame in enumerate(frames)), frames[:1]
    subprocess.run([ff,'-loglevel','error','-y','-framerate',str(fps),'-i',str(src/pattern),
        '-c:v','libx264','-threads','2','-preset','veryfast','-crf','19','-pix_fmt','yuv420p','-movflags','+faststart',str(path)],check=True)
    print(path,len(frames))
if 'base' in sys.argv:
    encode('ringbefore','a14013_%05d.jpg','Ring-Before',15)
    encode('before','2_-1_%03d.jpg','Curb-Before',20)
    encode('after','-1_2_-1_%03d.jpg','Curb-After',20)
if 'ramps' in sys.argv:
    for k,name in [('d501f1','West-Exit'),('a8b262','West-Entry'),('f8604e','East-Exit'),('bc9a74','East-Entry'),('a14013','Ring-After')]:
        encode('west' if k=='d501f1' else 'candidate',k+'_%05d.jpg',name,15)
if 'long' in sys.argv:
    encode('candidate','1a4ccf_%05d.jpg','Southside-Drive',15)
