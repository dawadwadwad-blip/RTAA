"""Read-only RTAA review tools. CLI and optional MCP share the same operations."""
import argparse
import hashlib
import html
import struct
import json
import math
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "godot/station_trial"
OUT = ROOT / "outputs/agent_views"
ENGINE = ROOT.parent / ".tools/godot-4.7.2/Godot_v4.7.2-stable_win64.exe"


def run_view(x, z, heading, *, y=None, eye=1.7, pitch=0, fov=65, radius=0, capture=True, roll=0, width=1280, height=720):
    request = locals().copy()
    if not all(math.isfinite(v) and abs(v) <= 100000 for v in request.values() if v is not None):
        raise ValueError("Expected finite local coordinates and angles")
    if not (-89 <= pitch <= 89 and 10 <= fov <= 115 and 0 <= radius <= 100 and 0 < eye <= 500):
        raise ValueError("Invalid pitch, vertical FOV, sample radius or eye height")
    OUT.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(dir=OUT, prefix="view-"))
    (folder / "request.json").write_text(json.dumps(request, allow_nan=False))
    env = dict(os.environ, RVA_REVIEW_DIR=str(folder), APPDATA=str(folder))
    cmd = [os.environ.get("RVA_GODOT_EXE", str(ENGINE)), "--path", str(PROJECT),
           "--resolution", f"{width}x{height}", "--disable-vsync", "--log-file", str(folder / "engine.log")]
    if not capture:
        cmd.append("--headless")
    cmd += ["--script", "res://tools/agent_view.gd", "--", "--laptop"]
    startup = None
    if os.name == "nt":
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = 0
    with (folder / "output.log").open("wb") as log:
        result = subprocess.run(cmd, env=env, cwd=ROOT, startupinfo=startup, timeout=180,
                                stdout=log, stderr=subprocess.STDOUT)
    report = folder / "report.json"
    if result.returncode or not report.exists():
        raise RuntimeError(f"Godot review failed ({result.returncode}). See {folder}/output.log")
    data = json.loads(report.read_text())
    data["report"] = str(report)
    if capture:
        data["image"] = str(folder / "view.png")
        if data["pending"] or data.get("photo_pending"):
            data["warning"] = "Incomplete streaming. Do not accept as a final review."
    return data


def capture_viewpoint(x: float, z: float, heading: float, pitch: float = 0,
                      eye: float = 1.7, y: float | None = None, fov: float = 65) -> dict:
    """Render Free Drive with stationary frame statistics. Heading clockwise from -Z, pitch up, degrees. Y overrides eye above highest support."""
    return run_view(x, z, heading, pitch=pitch, eye=eye, y=y, fov=fov)


def inspect_road(x: float, z: float, heading: float, radius: int = 10) -> dict:
    """Sample top road and layer 1 collisions every metre along a heading, up to 100 m each way."""
    data = run_view(x, z, heading, radius=radius, capture=False)
    rows = data["samples"]
    data["missing_offsets"] = [r["offset_m"] for r in rows if not r["road"]]
    data["max_adjacent_height_change_m"] = max(
        (abs(a["road"]["y"] - b["road"]["y"]) for a, b in zip(rows, rows[1:])
         if a["road"] and b["road"]), default=None)
    return data


def normalize(value):
    return " ".join({"n":"north", "s":"south", "e":"east", "w":"west", "st":"street"}.get(t,t)
                    for t in re.findall("[a-z0-9]+", value.lower()))


def inspect_building(address: str) -> dict:
    """Find Church Hill authoring records by exact address or CH ID. Records are not evidence of runtime appearance."""
    sources = [ROOT / "data/ch_26_massing.json", *sorted((ROOT / "data/ch_reconstruction").glob("*.json"))]
    matches = []
    for path in sources:
        records = json.loads(path.read_text(encoding="utf-8-sig"))
        if not isinstance(records, dict):
            continue
        for key, row in records.items():
            if not isinstance(row, dict) or not key.startswith("CH-"):
                continue
            if address.upper() == key or (normalize(address) and normalize(str(row.get("address"))) == normalize(address)):
                matches.append({"source": str(path.relative_to(ROOT)), "id": key, "record": row})
    if not matches:
        raise ValueError("No matching Church Hill authoring record")
    return {"matches": matches}


def capture_building(address: str, distance: float = 13, angle: float = 0) -> dict:
    """Aim at a recorded frontage. Angle is a lateral orbit in degrees, up to 60 either way."""
    if not 4 <= distance <= 80 or not -60 <= angle <= 60:
        raise ValueError("Use 4–80 metres and -60 to 60 degrees")
    matches = inspect_building(address)["matches"]
    if len({m["id"] for m in matches}) != 1:
        raise ValueError("Ambiguous address. Supply a CH ID.")
    poses = set()
    for match in matches:
        row = match["record"]
        b = row.get("b") or {}
        pts = b.get("pts_xz_world")
        i = row.get("edge", b.get("front_edge_idx"))
        if not pts or not isinstance(i, int) or not 0 <= i < len(pts):
            continue
        a, c = pts[i], pts[(i+1) % len(pts)]
        x, z = (a[0]+c[0])/2, (a[1]+c[1])/2
        nx, nz = c[1]-a[1], a[0]-c[0]
        if nx*(x-b["world_cx"]) + nz*(z-b["world_cz"]) < 0:
            nx, nz = -nx, -nz
        theta = math.atan2(-nx, nz) + math.radians(angle)
        poses.add((x-distance*math.sin(theta), z+distance*math.cos(theta), math.degrees(theta)))
    if len(poses) != 1:
        raise ValueError("Missing or conflicting frontage geometry. Use capture_viewpoint.")
    data = capture_viewpoint(*poses.pop(), pitch=10)
    data["building_id"] = matches[0]["id"]
    return data



SOURCE = Path.home() / "rva_streetview/church_hill"


def verified_reference(address):
    ledger = json.loads((ROOT / "data/ch_exterior_review.json").read_bytes())
    matches = [(key, row) for key, row in ledger.items()
               if key == address.upper() or (normalize(address) and
                  normalize(row["address"]) == normalize(address))]
    if len(matches) != 1:
        raise ValueError("Missing or ambiguous verified identity. Use a CH ID.")
    key, row = matches[0]
    name = row.get("source", "")
    if (row.get("status") != "verified_exterior" or not row.get("sha256")
            or not re.fullmatch(r"[A-Za-z0-9_.-]+\.jpg", name)):
        raise ValueError(f"{key} has no verified local exterior with a recorded checksum")
    path = (SOURCE / name).resolve()
    if path.parent != SOURCE.resolve() or not path.is_file():
        raise ValueError("Verified exterior unavailable locally")
    if hashlib.sha256(path.read_bytes()).hexdigest() != row["sha256"]:
        raise ValueError("Exterior checksum mismatch. Review the source again.")
    return key, row, path


def compare_reference(address: str) -> dict:
    """Return verified local photo then fresh Free Drive render. Review visually. No automatic likeness approval."""
    key, row, path = verified_reference(address)
    gis = ROOT.parent / ".tools/rva-gis-python/Scripts/python.exe"
    bridge = ROOT / "tools/rva_reference_camera.py"
    result = subprocess.run([str(gis), str(bridge), path.name], capture_output=True, timeout=45)
    if result.returncode:
        raise ValueError("Camera metadata unavailable. " + result.stderr.decode(errors="replace")[-400:])
    job = json.loads(result.stdout)
    capture = run_view(**job["camera"])
    if capture.get("warning"):
        raise RuntimeError(capture["warning"])
    render = Path(capture["image"])
    with render.open("rb") as file:
        dims = struct.unpack(">II", file.read(24)[16:])
    if dims != (job["camera"]["width"], job["camera"]["height"]):
        raise ValueError(f"Unexpected viewport {dims}. Cannot compare at source scale.")
    pose = job["source_pose"]
    info = {"building_id": key, "identity": row, "source_pose": pose,
            "reference": str(path), "image": str(render), "capture": capture["report"],
            "scene_sha256": capture["scene_sha256"], "status": "needs_visual_review",
            "alignment": "project offsets applied" if pose["offsets"] else "estimated from metadata",
            "review": ["Check camera alignment and occlusions first", "Roofline and eaves",
                       "Window count and spacing", "Porch, stairs and railings", "Materials and trim"]}
    viewer = render.with_name("compare.html")
    info["viewer"] = str(viewer)
    template = (ROOT / "tools/rva_reference.html").read_text(encoding="utf-8")
    for field, value in dict(address=row["address"], key=key, photo=path.as_uri(),
                             date=pose["capture_date"], alignment=info["alignment"],
                             notes=row.get("match", "")).items():
        template = template.replace("{{"+field+"}}", html.escape(str(value)))
    viewer.write_text(template, encoding="utf-8")
    render.with_name("comparison.json").write_text(json.dumps(info, indent=2))
    return info


TOOLS = [capture_viewpoint, inspect_road, inspect_building, capture_building, compare_reference]

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["serve"] + [fn.__name__ for fn in TOOLS])
    parser.add_argument("arguments", nargs="?", default="{}")
    args = parser.parse_args()
    if args.action == "serve":
        from mcp.server.fastmcp import FastMCP, Image
        from functools import wraps
        from inspect import signature

        def with_image(fn):
            @wraps(fn)
            def render(*a, **kw):
                result = fn(*a, **kw)
                images = [Image(path=Path(result[k])) for k in ("reference", "image") if k in result]
                return [json.dumps(result), *images]
            render.__signature__ = signature(fn).replace(return_annotation=list)
            render.__annotations__ = dict(fn.__annotations__, **{"return": list})
            return render

        server = FastMCP("Richmond review")
        for fn in TOOLS:
            server.tool(structured_output=False)(with_image(fn) if fn in (capture_building, capture_viewpoint, compare_reference) else fn)
        server.run()
    else:
        fn = next(f for f in TOOLS if f.__name__ == args.action)
        print(json.dumps(fn(**json.loads(args.arguments)), indent=2))



