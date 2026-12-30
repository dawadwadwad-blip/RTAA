"""Build Wilson's articulated glTF from the supplied 1280 x 720 turnaround. Requires numpy."""
from pathlib import Path
import json
import struct
import numpy as np

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[1] / 'godot/station_trial/assets/ren/ren.glb'
doc = dict(asset=dict(version='2.0'), scene=0, scenes=[dict(nodes=[0])],
           nodes=[], meshes=[], materials=[], animations=[], bufferViews=[], accessors=[])
data = bytearray()
scale = np.array([1, -1, 1]) * (1.72 / 587)
origins = []
parts = {}


def append(items, value):
    items.append(value)
    return len(items) - 1


def view(raw):
    start = len(data)
    data.extend(raw)
    data.extend(bytes(-len(data) % 4))
    return append(doc['bufferViews'], dict(buffer=0, byteOffset=start, byteLength=len(raw)))


def accessor(values, kind):
    a = np.array(values, dtype='<u2' if kind == 'indices' else '<f4').reshape(len(values), -1)
    return append(doc['accessors'], dict(bufferView=view(a.tobytes()), count=len(a),
        type={1:'SCALAR', 2:'VEC2', 3:'VEC3', 4:'VEC4'}[a.shape[1]],
        componentType=5123 if kind == 'indices' else 5126,
        min=a.min(0).tolist(), max=a.max(0).tolist()))


doc['images'] = [dict(name='RenPalette', mimeType='image/jpeg',
                      bufferView=view((HERE / 'turnaround.jpg').read_bytes()))]
doc['textures'] = [dict(source=0)]
colors = dict(ink='281f20', gold='edab33', rose='cb6961', steel='abb3bc', board='815839',
              paper='f3e8d5', skin='ca9071', hair='362920', navy='24344b', leather='493529')
for name in ['Artwork', *colors]:
    pbr = dict(metallicFactor=0, roughnessFactor=.86)
    if name == 'Artwork':
        pbr['baseColorTexture'] = dict(index=0)
    else:
        pbr['baseColorFactor'] = [(c/255)**2.2 for c in bytes.fromhex(colors[name])] + [1]
    append(doc['materials'], dict(name=name, pbrMetallicRoughness=pbr, doubleSided=True))


def joint(name, parent, xyz):
    origins.append(np.array(xyz))
    offset = origins[-1] - (origins[parent] if parent is not None else [0,666,0])
    i = append(doc['nodes'], dict(name=name, translation=(offset * scale).tolist()))
    if parent is not None:
        doc['nodes'][parent].setdefault('children', []).append(i)
    return i


def surface(node, rows, uv, color='Artwork'):
    vertices, coords, triangles = parts.setdefault((node, color), ([], [], []))
    for r, row in enumerate(rows):
        for c, v in enumerate(row):
            i = len(vertices)
            vertices.append((np.array(v) - origins[node]) * scale)
            coords.append(uv[r][c] if uv else [0,0])
            if r and c:
                a = i - len(row)
                triangles.extend([a-1, i-1, i, a-1, i, a])


def loft(node, sections, color='Artwork', power=.8):
    # Cross sections from crown to sole. Front and rear panels have independent UVs.
    for face in [1,-1]:
        rows, uv = [], []
        for y, x, w, depth, z, *mapping in sections:
            fx, bx, ty, tw = mapping or [196+x,671-x,y,w]
            row, tex = [], []
            for t in np.linspace(-np.pi/2, np.pi/2, 17):
                u = np.sign(t)*abs(np.sin(t))**power
                row.append([x+face*w*u, y, z+face*depth*np.cos(t)**power])
                tex.append([(fx if face == 1 else bx)+max(0,tw-2)*u, ty])
            rows.append(row)
            uv.append(tex)
        surface(node, rows, uv, color)


def rod(node, a, b, radius, color):
    axis = np.subtract(b,a).astype(float)
    axis /= np.linalg.norm(axis)
    u = np.cross(axis, [0,1,0] if abs(axis[1]) < .9 else [1,0,0])
    u *= radius / np.linalg.norm(u)
    v = np.cross(axis,u)
    ring = [u*np.cos(t)+v*np.sin(t) for t in np.linspace(0,-2*np.pi,9)]
    surface(node, [[p+k*d for d in ring] for p,k in [(a,0),(a,1),(b,1),(b,0)]], None, color)


def block(node, x,y,z,w,h,d,color):
    loft(node, [(y+dy,x,w*k,d*k,z) for dy,k in [(-h,0),(-h,1),(h,1),(h,0)]],
         color=color, power=.18)


root = joint('RenRig', None, [0,666,0])
hips = joint('Pelvis',root,[0,370,0])
torso = joint('Shirt',hips,[0,342,0])
head = joint('Head',torso,[0,163,0])
loft(hips, [(334,0,45,29,0),(344,0,54,36,0),(355,0,55,37,0),
            (382,0,59,41,-2),(405,0,56,36,-1),(416,0,42,24,0),(417,0,0,0,0)])
loft(torso, [(148,0,17,19,0),(166,0,21,23,0),(176,0,31,29,0),(194,0,67,37,0),
             (210,0,73,42,0),(241,0,65,47,0),(275,0,58,44,0),(309,0,55,40,0),
             (330,0,59,42,0),(341,0,51,35,0),(342,0,0,0,0)])
# Project the frontal likeness over a shaped brow, jaw, cheekbones and chin.
loft(head, [(79,0,0,0,-3,196,671,82,0),(82,0,13,17,-3),(90,-1,25,29,-3),
            (104,0,32,35,-3),(116,0,30,35,-3),(125,0,28,34,-2),
            (136,0,28,34,-1),(146,0,24,31,3),(157,0,21,24,9),
            (166,0,13,15,16),(169,0,0,0,21)],power=.72)
loft(head, [(125,0,1,1,31),(140,0,5,6,32),(144,0,6,4,33),(146,0,2,1,33)])
for s in [-1,1]:
    loft(head, [(121,s*28,1,1,1),(126,s*29,4,7,1),(136,s*28,4,6,1),
                (144,s*27,1,2,1)],color='skin')
    frame = [(2,125,35),(21,124,30),(22,127,30),(20,135,31),(6,136,35),(3,133,35),(2,125,35)]
    for a,b in zip(frame,frame[1:]):
        rod(head,[s*a[0],*a[1:]],[s*b[0],*b[1:]],.95,'ink')
    rod(head,[s*21,125,30],[s*31,124,-5],1.25,'ink')
    if s > 0:
        continue
    rod(head,[s*35,113,18],[s*31,133,-21],1.65,'gold')
    rod(head,[s*31,133,-21],[s*31,135,-25],1.7,'rose')
    rod(head,[s*35,113,18],[s*35,111,22],1.15,'leather')

rod(head,[-3,126,35],[3,126,35],1,'ink')
block(torso,0,286,46,12,18,1.5,'navy')
block(torso,0,286,48,9,14,.6,'paper')
block(torso,0,278,49,8,1.5,.4,"navy")
block(torso,-4,285,49,3,4,.4,"steel")
block(torso,4,284,49,3,.8,.4,"steel")
block(torso,4,288,49,3,.8,.4,"steel")
block(torso,0,267,47,3,4,1,'steel')
block(hips,0,352,38,8,6,1,'steel')
block(hips,0,352,39,6,4,1,'leather')
limbs = []
for s, suffix in [(-1,'R'),(1,'L')]:
    thigh = joint('Thigh'+suffix,hips,[s*31,385,0])
    calf = joint('Shin'+suffix,thigh,[s*40,506,2])
    foot = joint('Shoe'+suffix,calf,[s*45,628,0])
    loft(thigh, [(365,s*30,18,24,0),(384,s*31,29,39,0),(411,s*32,30,37,0),
                 (455,s*37,25,30,0),(493,s*40,22,24,1),(507,s*40,23,24,2),
                 (519,s*40,18,18,2),(523,s*40,0,0,2)])
    loft(calf, [(488,s*40,0,0,0),(495,s*40,19,20,0),(511,s*40,22,24,0),
                (528,s*41,21,24,-2),(555,s*43,22,25,-4),(601,s*45,19,21,0),
                (612,s*45,23,24,1),(631,s*45,20,21,0),(638,s*45,17,20,0),(639,s*45,0,0,0)])
    shoe_rows = [(622,s*45,15,18,0),(638,s*45,18,26,2),(649,s*48,21,39,14),
                (658,s*49,22,44,19),(664,s*49,22,44,19),(665,s*49,0,0,19)]
    loft(foot, [(y,x,w,d,z,196+s*54,671-s*52,min(y,660),min(w,12))
                for y,x,w,d,z in shoe_rows],power=.63)
    arm = joint('Sleeve'+suffix,torso,[s*69,211,0])
    elbow = joint('Forearm'+suffix,arm,[s*94,303,0])
    def sleeve(node, rows):
        loft(node, [(y,s*x,w,d,z,196+s*ref,671-s*ref,ty,max(3,w-5))
                    for y,x,w,d,z,ref,ty in rows])
    sleeve(arm, [(191,63,2,3,0,63,195),(198,68,10,19,0,68,202),
                 (218,73,20,31,0,70,221),(251,82,20,26,0,78,251),
                 (267,85,20,24,0,85,265),(275,86,16,19,0,86,274),
                 (301,94,15,16,0,99,298),(315,94,8,9,0,104,310),(316,94,0,0,0,104,310)])
    sleeve(elbow, [(289,94,0,0,0,95,294),(298,94,14,15,0,99,298),
                   (315,96,15,17,3,106,314),(341,97,12,13,9,120,337),
                   (370,98,9,10,16,132,364),(388,98,11,15,20,140,379),
                   (396,99,9,14,22,147,395),(399,99,0,0,22,147,395)])
    for j,length in enumerate([16,22,23,20]):
        z = 12+j*7
        loft(elbow, [(391,s*100,4,3.7,z),(399,s*100,5,3.8,z),
                     (394+length,s*97,4,3.4,z+2),(397+length,s*94,2,2,z+3),
                     (398+length,s*94,0,0,z+3)],color="skin")
    loft(elbow, [(376,s*96,2,3,24),(385,s*91,5,6,29),
                 (398,s*88,4,4,28),(402,s*89,1,2,27)],color="skin")
    limbs.append((s,thigh,calf,foot,arm,elbow))
board = joint('Clipboard',limbs[1][-1],[108,391,23])
block(board,108,411,20,2,49,36,'board')
block(board,110,411,20,1,45,32,'paper')
block(board,112,370,20,1.5,6,15,'steel')
block(board,112,364,20,1.5,5,6,'ink')

for (node, color), (verts, uv, indices) in parts.items():
    n = doc['nodes'][node]
    if 'mesh' not in n:
        n['mesh'] = append(doc['meshes'], dict(name=n['name'], primitives=[]))
    xyz = np.array(verts)
    normals = np.zeros_like(xyz)
    tri = np.reshape(indices,(-1,3))
    a,b,c = xyz[tri].transpose(1,0,2)
    cross = np.cross(b-a,c-a)
    for ids in tri.T:
        np.add.at(normals,ids,cross)
    normals /= np.maximum(np.linalg.norm(normals,axis=1,keepdims=True),1e-12)
    normals[~normals.any(axis=1)] = [0,1,0]
    attrs = dict(POSITION=accessor(xyz,'pos'), NORMAL=accessor(normals,'normal'))
    if color == 'Artwork':
        attrs['TEXCOORD_0'] = accessor(np.array(uv)/[1280,720],'uv')
    doc['meshes'][n['mesh']]['primitives'].append(dict(attributes=attrs,
        indices=accessor(indices,'indices'),material=['Artwork',*colors].index(color)))


def rotation(x=0,y=0,z=0):
    a,b,c = np.radians([x,y,z])/2
    i,j,k = np.sin([a,b,c])
    u,v,w = np.cos([a,b,c])
    return [i*v*w-u*j*k,u*j*w+i*v*k,u*v*k-i*j*w,u*v*w+i*j*k]


for carry in [False, True]:
    for walk in [False, True]:
        anim = dict(name=('Carry' if carry else '')+('Walk' if walk else 'Idle'), channels=[],samplers=[])
        doc['animations'].append(anim)
        phase = np.linspace(0,2*np.pi,25)
        times = accessor(phase/(2*np.pi)*(.68 if walk else 3.8),'time')
        def track(node, fn, path='rotation'):
            samples = accessor([fn(t) for t in phase],path)
            index = append(anim['samplers'], dict(input=times,output=samples))
            anim['channels'].append(dict(sampler=index,target=dict(node=node,path=path)))
        track(hips,lambda t:[0, (296 + (-28*np.cos(t)**2 if walk else 0))*scale[0], 0], 'translation')
        track(torso,lambda t:rotation(3 if walk else .8*np.sin(t), (2 if carry else 6)*np.cos(t) if walk else 0))
        track(head,lambda t:rotation(-2 if walk else np.sin(t), -3*np.cos(t)))
        for s,thigh,calf,foot,arm,elbow in limbs:
            track(thigh,lambda t:rotation(s*31*np.cos(t)-5 if walk else 0))
            track(calf,lambda t:rotation(9+48*max(0,s*np.sin(t))**2 if walk else 0))
            track(foot,lambda t:rotation(-4-s*19*np.cos(t) if walk else 0,s*7))
            track(arm,lambda t:rotation(-10 if carry else (-s*25*np.cos(t) if walk else np.sin(t)),0,-s*14 if carry else 0))
            track(elbow,lambda t:rotation(-58 if carry else (-18 if walk else -4)))
doc['buffers'] = [dict(byteLength=len(data))]
header = json.dumps(doc,separators=(',',':')).encode()
header += b' '*(-len(header)%4)
OUT.write_bytes(struct.pack('<4sIII4s',b'glTF',2,28+len(header)+len(data),len(header),b'JSON')+
                header+struct.pack('<I4s',len(data),b'BIN\0')+data)


