"""North 21st Street, archived stop measurements and plan view."""
import json
import math
from pathlib import Path

def measure(s):
    exit_xyz = s['exit_xyz']
    frontage_xyz = s['frontage_xyz']
    dx = exit_xyz[0] - frontage_xyz[0]
    dz = exit_xyz[2] - frontage_xyz[2]
    rise_m = frontage_xyz[1] - exit_xyz[1]
    return {'exit_to_front_m': math.hypot(dx, dz), 'rise_m': rise_m, 'nominal_m': s['truck_clearance_m_nominal']}

root = Path(__file__).resolve().parents[1]
lines = (root / "outputs/n21/verify_north21_mobility.txt").read_text(encoding="utf8").splitlines()
stops = json.loads(next(s[5:] for s in lines if s.startswith("PASS:")))["stops"]
rows = {str(i):measure(stop) for i,stop in enumerate(stops)}
out = root / "reports/street_review"
out.mkdir(parents=True,exist_ok=True)
(out/"n21_stops.json").write_text(json.dumps(rows,indent=2,allow_nan=False),encoding="utf8")
low = min(rows, key=lambda k: rows[k]["nominal_m"])
svg = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1060 590" font-family="Segoe UI, sans-serif" fill="#153346">',
       '<title>North 21st Street parking and frontage checks</title>',
       '<rect width="1060" height="590" fill="#f0eee7"/>',
       '<text x="36" y="52" font-size="30" font-weight="bold">North 21st Street</text>',
       '<text x="36" y="83" font-size="16">Archived mobility checks  /  X right, −Z up  /  10 px per metre</text>']
colors = ["#2866a1","#b24b22","#157767"]
for i,stop in enumerate(stops):
    r = rows[str(i)]
    xyz = [stop[k+"_xyz"] for k in ("park","exit","frontage")]
    x0 = sum((min(p[0] for p in xyz),max(p[0] for p in xyz)))/2
    z0 = sum((min(p[2] for p in xyz),max(p[2] for p in xyz)))/2
    pts = [(240+(x-x0)*10,167+(z-z0)*10) for x,_,z in xyz]
    svg += [f'<g transform="translate({36+i*506} 107)">',
            '<rect width="482" height="388" rx="12" fill="white"/>',
            f'<text x="24" y="39" font-weight="bold" font-size="21">Stop {i}</text>']
    if str(i)==low:
        svg.append('<text x="454" y="39" text-anchor="end" fill="#99401c">Lower nominal value*</text>')
    link = " ".join(f"{x},{y}" for x,y in pts)
    svg.append(f'<polyline points="{link}" stroke="#455f72" stroke-width="3" stroke-dasharray="5 4" fill="none"/>')
    for (x,y),color in zip(pts,colors):
        svg.append(f'<circle cx="{x}" cy="{y}" r="6" fill="{color}"/>')
    for j,(label,value) in enumerate([("Exit to frontage",r["exit_to_front_m"]),("Rise",r["rise_m"]),("Nominal clearance",r["nominal_m"])]):
        svg.append(f'<text x="24" y="{301+j*31}">{label}</text><text x="454" y="{301+j*31}" text-anchor="end">{value:.2f} m</text>')
    svg.append('</g>')
for j,(label,color) in enumerate(zip(["Park","Exit","Frontage"],colors)):
    svg.append(f'<circle cx="{46+j*120}" cy="526" r="6" fill="{color}"/><text x="{60+j*120}" y="532">{label}</text>')
spread = max(r["nominal_m"] for r in rows.values()) - rows[low]["nominal_m"]
svg.extend(['<text x="414" y="532">Dashed links show direct distances, not tested walking paths.</text>',
            f'<text x="36" y="566">* Nominal difference, before rounding, is {spread*1000:.3f} mm. Values are from simulation.</text>','</svg>'])
(out/"n21_stops.svg").write_text("\n".join(svg),encoding="utf8")
