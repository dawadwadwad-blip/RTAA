"""Isolated owner-feedback revision for the 200 North 21st direct trial.

This does not modify the direct trial or the ten-building baseline.  It builds
two revision assets from the already-verified direct profile:

* ``eave``       - 0.21 m design fascia projection, current direct materials
* ``illustrated`` - same geometry, original low-contrast illustrated materials

The revision solves the old blank upper shell with a narrow address-scoped
roof underlay placed behind the shingle face.  It is a visual substitute, not
a newly measured wall or a production change.

    python -m tools.facade_pilot.direct_revision build
    python -m tools.facade_pilot.direct_revision contact
    python -m tools.facade_pilot.direct_revision verify
"""
from __future__ import annotations

import hashlib
import json
import struct
from pathlib import Path

from PIL import Image, ImageDraw

from . import common
from . import direct_trial
from .profile import _font
from .revision_art import ART_NOTES, PALETTE, SHINGLES

OUT = common.ROOT / "outputs/freebuff-facade-direct-revision"
DIRECT = common.ROOT / "outputs/freebuff-facade-direct-trial"
ASSETS = common.ROOT / "godot/station_trial/assets/facade_pilot_revision"
DIRECT_ASSETS = common.ROOT / "godot/station_trial/assets/facade_pilot_direct"
PAINT = (18, 22, 26)
PAPER = (240, 236, 226)
MUTED = (168, 176, 182)
SCHEMA = "rva-facade-pilot/direct-revision/1"
EAVE_OVERHANG = 0.21
ROOF_FRONT_DEPTH = 0.20
ROOF_BACK_DEPTH = 0.03
SHELL_SUBSTITUTE_DEPTH = 0.015






def _read(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def _sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def _direct_model():
    model = _read(DIRECT / "direct-profile.json")
    if model.get("address") != direct_trial.ADDRESS or model.get("wall_id") != direct_trial.WALL_ID:
        raise SystemExit("revision: direct profile address/wall ID mismatch")
    if not all(check.get("pass") for check in model.get("checks", [])):
        raise SystemExit("revision: direct profile checks do not all pass")
    return model


def _revision_model(direct):
    revision = json.loads(json.dumps(direct))
    revision["schema"] = SCHEMA
    revision["mode"] = "direct_revision_eave_and_illustrated"
    revision["revision"] = {
        "parent": "outputs/freebuff-facade-direct-trial/direct-profile.json",
        "parent_sha256": _sha(DIRECT / "direct-profile.json"),
        "direct_glb": "godot/station_trial/assets/facade_pilot_direct/"
                      + direct_trial.WALL_ID.replace("/", "_") + "_direct.glb",
        "direct_glb_sha256": _sha(DIRECT_ASSETS / (direct_trial.WALL_ID.replace("/", "_") + "_direct.glb")),
        "current_direct_visual_front_depth_m": float(direct["roof"]["visual_front_depth_m"]),
        "design_eave_projection_m": EAVE_OVERHANG,
        "roof_front_depth_m": ROOF_FRONT_DEPTH,
        "roof_back_depth_m": ROOF_BACK_DEPTH,
        "shell_substitute_depth_m": SHELL_SUBSTITUTE_DEPTH,
        "owner_requested_range_m": [0.18, 0.25],
        "basis": "design starting point from the visible source eave, not a survey claim",
        "variants": ["eave", "illustrated"],
    }
    revision["dimensions"]["design_eave_projection_m"] = EAVE_OVERHANG
    revision["dimensions"]["design_eave_projection_evidence"] = (
        "0.21 m selected inside the owner's 0.18-0.25 m design starting range after "
        "checking the shallow source eave; not measured"
    )
    revision["roof"].update({
        "design_eave_overhang_m": EAVE_OVERHANG,
        "visual_front_depth_m": EAVE_OVERHANG,
        "visual_back_depth_m": ROOF_BACK_DEPTH,
        "visual_recede_m": round(EAVE_OVERHANG - ROOF_BACK_DEPTH, 3),
        "drawing_overhang_m": EAVE_OVERHANG,
        "roof_front_depth_m": ROOF_FRONT_DEPTH,
        "roof_back_depth_m": ROOF_BACK_DEPTH,
        "upper_shell_substitute": True,
        "upper_shell_substitute_depth_m": SHELL_SUBSTITUTE_DEPTH,
        "upper_shell_substitute_note": (
            "address-scoped visual underlay behind the shingle face; it covers only "
            "the production wall above this eave, is not measured wall geometry, and "
            "does not clip or edit the production scene"
        ),
        "visual_shell": (
            "The 1.05 m front projection is replaced by a 0.21 m design fascia. "
            "A narrow underlay at 0.015 m sits behind the shingle face and in front "
            "of the existing production wall above this eave; it is a visual "
            "substitute for this address only."
        ),
        "eave_projection_evidence": "design range 0.18-0.25 m; 0.21 m chosen; not measured",
        "courses": 16,
        "shingle_width_m": 0.28,
        "color_count": 4,
        "design_palette": {
            "brick": PALETTE["brick"],
            "brick_mortar": PALETTE["mortar"],
            "shingles": list(SHINGLES),
            "trim": PALETTE["trim"],
            "glass": PALETTE["glass"],
            "door": PALETTE["door"],
        },
        "shingle_colors": list(SHINGLES),
    })
    revision["art"] = {
        "direction": "original RVA illustrated treatment",
        "concept_references": [
            "outputs/freebuff-model-mission/references/concept-1.png",
            "outputs/freebuff-model-mission/references/concept-2.png",
            "outputs/freebuff-model-mission/references/concept-3.png",
        ],
        "stylization_notes": "docs/Stylization_Gauntlet.md",
        "principles": ART_NOTES,
        "palette": PALETTE,
        "textures": {
            "brick": "generated low-contrast 512x256 colour-block brick texture",
            "shingle": "generated low-contrast 512x256 staggered shingle-course texture",
            "filtering": "linear + mipmaps + anisotropic, assigned in the fixed-camera preview",
        },
        "variant_labels": {
            "current": "current direct trial (1.05 m design shell; 1.07 m measured fascia)",
            "eave": "corrected eave only (0.21 m fascia)",
            "illustrated": "corrected eave + illustrated materials",
        },
    }
    revision["checks"] = list(direct.get("checks", [])) + [
        {"check": "eave_in_owner_design_range",
         "pass": 0.18 <= EAVE_OVERHANG <= 0.25,
         "detail": "%.2f m design starting point" % EAVE_OVERHANG},
        {"check": "drawing_matches_design_eave",
         "pass": abs(float(revision["roof"]["drawing_overhang_m"]) - EAVE_OVERHANG) <= 0.001},
        {"check": "shell_substitute_is_narrow",
         "pass": 0.0 < SHELL_SUBSTITUTE_DEPTH < ROOF_BACK_DEPTH < ROOF_FRONT_DEPTH},
        {"check": "direct_parent_untouched",
         "pass": (DIRECT / "direct-profile.json").is_file()
                 and (DIRECT_ASSETS / (direct_trial.WALL_ID.replace("/", "_") + "_direct.glb")).is_file()},
    ]
    return revision


def _drawing(model):
    image = direct_trial._elevation(model)
    draw = ImageDraw.Draw(image)
    draw.rectangle([0, 0, image.width, 6], fill=(142, 105, 84))
    draw.text((image.width - 386, 24), "OWNER REVISION · 0.21 m DESIGN EAVE",
              font=_font(16), fill=(92, 72, 60))
    return image


def build():
    direct = _direct_model()
    revision = _revision_model(direct)
    OUT.mkdir(parents=True, exist_ok=True)
    ASSETS.mkdir(parents=True, exist_ok=True)
    _drawing(revision).save(OUT / "revision-elevation.png")
    common.write(OUT / "revision-profile.json", revision)
    print("wrote", (OUT / "revision-profile.json").relative_to(common.ROOT))
    print("wrote", (OUT / "revision-elevation.png").relative_to(common.ROOT))
    return 0


def _fit(image, size, background=(24, 28, 32)):
    tile = Image.new("RGB", size, background)
    copy = image.convert("RGB")
    scale = min(size[0] / copy.width, size[1] / copy.height)
    copy = copy.resize((max(1, int(copy.width * scale)), max(1, int(copy.height * scale))), Image.LANCZOS)
    tile.paste(copy, ((size[0] - copy.width) // 2, (size[1] - copy.height) // 2))
    return tile


def _render(report, variant, view):
    return Image.open(OUT / "godot" / ("%s-%s.png" % (variant, view))).convert("RGB")


def _sheet_grid(views, columns, report):
    tile = (600, 338)
    pad = 22
    header = 154
    caption = 66
    width = pad * (columns + 1) + tile[0] * columns
    height = header + pad + (tile[1] + caption) * len(views) + 122
    canvas = Image.new("RGB", (width, height), PAINT)
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 24), "200 North 21st Street · eave and illustrated-material revision",
              font=_font(26), fill=PAPER)
    draw.text((pad, 60),
              "isolated address-scoped revision · fixed cameras · current direct baseline kept beside both revisions",
              font=_font(14), fill=MUTED)
    draw.text((pad, 84),
              "source photos: 1583329482276322 / 1085720859260273 · 2024-09-11 · RichmondVA · Mapillary evidence only",
              font=_font(12), fill=(132, 142, 148))
    draw.text((pad, 104),
              "design eave 0.21 m · roof face front 0.20 m · shell substitute 0.015 m · no production scene save",
              font=_font(12), fill=(180, 188, 194))
    variants = ("current", "eave", "illustrated")
    labels = {
        "current": "CURRENT DIRECT TRIAL · shell 1.05 / fascia %.2f m" % report["current_fascia_projection_m"],
        "eave": "CORRECTED EAVE ONLY · 0.21 m fascia + shell substitute",
        "illustrated": "EAVE + ILLUSTRATED · muted brick / weathered shingle",
    }
    for row, view in enumerate(views):
        y = header + pad + row * (tile[1] + caption)
        draw.text((pad, y - 24), view.upper(), font=_font(13), fill=(204, 196, 182))
        for column, variant in enumerate(variants):
            x = pad + column * (tile[0] + pad)
            canvas.paste(_fit(_render(report, variant, view), tile), (x, y))
            draw.rectangle([x - 1, y - 1, x + tile[0], y + tile[1]], outline=(70, 76, 82))
            for line_index, line in enumerate(labels[variant].splitlines()):
                draw.text((x, y + tile[1] + 9 + line_index * 20), line,
                          font=_font(12), fill=PAPER)
    footer = height - 100
    draw.line([(pad, footer - 12), (width - pad, footer - 12)], fill=(72, 78, 84), width=1)
    draw.text((pad, footer),
              "Actual fascia projection: %.2f m · roof face front %.2f m / back %.2f m · remaining roof depth, rear form, chimney and side returns unknown."
              % (report["actual_fascia_projection_m"], report["roof_front_depth_m"], report["roof_back_depth_m"]),
              font=_font(13), fill=(214, 218, 220))
    draw.text((pad, footer + 24),
              "Baseline ten-building assets and the current direct trial are untouched. This is a comparison preview, not production adoption.",
              font=_font(12), fill=(164, 172, 178))
    draw.text((pad, footer + 46),
              "Illustrated textures: low contrast, matte, linear filtering + mipmaps/anisotropic; no screen-space filter.",
              font=_font(12), fill=(150, 160, 166))
    return canvas



def detail_sheet():
    """A source/current/revision sidewalk-detail strip for the art pass."""
    tiles = []
    source = Image.open(DIRECT / "source-front.png").convert("RGB")
    tiles.append((source, "SOURCE PHOTO", "raw front crop · review evidence only"))
    for variant, label in (("current", "CURRENT DIRECT"), ("eave", "CORRECTED EAVE"),
                           ("illustrated", "EAVE + ILLUSTRATED")):
        image = Image.open(OUT / "godot" / (variant + "-front.png")).convert("RGB")
        image = image.crop((250, 35, 1030, 575))
        tiles.append((image, label, "fixed front camera · sidewalk crop"))
    tile = (420, 300)
    pad = 22
    width = pad * (len(tiles) + 1) + tile[0] * len(tiles)
    height = 160 + tile[1] + 54 + 94
    canvas = Image.new("RGB", (width, height), PAINT)
    draw = ImageDraw.Draw(canvas)
    draw.text((pad, 24), "200 North 21st Street · sidewalk detail and material evidence",
              font=_font(25), fill=PAPER)
    draw.text((pad, 60),
              "source crop beside fixed-camera renders: current, corrected eave and illustrated material; no screen filter",
              font=_font(13), fill=MUTED)
    draw.text((pad, 84),
              "Illustrated courses: low-contrast generated brick and shingle; linear+mipmaps/anisotropic in the preview",
              font=_font(12), fill=(150, 160, 166))
    for index, (image, label, caption) in enumerate(tiles):
        x = pad + index * (tile[0] + pad)
        canvas.paste(_fit(image, tile), (x, 126))
        draw.rectangle([x - 1, 125, x + tile[0], 126 + tile[1]], outline=(70, 76, 82))
        draw.text((x, 126 + tile[1] + 8), label, font=_font(13), fill=PAPER)
        draw.text((x, 126 + tile[1] + 27), caption, font=_font(11), fill=(150, 160, 166))
    footer = height - 38
    draw.text((pad, footer),
              "No production adoption. Source pixels are not in the revision GLBs. Eave projection is a design choice, not a survey measurement.",
              font=_font(12), fill=(164, 172, 178))
    path = OUT / "art-detail.png"
    canvas.save(path)
    return path


def contact():
    report = _read(OUT / "godot" / "revision-render-report.json")
    comparison = _sheet_grid(("pedestrian", "oblique"), 3, report)
    comparison.save(OUT / "comparison.png")
    front = _sheet_grid(("front",), 3, report)
    front.save(OUT / "front-check.png")
    detail_sheet()
    _write_handoff(report)
    print("wrote", (OUT / "comparison.png").relative_to(common.ROOT))
    print("wrote", (OUT / "front-check.png").relative_to(common.ROOT))
    print("wrote", (OUT / "art-detail.png").relative_to(common.ROOT))
    return verify()


def _write_handoff(report):
    model = _read(OUT / "revision-profile.json")
    text = """# 200 North 21st Street — eave and illustrated-material revision

Isolated owner-feedback revision of the direct photo-to-elevation trial. The
ten-building baseline and the original direct trial are **not** changed.

## Result

- Address / wall ID: **200 North 21st Street** / `osm/way/371544518/ring/0/edge/2`.
- Parent: `outputs/freebuff-facade-direct-trial/direct-profile.json`
  (SHA-256 documented in `revision-profile.json`).
- Source photos: Mapillary `1583329482276322` (front) and
  `1085720859260273` (oblique), RichmondVA, 2024-09-11. Raw crops, review only.
- Revision elevation: `outputs/freebuff-facade-direct-revision/revision-elevation.png`.
- Fixed-camera comparison: `outputs/freebuff-facade-direct-revision/comparison.png`.
- Front/corner check: `outputs/freebuff-facade-direct-revision/front-check.png`.
- Sidewalk/material detail strip: `outputs/freebuff-facade-direct-revision/art-detail.png`.
- Revision assets: `godot/station_trial/assets/facade_pilot_revision/`.
- Current direct baseline GLB is loaded from the untouched
  `godot/station_trial/assets/facade_pilot_direct/` namespace for comparison.

## Geometry decision

- The old direct asset carries a **1.05 m design shell** (measured fascia
  **1.07 m**) at the front because the production wall above the eave was blank.
  That is retained only as the comparison baseline.
- The revision uses a **{eave:.2f} m design fascia projection**. This is a design
  starting point inside the owner's 0.18–0.25 m range, checked against the shallow
  source eave; it is **not** a survey measurement.
- The roof shingle face starts at **{roof_front:.2f} m** and recedes to
  **{roof_back:.2f} m** at the ridge. The fascia's outer face is the actual
  **{actual:.2f} m** projection measured in the preview.
- A narrow `upper_shell_substitute` underlay at **{shell:.3f} m** sits only behind
  this address's shingle face and in front of the existing production wall above
  the eave. It is a visual substitute for the blank old shell, not a new wall or
  a production-scene edit. Adjacent buildings and production collision are
  untouched.
- Drawing and render now use the same design overhang ({eave:.2f} m).

## Illustrated direction

- Original RVA treatment: muted warm brick, weathered warm gray-brown shingles,
  controlled matte color blocks, pale restrained trim, dark door/glass accents.
- Sable-like cues are limited to clean silhouettes, broad readable shadows,
  controlled value blocks and quiet trim; this is not a Sable imitation.
- Courses are generated with low contrast and broad blocks so they remain legible
  at sidewalk distance; the illustrated asset uses linear filtering with mipmaps
  and anisotropic sampling, not a full-screen filter or screen pixelation.
- References: `outputs/freebuff-model-mission/references/concept-1.png`,
  `concept-2.png`, `concept-3.png`.
- Reused the restraint findings in `docs/Stylization_Gauntlet.md`: existing
  presentation default, selective rather than heavy outlines, matte/rough
  materials, and no world-scale stylization claim.
- The illustration is a separate asset variant. No production adoption and no
  changes to the ten-building baseline are made here.

## Checks

- Direct parent checks: **10/10**.
- Revision render: **{passed}/{total}** checks; production scene saved:
  **{saved}**.
- Actual measured fascia projection: **{actual:.3f} m**.
- Design roof face starts at **{roof_front:.2f} m** and recedes to
  **{roof_back:.2f} m**; the preview measures **{actual_roof:.3f} m** at the
  shingle front. Course levels, shell-substitute presence and fascia projection
  are checked in `revision-render-report.json`.
- Front, pedestrian and oblique images exist for all three variants. The front
  check sheet is for fascia, corners and roof gaps/z-fighting; the comparison
  sheet is the three fixed-camera comparison at pedestrian and oblique views.
  `art-detail.png` adds the source photo, current, eave and illustrated sidewalk
  crops for material/course review.
- The preview also asserts fascia/roof depth separation, shell/roof separation,
  roof-and-fascia corner coverage, an unchanged production collision count, and
  a tabbed roof course count for **both** variants.
- Both variants share the same tabbed roof geometry signature and 1,792 runtime
  triangles; the illustrated pass changes materials, not the editable roof mesh.
- No Mapillary pixels are in either revision GLB; embedded images are generated
  textures. The direct parent is a raw-photo crop trial and remains review-only.
  The verifier records and checks the direct GLB hash as well as its profile.

## Remaining estimates / questions

1. Roof depth, rear slope/form, chimney and side returns remain unknown from these
   views. The 0.21 m eave is a design choice, not a measurement.
2. Opening dimensions and eave height remain estimates from the parent direct trial.
3. The shell substitute is a visual workaround. If this direction is adopted,
   the integration should replace the affected production shell surface for this
   address (or apply an address-scoped visual clip), not rely on a floating
   underlay in the shipped scene.
4. Confirm the illustrated material treatment is the desired RVA direction before
   applying it to any other façade.

## Repro

Run from `RTAA-EastMain`:

```bash
PY=outputs/facades/venv/Scripts/python.exe
$PY -m tools.facade_pilot.direct_revision build
../.tools/rva-mcp/blender-4.5.17-windows-x64/blender.exe -b -P tools/facade_pilot/blender_revision.py -- \\
  --trial outputs/freebuff-facade-direct-revision/revision-profile.json \\
  --out godot/station_trial/assets/facade_pilot_revision
APPDATA="$TEMP/rva-facade-revision-appdata" \\
RVA_REVISION_ASSETS="$PWD/godot/station_trial/assets/facade_pilot_revision" \\
RVA_REVISION_OUT="$PWD/outputs/freebuff-facade-direct-revision/godot" \\
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \\
  --resolution 1280x720 --rendering-method mobile --rendering-driver vulkan \\
  --script res://tools/facade_pilot_revision_preview.gd
$PY -m tools.facade_pilot.direct_revision contact
```
""".format(
        eave=float(model["revision"]["design_eave_projection_m"]),
        roof_front=float(model["revision"]["roof_front_depth_m"]),
        roof_back=float(model["revision"]["roof_back_depth_m"]),
        shell=float(model["revision"]["shell_substitute_depth_m"]),
        actual=float(report["actual_fascia_projection_m"]),
        actual_roof=float(report["roof_front_depth_m"]),
        passed=sum(1 for item in report["checks"] if item["pass"]),
        total=len(report["checks"]),
        saved=report["production_scene_saved"],
    )
    common.write_text(OUT / "revision-handoff.md", text)


def _glb_names(path):
    data = Path(path).read_bytes()
    json_length, _ = struct.unpack_from("<II", data, 12)
    document = json.loads(data[20:20 + json_length].decode("utf-8"))
    return document, data


def verify():
    model = _read(OUT / "revision-profile.json")
    problems = []
    if model["address"] != direct_trial.ADDRESS or model["wall_id"] != direct_trial.WALL_ID:
        problems.append("address/wall ID")
    if not all(check.get("pass") for check in model.get("checks", [])):
        problems.append("revision profile checks")
    if abs(float(model["revision"]["design_eave_projection_m"]) - EAVE_OVERHANG) > 1e-6:
        problems.append("revision profile eave")
    if _sha(DIRECT / "direct-profile.json") != model["revision"]["parent_sha256"]:
        problems.append("direct parent profile changed")
    direct_glb = DIRECT_ASSETS / (direct_trial.WALL_ID.replace("/", "_") + "_direct.glb")
    if _sha(direct_glb) != model["revision"].get("direct_glb_sha256"):
        problems.append("direct parent GLB changed")
    if model.get("art", {}).get("palette") != PALETTE:
        problems.append("profile art palette differs from shared palette")
    if model.get("roof", {}).get("shingle_colors") != list(SHINGLES):
        problems.append("profile roof shingle colours differ from shared palette")
    for name in ("revision-elevation.png", "comparison.png", "front-check.png",
                 "art-detail.png", "revision-handoff.md", "revision-profile.json"):
        if not (OUT / name).is_file():
            problems.append("missing " + name)
    manifest_path = ASSETS / "manifest.json"
    if not manifest_path.is_file():
        problems.append("revision manifest missing")
        manifest = {"variants": []}
    else:
        manifest = _read(manifest_path)
        variants = {variant["id"]: variant for variant in manifest.get("variants", [])}
        if set(variants) != {"eave", "illustrated"}:
            problems.append("revision manifest variants")
        signatures = {variant.get("roof_geometry_signature") for variant in variants.values()}
        if len(signatures) != 1 or None in signatures:
            problems.append("revision roof geometry signatures differ or missing")
        for variant in variants.values():
            path = ASSETS / variant["glb"]
            if not path.is_file():
                problems.append("missing " + variant["glb"])
                continue
            document, data = _glb_names(path)
            names = [node.get("name", "") for node in document.get("nodes", [])]
            for required in ("shingle_roof", "upper_shell_substitute", "eave_fascia",
                             "gutter", "rake_left", "rake_right"):
                if required not in names:
                    problems.append(variant["id"] + " GLB missing " + required)
            if any(pano.encode() in data for pano in (direct_trial.FRONT_PANO,
                                                       direct_trial.OBLIQUE_PANO)):
                problems.append(variant["id"] + " GLB contains a Mapillary pano ID")
            images = document.get("images", [])
            if len(images) < 1:
                problems.append(variant["id"] + " GLB has no embedded texture")
    report_path = OUT / "godot/revision-render-report.json"
    if not report_path.is_file():
        problems.append("revision render report missing")
        report = {}
    else:
        report = _read(report_path)
        if not report.get("passed") or report.get("production_scene_saved"):
            problems.append("revision render failed or saved production scene")
        if abs(float(report.get("actual_fascia_projection_m", 0)) - EAVE_OVERHANG) > 0.03:
            problems.append("measured fascia projection")
        expected_images = [
            "%s-%s.png" % (variant, view)
            for variant in ("current", "eave", "illustrated")
            for view in ("front", "pedestrian", "oblique")]
        if set(report.get("images", [])) != set(expected_images):
            problems.append("revision render image set")
        for image in expected_images:
            if not (OUT / "godot" / image).is_file():
                problems.append("missing render " + image)
    if problems:
        print("revision verify: FAIL")
        for problem in problems:
            print("  " + problem)
        return 1
    print("revision verify: pass; %d/%d render checks; actual fascia %.2f m"
          % (sum(1 for item in report["checks"] if item["pass"]),
             len(report["checks"]), report["actual_fascia_projection_m"]))
    return 0


def main(argv):
    if not argv or argv[0] not in ("build", "contact", "verify"):
        raise SystemExit("usage: python -m tools.facade_pilot.direct_revision build|contact|verify")
    if argv[0] == "build":
        return build()
    return contact() if argv[0] == "contact" else verify()


if __name__ == "__main__":
    import sys
    sys.exit(main(sys.argv[1:]))
