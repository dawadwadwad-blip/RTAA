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
  - Inner retaining & center dividing walls: `StaticBody3D` on `GUARDRAIL_MASK = 32` (NOT tagged `breakable_guardrail`, so concrete walls provide solid containment outside the asphalt lane width).
  - No colliders hang below the ceiling soffit (`min_clearance_m = 5.15 m` design floor; `>= 5.87 m` measured dynamically during Gladys physics drives).

## 4. Provisional Structural Details & Uncertainties

Where public GIS/aerial/roadway references do not publish exact as-built dimensions, plausible low-poly approximations were used rather than claiming verified survey measurements:

- **Wall & Slab Thicknesses:** Outer retaining walls (`0.85 m`), center dividing wall (`1.70 m`), roof slab (`0.72 m`), and transverse ceiling ribs (`0.34 m × 0.55 m` at `10 m` spacing).
- **Portal Treatments:** Drip lintel projection (`0.45 m`), reveal liner length (`3.0 m`), yellow clearance stripe, and green overhead sign panels (no text baked into panel geometry).
- **Kanawha Plaza Surface Details:** Central reflecting pool basin footprint (`8.0 m × 16.4 m` interior water sheet), walkway widths, planter curb placement, and individual tree locations/heights are stylized low-poly representations of the park footprint between E. Canal, E. Byrd, S. 7th, and S. 9th Streets.

## 5. Static Structural Verification (`verify_downtown_expressway_cap.gd`)

All structural checks passed (`overall_pass: true`) against `richmond_free_drive.tscn` on Intel Arc 140V (`GL Compatibility`):

| Check | Result | Key Metrics |
| --- | --- | --- |
| **Eastbound Sampled Raycast (VA-195 EB)** | **PASS** | `47/47` floor hits (`1.0`), `24` cap overhead hits, `min_overhead_clear_m = 5.90 m`, `center_wall_blocks = 0` |
| **Westbound Sampled Raycast (VA-195 WB)** | **PASS** | `48/48` floor hits (`1.0`), `24` cap overhead hits, `min_overhead_clear_m = 5.91 m`, `center_wall_blocks = 0` |
| **Kanawha Plaza Surface** | **PASS** | `9/9` solid `TERRAIN_MASK` hits (`1.0`), `y_range = [27.84, 28.14]` |
| **9th–10th St Cap Surface** | **PASS** | `15/15` solid `TERRAIN_MASK` hits (`1.0`), `y_range = [25.89, 28.37]` |
| **Rebuild Idempotency** | **PASS** | `child_count_after_rebuild = 2` (zero duplicates across repeated `build_all()`) |
| **`6dd87d1` Overpasses Preserved** | **PASS** | All 4 present: S. 9th NB, S. 9th SB, S. 10th, S. Sheppard (`min_freeway_clearance_m = 5.343 m`) |

## 6. Final Acceptance Testing (`accept_downtown_expressway_cap.gd`)

No reproducible gameplay, collision, clearance, or lighting defects were found; no code modifications were required beyond `7f78e99`.

### 6.1 Diagnosis of the Reported `0.54–0.55 m` Elevation Changes

Direct inspection of `metro_drive.json` confirms the `0.54–0.55 m` deltas are **normal longitudinal grade between ~9.70–9.78 m sampled points (`5.5%–5.65%`)**, not vertical steps or mesh discontinuities:
- `VA-195 EB`: `n = 47`, `max |dy| = 0.551 m` over `ds = 9.75 m` (`5.65%` grade).
- `VA-195 WB`: `n = 48`, `max |dy| = 0.541 m` over `ds = 9.77 m` (`5.54%` grade).
- Pre-existing sharp grade reversals (V-sags from `-5.5%` to `+5.5%`) exist in `metro_drive.json` near the west approach (`-1648, 20.15, -649.8` EB / `-1637.4, 20.26, -657.5` WB), inside the 9th–10th St bore (`-1506.7, 20.67, -536.6` EB), and near the east portal (`-1415.4, 19.12, -464.3` EB / `-1406.3, 19.52, -475.3` WB). These were left untouched per task constraints (no unrelated road-grade edits).

### 6.2 Production Gladys Physics Drives & Wall Containment

| Test | Result | Key Metrics |
| --- | --- | --- |
| **Eastbound Drive (`VA-195 EB`)** | **PASS** | `reached_end = true`, `731` ticks, `avg_speed = 59.3 mph`, `peak = 60.0 mph`, `on_floor_ratio = 0.993` (`5` brief airborne ticks), `bump_events_over_0_22m = []`, `max_dy_per_tick = 0.122 m`, `wall_slide_hits = 0`, `min_overhead_clear = 5.87 m`, `avg_frame_ms = 20.6 ms` |
| **Westbound Drive (`VA-195 WB`)** | **PASS** | `reached_end = true`, `745` ticks, `avg_speed = 59.1 mph`, `peak = 60.0 mph`, `on_floor_ratio = 1.000` (`0` airborne ticks), `bump_events_over_0_22m = []`, `max_dy_per_tick = 0.114 m`, `max_abs_vy = 0.0 m/s`, `wall_slide_hits = 0`, `min_overhead_clear = 5.87 m`, `avg_frame_ms = 19.1 ms` |
| **Wall Containment Test** | **PASS** | Lateral drive toward center dividing wall recorded `wall_hits = 1`, `max_lateral_displacement = 2.59 m`, `contained_in_bore = true` |
| **`6dd87d1` Overpasses & S. 9th Slot** | **PASS** | All 4 `OverpassStructurePilot` structures preserved intact |

### 6.3 Integrated `DayNightCycle` Lighting & Arc 140V Budget

| Phase | Preset | West Portal EB Luma | Inside Kanawha EB Luma | East Portal WB Luma | Draw Calls | Objects | Pool Lamps |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Day** | `afternoon` (`13.5 h`) | `0.606` | `0.349` | `0.622` | `654` | `1031` | `0` |
| **Night** | `night` (`22.5 h`) | `0.165` | `0.115` | `0.175` | `721` | `1098` | `1` |

Daytime portal transitions remain readable with believable sheltered contrast (`0.606` / `0.622` outside vs. `0.349` inside), and nighttime interior lighting stays legible (`0.115`) via the 14 shadowless `OmniLight3D` nodes and emissive strips at only `+67` draw calls over day.

## 7. Generated Verification Media (Local Only / `.gitignore`d Binaries)

- `reports/downtown_expressway_cap/gladys_drive_eb.mp4` — uninterrupted eastbound Gladys production-physics drive (`182` frames @ 15 fps, ~12.1 s, 640×360).
- `reports/downtown_expressway_cap/gladys_drive_wb.mp4` — uninterrupted westbound Gladys production-physics drive (`186` frames @ 15 fps, ~12.4 s, 640×360).
- `reports/downtown_expressway_cap/day_night_lighting_compare.png` — side-by-side day (`13.5 h`) vs. night (`22.5 h`) portal and interior lighting comparison sheet.
- `reports/downtown_expressway_cap/before_after_compare.png` — side-by-side contact sheet pairing all 5 matched before/after structural views.
- `reports/downtown_expressway_cap/accept/acceptance_results.json` — full JSON telemetry from `accept_downtown_expressway_cap.gd`.
