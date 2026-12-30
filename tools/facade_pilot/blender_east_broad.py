"""Export the East Broad supported elevations as editable GLBs.

Run headless after ``east_broad profile``:

    blender.exe -b -P tools/facade_pilot/blender_east_broad.py

Every wall with a supported rectification (matched or partial) is exported.  The reusable
``blender_direct.build`` builder owns the actual geometry; this wrapper loops it
and rebuilds the combined manifest that the Godot preview reads.  No Mapillary
pixels enter the assets: the materials are the original game palette and brick
texture.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blender_direct  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "outputs/freebuff-facade-east-broad"
ASSETS = ROOT / "godot/station_trial/assets/facade_pilot_east_broad"


def main():
    profiles = json.loads((OUT / "profiles.json").read_text(encoding="utf-8"))["profiles"]
    supported = [profile for profile in profiles
                 if profile.get("status") in ("matched", "partial")
                 and profile.get("evidence_class") in ("registered_rectification",
                                                        "partial_rectification")]
    if not supported:
        raise SystemExit("east broad: no supported profiles to export")
    ASSETS.mkdir(parents=True, exist_ok=True)
    assets = []
    for profile in supported:
        manifest = blender_direct.build(profile, ASSETS)
        manifest["evidence_class"] = profile.get("evidence_class")
        manifest["status"] = profile.get("status")
        manifest["unknown_fraction"] = profile.get("unknown_fraction")
        manifest["source_rectification"] = (profile.get("source") or {}).get("image")
        assets.append(manifest)
        print("built %s (%s)" % (manifest["glb"], profile["address"]), flush=True)
    combined = {
        "schema": "rva-facade-pilot/east-broad-assets/1",
        "source": "outputs/freebuff-facade-east-broad/profiles.json",
        "palette": "outputs/freebuff-model-mission/references (concept-art simplification)",
        "assets": assets,
        "notes": [
            "Only supported rectifications are exported; held walls keep their GIS footprint.",
            "Shingle roof, porch and trim are separate editable meshes.",
            "No Mapillary pixels or image IDs are embedded in the GLBs.",
            "Eave overhang is the documented 0.21 m design choice, not a survey measurement.",
        ],
    }
    (ASSETS / "manifest.json").write_text(json.dumps(combined, indent=2) + "\n", encoding="utf-8")
    print("wrote %d assets to %s" % (len(assets), ASSETS.relative_to(ROOT)), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
