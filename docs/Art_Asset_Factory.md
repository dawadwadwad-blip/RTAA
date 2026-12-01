# Procedural art asset factory

Status: **remote verified** (headless), **visual quality unverified**. Remote evidence covers geometry, metadata, licensing, determinism, rig compatibility, budgets and scene construction. No frame was rendered for these assets.

The factory produces the screen-printed Richmond asset library described in the [art direction](Richmond_Screen_Print_Experiment.md) without Blender, paid tools, downloaded meshes or textures. Every asset is a deterministic GDScript build from configuration data using flat-colour `BoxMesh`, eight-segment `CylinderMesh` (the `prism` kind) and low-segment `SphereMesh`, all unshaded (`SHADING_MODE_UNSHADED`). No new dependency, addon or rendering pipeline was introduced.

## Files

| Path | Role |
| --- | --- |
| `godot/gameplay_core/art/rva_asset_factory.gd` | Palette, vehicle/cast/prop/vegetation/skeleton/pedestrian data and builders; `catalog()` is the single source of truth. |
| `godot/gameplay_core/art/rva_animation_library.gd` | 17 shared clips over the common rig node names. |
| `godot/gameplay_core/art/showcase/showcase.gd` | Fixed-camera showcase builder. |
| `godot/gameplay_core/art/showcase/*.tscn` | Nine showcase scenes (vehicles, characters, street furniture, civic props, skeletons, vegetation, crowd, materials, all-family gallery). |
| `godot/gameplay_core/tests/run_art_assets.gd` | 77-check headless suite and report writer. |
| `godot/gameplay_core/tools/build_art.gd` | Exports `outputs/art/catalog.json` and `index.md`. |
| `tools/quality_gate.py` → `art-assets` | Gate over the suite report. |

Regenerate the catalogue (also the documented per-asset regeneration command):

```bash
godot --headless --path godot/gameplay_core --script res://tools/build_art.gd
```

Validate the library:

```bash
godot --headless --path godot/gameplay_core --script res://tests/run_art_assets.gd
python tools/quality_gate.py --gate art-assets
```

`outputs/` is gitignored, so the catalogue is regenerated rather than committed. Nothing large is added to the repository.

## Palette and materials

31 flat colours in `PALETTE` (ink, paper, brick, siding, concrete, asphalt, metal, glass, foliage, fabric, plastic, paints, print inks, stamp, three skin tones, three hair tones, clinic). One `StandardMaterial3D` per colour, unshaded, roughness 1.0, no textures. Materials are shared by colour across the whole library; there is no per-asset material set.

Outline intensity and halftone are deliberately **not rendered**. They are reserved parameters for a future composite/shader pass and are documented here rather than implemented, so no claim of a screen-print shader effect is made. The existing Church Hill art mode is untouched.

## Library

| Family | Count | Contents |
| --- | --- | --- |
| `vehicle` | 14 | Gladys (kei truck), three campaign vehicles (outback-style pickup, hybrid hatch, electric adventure pickup), seven ambient road vehicles, cargo bike, bicycle, scooter. |
| `character` | 8 | Ren Marlowe, Miss Birdie Haskell, June Castellanos, Marcus Thibodeaux, Dee Fairweather, Lenora Pike, Winslow Tate, Garrett Ames. |
| `prop` | 24 | Streetlights, utility pole, signals, signs, crosswalk, bench, bike rack, bins, mailbox, hydrant, railings, cast-iron fence, bollards, retaining wall, stairs, planter, cone, barricade, loading sign, café furniture, utility cabinet. |
| `civic` | 22 | Clipboard, lanyard, permit folder, stamp, folding table/chair, comment microphone, hearing podium, notice board, waiver sign, Compromise Map, ballot display, assessment binder, impact statement, donor signage, festival tent, portable barrier, vending machine, raft, jump-start cables, municipal work kit. |
| `skeleton` | 4 | Standing Committee base skeleton in standing, seated, meeting and festival poses; costume layer. |
| `vegetation` | 8 | Summer/autumn/winter street trees, residential tree, shrub, grass patch, ivy, flower bed. |
| `pedestrian` | 9 | Deterministic appearance presets: VCU student, municipal, office, cyclist, festival, resident, construction, brewery, tourist. |
| `material` | 1 | Palette chart: 26 swatches, one per material. |

90 assets, 14 340 triangles, 513 mesh parts in total (measured, see below).

### Vehicles

Spec-driven: dimensions, paint, trim, cab length, bed flag, wheel count, collision and marker flags. Node contract:

- `Wheel_FL`, `Wheel_FR`, `Wheel_RL`, `Wheel_RR` — cylinders with their axis on X, sitting exactly on the ground plane (`y = wheel_radius`), left at negative X and right at positive X. Vehicles with two or three wheels use the first labels only.
- `Gladys` specifically: `Chassis`, `Cab`, `Windshield`, `SideGlassL/R`, `BedFloor`, `BedWallL/R`, `DriverMarker`, `DoorMarker`, `CargoPointA`, `CargoPointB`, two-tone `paint_cream` body with `paint_red` bed trim.
- `Collision`: `StaticBody3D` with one `BoxShape3D` matching the declared dimensions, added only where the catalogue declares collision.
- Origin at ground centre, +Z forward. Fictional names and original proportions throughout; no real branding.

The existing driving controller was not modified. Wheels are static child nodes with correct pivots, ready for a consumer to rotate them.

### Characters and pedestrians

Characters share the rig node names `LegL`, `LegR`, `Torso`, `ArmL`, `ArmR`, `Head`, `Hair`, `ShoeL`, `ShoeR`, plus named accessories (`Lanyard`, `Clipboard`, `Glasses`, `Parcel`, `HardHat`, `Gavel`, `Watch`, `Folder`, `Charter`, `Badge`, `Bag`, `Phone`, `Toolkit`). Heights, builds, skin, hair, top, bottom and shoes are data, so a cast member is a configuration, not a mesh. Designs are provisional; the story leaves physical details open and nothing permanent was invented beyond silhouette-level placeholders.

`build_pedestrian(preset, seed)` draws from the shared palette with a seeded `RandomNumberGenerator`; the same preset and seed always produce the identical body. Presets set clothing/activity colours and one accessory (helmet, festival band, bag, camera); they are not demographic claims and reuse the same components as the cast.

### Shared animations

`RVAAnimationLibrary` implements 17 clips over the shared rig: idle, walk, jog, turn, sit, talk, point, wave, carry, carry tools, inspect paperwork, use clipboard, use phone, enter vehicle, exit vehicle, operate door, surprise. Each clip has a documented length, loop flag and animated node list; `attach_player(root)` adds an `AnimationPlayer` with the `shared` library. These are placeholder transform timings for review and state wiring — not hand-authored performance — and the suite validates references, lengths, loop flags and rig-node compatibility rather than animation quality.

### Standing Committee skeletons

Base skeleton in the four poses, pose recorded as node metadata (`pose`), costume list metadata, and a swappable `Costume` child layer (safety vest, rain gear, office). `apply_costume()` rejects unknown costumes and clears the layer for `plain` without rebuilding the skeleton. Clue integration reads the stable asset identifier (`skeleton_<pose>`) and the `pose` metadata. No additional story revelations are encoded.

### Vegetation

Shared geometry with seasonal configuration: summer and autumn share canopy proportions and swap foliage tint, winter shrinks the canopy to sparse branches and drops the second canopy blob, shrubs/grass/ivy have no trunk, flower beds use the print-yellow tint. Instance cost is measured in the suite's benchmark rather than assumed.

## Showcases

`art/showcase/` contains nine fixed-camera scenes (`vehicles`, `characters`, `street_furniture`, `civic_props`, `skeletons`, `vegetation`, `crowd`, `materials`, and an all-family `gallery`). Each lays its family out in a fixed grid under one camera at `spacing = 2.6` (`gallery` uses 3.2), so a capture configuration exists and is reproducible. `gallery` is the project's `run/main_scene` on the art-only branch; on the stacked branch that also carries the Autumn campaign, traffic and set pieces, `autumn/autumn_trial.tscn` is the default and both the Retreat set piece and the gallery remain directly runnable. They build on demand (`build_now()`), so the suite can instantiate and inspect them headlessly. **No screenshots exist**: this environment has no display and the project has no renderer available, so any capture is owner-machine work and visual quality is unverified.

## Measured verification

| Item | Result |
| --- | --- |
| Art suite | 77 checks, 0 failures (groups: catalogue, vehicles, characters, pedestrians, props, skeletons, vegetation, materials, animations, showcase, benchmark) |
| `--gate art-assets` | passed |
| `--gate assets` | passed (a runnable scene is the project's declared main scene, so no project check is bypassed) |
| `--gate setpieces` | passed, 87 checks (unchanged) |
| Determinism | Every asset and pedestrian preset rebuilt byte-identical (signature includes node names, transforms, mesh sizes and material colours). |
| 200 pedestrians | 56 ms total build in the gate run (36–56 ms across runs), provisional budget 4000 ms |
| Whole library | 14 340 triangles against a provisional 60 000 total |
| Materials | 26 chart swatches, all palette colours unique |
| Licence | Every catalogue entry declares `project-procedural (no third-party meshes, textures or fonts)`; nothing third-party is bundled. |

The suite fails on: a missing/empty asset or catalogue entry, duplicate identifiers, missing licence or regeneration command, missing family, an asset over its triangle budget, a mesh without a palette material, missing required collision, nondeterministic rebuild, wrong wheel grounding/sides, missing Gladys markers, vehicle bounds outside the declared dimensions, missing rig nodes or accessories, invalid pedestrian appearance, missing required props, skeleton pose/costume errors, wrong seasonal metadata, invalid palette, invalid animation references/loop flags, a showcase that does not instantiate, and construction cost over budget.

## Budgets (provisional, for review)

No pre-existing per-asset triangle budget was defined in the repository, so these are documented provisional ceilings rather than silent standard changes: vehicles 300–1300 (kei and campaign vehicles ≤1300, bicycle 320), characters and pedestrians ≤320, street furniture ≤360, civic props ≤260, skeletons ≤520 per pose, vegetation ≤360, material chart ≤400, whole library ≤60 000. Budgets are per asset in `catalog()`; raising one is a visible, reviewable change, not a silent edit.

## Integration contract for Codex

1. Add `godot/gameplay_core/art/` to the local project (the folder is self-contained; `class_name RVAArtFactory`).
2. Build an asset by stable id: `RVAArtFactory.build("gladys")`. Never rely on scene file paths for generated assets.
3. Vehicles: attach the existing driving logic to the root, rotate `Wheel_*` for spin, use `DriverMarker`/`DoorMarker`/`CargoPointA/B` transforms for entry and cargo, and keep the generated `Collision` body unless production collision is authored.
4. Characters: `AnimationPlayer` from `RVAAnimationLibrary.attach_player(root)` and clip names `shared/<clip>`; accessory nodes can be hidden or swapped per mission.
5. Traffic/pedestrian consumers: use `build_pedestrian(preset, seed)` with the simulation's own seed for stable crowds. The traffic and pedestrian simulator was **not** rewired in this change.
6. Placement: props expose no placement metadata beyond dimensions and origin-at-ground-centre; world generation must decide placement. No actual Richmond street, tree or building location was asserted.
7. Licence string travels with every catalogue entry; keep it attached if assets are exported.

## Known limitations

- No rendered frame, screenshot or capture exists; silhouette quality, readability at gameplay distance, colour balance and the screen-print feel are unverified and need owner review.
- Outline and halftone are unimplemented reserved parameters, not a shader.
- Animations are placeholder transform tracks; they have not been played on a rendered character.
- No LODs, texture atlases or MultiMesh batching yet; the measured counts are small, so optimization would be premature.
- No printed-UI/theme system (fonts, dialogue panels, receipts, forms) was produced; civic props provide flat printed surfaces only. Typography needs a licensed font decision and is left for review.
- Pedestrian "naturalness" is not claimed: only geometric validity, determinism and cost are verified.
- The Autumn trial (`autumn/autumn_trial.gd`) now builds Ren, every interaction pedestal and its plaza dressing from this library; the production Church Hill scene and the traffic/driving consumers are unchanged.
- Budgets are provisional; no existing pipeline standard was replaced.
