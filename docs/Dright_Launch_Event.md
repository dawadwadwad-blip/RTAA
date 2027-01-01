# Dright Launch Event Set

Reusable, temporary publicity-event prop kit for **The Pilot** (*First in Dright*). Built on branch `art/dright-launch-event` in an isolated worktree (`Dright-Launch-Event`) from `47cc962`.

This branch adds only `godot/gameplay_core/art/dright_launch_event/` and this document. Jefferson Park, Mustard Island, the flight controller, and existing city geometry are untouched.

## Branding status

Uses the **official published Earl's Mustard brand kit** from `art/earls-mustard-brand-kit` (commit `07b75be`), stamped on all props and the event-set root as:
- `branding_status = "official_earls_mustard_brand_kit"`
- `brand_kit_commit = "07b75be"`

Official palette applied in `dright_launch_event_builder.gd`:
- `earl_mustard` (Mustard Gold `#D4A017`): `Color(0.831, 0.627, 0.090)`
- `mustard_dark` (Seed Brown `#8B6914`): `Color(0.545, 0.412, 0.078)`
- `chrome_white` (Cream `#F5F1E6`): `Color(0.961, 0.945, 0.902)`
- `ink` / `civic_navy` (Ink Black `#1A1A1A`): `Color(0.102, 0.102, 0.102)`
- `burgundy` (Burgundy `#800020`): `Color(0.502, 0.000, 0.125)`

Published SVG artwork copied into `godot/gameplay_core/art/dright_launch_event/brand/` (all 5 imported cleanly by Godot 4.7.2) and applied as unshaded `Sprite3D` overlays with crisp `Label3D` typography for GL Compatibility readability:
- `logo.svg` — ceremonial mustard bottle label & ceremony arch pillar bases
- `event-banner.svg` — ceremony arch front/back header banners
- `sponsor-decal.svg` — municipal press podium badge
- `promotional-poster.svg` — sponsor banners (prefab + all 6 batched instances)
- `innovation-campus-sign.svg` — solar demo stands (prefab + both batched instances)

Note: `art/earls-mustard-signage-prefabs` is now published (commit `027061e`) with medieval royal Gothic branding. This set reuses the published SVG textures directly; signage prefabs were not imported as meshes to preserve batching, LODs, and the removable root.

## Modular props

Every prop is saved as a standalone, script-free `.tscn` with `LOD0` and `LOD1` meshes switching at **40 m** via `GeometryInstance3D` visibility ranges, ground-aligned to `y = 0`, using flat unshaded `StandardMaterial3D` materials (roughness `1.0`, back-face culled, shadow casting off, zero textures):

| Prop | Scene | LOD0 tris | LOD1 tris | Size (m) |
| --- | --- | ---: | ---: | --- |
| Municipal press podium | `props/press_podium.tscn` | 328 | 84 | 0.92 × 1.39 × 0.68 |
| Launch ceremony arch | `props/ceremony_arch.tscn` | 1238 | 276 | 8.54 × 5.57 × 1.24 |
| Oversized ceremonial mustard bottle | `props/ceremonial_mustard_bottle.tscn` | 624 | 256 | 2.10 × 3.44 × 2.10 |
| Portable press camera | `props/portable_camera.tscn` | 280 | 112 | 0.81 × 1.72 × 0.85 |
| Sponsor banner | `props/sponsor_banner.tscn` | 204 | 72 | 1.12 × 2.30 × 0.52 |
| Folding chair | `props/folding_chair.tscn` | 96 | 72 | 0.45 × 0.86 × 0.44 |
| Temporary spectator barrier | `props/spectator_barrier.tscn` | 336 | 144 | 2.25 × 1.09 × 0.68 |
| Solar demo stand | `props/solar_demo_stand.tscn` | 232 | 112 | 1.43 × 1.75 × 0.84 |

## Files

| Path | Role |
| --- | --- |
| `godot/gameplay_core/art/dright_launch_event/props/*.tscn` | Eight standalone modular prop scenes (data-only, no script). |
| `godot/gameplay_core/art/dright_launch_event/dright_launch_event_set.tscn` | Assembled removable event set (3 hero props + 42 MultiMesh-batched props). |
| `godot/gameplay_core/art/dright_launch_event/dright_launch_event_preview.tscn` | Standalone preview scene with plaza ground, ceremony carpet, and camera. |
| `godot/gameplay_core/art/dright_launch_event/dright_launch_event_builder.gd` | Procedural builder, shared palette, MultiMesh batching, and `remove_event_set()` helper. |
| `godot/gameplay_core/art/dright_launch_event/tool_build_dright_launch_event.gd` | Headless scene generator. |
| `godot/gameplay_core/art/dright_launch_event/tool_verify_dright_launch_event.gd` | 174-check headless audit writing `performance_audit.json`. |
| `godot/gameplay_core/art/dright_launch_event/tool_capture_dright_launch_event.gd` | GL Compatibility screenshot renderer (`1280 × 800`). |
| `godot/gameplay_core/art/dright_launch_event/performance_audit.json` | Generated triangle, LOD, material, batching, and teardown audit. |
| `godot/gameplay_core/art/dright_launch_event/brand/*.svg` | Official Earl's Mustard SVG artwork reused from `art/earls-mustard-brand-kit` (`07b75be`). |
| `godot/gameplay_core/art/dright_launch_event/screenshots/*.png` | Seven GL Compatibility review screenshots. |

## Mission removal contract

The assembled `DrightLaunchEventSet` root node is completely self-contained and mutates no external world nodes. It carries metadata:
- `temporary_event = true`
- `removable_after_mission = true`
- `mission_id = "the_pilot_launch_event"`
- `branding_status = "official_earls_mustard_brand_kit"`
- `brand_kit_commit = "07b75be"`

After the mission, call `queue_free()` on the event root (or `Builder.remove_event_set(node)`) to remove all 45 props, batches, and labels cleanly with zero leftover nodes.

## Performance & batching audit

Verified by `tool_verify_dright_launch_event.gd` (**174 passed, 0 failed**):

- **Total props:** 45 (3 unique hero props + 42 repeated props in `MultiMeshInstance3D` batches: 18 folding chairs, 12 spectator barriers, 6 sponsor banners, 4 portable cameras, 2 solar demo stands).
- **LOD0 / LOD1 triangles:** **10,758** at LOD0, **4,744** at LOD1 (**44.1 %** of LOD0), switching at 40 m.
- **Draw-call batching (surfaces):** **295** naive unbatched → **63** batched at LOD0 (**78.6 % reduction**); **46** batched at LOD1.
- **Shared materials:** **19** flat unshaded `StandardMaterial3D` materials, **0** core-mesh textures (5 official SVGs overlaid via `Sprite3D`), **0** shadow-casting meshes.
- **Teardown check:** removing `DrightLaunchEventSet` leaves **0** child nodes on the host.

## Screenshots

Captured in GL Compatibility on Intel Arc 140V (`1280 × 800`):

- `screenshots/01_hero_overview.png` — wide establishing three-quarter view of the event plaza
- `screenshots/02_arch_and_bottle.png` — absurdly polished ceremony arch and oversized mustard bottle
- `screenshots/03_press_podium_area.png` — municipal press podium, sponsor banners, and portable cameras
- `screenshots/04_audience_and_barriers.png` — batched folding chairs and temporary spectator barriers
- `screenshots/05_solar_demo_props.png` — solar technology demonstration stands
- `screenshots/06_top_plan.png` — overhead plan showing modular footprint and sightlines
- `screenshots/07_sponsor_banner_closeup.png` — close-up of the official Earl's Mustard promotional banner
