"""Split a large cooked Free Drive package into cell shards.

The Godot assembler reads and frees one shard at a time, so the whole vertex
and face table is never parsed into memory at once. The main package keeps
everything else: network, probes, checks, palette, facades, terrain tiles.

Usage:
  python tools/shard_free_drive_package.py --package outputs/neighborhoods_circle/streets.json
"""

import argparse
import json
import os
from pathlib import Path
import tempfile


def write_compact(path: Path, payload) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, staging = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as output:
            json.dump(payload, output, separators=(",", ":"), sort_keys=True)
            output.write("\n")
            output.flush()
            os.fsync(output.fileno())
        os.replace(staging, path)
    finally:
        if os.path.exists(staging):
            os.unlink(staging)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package", type=Path, required=True)
    parser.add_argument("--shard-bytes", type=int, default=6_000_000,
                        help="Target compact JSON size of one shard file.")
    parser.add_argument("--parts-dir", default="streets_parts")
    args = parser.parse_args()
    path = args.package
    with path.open("r", encoding="utf-8") as handle:
        doc = json.load(handle)
    if "part_shards" in doc:
        print("Package is already sharded.")
        return 1
    if not isinstance(doc.get("parts"), dict) or not isinstance(doc.get("vertices"), list):
        print("Package has no street parts to shard.")
        return 1
    vertices = doc.pop("vertices")
    parts = doc.pop("parts")
    shard_dir = path.with_name(args.parts_dir)
    shard_dir.mkdir(exist_ok=True)
    for old in shard_dir.glob("*.json"):
        old.unlink()

    shards = []
    batch, batch_bytes = {}, 0
    total_cells = 0

    def flush() -> None:
        nonlocal batch, batch_bytes
        if not batch:
            return
        local, remap = [], {}
        faces_written = 0
        for cell_id in sorted(batch):
            for surface, faces in batch[cell_id].items():
                for face in faces:
                    for position in range(len(face)):
                        old_index = face[position]
                        new_index = remap.get(old_index)
                        if new_index is None:
                            new_index = len(local)
                            remap[old_index] = new_index
                            local.append(vertices[old_index])
                        face[position] = new_index
                    faces_written += 1
        name = "part_%04d.json" % len(shards)
        write_compact(shard_dir / name, {"vertices": local, "parts": batch})
        shards.append({"file": name, "cells": len(batch), "vertices": len(local), "faces": faces_written})
        print("shard", name, "cells", len(batch), "vertices", len(local), "faces", faces_written, flush=True)
        batch, batch_bytes = {}, 0

    for cell_id in sorted(parts):
        cells = parts[cell_id]
        size = len(json.dumps(cells, separators=(",", ":")))
        if batch and batch_bytes + size > args.shard_bytes:
            flush()
        batch[cell_id] = cells
        batch_bytes += size
        total_cells += 1
    flush()
    doc["part_shards"] = [row["file"] for row in shards]
    doc["part_shards_dir"] = args.parts_dir
    doc["part_shard_info"] = shards
    doc["checks"] = dict(doc.get("checks", {}))
    doc["checks"]["street_cells"] = total_cells
    doc["checks"]["street_shards"] = len(shards)
    write_compact(path, doc)
    print(json.dumps({"package": str(path), "cells": total_cells, "shards": len(shards),
                      "shard_dir": str(shard_dir)}, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
