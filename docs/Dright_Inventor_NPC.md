# Dright Inventor NPC (`art/dright-inventor-npc`)

An original eccentric clean-energy entrepreneur NPC (*Gordon Dright*) for *The Pilot*, built in an isolated worktree (`art/dright-inventor-npc`) using pure GDScript smooth-shaded procedural geometry and embedded procedural `ImageTexture`s targeting Godot 4.7 GL Compatibility.

## Scope & Isolation
- Added/updated files live solely under `godot/gameplay_core/art/dright_inventor_npc/` and this doc (`docs/Dright_Inventor_NPC.md`).
- No modifications were made to Wilson (`ren.glb` / `wilson_motion.gd`), campaign logic, the flight prototype, or existing city assets.

## v3 Rebuild — Approved Full-Length Flannel Whitecoat Reference Sheet
Built directly from the approved production reference sheet (`FRONT`, `SIDE`, `BACK`, `3/4 VIEW`, and `CLOSE-UP`), fixing all four geometry defects found in the `v2` close-up screenshot:

- **Fixed half-beard wrap**: Removed the floating `BeardJaw` shell and integrated a natural short scruffy salt-and-pepper beard, mustache, and lopsided confident grin directly onto the continuous sculpted head mesh via a `512×512` procedural face texture (zero floating beard geometry, zero clipping).
- **Fixed reversed open-coat shell**: Corrected shell angular orientation (`px = sin(rad)*rx, pz = cos(rad)*rz`, `0° = +Z` front) so `WhitecoatUpper` (`+34°` to `+326°`) and `WhitecoatSkirt` (`+28°` to `+332°`) wrap cleanly around the back and sides, leaving the front wide open over the graphic tee and mustard lanyard.
- **Fixed floating hair ribbons**: Replaced detached flat ribbon strips with a cohesive solid crown/back/side hair volume (`HairMassBack` + `HairCrownCap`) and sculpted salt-and-pepper tufts seated directly into the skull.
- **Natural mid-40s proportions & expression**: Slightly wider ordinary face, forehead creases, under-eye sleep-deprivation bags, slightly larger eccentric nose, restrained almond eyes (not cartoon), and round tortoiseshell glasses sitting faintly askew (`1.6°`).

### Wardrobe & Props (Matches Approved Concept Art)
- **Full-length white-on-white flannel plaid lab coat**: Below-knee length (`y ≈ 0.41 m`, rear center vent, hip patch pockets, small front placket buttons) using a procedural `256×256` tone-on-tone ivory/cream/chalk-white/dove-gray flannel plaid texture, rolled-up mid-forearm sleeves, and a left chest pocket ("frocket") holding a pocket protector and dark fountain pen with brass clip.
- **Graphic T-shirt & sponsor lanyard**: Washed charcoal-slate crew-neck tee with a distressed retro sunburst & arched river-bridge emblem under a bright mustard-yellow woven lanyard with an askew founder ID badge and green LED.
- **Forearm tattoos, hands, jeans & boots**: Original slate-ink forearm tattoos (right: arched Richmond bridge; left: sun/gear motif), articulated 5-finger hands (`PrototypeClicker` held in left hand), dark indigo cuffed jeans with lighter weft turn-ups, worn brown leather belt, and laced brown work boots with chunky rubber lug soles (`min_y = 0.0000 m`).

## Wilson Rig Compatibility
Preserves exact `wilson_compatible_v1` (`+Z` forward) hierarchical `Node3D` joint names and animation tracks (`Idle`, `Present`, `Talk`):
- `Pelvis` → `Pelvis/Shirt` → `Pelvis/Shirt/Head` (with `Glasses` child)
- `Pelvis/Shirt/SleeveR` → `Pelvis/Shirt/SleeveR/ForearmR`
- `Pelvis/Shirt/SleeveL` → `Pelvis/Shirt/SleeveL/ForearmL` → `Pelvis/Shirt/SleeveL/ForearmL/PrototypeClicker`
- `Pelvis/ThighR` → `Pelvis/ThighR/ShinR` → `Pelvis/ThighR/ShinR/ShoeR`
- `Pelvis/ThighL` → `Pelvis/ThighL/ShinL` → `Pelvis/ThighL/ShinL/ShoeL`

## Metrics (`rig_audit.json` & GL Compatibility Capture)
| Metric | Before (`b3ec43e`) | v3 (Approved Whitecoat) |
| --- | --- | --- |
| Renderer | `gl_compatibility` | `gl_compatibility` |
| Meshes | 80 | 123 |
| Triangles | 2,116 | 12,134 (budget ≤ 18,000; Wilson = 12,640) |
| Vertices | 5,616 | 7,909 (smooth indexed normals) |
| Bounds W × D × H | 0.643 × 0.567 × 1.855 m | 0.645 × 0.627 × 1.833 m |
| Ground contact (`min_y`) | 0.0000 m | 0.0000 m |
| Avg frame time (GL Compat) | 16.61 ms | 16.91 ms |
| Visible primitives / draw calls | 4,036 / 16 | 5,668 / 30 |
| Automated verification | 37 checks, 0 failures | 37 checks, 0 failures |

## Verification & Captures
- **Automated suite**: `37 checks, 0 failures` (`tool_verify_dright_inventor_npc.gd`).
- **Updated captures**: `godot/gameplay_core/art/dright_inventor_npc/screenshots/after/` (`face_closeup_front.png`, `face_closeup_three_quarter.png`, `hand_closeup.png`, `full_front_idle.png`, `full_side_idle.png`, `full_three_quarter_idle.png`, `full_three_quarter_present.png`, `full_back_idle.png`, `dialogue_preview.png`).
- **Dialogue animation clip**: `godot/gameplay_core/art/dright_inventor_npc/screenshots/preview_dialogue_clip.mp4` (`448,092` bytes, 90 frames @ 20 fps, 4.5 s, H.264 `yuv420p`, `1280×800`).
