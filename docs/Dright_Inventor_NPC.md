# Dright Inventor NPC (`art/dright-inventor-npc`)

An original eccentric clean-energy entrepreneur NPC (*Gordon Dright*) for *The Pilot*, built in an isolated worktree (`art/dright-inventor-npc`) targeting Godot 4.7 GL Compatibility.

## Scope & Isolation
- Added/updated files live solely under `godot/gameplay_core/art/dright_inventor_npc/` and this doc (`docs/Dright_Inventor_NPC.md`).
- No modifications were made to Wilson (`Day-One-Alpha/godot/station_trial/assets/ren/ren.glb`), campaign logic, the flight prototype, or existing city assets.
- Not yet integrated into the mission pending visual approval.

## v4 Rebuild — Wilson-Pipeline Turnaround-Projection GLB
Blender is not installed on this workstation, so rather than assembling disconnected primitive shapes in GDScript, **v4 adopts Wilson White's actual production pipeline** (`Day-One-Alpha/tools/ren/build.py` → `.glb` turnaround projection).

- **Generator**: `godot/gameplay_core/art/dright_inventor_npc/build_inventor_glb.py` (Python + NumPy + Pillow derivative of Wilson's `build.py`).
- **Source Reference**: Approved production turnaround sheet (`godot/gameplay_core/art/dright_inventor_npc/turnaround.jpg`, `1344×756`), projected directly onto smooth welded front/rear lofted meshes with 21 horizontal columns per limb/torso/head segment.
- **Output Asset**: `godot/gameplay_core/art/dright_inventor_npc/dright_inventor_npc.glb` (`849,468` bytes, 14 single-per-joint multi-primitive meshes, 11 materials, `11,376` triangles, `7,254` vertices).
- **Scene Wrapper**: `tool_build_dright_inventor_npc.gd` unwraps the imported GLB root so `Pelvis` sits directly under `DrightInventorRig` and strips the redundant `DrightInventorRig/` prefix from `AnimationPlayer` tracks so all animations resolve with zero warnings.

### Approved Character Design Preserved
- Mid-40s eccentric, sleep-deprived Richmond maker-space hipster; slightly receding messy brown hair with salt-and-pepper grey temples, scruffy beard & mustache, forehead creases, tired under-eye bags, slightly larger nose, round tortoiseshell glasses, lopsided grin.
- Full-length (below-knee) open **white-on-white flannel plaid lab coat** with rear vent, rolled mid-forearm sleeves, hip patch pockets, and chest "frocket" with pocket protector and dark fountain pen with brass clip.
- Faded charcoal-slate crew-neck graphic tee, bright mustard-yellow sponsor lanyard with askew ID badge, forearm tattoos, dark indigo cuffed jeans, and worn brown lace-up work boots.

## Wilson Rig Compatibility
Preserves exact `wilson_compatible_v1` (`+Z` forward) hierarchical `Node3D` joint names and animation tracks (`Idle`, `Present`, `Talk`):
- `Pelvis` → `Pelvis/Shirt` → `Pelvis/Shirt/Head`
- `Pelvis/Shirt/SleeveR` → `Pelvis/Shirt/SleeveR/ForearmR`
- `Pelvis/Shirt/SleeveL` → `Pelvis/Shirt/SleeveL/ForearmL` → `Pelvis/Shirt/SleeveL/ForearmL/PrototypeClicker`
- `Pelvis/ThighR` → `Pelvis/ThighR/ShinR` → `Pelvis/ThighR/ShinR/ShoeR`
- `Pelvis/ThighL` → `Pelvis/ThighL/ShinL` → `Pelvis/ThighL/ShinL/ShoeL`

## Metrics: Wilson Benchmark vs. v3 vs. v4
| Metric | Wilson White (`ren.glb`) | v3 (`3e9408e`, GDScript) | v4 (Wilson-pipeline GLB) |
| --- | --- | --- | --- |
| Pipeline | Python + NumPy GLB | Procedural GDScript | Python + NumPy GLB |
| File size | 431,016 B | — (procedural) | 849,468 B |
| Nodes / Meshes | 15 / 14 | 123 meshes | 15 / 14 |
| Materials | 11 | — | 11 |
| Triangles | 12,640 | 12,134 | **11,376 (-10.0% vs. Wilson)** |
| Vertices | 8,230 | 7,909 | 7,254 |
| Height / Ground (`min_y`) | 1.717 m / 0.0029 m | 1.833 m / 0.0000 m | **1.780 m / 0.0000 m** |
| Renderer | `gl_compatibility` | `gl_compatibility` | `gl_compatibility` |
| Avg frame time (GL Compat) | — | 16.91 ms | **8.47 ms** |
| Visible primitives / draw calls | — | 5,668 / 30 | **9,264 / 17** |
| Automated verification | — | 37 checks, 0 failures | **37 checks, 0 failures** |

## Verification & Captures
- **Automated suite**: `37 checks, 0 failures`, zero warnings (`tool_verify_dright_inventor_npc.gd`). `Present` pose verified via physical arm vector (`-basis.y.y = 0.62`, well above horizontal) to avoid Euler gimbal-wrap artifacts.
- **Side-by-side Wilson comparisons** (`tool_compare_wilson_and_inventor.gd`, identical 3-point GL Compatibility lighting):
  - `godot/gameplay_core/art/dright_inventor_npc/screenshots/compare/compare_closeup.png`
  - `godot/gameplay_core/art/dright_inventor_npc/screenshots/compare/compare_dialogue.png`
  - `godot/gameplay_core/art/dright_inventor_npc/screenshots/compare/compare_gameplay.png`
  - `godot/gameplay_core/art/dright_inventor_npc/screenshots/compare/compare_back.png`
- **Solo captures & animation clip**:
  - `godot/gameplay_core/art/dright_inventor_npc/screenshots/after/` (90 frames saved in `screenshots/_frames/`)
  - `godot/gameplay_core/art/dright_inventor_npc/screenshots/preview_dialogue_clip.mp4` (`291,597` bytes, 90 frames @ 20 fps, 4.5 s, H.264 `yuv420p`, `1280×800`).
