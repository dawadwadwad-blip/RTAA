import json
import math
from pathlib import Path

ROOT = Path(r"C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Monumental-Church")

def main():
    with open(ROOT / "data" / "vcu_health_campus_buildings.json", "r", encoding="utf-8") as f:
        data = json.load(f)
    mc = next(b for b in data["buildings"] if b["id"] == 224530979)
    pts = mc["pts"]
    print(f"=== GIS 224530979 ({mc['name']}) ===")
    print(f"area={mc['area']} m2, h={mc['h']} m, y_min={mc['y_min']}, y_avg={mc['y_avg']}, y_max={mc['y_max']}")
    print(f"center=({mc['cx']}, {mc['cz']}), num_pts={len(pts)}")
    for i in range(len(pts)):
        x1, z1 = pts[i]
        x2, z2 = pts[(i + 1) % len(pts)]
        dx, dz = x2 - x1, z2 - z1
        dist = math.hypot(dx, dz)
        ang = math.degrees(math.atan2(dz, dx))
        print(f"  edge {i:2d}->{(i+1)%len(pts):2d}: ({x1:7.2f},{z1:7.2f})->({x2:7.2f},{z2:7.2f}) len={dist:5.2f}m ang={ang:7.2f}deg")

    print("\n=== Adjacent Buildings within 65m ===")
    for b in data["buildings"]:
        if b["id"] == 224530979:
            continue
        d = math.hypot(b["cx"] - mc["cx"], b["cz"] - mc["cz"])
        if d <= 65.0:
            print(f"  id={b['id']} name={b['name']!r} d={d:.1f}m cx={b['cx']} cz={b['cz']} h={b['h']} y_avg={b['y_avg']}")

    # Compute local coords for GIS footprint relative to portico axis
    # Notice edge 0->20 or check the rectangular portico facing East Broad Street (south-east or south-west)
    xs = [p[0] for p in pts]
    zs = [p[1] for p in pts]
    print(f"\nX range: {min(xs):.2f} to {max(xs):.2f} ({max(xs)-min(xs):.2f}m)")
    print(f"Z range: {min(zs):.2f} to {max(zs):.2f} ({max(zs)-min(zs):.2f}m)")

if __name__ == "__main__":
    main()
