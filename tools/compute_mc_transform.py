import json
import math

GIS_PATH = r"C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Monumental-Church\data\vcu_health_campus_buildings.json"
with open(GIS_PATH, "r", encoding="utf-8") as f:
    data = json.load(f)

target = None
for b in data.get("buildings", []):
    if str(b.get("id")) == "224530979":
        target = b
        break

if not target:
    raise SystemExit("Building 224530979 not found!")

print("TARGET:", {k: target[k] for k in ("id", "name", "area", "h", "y_min", "y_avg", "y_max", "center") if k in target})
pts = target.get("pts", target.get("poly", target.get("polygon", [])))
print("Keys:", list(target.keys()))
print(f"Points ({len(pts)}):")
for i, p in enumerate(pts):
    p2 = pts[(i + 1) % len(pts)]
    dx = p2[0] - p[0]
    dz = p2[1] - p[1]
    length = math.hypot(dx, dz)
    ang = math.degrees(math.atan2(dz, dx))
    print(f"  {i:2d}: ({p[0]:8.2f}, {p[1]:8.2f}) -> edge len={length:5.2f}m ang={ang:7.2f}deg")

# Centroid of polygon
cx = sum(p[0] for p in pts) / len(pts)
cz = sum(p[1] for p in pts) / len(pts)
print(f"Vertex-avg center: ({cx:.3f}, {cz:.3f})")

# SW portico face is edge 9->10
p9, p10 = pts[9], pts[10]
dx, dz = p10[0] - p9[0], p10[1] - p9[1]
mid9_10 = ((p9[0] + p10[0]) * 0.5, (p9[1] + p10[1]) * 0.5)
edge_len = math.hypot(dx, dz)
ux, uz = dx / edge_len, dz / edge_len  # along edge 9->10
# Outward normal (pointing SW / away from polygon center)
nx, nz = -uz, ux
if (mid9_10[0] - cx) * nx + (mid9_10[1] - cz) * nz < 0:
    nx, nz = -nx, -nz
yaw_out = math.atan2(nx, nz)
print(f"Edge 9->10 mid={mid9_10[0]:.3f},{mid9_10[1]:.3f} len={edge_len:.3f}m")
print(f"Outward normal (local -Z if portico at -Z): ({nx:.4f}, {nz:.4f}) yaw={math.degrees(yaw_out):.2f}deg")

# Compute rotated bbox in (u, n) frame where -n is inward (+Z local)
in_x, in_z = -nx, -nz
u_vals = [(p[0] - mid9_10[0]) * ux + (p[1] - mid9_10[1]) * uz for p in pts]
d_vals = [(p[0] - mid9_10[0]) * in_x + (p[1] - mid9_10[1]) * in_z for p in pts]
print(f"In rotated frame (origin at portico mid, +Z inward toward apse):")
print(f"  X (along portico) range: {min(u_vals):.2f} to {max(u_vals):.2f} (width {max(u_vals)-min(u_vals):.2f}m)")
print(f"  Z (inward from portico) range: {min(d_vals):.2f} to {max(d_vals):.2f} (depth {max(d_vals)-min(d_vals):.2f}m)")

# Regular octagon math for comparison with HABS VA-1241 ("about 35' on a side")
side_35ft = 35.0 * 0.3048
apothem_35ft = side_35ft / (2.0 * math.tan(math.pi / 8.0))
circ_35ft = side_35ft / (2.0 * math.sin(math.pi / 8.0))
area_35ft = 2.0 * (1.0 + math.sqrt(2.0)) * side_35ft * side_35ft
print(f"\nRegular octagon (side=35' = {side_35ft:.3f}m):")
print(f"  apothem (flat-to-flat / 2) = {apothem_35ft:.3f}m  (flat-to-flat = {apothem_35ft*2:.3f}m = {apothem_35ft*2/0.3048:.2f}')")
print(f"  circumradius = {circ_35ft:.3f}m  (vertex-to-vertex = {circ_35ft*2:.3f}m = {circ_35ft*2/0.3048:.2f}')")
print(f"  area = {area_35ft:.1f} m^2")

# Regular octagon with flat-to-flat = 70' (21.336m)
d70 = 70.0 * 0.3048
ap70 = d70 * 0.5
s70 = 2.0 * ap70 * math.tan(math.pi / 8.0)
area70 = 2.0 * (1.0 + math.sqrt(2.0)) * s70 * s70
print(f"\nRegular octagon (flat-to-flat=70' = {d70:.3f}m):")
print(f"  side = {s70:.3f}m = {s70/0.3048:.2f}', apothem = {ap70:.3f}m, area = {area70:.1f} m^2")
print(f"GIS total area (incl portico, side blocks, sacristy): {target.get('area')} m^2")
print(f"  Portico approx 11.74m x 10.5m = {11.74*10.5:.1f} m^2")
print(f"  Octagon (side 35ft? no, let's check apothem=10.67m -> 377m^2 + portico + 2 side blocks + sacristy)")

# Print points in rotated frame for easy schematic matching
print("\nPoints in portico-aligned frame (x=along SW face, z=inward toward apse):")
for i, p in enumerate(pts):
    u = (p[0] - mid9_10[0]) * ux + (p[1] - mid9_10[1]) * uz
    d = (p[0] - mid9_10[0]) * in_x + (p[1] - mid9_10[1]) * in_z
    print(f"  {i:2d}: x={u:6.2f}m  z={d:6.2f}m")
