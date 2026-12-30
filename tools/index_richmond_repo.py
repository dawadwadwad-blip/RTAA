"""Index source files for focused assistant context without a model call."""
import ast
import json
from pathlib import Path
import re
import subprocess

from atomic_output import write_json, write_text

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "outputs/automation"
GODOT = ROOT/"godot/station_trial"
DOMAINS = {
    "automation":("tools/richmond_controller.py","tools/richmond_development.py","data/development_tasks.json"),
    "world":("tools/world_pipeline.py","tools/world_pipeline_core.py","tools/index_richmond_assets.py"),
    "façades":("tools/build_facades.py","docs/Church_Hill_Blue_Roof.md","godot/station_trial/facade_runtime.gd"),
    "playtest":("tools/richmond_development.py","godot/station_trial/tools/verify_free_drive.gd"),
    "missions":("data/pilot_work_orders.json","tools/compile_pilot_work_orders.py","godot/station_trial/pilot_tour_rules.gd"),
    "story":("docs/RVA_PILOT_STORY.md","godot/station_trial/pilot_story.gd"),
}


def main():
    raw = subprocess.check_output(["git","ls-files","-z","--cached","--others","--exclude-standard"],cwd=ROOT)
    files = sorted(set(raw.decode("utf-8").split("\0")))
    python = {Path(path).stem:path for path in files if path.startswith("tools/") and path.endswith(".py")}
    records = {}
    for name in files:
        path = ROOT/name
        if not path.is_file() or path.suffix not in {".py",".gd",".md",".json"} or name.startswith("reports/"):
            continue
        text = path.read_text(encoding="utf-8-sig",errors="replace")
        record={"lines":len(text.splitlines())}
        if path.suffix==".py":
            try:
                tree=ast.parse(text)
            except SyntaxError:
                record["parse_error"]=True
            else:
                record["symbols"]=[node.name for node in tree.body if isinstance(node,(ast.FunctionDef,ast.ClassDef,ast.AsyncFunctionDef))]
                record["imports"]=sorted({python[node.module] for node in ast.walk(tree)
                                          if isinstance(node,ast.ImportFrom) and node.module in python})
        elif path.suffix==".gd":
            record["symbols"]=re.findall(r"^(?:static )?func (\w+)",text,re.M)
            record["imports"]=sorted({(GODOT/p).relative_to(ROOT).as_posix() for p in
                                       re.findall(r'preload\("res://([^"]+\.gd)"\)',text)})
        elif path.suffix==".md":
            record["summary"]=next((line.lstrip("# ").strip() for line in text.splitlines() if line.startswith("# ")),"")
        records[name]=record
    queue=json.loads((ROOT/"data/development_tasks.json").read_bytes())
    domains={name:[path for path in paths if path in records] for name,paths in DOMAINS.items()}
    write_json(OUTPUT/"REPO_MAP.json",{"schema":"rva-repo-map/1","domains":domains,"files":records})
    for task in queue["tasks"]:
        paths=task.get("context",[])
        lines=[f"# {task['title']}","",*("Read `"+name+"` first." for name in paths),""]
        if task.get("prompt"):
            lines.append(task["prompt"])
        write_text(OUTPUT/"context"/(task["id"]+".md"),"\n".join(lines)+"\n")
    print(f"Indexed {len(records)} code and context files and {len(queue['tasks'])} task entry points")


if __name__=="__main__":
    main()
