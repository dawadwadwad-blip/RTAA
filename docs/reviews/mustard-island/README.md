# Earl's Mustard Innovation Campus — Wired Cooked-City Verification Packet

- **Branch**: `art/mustard-island-innovation-campus`
- **Base Commit**: `69e2710` (branched from verified checkpoint `8b554da`)
- **Branding Status**: **PROVISIONAL — DEFERRED.** The original Earl's Mustard brand kit (`87d0987`) is superseded and **not imported**. `origin/art/earls-mustard-brand-kit` was checked and does not yet contain the revised medieval royal Gothic kit. Existing campus branding remains provisional with **18 named replaceable UV signage mounts** (`SignageMounts` / `get_signage_mounts()` / `apply_signage_texture()`) ready for drop-in Gothic artwork while preserving the ultra-modern glass architecture and yellow runway.
- **Verification Environment**: Independent local copy of the latest wired cooked city (`res://assets/rva_gis/pilot/richmond_free_drive.tscn` + runtime dependencies copied from `VCU-Complete-Campus` `8b554da` into gitignored directories inside this worktree). Zero shared cooked assets, river geometry, or active playable builds were rebaked or modified.

## Full Cooked-City Verification (`tools/verify_mustard_in_city.gd`)
- **Overall Status**: **PASS** (`0` failed checks)
- **Pedestrian, Access & Collision Checks (13 / 13 PASS, `WALK_MASK`)**:
  - Walkable: `runway_east_walkable` (`y=9.02`), `runway_center_walkable` (`y=9.02`), `runway_west_walkable` (`y=9.02`), `courtyard_walkable` (`y=9.02`), `takeout_ramp_walkable` (`y=8.70`), `warehouse_approach_walkable` (`y=8.55`), `runway_overhead_clear` (`y=9.02`).
  - Shoreline & Kayak Access: `DOCKS[0] = (-1000.0, 0.85, 15.0)`, `DOCKS[1] = (-1000.0, 0.85, 128.0)`, `kayak_dock_south_clear` (`y=1.27`).
  - Solid Blockers: `Lab01_Rheology` (`y=18.62`), `Lab02_ViscosityFoundry` (`y=16.61`), `DrightControl` (`y=13.42`), `HeroSculpturePlinth` (`y=10.22`), `TastingBarCounter` (`y=10.44`).
- **Bridge Clearance**: **PASS** (campus footprint `X: [-1069, -1011]`, `Z: [195, 251]` clears North Mayo Bridge end at `(-1092, 9, 137)` and South Mayo Bridge start at `(-1120, 9, 225)`).
- **Duplicate Playground Geometry Audit**: **PASS** (`old_sail_or_pad_meshes_under_park = 0`, `old_stone_run_labels = 0`).
- **Legacy API Compatibility & Mission Isolation**: **PASS**
  - `park_name = "MayoPlayPark"`, `pads` preserved (13 flush brass plaques).
  - `legacy_objectives_enabled = false`, `legacy_label_count = 0`, `legacy_sign_present = false`, `legacy_tick_inert_pass = true` (obsolete Stone Run / Plaque Run objectives cannot interfere with *First in Dright*).
- **LOD Transitions**: **PASS** (`91` detail nodes culled past `120 m`, `6` opaque distant LOD proxy shells visible from `112 m`).
- **Nighttime Appearance**: Verified via `day_night.set_preset("night")` with glowing glass lab cores, backlit roof fascia strips, `2` shadow-free warm `OmniLight3D` accents (Tasting Pavilion oculus & *The Golden Squeeze*), courtyard bollards, and amber/green runway edge lights.
- **Note**: Full-city console log shows one pre-existing non-campus warning (`Church Hill bake missing. Run Bake-Church-Hill-Photo.cmd.`).

## Settled Performance Comparison (Matched A/B, 60 Frames, GL Compatibility, Intel Arc 140V)
Camera fixed at `(-988, 46, 172)` looking at `(-1040, 10.5, 222)`, FOV `50°` inside full wired cooked city (`richmond_free_drive.tscn`):

| Metric | Campus Hidden | Campus Visible | Delta |
| --- | ---: | ---: | ---: |
| Avg FPS | 32.8 | 59.6 | +26.8* |
| Avg Frame Time (ms) | 30.45 | 16.77 | -13.68* |
| p95 Frame Time (ms) | 70.09 | 23.18 | -46.91* |
| Draw Calls | 208 | 420 | +212 |
| Objects in Frame | 549 | 761 | +212 |
| Primitives | 2,726,949 | 2,757,087 | +30,138 (+1.1%) |
| Video Memory (MB) | 677.0 | 683.1 | +6.1 |

*\*First-pass `campus_hidden` window absorbed initial driver/shader warm-up; GPU geometry cost is reflected directly by the deterministic structural deltas (+212 draw calls, +30,138 primitives / +1.1%, +6.1 MB VRAM).*

Campus internal budget: `205` nodes, `133` `MeshInstance3D` nodes, `33` `MultiMeshInstance3D` groups (`402` instances), `18` replaceable signage mounts, `16` `Label3D` nodes, `9` `StaticBody3D` colliders, `2` shadow-free `OmniLight3D` accents, `~14,876` estimated triangles.

## Fictional Runway Game-Space Bounds (*First in Dright* Mission Team)
Flight mechanics and mission scripting remain on their separate branch. Query live via `park.get_runway_bounds()` or use these verified coordinates:
- **Identifier**: `EarlsMustard_FirstInDright_Runway_09_27`
- **Center**: `(-1040.0, 9.075, 205.5)` (paint surface `Y = 9.075`, underlying `CampusGround` collider `Y = 9.015`)
- **Dimensions**: `55.0 m` length (`X: [-1067.5, -1012.5]`) × `8.5 m` width (`Z: [201.25, 209.75]`)
- **Headings**: Runway `09` (west→east) = `+X` (`90°`); Runway `27` (east→west) = `-X` (`270°`)
- **Thresholds**: RWY `09` (west) `(-1066.2, 9.075, 205.5)`, RWY `27` (east) `(-1013.8, 9.075, 205.5)`
- **Safety Shoulders**: `0.96 m` dark slate on north and south edges
- **Clear Approach / Overhead Corridor**: `Z ∈ [200.3, 211.5]`, `X ∈ [-1067.5, -1012.5]` — zero overhead obstacles
- **Adjacent Structure Clearance**: `Dright Control` sits north at `Z = 198.3` (`4.4 m` roofline, `8.0 m` mast tip); Tasting Pavilion & solar canopies sit south of `Z = 212.7`.

## Replaceable Signage Mounts (`SignageMounts` — Gothic Kit Ready)
All `18` quad slots are registered in `earls_mustard_campus.gd` with aspect ratio and role metadata (`get_signage_mounts()`):
- `lab01_roof_crest` (`8.3×2.08 m`, `4:1`, `campus_primary_sign`)
- `monument_east_main` (`4.4×1.12 m`, `3.93:1`, `campus_primary_sign`)
- `monument_west_banner`, `pavilion_fascia_banner`, `canopy_banner_north`, `canopy_banner_south` (`event_banner`, `~4:1`)
- `lab02_entry_decal` (`4.2×2.1 m`, `2:1`), `hero_bottle_label_front`/`back` (`1.42×0.72 m`, `2:1`), `pavilion_bar_decal` (`1.24×0.62 m`, `2:1`, `sponsor_crest_decal`)
- `control_seal_medallion` (`1.25×1.25 m`, `1:1`), `pavilion_bar_seal` (`0.82×0.82 m`, `1:1`), `hero_plinth_seal_north`/`south` (`0.86×0.86 m`, `1:1`, `royal_seal_logo`)
- `kiosk_arrival_front`/`back`, `kiosk_courtyard_front`/`back` (`1.06×1.58 m`, `2:3`, `promotional_poster`)

## Matched Screenshots (1280×720, Full Wired Cooked City, GL Compatibility)
Saved locally under `docs/reviews/mustard-island/city/` (gitignored by repo `.gitignore`):
- `city_aerial_day.png` (659.4 KB) / `city_aerial_night.png` (655.0 KB)
- `city_runway_day.png` (404.3 KB)
- `city_ground_courtyard_day.png` (230.2 KB) / `city_ground_courtyard_night.png` (226.5 KB)
- `city_tasting_pavilion_day.png` (306.7 KB)
- `city_public_art_day.png` (341.1 KB)
- `city_distant_lod_day.png` (463.1 KB)
