"""Time and verify repeatable local world builds without acquiring imagery."""
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from facade_area import OUT, ROOT, read, sha, write

DEST = OUT/"followups"
WORLD = OUT/"world-pipeline"
ASSETS = ROOT/"godot/station_trial/assets/church_hill_facades"
PROFILE = ROOT/"godot/station_trial/tools/facade_opening_profiles.json"


def snapshot_assets():
    return {p.relative_to(ROOT).as_posix():sha(p) for p in (PROFILE,ASSETS/"finishes.json",ASSETS/"frontages.json",ASSETS/"index.json")}


def measure(label, flags=()):
    args = [sys.executable,ROOT/"tools/build_facades.py","--stage","world-build","--no-bake",*flags]
    env = dict(os.environ,HF_HUB_OFFLINE="1",TRANSFORMERS_OFFLINE="1")
    for key in ("MAPILLARY_TOKEN","MAPILLARY_ACCESS_TOKEN"):
        env.pop(key,None)
    before = time.perf_counter()
    with (DEST/(label+".log")).open("w",encoding="utf-8") as file:
        subprocess.run(args,env=env,check=True,cwd=ROOT,stdout=file,stderr=subprocess.STDOUT)
    summary = read(WORLD/"summary.json")
    return dict(seconds=time.perf_counter()-before,stages=summary["steps"],source_acquisition=summary["source_acquisition"])


def run():
    before = snapshot_assets()
    trials = {label:measure(label,flags) for label,flags in (("warm-before",()),("forced",("--no-cache",)),("warm-after",()))}
    after = snapshot_assets()
    if before != after:
        raise ValueError("The offline repeat changed a deliverable")
    baseline = read(DEST/"baseline.json")
    changed = [p for p,digest in baseline["files"].items() if sha(ROOT/p)!=digest]
    if changed:
        raise ValueError("Protected source changed: "+", ".join(changed))
    plan = read(ASSETS/"finishes.json")
    assert sorted(baseline["scope"])==plan["scope"]
    assert all(w.split("/ring/")[0] in plan["scope"] for w in plan["decisions"])
    write(DEST/"rebuild-evidence.json",dict(trials=trials,assets_sha256=after,
          source_and_scene_hashes_unchanged=baseline["files"],reviewed_finish_count=len(plan["decisions"]),
          output_bytes=sum(p.stat().st_size for p in ASSETS.rglob("*") if p.is_file()),
          local_panorama_bytes=sum(p.stat().st_size for p in (OUT/"lab/cache/panos").glob("*.jpg")),
          scope="Offline world data runs with pre-acquired imagery and cached detector, no Godot bake. A forced run bypasses stage memoization."))
    print(json.dumps({k:round(v["seconds"],3) for k,v in trials.items()}))


if __name__=="__main__":
    run()
