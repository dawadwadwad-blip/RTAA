# Monumental Church Architectural Detail Refinement (`art/monumental-church-detail`)

- **Branch**: `art/monumental-church-detail`
- **Base Commit**: `68bfb92` (`Record landmark integration ac49517 (from d6511ca) in integration.json`)
- **Phase 1 Commit**: `539a611` (`Refine Monumental Church architectural detail from HABS VA-1241 and photos`)
- **Worktree**: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Monumental-Church-Detail`
- **Target Landmark**: Monumental Church, `1224 E Broad St`, Richmond, VA (`GIS ID 224530979`, Robert Mills, 1812–1814)
- **Modified Source File**: `godot/station_trial/interiors/monumental_church/monumental_church_builder.gd`
- **Playable Baseline**: Untouched (`Pilot-RC`, `Day-One-Alpha`, `main`, and `68bfb92` worktrees unmodified; no city rebake)

---

## Reference Disclosure, Access Record & Unchecked Features

1. **Sources Actually Inspected**:
   - **HABS VA-1241 written report** (`va1448data_clean.txt`, 16 data pages, 1989; local copy in `godot/station_trial/outputs/monumental_church/habs/`)
   - **Robert Mills's July 17, 1812 dome drawing** (`Delorme-dome.jpg` from Historic Richmond, `https://historicrichmond.com/wp-content/uploads/2024/12/Delorme-dome.jpg`, `1361×1096`), visually confirming the shallow De l'Orme saucer dome profile, springline curb, and low-profile lantern proportions
   - Verified historic & current photographs (LOC ca. 1861 / 1903, 1987 HABS aerial, 2024–2026 Historic Richmond & DHR Virginia restoration photography)
   - Measured **GIS Footprint ID `224530979`** (`735.6 m²`, `21.336 m` / `70'-0"` flat-to-flat)
2. **HABS Sheet Images Unavailable (Access Record)**:
   - `google:browse` on `https://www.loc.gov/pictures/item/va1448/` and `https://www.loc.gov/item/va1448/` returned `POLICY_DECISION_DENY`.
   - Wikimedia Commons API (`commons.wikimedia.org/w/api.php`) returned `POLICY_DECISION_DENY` in the prior session.
   - Alternate TIFF/JPEG downloads of the 21 HABS measured drawing sheets (`HABS VA,44-RICH,24-`, Call No. `HABS VA-1241`) could therefore **not** be inspected directly.
3. **Exact Features That Could Not Be Checked at Inch/Pixel Precision (Not Guessed)**:
   - Exact portico column entasis curve and intercolumniation in inches (`sheets 5, 6`)
   - Exact cornice, architrave, and molding cross-section profiles (`sheets 8–10`)
   - Exact built cupola height-to-diameter ratio in feet/inches (`sheets 8–10`)
   - Exact gallery balustrade panel and baluster spacing in inches (`sheets 11, 17`)
   - Exact pew dimensions and the exact curve of the pulpit stairs (`sheets 13, 14, 21`)
4. **Documented Interior Color Discrepancy (1989 HABS vs. 2025/2026 Restoration — Retained)**:
   - **HABS VA-1241 (1989)** records `"white plaster walls"` and `"green, trompe-l'oeil marbleized"` fluted Ionic columns flanking the pulpit.
   - **Current 2025/2026 Historic Richmond & DHR photos** show **soft blush-rose** upper plaster walls above cream wainscoting and **deep cobalt/slate-blue** fluted Ionic columns, pilasters, and apse entablature frieze with white capitals and cap rails.
   - The **2025/2026 restored palette** (`plaster_blush` `#d9beb6`, `apse_cobalt` `#2b4363`) is retained as requested.

---

## Phase 2 Corrections Applied (`539a611` → HEAD)

All four edits are strictly supported by verbatim quotes from the 1989 HABS VA-1241 report (`va1448data_clean.txt`):

| # | Feature | Verbatim HABS VA-1241 Source | Change in `monumental_church_builder.gd` |
| --- | --- | --- | --- |
| 1 | **SW Funerary Portico Roof** | Page 8, §8.a: *"The funerary porch has a pedimental stone parapet, behind which is a gable roof covered with **slate shingles**."* | Added `slate_roof` material (`#3e4247`, roughness `0.86`, metallic `0.06`). Switched SW portico gable roof quads from `copper_roof` to `slate_roof`, changed ridge flashing to `copper_dark`, and removed the standing-seam copper ribs on the portico slopes. Standing-seam copper remains on the dome, cupola, and sacristy/rotunda roof deck. |
| 2 | **Cupola Engaged Doric Columns** | Page 8–9, §8.c: *"separated by engaged Doric columns (like others on the church, fluted [at base and capital])."* | Added partial-fluting collar bands (`aquia_stone`) at the base (`y = 0.31`) and capital necking (`y = c_h - 0.28`) on all 10 engaged cupola columns to match the church's other Doric columns. |
| 3 | **Gallery Balustrade Ornament** | Sheets 11 & 17: *"On the balustrade, severe, decorative Greek Revival details of **incised circles, a short triglyph, and carved relief palmettes within the acroteria** repeat those found on the first-floor do[ors]."* | Added circular medallions (`_cyl`, `segs = 10`, rotated to face `-n`) centered between adjacent newel posts on the lower fascia and upright palmette acroterion cap blocks atop the newel posts. Preserved the full-height invisible `_col_box` safety collider. |
| 4 | **Apse Skylight Lunette Mullions** | Page 8, sheet 14: *"It consists of thirty-five overlapping panes of glass secured in place by **fifteen vertical metal mullions** (HABS drawings, sheet 14)."* | Replaced the 7 vertical trim mullions with **15** evenly spaced thin vertical metal mullions (`iron_black`, `0.035 m` wide) across the `2.25 m`-radius apse skylight lunette. |

---

## Reference-to-Model Comparison (Cumulative)

| Architectural Element | Reference Source (HABS VA-1241 / Photos) | Implemented in `monumental_church_builder.gd` |
| --- | --- | --- |
| **Octagonal Footprint** | `21.336 m` (`70'-0"`) flat-to-flat; GIS ID `224530979` | Preserved verbatim (`ROT_APOTHEM = 10.67`, `SIDE_OUT = 8.839`) |
| **Watertable, Stringcourses & Cornice** | Stone watertable; 1F/2F stringcourses; stepped eave entablature | Molded stone watertable + dark cap rail (`y = 0.91`); 2-tier stringcourse (`y = 5.25`); architrave + frieze + projecting cornice cap at `EAVE_Y = 11.00`; corner pilaster plinths & capitals |
| **SW Funerary Portico Columns & Roof** | Latrobe/Soane Greek Doric *in antis* fluted at base and capital necking only; **slate-shingle** gable roof | Entasis-tapered Doric shafts (`partial_flute = true`) with fluted collar bands at base and necking only; **slate-shingle gable roof** (`slate_roof`) w/ dark ridge flashing (no copper ribs) |
| **Portico Frieze, Pediment & Ceiling** | Lachrymatory reliefs on frieze; pediment acroteria; Adamesque ceiling medallion | Shaped tapered teardrop lachrymatory reliefs on SW front (6) and NW/SE flanks (8); raking stone gable cornice moldings; sculpted apex + corner acroteria; 3-ring Adamesque plaster medallion |
| **Funerary Monument & Urn** | Battered trapezoidal marble sarcophagus, flared cornice, corner acroteria ears, gadrooned urn, wreath/handles, flame finial, spearhead picket fence | Explicit battered quad sarcophagus, carved frieze band, flared molded cap, 4 upturned corner acroteria, stepped pedestal, gadrooned bowl + fluted collar, paired side handles, domed lid + flame finial, spearhead tips on iron fence (`fhw = 1.42`, solid inner collision box preserved) |
| **Windows (Diagonal Faces `1, 3, 5, 7`)** | 1F tripartite `20/20` + `8/8`; 2F `10/10` + `4/4`; incised strips w/ corner blocks; pedimental stone lintels w/ acroteria; East `i=1` clear glass, shorter 2F, no 2F pediment; wood window seats | Full muntin grid bars on 1F & 2F; vertical architrave strips + corner blocks; projecting sills; pitched triangular pediments w/ 3 acroteria (omitted on `i=1` East 2F per HABS); paneled interior window-seat backrests |
| **Main & Side Doors** | SW double doors (3-panel ext / golden-oak 6-panel int in 2026 DHR photo) + 4-panel transom; NW/SE entrance porches + lunette window | SW eared Greek Revival surround, swung-open dual-face leaves (`door_wood` + `oak_door`), 4-panel transom w/ 3 vertical mullions; NW/SE gallery paneled double doors; NW/SE outer lunettes w/ radial muntins; sloped stair handrails |
| **Sacristy Tower & Apse** | 3-story + 4th-level louvered belfry; 7-ray fan lunette; apse skylight lunette w/ **15 vertical metal mullions** | Framed 6 NE sash windows; belfry louvers w/ horizontal slats & circular rims; 7-ray fan lunette in gable; apse skylight w/ **15** vertical `iron_black` mullions |
| **Dome & 10-Facet Cupola** | De l'Orme shallow saucer dome (1812 Mills drawing); 10-facet cupola, **partial-fluted engaged Doric columns**, 16-light (4×4) windows, palmette cresting, conical copper roof & gilded finial | Radial standing-seam copper ribs (`copper_seam`) on shallow dome + base flashing collar; interior cornice + oculus ring; cupola columns w/ **base & necking partial-fluting collar bands**, 4×4 window muntins, scalloped/palmette cresting, conical copper roof ribs, gilded ball-and-spire finial |
| **Interior Sanctuary, Gallery & Pulpit** | 7-sided gallery on 8 Doric colonnettes; open Greek Revival balustrade w/ **triglyphs, incised circles, newels & palmette acroteria**; cobalt-blue Ionic columns (2025/2026 photos); elevated pulpit w/ white cap rails; 8 box-pew groups; 5 iron floor grills | Open balustrade (lower fascia w/ triglyphs + **incised circle medallions** + square newel posts w/ **acroterion caps** + 20 vertical balusters + top handrail) with invisible full-height `_col_box`; cobalt-blue Ionic shafts & pilasters w/ Attic bases & scrolled volutes; paneled pulpit base, white cap rails & sloped stair handrails; pew cap rails; framed iron grill lattice crossbars |

---

## Performance & Verification Results

### Standalone Verification (`verify_monumental_church.gd -- --capture`)
- **Result**: **`VERIFY SUMMARY: pass=33 fail=0`** (`gl_compatibility`, `1280×720`, Intel Arc 140V)
- **Preserved Geometry / Collision**:
  - `floor_sw_sidewalk`: `y = -0.000`
  - `portico_step_1_rise_ok`: `y = 0.150`
  - `floor_portico_podium`: `y = 0.450`
  - `floor_sanctuary_center`: `y = 0.450`
  - `floor_gallery_sw`: `y = 4.650`
  - `floor_pulpit_platform`: `y = 1.650`
  - `portico_monument_collision_solid`: exact match `(0.0, 1.4, 4.555)`
  - `portico_walkway_around_monument_clear`: clear
  - `door_sw / nw / se`: all clear
  - `zero_shadowed_omnis`: `omnis = 6, shadowed = 0`

### Benchmark Progression (`bench_monumental_church.gd`, Batched)

| Metric | Baseline (`68bfb92`) | Phase 1 (`539a611`) | Phase 2 (HEAD) | Delta vs. Baseline |
| --- | ---: | ---: | ---: | ---: |
| **Draw Meshes (Batched)** | `32` | `38` | `39` | `+7` |
| **Logical Primitives** | `1,407` | `2,444` | `2,521` | `+1,114` |
| **Triangles** | `14,002` | `31,748` | `35,216` | `+21,214` (`2.51×`) |
| **Avg Draw Calls (all views)** | `43.2` | `50.4` | `51.6` | `+8.4` |
| **Avg Frame Time (all views)** | `1.50 ms` | `1.73 ms` | `2.04 ms` | `+0.54 ms` |
| **Avg FPS (all views)** | `665.9` | `579.6` | `489.3` | `-176.6` |
| **Static Memory** | `49.5 MB` | `61.9 MB` | `64.5 MB` | `+15.0 MB` |
| **Cold Build Time** | `128.1 ms` | `345.9 ms` | `350.5 ms` | `+222.4 ms` |
| **Collision Shapes** | `141` | `142` | `142` | `+1` |
| **Shadowed `OmniLight3D`s** | `0` | `0` | `0` | `0` |

Per-view batched Phase 2 (`1280×720`, Intel Arc 140V):
- `Exterior_SW`: `2.06 ms` / `55.0 dc` / `486.6 fps`
- `Portico_Urn`: `2.10 ms` / `54.0 dc` / `476.3 fps`
- `Sanctuary_Apse`: `1.90 ms` / `47.0 dc` / `527.6 fps`
- `Gallery_View`: `2.31 ms` / `47.0 dc` / `432.0 fps`
- `Sacristy_NE`: `1.85 ms` / `55.0 dc` / `539.3 fps`

### Live Cooked-City 59-Check Landmark Regression (`verify_combined_river_landmarks.gd`)
- **Result**: **`59 passed, 0 failed`** (`city_load_ms = 14,554.8`)
- **Auto-streaming & Neighbors**: `MonumentalChurchStreamer_224530979` mounted once; `EgyptianBuilding (224530980)` intact under `VCUHealthCampus`; `WickhamHouseStreamer_224601769` intact.
- **Interior Culling**: `interior_visibility_enabled = false`, `VisibilityController` inactive (`enabled = false, hidden_roots = 0`).
- **Cold / Warm Attach**: Cold `360.07 ms` vs. Warm **`4.98 ms`** (**`72.3×`** cache speedup).
- **Live Walkthrough & Collision**:
  - Broad St sidewalk hit: `local y = -0.268` (`TerrainCollision`)
  - Walk up steps -> portico podium: `grounded = 1.00`, `y = 39.50`
  - Walk into sanctuary: `grounded = 1.00`, `y = 39.50`
  - Walk back out to Broad St: `grounded = 0.89`, `y = 38.84`
  - Fall-through / recovery events: **`0`**
  - Night mode: **`0` shadowed omnis** (`6` total)
  - Pause/resume & 3× unload/reload cycles: **PASS**

---

## Generated Review Media (Untracked `outputs/`)

- **Before PNGs (`68bfb92`)**: `godot/station_trial/outputs/monumental_church_detail/before/01..07_*.png`
- **After PNGs (Phase 2 HEAD)**: `godot/station_trial/outputs/monumental_church_detail/after/01..07_*.png`
- **Side-by-Side Comparison PNGs (Refreshed)**: `godot/station_trial/outputs/monumental_church_detail/comparison/cmp_01..07_*.png`
- **Hero 4×1 Comparison Sheet (Refreshed)**: `godot/station_trial/outputs/monumental_church_detail/comparison/before_after_hero_sheet.png`
- **Walkthrough MP4 (Phase 1, 22 s, H.264 1280×720)**: `godot/station_trial/outputs/monumental_church_detail/monumental_church_walkthrough.mp4`
- **Live Validation Report**: `godot/station_trial/outputs/landmarks_validation_071304a/validation_report.json`
