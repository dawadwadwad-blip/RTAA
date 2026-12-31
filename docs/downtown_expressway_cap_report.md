# Downtown Expressway (VA-195) Cut-and-Cover Cap Reconstruction

- **Branch:** `fix/downtown-expressway-cap` (branched cleanly from `6dd87d1`)
- **Renderer Tested:** Godot 4.7.2, **GL Compatibility** (`OpenGL 3.3.0`, Intel Arc 140V GPU)
- **Scene Host:** Read-only `richmond_free_drive.tscn` (no city rebake, no edits to `Day-One-Alpha` or `main`)

## 1. Corridor Identification (VA-195 vs. I-195 vs. I-95)

- **VA-195 (Downtown Expressway / SR 195):** State toll highway connecting I-195 near Carytown/City Stadium east to I-95 in Downtown Richmond. In the `metro_drive.json` corridor between **S. 7th Street** and **S. 10th Street**, VA-195 drops below grade through **two distinct cut-and-cover tunnel lids**, separated by a short open trench slot beneath **S. 9th Street** (references: [AARoads I-195 South / SR 195 East](https://www.aaroads.com/guides/i-195-south-va), [AARoads I-195 North / SR 195 West](https://www.aaroads.com/guides/i-195-north-va), [Roads to the Future](https://www.roadstothefuture.com/Richmond_Interstate_Expy.html)).
- **I-195 (Beltline Expressway):** Separate north-south Interstate connector between Bryan Park (I-95/I-64) and VA-195 near Carytown/Stadium. Not modified by this task; verified South Sheppard Street underpass clearance (`6dd87d1`) remains intact.
- **I-95 (Richmond–Petersburg Turnpike):** North-south Interstate meeting the eastern viaduct terminus of VA-195. Not modified by this task.

## 2. Reconstructed Alignment & Way Mapping

All coordinates and grades come directly from `godot/station_trial/data/metro_drive.json` (`hw=motorway`, `ln=2`, `_deck_width = 8.6 m` -> `half_w = 4.30 m`):

| Section | Eastbound Way | Westbound Way | Ground Elevation Jump (`metro_drive.json`) | Modeled Length |
| --- | --- | --- | --- | --- |
| **Kanawha Plaza Cap** (S. 7th–S. 9th St) | `37961317` | `185937434` | `21.7–22.1 m` -> **`27.65–28.32 m`** | `83.0 m` |
| **S. 9th St Open Slot** (preserved for `6dd87d1`) | `185937429` | `185937430` | `19.42–19.51 m` | Open trench (~25 m) |
| **9th-to-10th St Cap** (S. 9th–S. 10th St) | `185937427` | `37961320` | `21.7–23.6 m` -> **`25.53–28.36 m`** | `137.1 m` |

The open trench east of S. 10th Street (spanned by S. 10th Street `osm/way/6038562/4`) and the S. 9th Street crossings (`osm/way/374729954/1`, `osm/way/38231001/1`) remain completely open beneath `OverpassStructurePilot` (`6dd87d1`).

## 3. Structural, Lighting & Collision Design

Implemented in `godot/station_trial/tools/downtown_expressway_cap.gd` and wired into `godot/station_trial/tools/assemble_free_drive.gd` with an idempotency guard (`if world.has_node(label): continue`).

- **Twin-Bore Cut-and-Cover Boxes:** Outer reinforced-concrete retaining walls at `5.65 m` outboard of each carriageway centerline (`1.35 m` clear outside asphalt edges), `1.70 m` thick center dividing wall between EB and WB bores, structural ceiling slab (`0.72 m` thick), transverse ceiling ribs every `10 m`, portal headwalls with drip lintels, darkened entrance reveal liners, yellow clearance stripes, green overhead highway portal panels, top safety parapets/rails, and `14 m` flaring approach wingwalls into the open trench.
- **Surface Decks & Landscaping:**
  - **Kanawha Plaza Cap:** Paved pedestrian promenade, flanking Virginia lawn turf beds, low-poly central sunken reflecting pool/fountain basin with concrete coping, and simplified two-tone tree bosques grounded along the Canal/Byrd perimeter.
  - **9th-to-10th St Cap:** Paved surface terrace with landscaped lawn strips, concrete planter curbs, and simplified low trees.
- **GL Compatibility Lighting Budget:** Emissive ceiling strips every `12 m` (tightened to `6 m` within the `18 m` portal threshold zone for daylight-to-tunnel eye adaptation), paired with **14 total shadowless `OmniLight3D` nodes** (`6` in Kanawha Plaza Cap, `8` in 9th-to-10th St Cap, `omni_range = 24.0`, `shadow_enabled = false`).
- **Collision Separation:**
  - Cap top surface deck: `StaticBody3D` on `TERRAIN_MASK = 1` (supports solid surface traversal above).
  - Inner retaining & center dividing walls: `StaticBody3D` on `GUARDRAIL_MASK = 32` (outside lane asphalt; zero center-lane blocking).
  - No colliders hang below the ceiling soffit (`min_clearance_m = 5.15 m` design floor; `>= 5.90 m` measured to top deck).

## 4. Provisional Structural Details & Uncertainties

Where public GIS/aerial/roadway references do not publish exact as-built dimensions, plausible low-poly approximations were used rather than claiming verified survey measurements:

- **Wall & Slab Thicknesses:** Outer retaining walls (`0.85 m`), center dividing wall (`1.70 m`), roof slab (`0.72 m`), and transverse ceiling ribs (`0.34 m × 0.55 m` at `10 m` spacing).
- **Portal Treatments:** Drip lintel projection (`0.45 m`), reveal liner length (`3.0 m`), yellow clearance stripe, and green overhead sign panels (no text baked into panel geometry).
- **Kanawha Plaza Surface Details:** Central reflecting pool basin footprint (`8.0 m × 16.4 m` interior water sheet), walkway widths, planter curb placement, and individual tree locations/heights are stylized low-poly representations of the park footprint between E. Canal, E. Byrd, S. 7th, and S. 9th Streets.

## 5. Verification Results (`verify_downtown_expressway_cap.gd`)

All checks passed (`overall_pass: true`) against `richmond_free_drive.tscn` on Intel Arc 140V (`GL Compatibility`):

| Check | Result | Key Metrics |
| --- | --- | --- |
| **Eastbound Drive (VA-195 EB)** | **PASS** | `47/47` floor hits (`1.0`), `24` cap overhead hits, `min_overhead_clear_m = 5.90 m`, `center_wall_blocks = 0`, `max_y_step_m = 0.55 m` |
| **Westbound Drive (VA-195 WB)** | **PASS** | `48/48` floor hits (`1.0`), `24` cap overhead hits, `min_overhead_clear_m = 5.91 m`, `center_wall_blocks = 0`, `max_y_step_m = 0.54 m` |
| **Kanawha Plaza Surface** | **PASS** | `9/9` solid `TERRAIN_MASK` hits (`1.0`), `y_range = [27.84, 28.14]` |
| **9th–10th St Cap Surface** | **PASS** | `15/15` solid `TERRAIN_MASK` hits (`1.0`), `y_range = [25.89, 28.37]` |
| **Rebuild Idempotency** | **PASS** | `child_count_after_rebuild = 2` (zero duplicates across repeated `build_all()`) |
| **`6dd87d1` Overpasses Preserved** | **PASS** | All 4 present: S. 9th NB, S. 9th SB, S. 10th, S. Sheppard (`min_freeway_clearance_m = 5.343 m`) |

## 6. Generated Verification Media

- `reports/downtown_expressway_cap/after/` — matched 1280×720 screenshots (`aerial_kanawha.png`, `west_portal_eb.png`, `east_portal_wb.png`, `surface_kanawha_9th.png`, `trench_9th_to_10th.png`, plus `inside_kanawha_eb.png`) and `after_verification.json`.
- `reports/downtown_expressway_cap/before_after_compare.png` — side-by-side contact sheet pairing all 5 matched before/after views.
- `reports/downtown_expressway_cap/downtown_expressway_drive_eb.mp4` — uninterrupted 7.16 s H.264 drive-through (88 frames @ 12 fps, 640×360) entering the Kanawha Plaza west portal, crossing the S. 9th St open slot, passing through the 9th–10th St tunnel, and exiting into the open east trench.
