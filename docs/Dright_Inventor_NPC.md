# Dright Inventor NPC (`art/dright-inventor-npc`)

An original eccentric clean-energy entrepreneur NPC for *The Pilot*, built in an isolated worktree (`art/dright-inventor-npc`, based on `47cc962`) using pure GDScript procedural geometry targeting Godot 4.7 GL Compatibility.

## Scope & Isolation
- Added files live solely under `godot/gameplay_core/art/dright_inventor_npc/` and this doc (`docs/Dright_Inventor_NPC.md`).
- No modifications were made to Wilson (`ren.glb` / `wilson_motion.gd`), campaign logic, the flight prototype, or existing city assets.

## Wilson Rig Inspection & Compatibility
Wilson's existing model (`Day-One-Alpha/godot/station_trial/assets/ren/ren.glb`) uses a clean hierarchical `Node3D` pivot rig facing local `+Z` (`1.72 m` target height) rather than a skinned `Skeleton3D`. `DrightInventorRig` mirrors that convention (`rig_convention = "wilson_compatible_v1"`, `forward_axis = "+Z"`):

- `Pelvis`
  - `Pelvis/Shirt`
    - `Pelvis/Shirt/Head`
    - `Pelvis/Shirt/SleeveR` → `Pelvis/Shirt/SleeveR/ForearmR`
    - `Pelvis/Shirt/SleeveL` → `Pelvis/Shirt/SleeveL/ForearmL` → `Pelvis/Shirt/SleeveL/ForearmL/PrototypeClicker`
  - `Pelvis/ThighR` → `Pelvis/ThighR/ShinR` → `Pelvis/ThighR/ShinR/ShoeR`
  - `Pelvis/ThighL` → `Pelvis/ThighL/ShinL` → `Pelvis/ThighL/ShinL/ShoeL`

## Character Design & Silhouette
- **Wardrobe**: Rumpled slate-teal blazer with asymmetric popped lapels and pocket pen, off-white dress shirt, mustard-gold bow tie, prototype-company teal/mustard lanyard with askew ID badge and blinking green LED, chunky brass/ink safety goggles with translucent aqua lenses, tousled auburn-brown hair with eccentric cowlick and grey temple streaks, wide grin, and oxblood dress-sneakers with cream soles.
- **Prop**: Handheld `PrototypeClicker` mounted to the left forearm (`Pelvis/Shirt/SleeveL/ForearmL/PrototypeClicker`), mirroring Wilson's `Clipboard` attachment slot.
- **Style**: Stylized late-PS2 / early-PS3 flat-shaded / clean-albedo low-poly silhouette matching the `rva_asset_factory` and Dright art direction.

## Asset Metrics (`rig_audit.json`)
| Metric | Value |
| --- | --- |
| Renderer | `gl_compatibility` (Godot 4.7) |
| Scene | `res://art/dright_inventor_npc/dright_inventor_npc.tscn` |
| Root node | `DrightInventorRig` |
| Meshes | 80 |
| Triangles | 2,116 (budget ≤ 5,000) |
| Vertices | 5,616 |
| Bounds width / depth / height | 0.643 m / 0.567 m / 1.855 m (includes cowlick) |
| Ground contact (`bounds_min_y_m`) | 0.0000 m |
| Bounds max Y (`bounds_max_y_m`) | 1.8549 m |

## Animations
- **`Idle`** (3.2 s loop): relaxed weight shift, subtle breathing, slight head curiosity tilt.
- **`Present`** (2.4 s loop): enthusiastic pitch gesture raising the right arm (`-74.0°` verified), leaning forward with bobbing energy.
- **`Talk`** (2.0 s loop): expressive conversational cadence for dialogue beats.

## Standalone Dialogue Preview Scene
- `res://art/dright_inventor_npc/dright_inventor_npc_dialogue_preview.tscn` (`dialogue_preview.gd`)
- Instantiates `DrightInventorRig`, camera framing, and a lightweight dialogue UI that cycles through character lines and animation states.

## Tools & Captures
All scripts reside under `godot/gameplay_core/art/dright_inventor_npc/`:
- `dright_inventor_npc_builder.gd` — procedural mesh, material, rig, and animation builder
- `tool_build_dright_inventor_npc.gd` — builds `dright_inventor_npc.tscn` and writes `rig_audit.json`
- `tool_verify_dright_inventor_npc.gd` — automated check suite (passed **37 checks, 0 failures**)
- `tool_capture_dright_inventor_npc.gd` — GL Compatibility screenshot & turntable frame capture

### Generated Screenshots & Video
Saved under `godot/gameplay_core/art/dright_inventor_npc/screenshots/`:
- `01_front_idle.png`
- `02_side_idle.png`
- `03_three_quarter_idle.png`
- `04_three_quarter_present.png`
- `05_dialogue_preview.png`
- `preview_turntable_present.mp4` (60 frames @ 20 fps, H.264 `yuv420p`)

## Verification Summary
- Automated rig, bounds, triangle budget, renderer, animation finiteness/motion, and dialogue preview checks passed: **37 checks, 0 failures**.
- Rendered on GL Compatibility (`OpenGL API 3.3.0 - Build 32.0.101.8626 - Compatibility - Intel(R) Arc(TM) 140V GPU`).
