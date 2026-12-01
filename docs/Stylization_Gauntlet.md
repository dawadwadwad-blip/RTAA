# Stylization gauntlet — measured comparison

1 December 2026. Experimental art-direction comparison on a representative Church
Hill block. **No shipped look has been adopted.** The existing presentation remains
the default; the stylized layers are additive, reversible and off by default.

## What was compared

One geometry, one camera set, one lighting rig, four presentation variants. The block
(`godot/station_trial/art_style/gauntlet_block.gd`) reproduces the architectural
families already authored in the slice: the tall brick school mass with three window
rows and a heavy cornice, the pale low painted commercial frontage with a roll-up
shutter, the three-bay portico house with porch, columns and steps, a corner
storefront with a glazed band and signboard, a narrow side-street rowhouse, street
trees, utility poles, signs, kerbs and brick sidewalks, Gladys as a two-tone kei
truck, and one low-poly pedestrian.

This is a **test rig**, not the Church Hill world scene. The actual streamed Church
Hill geometry was not re-rendered in this pass: that needs the owner's generated GIS
and facade caches, which are local and uncommitted. Applying the same system to
`richmond_free_drive.tscn` is a documented integration step, not a completed check.

## Exact reproduction

```powershell
cd RTAA-EastMain
$godot = '..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe'
New-Item -ItemType Directory -Force outputs\art_style\gauntlet-10 | Out-Null
$env:RVA_ART_GAUNTLET_OUT = "$PWD\outputs\art_style\gauntlet-10"
& $godot --path godot/station_trial --script res://art_style/art_style_gauntlet.gd
python tools/art_style_contact_sheet.py --gauntlet outputs/art_style/gauntlet-10
python tools/validate_art_style.py --profiles godot/station_trial/art_style/profiles.json --gauntlet outputs/art_style/gauntlet-10/report.json
python -m unittest tests.test_art_style -v
python tools/quality_gate.py --gate assets --gate fixtures
```

A window and the native renderer are required; the driver refuses to run headless.
The run takes about 40 seconds and writes `report.json`, eight fixed-camera PNGs,
one restraint capture, one revert capture and two contact sheets.

## Measured results

1280×720, GL Compatibility, Intel Arc 140V (16 GB), Godot 4.7.2, VSync disabled,
engine cap removed. GPU render time is `RenderingServer.viewport_get_measured_render_time_gpu`,
96 samples after 12 warm-up frames. Wall-clock frame deltas were 1–4 ms and are
dominated by scheduler noise at this scale, so they are recorded but not used for
conclusions.

| Variant | Meshes stylized | Meshes outlined | Walk draws | Walk GPU median / p95 (ms) | Drive draws | Drive GPU median / p95 (ms) |
|---|---:|---:|---:|---|---:|---|
| A existing | 0 | 0 | 253 | 0.882 / 2.155 | 350 | 0.797 / 3.255 |
| B cel | 151 | 0 | 253 | 0.790 / 2.801 | 350 | 0.916 / 2.797 |
| C screen-printed | 151 | 48 | 380 | 0.886 / 3.485 | 534 | 0.943 / 2.384 |
| D + building textures | 151 | 48 | 380 | 0.851 / 3.473 | 534 | 0.960 / 3.408 |

Also measured: texture memory 7.64 MB and video memory 14.17 MB unchanged across all
four variants; stylized wall textures (5 × 96²) do not move either figure at this
size. The first frame after switching materials cost 23.6 ms (B), 12.8 ms (C) and
12.0 ms (D) because the two shaders are shared and already compiled.

**Reading these numbers.** The stylized variants are performance-neutral within
noise on GPU time in this scene, while outlines cost a 50% draw-call increase
(253 → 380 walking, 350 → 534 driving). That is the clearest technical conclusion of
the gauntlet: **selectivity of outlines matters more than the shading model**.
Stylization did not automatically improve performance, and this scene is far smaller
than the streamed world, so no world-scale claim follows.

## Reversibility

After applying A, B, C and D in sequence, `revert()` returned the block to
byte-identical pixels against the pre-change variant A capture
(`mean_abs_diff_vs_A = 0.0`, 151 meshes restored). This is enforced by the validator,
which fails a report whose reversibility check is not exactly identical.

## Subjective observations

These are artistic judgements, not test output, and they need independent review.

- Variant B reads as a cleaner, more graphic version of A with no loss of building
  recognizability; the two-band ramp does most of the work for the cheapest change.
- Variant C reads as printed: the flat value bands make the school mass and the
  cornice legible at distance, and the halftone stays subtle at 1280×720.
- Variant D is the first version that feels like an illustrated Richmond rather than
  a filtered photograph, because the linework follows the wall's own courses and
  opening edges.
- The reflective brick in A reads slightly more "real" and considerably more dated;
  the printed brick loses gloss but gains structural clarity.
- The restrained palette visibly softens the same block without changing the
  language, which supports the sincere-neighbourhood intent.

## Defects and limitations

1. **Not verified on the real Church Hill scene.** No comparison was rendered against
   `richmond_free_drive.tscn`; the screenshots are the test rig only.
2. **Ochre masonry cools under shadow.** In variant D the corner store's ochre brick
   drifts toward olive in shade. Warming `shadow_tint` reduced but did not remove it;
   the palette needs a per-material warmth bias.
3. **Halftone moiré at distance.** The screen-space dot pattern can alias on far
   facades. A distance fade or mip-aware dot size is needed before world use.
4. **Outline thickness is model-space.** On very large meshes the hull width grows
   with scale; a view-space width is safer for the world.
5. **Restraint is palette-only.** Reduced HUD activity, softer animation and quieter
   sound for Jackson Ward are gameplay-side and unbuilt.
6. **Printed graphic design is unbuilt.** No municipal forms, mission notices,
   dialogue portraits or Compromise Map styling exist yet.
7. **The stylizer's real-photo sample is small and light overall.** It processed the
   four cached Church Hill crops described below. Bright trim prints near paper
   white and halftone multiplies the ink base into several hundred unique values, so
   the printed result is brighter and more tonal than a strict spot-colour poster.
8. **World-scale gameplay, performance and visual gates were not run.** The
   provider-neutral harness is present and its available targeted gates pass
   (`--gate assets --gate fixtures`), but the gameplay, performance and visual gates
   need the generated GIS world scene, which is local and uncommitted here. Those
   criteria stay blocked, not passed.
9. **Frame-time evidence is single-machine.** One GPU, one run per variant, 96
   samples each. The p95 spread within a variant is larger than the spread between
   variants, so only the draw-call conclusion is treated as robust.

## Facade stylization on real crops

The deterministic stylizer was run on four cached Church Hill facade crops from the
local asset cache (`godot/station_trial/assets/church_hill_facades/*.png`,
Mapillary sources attributed in the facade runtime label). Same command as above with
`tools/stylize_facade.py --input <crop> --output <png> --report <json>`; outputs are in
`outputs/art_style/facade-stylize/`, which is git-ignored with the rest of the local
evidence.

The first pass used the shared project ink set and produced a real defect: red brick
acquired green and teal in its window glass, because foliage and vehicle inks were
competing for dark pixels. The repair derives each wall's base palette from its own
dominant colours and keeps only black, paper and the linework ink shared. A second
defect appeared in shadowed crops: the whole wall collapsed into one muddy tone. The
repair stretches luminance to the 2nd–98th percentile before quantizing.

Result after both repairs: brick stays brick, cream trim stays cream, sashes stay
dark, and the openings survive. Measured ink base is 11 colours (8 dominant plus
black, paper and linework); reported unique output colours range 587–2,764 after the
halftone screen, with architectural edge coverage 0.12–0.21 of the crop.

This is not proof that the pipeline reconstructs real architecture: the crops are
rectified wall patches, not whole buildings, and no projection, scale or alignment
check was performed here.

## Handoff for the local agent

`RvaArtStyle` needs no project setting. To try it on the real scene without editing
gameplay code:

```gdscript
var style := preload("res://art_style/art_style.gd").new()
add_child(style)
style.load_profiles()
style.apply(world_node, "D", "default")   # or "C", "B"; "A" reverts
```

Suggested integration points, in order of value: run the applier over the streamed
GIS visual parent rather than the whole tree; keep variant A as the default entry;
bind a key beside the existing `F6` facade cycle; use `jackson_ward_sincere` when the
player is inside the Jackson Ward or Shockoe Bottom historical bounds; and add
`stylized_albedo_texture` metadata from the facade bake once
`tools/stylize_facade.py` has processed the owner's real photos.

Do not apply this to the shipped build until the owner has reviewed the contact
sheets.
