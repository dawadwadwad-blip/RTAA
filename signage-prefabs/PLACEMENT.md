# Earl's Mustard Signage Prefabs — Placement Guide

## Overview
Reusable Godot 4 signage scenes for the "First in Dright" mission. Each scene is low‑poly (a single PlaneMesh) and uses the corresponding SVG texture from `art/earls-mustard-brand-kit/`. All scenes share the same material settings (unshaded, albedo texture only) to keep rendering cost minimal.

## Scene list
| Scene | Size (units) | SVG source | Typical in‑game location |
|-------|--------------|------------|--------------------------|
| `entrance_sign` | 4 × 1 | `innovation-campus-sign.svg` | Main campus entrance, visible from the player spawn |
| `event_banner` | 8 × 2 | `event-banner.svg` | Along the event route, hangs between trees |
| `sponsor_billboard` | 2.56 × 1.28 | `sponsor-decal.svg` | Near the launch‑event area, on a pole |
| `promotional_poster` | 6 × 9 | `promotional-poster.svg` | At the mission briefing screen, wall‑mounted |
| `car_decal` | 1 × 1 | `logo.svg` | On the player vehicle (rear window) |

## Import settings (Godot 4)
1. **Texture import** – Each SVG is imported as **Texture2D** with:
   - `Filter`: `Linear` (mipmaps disabled for crisp UI)
   - `Compress**`**: `Disabled` (keeps exact colours, size small)
   - `Max Size`: set to the SVG’s pixel dimension (e.g., 256 for logo, 800 for banner) so the texture fits the PlaneMesh without scaling artefacts.
   - `Anisotropic`*: `0` (2D UI, no extra cost).

2. **Material** – Each scene uses a `StandardMaterial3D` with:
   - `Shading Mode` → `Unshaded`
   - `Albedo Texture` → the imported SVG texture
   - `Albedo Modulate` → white (`1,1,1`)
   - `Transparency` → disabled (opaque cardboard look)

3. **PlaneMesh** – `size` must match the expected units listed above. The mesh is 1 unit thick, culled double‑sided so it reads correctly from both sides when the camera passes.

## Visibility at gameplay distances
- All signs are placed **≥ 2 units** away from the player camera in the demo scene (`preview_scene.tscn`).  
- With a typical 60° FOV and 1080p view, the smallest sign (`car_decal` at 1 unit) subtends ≈ 2 px on screen, which is still legible because the SVG uses bold text and high contrast (mustard yellow on charcoal).  
- Increase `Max Size` or enable `Mipmaps` only if you notice LOD popping at > 15 units.

## Adding a new sign
1. Place the SVG in `art/earls-mustard-brand-kit/`.
2. Create a new folder under `signage-prefabs/`.
3. Copy one of the existing `.tscn` / `.tres` pairs and update:
   - `ext_resource` path to the new SVG.
   - `PlaneMesh.size` to the desired width × height.
   - Material’s `albedo_texture` reference.
4. Run `python validate_signage.py` to confirm sizes.
5. Add the new `PackedScene` to `preview_scene.tscn` if you want it in the preview.

## Review screenshot
See `review-screenshot.jpg` for a quick visual of the five prefabs laid out with their colour legend (mustard yellow #D4A017, charcoal #2B2B2B, cream #F5F1E6).

## Running the validator
```bash
cd signage-prefabs
python validate_signage.py
```
Exit 0 means all sizes and texture references are correct.
