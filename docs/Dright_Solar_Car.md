# Dright Solar Car

Fictional solar-powered flying compact hybrid car for **First in Dright**. Branch `art/dright-solar-car`, built in the isolated `Dright-Solar-Car` worktree from `main` (`47cc962`). This branch adds one self-contained art folder and this document. It does not touch the map, the playable scenes, the driving code, the Autumn trial or any project setting.

## What it is

A wedge-shaped economy-car body with flying-car hardware in the screen-printed flat-colour style of the existing procedural art library:

- **Car proportions:** 4.37 m long, 1.98 m tall (to the T-tail), 1.90 m body width on 0.30 m wheels. A low nose rises along a wedge hood to a steep windshield, fastback hatch glass, short tail deck, flat T-tail.
- **Fold-out wings:** two tapered wings hinged on the roof edges, swept back with dihedral. Each carries a motor pod and its own propeller. Neutral scene state is **deployed**; the wing pivots fold upright for stowing.
- **Solar-panel roof:** dark blue roof plate with 3 × 6 cell grid and an Earl's Mustard frame.
- **Small electric propellers:** four three-blade propellers, two on the wings and two rear pushers in pods on the tail deck.
- **Earl's Mustard accents:** hood stripes, side belt stripe, front splitter, rear diffuser, mirrors, solar frame, wing leading edges, wing bands, wing tips, propeller tips, wheel hub caps, pod rings and tail-trim tips.
- **Overconfident prototype branding:** `DRIGHT SUNCHASER` on both doors, `PROTOTYPE 001 • 100% SOLAR*` on the side stripe, `OVERCONFIDENT` / `PROTOTYPE 001` on the tail, `FIRST IN DRIGHT` on both wings. The asterisk has no footnote.

## Files

| Path | Role |
| --- | --- |
| `godot/gameplay_core/art/dright/dright_solar_car.tscn` | **The reusable standalone scene.** Data only: ArrayMesh, StandardMaterial3D, Label3D. No script dependency. |
| `godot/gameplay_core/art/dright/dright_solar_car_builder.gd` | Procedural builder (palette, geometry, pivots, labels). `build()` returns a fresh node tree. |
| `godot/gameplay_core/art/dright/tool_build_dright_solar_car.gd` | Regenerates the `.tscn` headlessly. |
| `godot/gameplay_core/art/dright/tool_verify_dright_solar_car.gd` | 127 headless checks and writes `mesh_lod_audit.json`. |
| `godot/gameplay_core/art/dright/tool_capture_dright_solar_car.gd` | Renders the six review screenshots in the GL Compatibility renderer. |
| `godot/gameplay_core/art/dright/mesh_lod_audit.json` | Generated audit: per-mesh triangles, surfaces, materials, visibility ranges, pivots, dimensions, checks. |
| `godot/gameplay_core/art/dright/screenshots/*.png` | 1280 × 800 review screenshots. |

Commands (run from the worktree root, Godot 4.7.2):

```sh
# Regenerate the scene
godot --headless --path godot/gameplay_core --script res://art/dright/tool_build_dright_solar_car.gd
# Audit and checks (exit code 1 on failure)
godot --headless --path godot/gameplay_core --script res://art/dright/tool_verify_dright_solar_car.gd
# Screenshots (needs a display, not --headless)
godot --path godot/gameplay_core --rendering-method gl_compatibility --script res://art/dright/tool_capture_dright_solar_car.gd
```

## Reuse contract

- Units are metres. `+Z` is forward, `+Y` up, `+X` right (same as the vehicle convention in `docs/Art_Asset_Factory.md`). Origin is at **ground centre**; the wheels rest on `y = 0`.
- Root `DrightSolarCar` has an identity transform and **neutral transforms** everywhere: every pivot has zero rotation and unit scale. The wings are deployed in the saved scene.
- Root metadata: `asset_id`, `title`, `game`, `license`, `units`, `forward_axis`, `origin`, `lod_switch_distance` (36 m), `declared_dimensions`, `regenerate`.
- Materials: 13 flat `StandardMaterial3D` colours (unshaded, roughness 1, no textures, back-face culling), shared across all meshes. `mustard_dark` exists only as a label colour. No third-party meshes, textures or fonts (Label3D uses the engine fallback font).
- Nothing in this folder references the playable project, so it can be copied into another Godot project as-is. `godot/gameplay_core` already uses the GL Compatibility renderer.
- No collision body is included. No flight mechanics, folding animation, propeller spin, control-surface logic or sound were added; this branch is the asset plus its audit.

### Node tree and animation pivots

```
DrightSolarCar
├─ Body                      LOD0, LOD1, Brand_Side_L/R, Brand_Side_L/R_Sub, Brand_Rear, Brand_Rear_Sub
├─ Wheels
│  ├─ Wheel_FL/FR/RL/RR      pivot at axle centre, spin_axis = +X
├─ Wings
│  ├─ Wing_L                 pivot at left roof-edge hinge, fold_axis = +Z, fold_angle_deg = -80
│  │  ├─ LOD0, LOD1, Brand_Wing
│  │  ├─ Aileron_L           pivot at trailing-edge hinge, hinge_axis = +X
│  │  └─ Prop_Wing_L         pivot at spinner, spin_axis = +Z (folds with the wing)
│  └─ Wing_R                 pivot at right hinge, fold_axis = +Z, fold_angle_deg = +80
│     ├─ LOD0, LOD1, Brand_Wing
│     ├─ Aileron_R           hinge_axis = +X
│     └─ Prop_Wing_R         spin_axis = +Z
├─ Propellers
│  ├─ Prop_Rear_L            spin_axis = +Z
│  └─ Prop_Rear_R            spin_axis = +Z
└─ TailControls
   ├─ Elevator_L, Elevator_R hinge_axis = +X
   └─ Rudder                 hinge_axis = +Y
```

Fifteen pivot nodes in total. Each uses the same convention: the node origin is the hinge, axle or spinner centre, its rotation is zero in neutral, and `pivot_axis` / `spin_axis` / `hinge_axis` / `fold_axis` / `fold_angle_deg` metadata records the intended motion. Folding the wings to their documented angles moves the span from 5.98 m (deployed) to 2.18 m (upright) and the height to 3.84 m; the wing propellers travel with the wings. The wing-mounted propellers sit under their wing pivots on purpose so that stowing does not leave them floating.

## Mesh and LOD audit

Generated by `tool_verify_dright_solar_car.gd` into `mesh_lod_audit.json`. Both LODs switch at 36 m through `GeometryInstance3D` visibility ranges: LOD0 meshes use `visibility_range_end = 36`, LOD1 meshes use `visibility_range_begin = 36`. Branding labels hide at the same distance. Every unshaded mesh has shadow casting off.

Totals: **1984 triangles at LOD0**, **676 triangles at LOD1** (34.1 % of LOD0). Provisional budgets: LOD0 ≤ 6000, LOD1 ≤ 2500, LOD1 ≤ 40 % of LOD0. 16 LOD0 meshes, 16 LOD1 meshes, 15 pivots, 8 labels. Deployed bounds 5.98 × 1.98 × 4.37 m; folded bounds 2.18 × 3.84 × 4.37 m.

| Part | LOD0 tris | LOD1 tris | LOD0 surfaces | LOD0 materials |
| --- | ---: | ---: | ---: | --- |
| `Body` | 796 | 152 | 9 | body_white, body_shade, earl_mustard, ink, glass, solar, solar_line, light_white, light_red |
| `Propellers/Prop_Rear_L` | 128 | 80 | 3 | earl_mustard, metal, prop_blade |
| `Propellers/Prop_Rear_R` | 128 | 80 | 3 | earl_mustard, metal, prop_blade |
| `TailControls/Elevator_L` | 24 | 12 | 3 | body_white, body_shade, earl_mustard |
| `TailControls/Elevator_R` | 24 | 12 | 3 | body_white, body_shade, earl_mustard |
| `TailControls/Rudder` | 24 | 12 | 3 | body_white, body_shade, earl_mustard |
| `Wheels/Wheel_FL` | 84 | 24 | 3 | earl_mustard, rubber, rim |
| `Wheels/Wheel_FR` | 84 | 24 | 3 | earl_mustard, rubber, rim |
| `Wheels/Wheel_RL` | 84 | 24 | 3 | earl_mustard, rubber, rim |
| `Wheels/Wheel_RR` | 84 | 24 | 3 | earl_mustard, rubber, rim |
| `Wings/Wing_L` | 110 | 24 | 4 | body_white, body_shade, earl_mustard, ink |
| `Wings/Wing_L/Aileron_L` | 24 | 12 | 3 | body_white, body_shade, earl_mustard |
| `Wings/Wing_L/Prop_Wing_L` | 128 | 80 | 3 | earl_mustard, metal, prop_blade |
| `Wings/Wing_R` | 110 | 24 | 4 | body_white, body_shade, earl_mustard, ink |
| `Wings/Wing_R/Aileron_R` | 24 | 12 | 3 | body_white, body_shade, earl_mustard |
| `Wings/Wing_R/Prop_Wing_R` | 128 | 80 | 3 | earl_mustard, metal, prop_blade |
| **Total** | **1984** | **676** | | 13 materials |

LOD1 changes: the body keeps four coarse lofted stations, drops the solar grid, stripes, lights, bumpers, mirrors, handles, rocker cladding and wheel-arch panels, and simplifies the tail; wheels drop from 12 to 6 segments and lose rims and hub caps; wings drop to one loft segment and lose the mustard band, hinge collar and pylon detail, keeping a box pod; propellers drop from three to two blades and fewer hub segments; elevators and rudder become one box each. The 152-triangle LOD1 body is measured in `mesh_lod_audit.json`.

What the 127 checks cover: scene loads with no script on the root; identity root transform; required groups and pivots; neutral pivot transforms and documented axes; every pivot has separate LOD0 and LOD1 children; LOD0 heavier than LOD1 for every part; LOD ranges and label ranges match the switch distance; shadow casting off; triangle budgets and ratio; all surfaces are unshaded, untextured, roughness 1, back-face culled `StandardMaterial3D`; palette coverage; Earl's Mustard on body, wing and propeller; solar surface on the roof; all five branding strings plus both-side and both-wing placement; deployed bounds match declared dimensions; wheels touch `y = 0`; origin centred; folded span and height; deterministic rebuild signature matches the saved scene.

## Screenshots

Rendered by the capture tool with the project's GL Compatibility renderer on the owner machine (1280 × 800). The capture stage (sky-coloured background, grey ground plane, camera) is temporary and is not part of the asset scene. The last two shots pose the separate pivots to show that they move independently.

| File | View |
| --- | --- |
| `screenshots/01_front_three_quarter.png` | Front three-quarter, deployed wings, hood stripes, lights, solar roof, side branding |
| `screenshots/02_rear_three_quarter.png` | Rear three-quarter, hatch glass, T-tail, rear pushers, tail branding |
| `screenshots/03_side_profile.png` | Side profile, wedge silhouette, door branding, wheels and arches |
| `screenshots/04_top_plan.png` | Top plan, wing planform, solar grid, hood stripes, wing labels |
| `screenshots/05_wings_folded.png` | Wing pivots at their folded angle (-80° / +80° about Z); wing propellers fold with them |
| `screenshots/06_controls_pose.png` | Propellers spun to different angles, ailerons, elevators and rudder deflected |

## Known limits

- This is a stylised low-poly art asset, not an aerodynamic or mechanical design. The upright fold is tall (3.84 m); a different stow angle is just a change to the two wing pivot rotations.
- No wheel wells are cut into the body; the wheels tuck under the lofted shell with rocker cladding and arch shadow panels.
- Labels use the engine fallback font and are English only, placed as flat 3D text slightly off the surface. They are not baked into textures.
- LOD switching uses per-mesh visibility ranges, not a `LODGroup` node. At the 36 m switch the labels and small details disappear together.
- Nothing was integrated into the playable game, map or campaign; owner review decides whether and where this asset is used.
