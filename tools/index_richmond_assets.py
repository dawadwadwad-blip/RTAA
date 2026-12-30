"""Fingerprint cooked scene cells and locate indirect changes across their dependencies."""
import argparse
from collections import Counter
from functools import lru_cache
from hashlib import sha256
import json
from pathlib import Path
import re

from atomic_output import write_json
from richmond_development import ROOT, PROJECT, SCENE, digest

OUTPUT = ROOT / "outputs/automation/world-assets.json"
CELL = re.compile(r'\{\s*"bounds": Rect2\(([^)]*)\),(.*?)\}',re.S)
PATH = re.compile(r'"res://([^"]+)"')


def cell_rows(scene):
    rows = {}
    for bounds,text in CELL.findall(scene):
        kind = re.search(r'"kind": "([^"]+)"',text)
        path = re.search(r'"path": "res://([^"]+)"',text)
        if not kind or not path:
            continue
        relative = path[1]
        deps = []
        for line in text.splitlines():
            if re.match(r'\s*"(?:terrain_)?dependencies":',line):
                deps.extend(PATH.findall(line))
        if relative in rows:
            raise ValueError(f"Duplicate cell {relative}")
        rows[relative] = {"kind":kind[1],"bounds_xz":[float(n) for n in bounds.split(",")],
                          "dependencies":sorted(set(deps))}
    return rows


def signature(value):
    return sha256(json.dumps(value,sort_keys=True,separators=(",",":")).encode()).hexdigest()


def fingerprint_graph(rows):
    visiting = set()

    @lru_cache(maxsize=None)
    def resolve(name):
        if name not in rows:
            raise ValueError(f"Missing baked cell dependency: {name}")
        if name in visiting:
            raise ValueError(f"Cyclic baked cell dependency: {name}")
        visiting.add(name)
        row = rows[name]
        children = {dep:resolve(dep) for dep in row["dependencies"]}
        visiting.remove(name)
        return signature(row | {"resolved_dependencies":children})

    return {name:row | {"fingerprint":resolve(name)} for name,row in rows.items()}


def asset_index(project):
    scene = project / SCENE
    rows = cell_rows(scene.read_text(encoding="utf-8"))
    if not rows:
        raise ValueError("No Free Drive stream cells found")
    index = project/"assets/church_hill_facades/index.json"
    if index.is_file():
        catalog = json.loads(index.read_bytes())
        for layer in catalog["chunks"]:
            relative = layer["path"].removeprefix("res://")
            rows[relative] = {"kind":"facade","bounds_xz":layer["bounds_xz"],"dependencies":[]}
        for entry in catalog.get("shell_meshes",[]):
            if not entry["mesh"]:
                continue
            relative = entry["mesh"].removeprefix("res://")
            rows[relative] = {"kind":"roof-swap","dependencies":[entry["cell"].removeprefix("res://")]}
        textures = project/"assets/church_hill_facades/manifest.json"
        if textures.is_file():
            manifest = json.loads(textures.read_bytes())
            for item in manifest["photographic_walls"]:
                for name in (item["texture"],item.get("inferred_fill_texture")):
                    if name:
                        relative = "assets/church_hill_facades/"+name
                        rows[relative] = {"kind":"facade-texture","dependencies":[]}
            # Shared texture changes can affect the photographic variants.
            paths = sorted(key for key,row in rows.items() if row["kind"]=="facade-texture")
            for key,row in rows.items():
                if row["kind"]=="facade" and Path(key).name.startswith(("Photographic","PhotoTrial")):
                    row["dependencies"] = paths
    for name,row in rows.items():
        path = project/name
        if not path.resolve().is_relative_to(project.resolve()):
            raise ValueError(f"Cooked asset escaped the project: {name}")
        row["sha256"] = digest(path)
    return fingerprint_graph(rows)


def compare(previous, current):
    direct = sorted(k for k,row in current.items() if previous.get(k,{}).get("sha256")!=row["sha256"])
    changed = sorted(k for k,row in current.items() if previous.get(k,{}).get("fingerprint")!=row["fingerprint"])
    return {"direct":direct,"affected_by_dependencies":sorted(set(changed)-set(direct)),
            "removed":sorted(previous.keys()-current.keys()),"reused":len(current)-len(changed)}


def previous_assets(path):
    if not path.is_file():
        return {}
    try:
        report = json.loads(path.read_bytes())
        if report.get("schema") == "rva-world-assets/1" and isinstance(report["assets"], dict):
            return report["assets"]
    except (AttributeError, KeyError, ValueError):
        pass
    print(f"Recreating unreadable asset index: {path}")
    return {}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output",type=Path,default=OUTPUT)
    args=parser.parse_args()
    current=asset_index(PROJECT)
    impact=compare(previous_assets(args.output),current)
    write_json(args.output,{"schema":"rva-world-assets/1","assets":current,"impact":impact,
                            "counts":dict(Counter(row["kind"] for row in current.values()))})
    print(f"Indexed {len(current)} assets, reused {impact['reused']}, directly changed {len(impact['direct'])}, "
          f"indirectly affected {len(impact['affected_by_dependencies'])}")
    return 0


if __name__=="__main__":
    raise SystemExit(main())
