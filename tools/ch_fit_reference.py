"""Fit source camera offsets against manually paired facade landmarks.

Run after modifying the benchmark geometry or control points. These residuals
measure camera fit on the same observations, not independent visual quality.
"""
import math
import json
from scipy.optimize import least_squares
from statistics import median
from ch_source_viewer import ROOT, OUT, CALIBRATION, jobs, read

# [distance along front from corner in m, sill/feature elevation relative to
# model origin in m, raw column, raw row]. Negative distance = side wall.
CONTROLS = {
    '37.53012_-77.42082_pWbhRo3Nw_h180.jpg': [
        [0,10.7,2,182],[14.9,10.7,185,110],[7.45,11.51,75,131],
        [2,5.18,17,273],[4.7,5.18,44,269],[7.45,5.18,75,265],
        [10.2,5.18,115,261],[12.9,5.18,154,254],[16.35,5.18,220,249],
        [19.3,5.18,292,244],[22.25,5.18,383,228],[25.2,5.18,507,206],
        [16.35,8.35,220,159],[19.3,8.35,292,136],[22.25,8.35,383,110],[25.2,8.35,507,73]],
    '37.530006_-77.420633_pQS0KQh3x_h270.jpg': [
        [14.9,10.7,132,28],[12.9,5.18,49,212],[16.35,5.18,182,236],
        [19.3,5.18,264,247],[22.25,5.18,323,257],[25.2,5.18,367,263],
        [28.15,5.18,402,269],[30.6,5.18,438,270],[32.95,5.18,474,278],
        [34.2,10.7,487,205],[16.35,8.35,182,122],[19.3,8.35,264,151],
        [22.25,8.35,323,174],[25.2,8.35,367,191],[28.15,8.35,402,205]],
    '37.529855_-77.420386_pU2g-vgOl_h270.jpg': [
        [0,10.7,355,155],[2,8.35,377,201],[4.7,8.35,403,211],
        [7.45,8.35,429,217],[10.2,8.35,453,227],[12.9,8.35,469,234],
        [14.9,10.7,479,212],[7.45,11.51,429,169],[34.2,10.7,558,246],
        [-1.79,8.35,327,201],[-5.25,8.35,265,211],[-8.71,8.35,212,217],
        [-12.17,8.35,168,229],[-15.63,8.35,130,235],[-26.43,10.7,74,221]]
}

def fit(job):
    points = job['b']['pts_xz_world']
    bx, bz = points[0]
    output = {}
    for c in job['photos']:
        controls = CONTROLS[c['filename']]
        f = 320/math.tan(math.radians(c['fov']/2))
        def errors(offset):
            east,north,heading,h = offset
            angle = math.radians(c['grid_yaw']+heading)
            co, si = math.cos(angle), math.sin(angle)
            res = []
            for d,y,u,v in controls:
                ax,az = points[1] if d<0 else points[-1]
                frac = abs(d)/math.hypot(ax-bx,az-bz)
                x = bx + (ax-bx)*frac - c['x']-east
                z = bz + (az-bz)*frac - c['z']+north
                depth = x*si-z*co
                res.extend([320+f*(x*co+z*si)/depth-u,
                            320-f*(y+job['b']['ground_y']-c['terrain_y']-h)/depth-v])
            return res
        offsets = least_squares(lambda p: errors(p)+[p[0]*2,p[1]*2,p[2]*4,(p[3]-2.5)*7],
                                [0,0,0,2.5], bounds=([-6,-6,-6,1],[6,6,6,4]),loss='soft_l1', f_scale=5).x
        rounded = [round(float(v),3) for v in offsets]
        res = errors(rounded)
        output[c['filename']] = dict(zip(('east_m','north_m','yaw_deg','height_m'),rounded))
        print(c['filename'],rounded,'median pixel error',round(median(math.hypot(x,y) for x,y in zip(res[::2],res[1::2])),2))
    # Keep the fitted world-space eye fixed after re-sampling a sloping street.
    adjusted=jobs({job['b']['id']:job['spec']},output)[0]['photos']
    for photo,shifted in zip(job['photos'],adjusted):
        data=output[photo['filename']]
        data['height_m']=round(data['height_m']+photo['terrain_y']-shifted['terrain_y'],3)
    return output

if __name__ == '__main__':
    config = read(CALIBRATION) if CALIBRATION.exists() else {}
    old = dict(config)
    for k in CONTROLS:
        config.pop(k,None)
    job = jobs(read(ROOT/'data/ch_reconstruction/factory.json'),config)[0]
    old.update(fit(job))
    CALIBRATION.write_text(json.dumps(old,indent=2)+'\n')
