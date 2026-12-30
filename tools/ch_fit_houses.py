"""Approximate shot registration from a manually inspected 400px reference sheet.
Anchor coordinates use the native photographed framing. They are control points
for camera fitting, not holdout validation and not scores of architectural accuracy.
"""
from collections import defaultdict
import math, json

from scipy.optimize import least_squares
from ch_source_viewer import jobs, read, ROOT, CALIBRATION
# [fraction on facade, height relative to building datum, image x, image y].
# Use eaves or opening centres away from projecting porches and trees.
POINTS={
"CH-1521978141_0":[[.194,6.31,219,115],[.478,6.31,246,112],[.795,6.31,280,108],[.194,3.03,220,169],[.478,3.03,245,168],[1,8.9,296,53]],
"CH-746447718_0":[[1,8.64,256,104],[.82,6.66,233,126],[.51,6.66,202,133],[.82,1.58,229,208]],
"CH-746447718_1":[[1,8.64,216,166],[1,0,216,232],[.82,1.58,202,215]],
"CH-06_0":[[0,8.78,150,478-400],[.16,6.45,165,113],[.48,6.45,191,109],[.799,6.45,220,103],[.16,3,165,179],[.799,1.38,226,206]],
"CH-751156512_0":[[-.54,9.03,217,145],[1,9.03,256,151],[-.54,0,218,237]],
"CH-751156512_1":[[-.54,9.03,234,40],[-.27,6.565,265,92],[.243,6.565,321,81],[.243,3.1,321,178]],
"CH-751156545_0":[[0,8.22,151,117],[.116,6.45,166,135],[.212,6.45,176,133],[.413,6.45,201,129],[.587,6.45,224,124],[.116,3,166,183],[.587,3,224,182]],
"CH-751156545_1":[[1,8.22,170,96],[.884,6.45,555-400,112],[.587,6.45,519-400,103],[.413,6.45,489-400,97],[.212,6.45,458-400,86],[.212,3,451-400,151],[.587,3,515-400,160]],
"CH-01_0":[[1,8.21,114,48],[1,0,114,214]],
"CH-01_1":[[0,8.21,77,115],[1,8.21,175,71],[.176,6.29,97,130]],
"CH-1518535656_0":[[0,8.37,284,53],[.206,6.09,322,103],[.785,6.09,381,95],[.198,1.01,306,215]],
"CH-1518535656_1":[[0,8.37,60,135],[.206,6.09,71,163],[.785,6.09,86,161]],
"CH-751156474_0":[[1,8.37,138,120],[.206,6.09,106,159],[.785,6.09,125,156]],
"CH-753721987_0":[[1,4.06,133,160],[.814,1.44,110,188]],
"CH-753721987_1":[[0,4.06,92,158],[1,4.06,227,146],[1,0,227,215],[.814,1.44,196,190]],
"CH-822722115_0":[[0,7.82,199,127],[1,7.82,265,114],[.495,0,228,226],[.495,5.31,229,156],[.816,5.31,252,154]],
"CH-822722115_1":[[1,0,144,249],[.816,5.31,113,74],[.495,5.31,61,54],[.495,.07,57,267]],
"CH-822722115_2":[[1,7.82,13,62],[1,0,13,228]],
"CH-266957167_0":[[0,9.34,660-400,62],[1,9.34,745-400,40],[.705,6.39,716-400,115],[.215,6.39,680-400,123],[.705,3.32,716-400,182]],
"CH-266957167_1":[[0,9.34,1121-800,132],[1,9.34,1166-800,123],[.705,6.39,1155-800,156],[.215,6.39,1134-800,157]],
}

def calibrate(source="houses.json", points_by_view=POINTS):
    batch=jobs(read(ROOT/'data/ch_reconstruction'/source),{})
    anchors=defaultdict(list)
    for j in batch:
        b=j['b']; s=j['spec']; i=s['edge']; pts=b['pts_xz_world']
        a,d=pts[s.get("front_end",(i+1)%len(pts))],pts[i]
        for c in j['photos']:
            for frac,h,x,y in points_by_view.get(c['key'],[]):
                anchors[c['filename']].append((c,a[0]+frac*(d[0]-a[0]),b['ground_y']+s.get('grade',0)+h,a[1]+frac*(d[1]-a[1]),x,y))
    config=read(CALIBRATION)
    for name,points in anchors.items():
        c=points[0][0]
        f=200/math.tan(math.radians(c['fov']/2))
        def residual(o):
            yaw=math.radians(c['grid_yaw']+o[2])
            co,si=math.cos(yaw),math.sin(yaw)
            err=[]
            for _,x,y,z,u,v in points:
                xx=x-c['x']-o[0]; zz=z-c['z']+o[1]
                depth=xx*si-zz*co
                err.extend([200+f*(xx*co+zz*si)/depth-u,200-f*(y-c['y']-o[3])/depth-v])
            return err
        opt=least_squares(lambda o:residual(o)+[o[0]*1.7,o[1]*1.7,o[2]*2.3,o[3]*3],
            [0,0,0,0],bounds=([-6,-6,-5,-1.8],[6,6,5,2.5]),loss='soft_l1',f_scale=3).x
        config[name]={key:round(float(v),3) for key,v in zip(['east_m','north_m','yaw_deg','delta_y'],opt)}
        print(name,config[name])
    shifted=jobs(read(ROOT/'data/ch_reconstruction'/source),config)
    for j in shifted:
        for c in j['photos']:
            name=c['filename']
            if name in anchors and 'delta_y' in config[name]:
                ey=anchors[name][0][0]['y']+config[name].pop('delta_y')
                config[name]['height_m']=round(ey-c['terrain_y'],3)
    CALIBRATION.write_text(json.dumps(config,indent=2)+'\n')
if __name__=='__main__':calibrate()
