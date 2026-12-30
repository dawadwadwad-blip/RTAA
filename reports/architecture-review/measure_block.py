"""Measure the two OSM2World bakes and register their junctions for fixed cameras."""

import argparse
import hashlib
import json
import struct
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
POC = HERE.parents[1] / "outputs/architecture-review/poc"


def sha(path):
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for block in iter(lambda: file.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def measure(path):
    data = path.read_bytes()
    size, kind = struct.unpack_from("<II", data, 12)
    assert data[:4] == b"glTF" and kind == 0x4E4F534A
    doc = json.loads(data[20:20 + size])
    names = {}
    for node in doc["nodes"]:
        if node.get("name", "").startswith("RoadJunction"):
            prim = doc["meshes"][node["mesh"]]["primitives"][0]
            pos = doc["accessors"][prim["attributes"]["POSITION"]]
            names[node["extras"]["osmId"]] = ((np.array(pos["min"]) + pos["max"]) / 2).tolist()
    buildings = sorted(n["extras"]["osmId"] for n in doc["nodes"]
                       if n.get("name", "").startswith("Building "))
    triangles = 0
    for mesh in doc["meshes"]:
        for prim in mesh["primitives"]:
            assert prim.get("mode", 4) == 4
            triangles += doc["accessors"][prim.get("indices", prim["attributes"]["POSITION"])]["count"] // 3
    return dict(bytes=len(data), sha256=sha(path), triangles=triangles, meshes=len(doc["meshes"]),
                materials=[m["name"] for m in doc["materials"]], buildings=buildings, junctions=names)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", type=Path, default=POC)
    parser.add_argument("--output", type=Path, default=HERE)
    args = parser.parse_args()
    base = json.loads((args.work / "fixture.json").read_text(encoding="utf-8"))
    first, second = [measure(args.work / name) for name in ("block.glb", "repeat.glb")]
    controls = base["controls"]
    source = np.array([first["junctions"]["n" + str(c["node"])] for c in controls])
    target = np.array([c["xz_m"] for c in controls])
    # Fit horizontal translation, uniform scale and rotation on three junction centers.
    # The center of an asphalt bounding box is an approximation to its OSM node.
    rows = []
    for x, _, z in source:
        rows.extend([[x, -z, 1, 0], [z, x, 0, 1]])
    rows = np.array(rows)
    fit = np.linalg.lstsq(rows[:6], target[:3].ravel(), rcond=None)[0]
    predicted = (rows @ fit).reshape(-1, 2)
    rise = np.ptp([c["ground_m"] for c in controls])
    report = dict(converter="OSM2World 0.4.0 / standard.properties / LOD 3",
                  sha256_inputs={"block.osm": sha(args.work / "block.osm"),
                                 "osm2world-0.4.0.zip": sha(POC / "osm2world-0.4.0.zip"),
                                 "temurin-jre.zip": sha(POC / "temurin-jre.zip")},
                  fixture=base, first=first, repeat=second, byte_identical=first == second,
                  cook_wall_seconds=json.loads((args.work / "cook-seconds.json").read_text(encoding="utf-8-sig")),
                  horizontal_fit_a_b_tx_tz=fit.tolist(), single_vertical_offset_m=controls[0]["ground_m"],
                  four_xy_errors_m=np.linalg.norm(predicted - target, axis=1).tolist(),
                  held_out_node=controls[3]["node"], game_junction_relief_m=rise,
                  candidate_junction_relief_m=np.ptp(source[:, 1]))
    (args.output / "comparison.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
