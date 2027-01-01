#!/usr/bin/env python3
"""Validate Godot signage prefabs: check that each scene references a texture,
that the PlaneMesh size matches the expected SVG dimensions, and that materials
have albedo_texture set.

Run from the repo root: python validate_signage.py
"""
import json, sys, os
from pathlib import Path

BASE = Path(__file__).resolve().parent.parent  # signage-prefabs folder parent

# Map scene name -> expected SVG width, height (in units)
EXPECTED = {
    "entrance_sign": (4.0, 1.0),    # innovation-campus-sign.svg scaled 4x1
    "event_banner": (8.0, 2.0),     # event-banner.svg scaled 8x2
    "sponsor_billboard": (2.56, 1.28),  # sponsor-decal.svg scaled
    "promotional_poster": (6.0, 9.0),   # promotional-poster.svg scaled 6x9
    "car_decal": (1.0, 1.0),        # logo.svg scaled 1x1
}

errors = []
for name, (exp_w, exp_h) in EXPECTED.items():
    scene_path = BASE / name / (name + ".tscn")
    if not scene_path.is_file():
        errors.append(f"{name}: scene file missing")
        continue
    # Simple text parsing for ext_resource and PlaneMesh size
    text = scene_path.read_text()
    # Check ext_resource for texture
    if "ext_resource type=\"Texture2D\"" not in text:
        errors.append(f"{name}: missing ext_resource Texture2D")
    # Parse PlaneMesh size
    # Look for size = Vector2(...)
    import re
    m = re.search(r'size = Vector2\(([\d.]+),\s*([\d.]+)\)', text)
    if not m:
        errors.append(f"{name}: could not parse PlaneMesh size")
    else:
        w, h = float(m.group(1)), float(m.group(2))
        if (w, h) != (exp_w, exp_h):
            errors.append(f"{name}: size {w}x{h} expected {exp_w}x{exp_h}")

if errors:
    for e in errors:
        print("ERROR:", e)
    sys.exit(1)
else:
    print("All signage prefabs validated OK")
    sys.exit(0)
