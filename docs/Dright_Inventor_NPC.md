# Dright Inventor NPC (`art/dright-inventor-npc`)

An original eccentric clean-energy entrepreneur NPC for *The Pilot*, built in an isolated worktree (`art/dright-inventor-npc`) using pure GDScript smooth-shaded procedural geometry and embedded procedural `ImageTexture`s targeting Godot 4.7 GL Compatibility.

## Scope & Isolation
- Added/updated files live solely under `godot/gameplay_core/art/dright_inventor_npc/` and this doc (`docs/Dright_Inventor_NPC.md`).
- No modifications were made to Wilson (`ren.glb` / `wilson_motion.gd`), campaign logic, the flight prototype, or existing city assets.

## v2 Redesign — Richmond Grungy Hipster / Maker-Space Aesthetic
Continued from `b3ec43e`, replacing the corporate blazer, safety goggles, and bow tie with a thrift-store maker-space silhouette and substantially upgraded early-PS3 stylized human anatomy:

- **Face & Expression**: Sculpted smooth-shaded head mesh (24 radial × 10 vertical rings with brow ridge, eye-socket recess, cheekbones, jawline taper), curved ears with inner concha depth, sculpted nose bridge/tip/nostrils, almond eyes with hazel-green irises, specular catchlights, heavy slightly lowered upper eyelids, under-eye sleep-deprivation shadows baked into the face texture, asymmetric raised left eyebrow, and an overconfident smirk/grin with curved lips and teeth.
- **Hair & Beard**: Layered messy medium-length hair (crown/nape shell + 11 arched tapered 3D strands framing the forehead, ears, and nape) and contoured scruffy jaw beard/mustache with procedural whisker grain blending into facial stubble.
- **Round Glasses**: True circular torus dark-tortoise rims, arched wire bridge, temple arms resting behind the ears, and low-opacity translucent tinted lenses so facial expression reads clearly.
- **Wardrobe**:
  - **Faded graphic T-shirt**: Washed charcoal-sage crew-neck tee with a procedural retro clean-energy sunburst/river-bridge emblem.
  - **Open plaid flannel shirt**: Procedural muted burgundy/charcoal/ochre/slate twill plaid shell with open front panels framing the graphic tee, folded collar, chest patch pocket with clipped pen, small horn buttons, untucked back tail, and thick rolled-up sleeve cuffs.
  - **Mustard-yellow sponsor lanyard**: Curved woven mustard strap draped naturally inside the open flannel with an askew textured ID badge and tiny blinking green LED as comic contrast.
  - **Cuffed dark jeans & worn boots**: Procedural indigo-charcoal denim with thick turned-up lighter-weft ankle cuffs, dark socks, worn leather work boots with rounded toe caps, stacked rubber soles/heel blocks, welt trim, and crisscrossed laces.
- **Forearms, Tattoos & Hands**: Exposed forearms with subtle original vintage slate-ink tattoos (left: geometric diamond/lightning-leaf motif; right: arched Richmond bridge & half-sun linework) and articulated 5-finger hands (4 curved tapered fingers + opposable thumb; left hand curled around `PrototypeClicker`, right hand relaxed/expressive for gestures).

## Wilson Rig Inspection & Compatibility
Preserves exact `wilson_compatible_v1` (`+Z` forward) hierarchical `Node3D` joint names and animation tracks (`Idle`, `Present`, `Talk`):

- `Pelvis`
  - `Pelvis/Shirt`
    - `Pelvis/Shirt/Head`
    - `Pelvis/Shirt/SleeveR` → `Pelvis/Shirt/SleeveR/ForearmR`
    - `Pelvis/Shirt/SleeveL` → `Pelvis/Shirt/SleeveL/ForearmL` → `Pelvis/Shirt/SleeveL/ForearmL/PrototypeClicker`
  - `Pelvis/ThighR` → `Pelvis/ThighR/ShinR` → `Pelvis/ThighR/ShinR/ShoeR`
  - `Pelvis/ThighL` → `Pelvis/ThighL/ShinL` → `Pelvis/ThighL/ShinL/ShoeL`

## Before (`b3ec43e`) vs. After (v2) Metrics
| Metric | Before (`b3ec43e`) | After (v2) |
| --- | --- | --- |
| Renderer | `gl_compatibility` | `gl_compatibility` |
| Meshes | 80 | 135 |
| Triangles | 2,116 | 11,118 (budget ≤ 18,000; Wilson = 12,640) |
| Vertices | 5,616 | 7,389 (smooth indexed normals) |
| Bounds W × D × H | 0.643 × 0.567 × 1.855 m | 0.631 × 0.603 × 1.817 m |
| Ground contact (`min_y`) | 0.0000 m | 0.0000 m |
| Avg frame time (GL Compat) | 16.61 ms | 16.51 ms |
| Visible primitives / draw calls | 4,036 / 16 | 5,480 / 28 |
| Automated verification | 37 checks, 0 failures | 37 checks, 0 failures |

## Matched Before / After Captures & Video
Rendered on GL Compatibility (`OpenGL API 3.3.0 - Build 32.0.101.8626 - Compatibility - Intel(R) Arc(TM) 140V GPU`):

- **Before** (`godot/gameplay_core/art/dright_inventor_npc/screenshots/before/`):
  - `face_closeup_front.png`, `face_closeup_three_quarter.png`, `hand_closeup.png`
  - `full_front_idle.png`, `full_side_idle.png`, `full_three_quarter_idle.png`, `full_three_quarter_present.png`, `full_back_idle.png`
  - `dialogue_preview.png`
- **After** (`godot/gameplay_core/art/dright_inventor_npc/screenshots/after/`):
  - `face_closeup_front.png`, `face_closeup_three_quarter.png`, `hand_closeup.png`
  - `full_front_idle.png`, `full_side_idle.png`, `full_three_quarter_idle.png`, `full_three_quarter_present.png`, `full_back_idle.png`
  - `dialogue_preview.png`
- **Dialogue animation clip**: `godot/gameplay_core/art/dright_inventor_npc/screenshots/preview_dialogue_clip.mp4` (90 frames @ 20 fps, 4.5 s, cycling `Present` → `Talk` → `Idle` with captions, H.264 `yuv420p`, `1280×800`).

## Verification Summary
- Automated rig, bounds, triangle budget, renderer, material assignment, animation finiteness/motion, and dialogue preview checks passed: **37 checks, 0 failures**.
- `Present` pose raises right arm enthusiastically (`-74.0°`).
