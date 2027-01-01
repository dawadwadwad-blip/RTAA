# Monumental Church Architectural Detail Refinement (`art/monumental-church-detail`)

- **Branch**: `art/monumental-church-detail`
- **Base Commit**: `68bfb92` (`Record landmark integration ac49517 (from d6511ca) in integration.json`)
- **Worktree**: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Monumental-Church-Detail`
- **Target Landmark**: Monumental Church, `1224 E Broad St`, Richmond, VA (`GIS ID 224530979`, Robert Mills, 1812–1814)
- **Modified Source File**: `godot/station_trial/interiors/monumental_church/monumental_church_builder.gd`
- **Playable Baseline**: Untouched (`Pilot-RC`, `Day-One-Alpha`, `main`, and `68bfb92` worktrees unmodified; no city rebake)

---

## Reference Disclosure & Limitations

1. **Raw HABS VA-1241 Drawing Sheet TIFFs Unavailable**: Automated download of the 21 high-resolution HABS measured drawing sheet TIFFs (`sheets 5, 6, 8–11, 13–14`) from Wikimedia Commons API was blocked by environment policy (`POLICY_DECISION_DENY`). Modeling therefore relies exclusively on:
   - The complete 16-page **HABS VA-1241 written report** (`va1448data_clean.txt`, 1989)
   - Verified historic & current photographs (LOC ca. 1861 / 1903, 1987 HABS aerial, 2024–2026 Historic Richmond & DHR Virginia restoration photography)
   - Measured **GIS Footprint ID `224530979`** (`735.6 m²`, `21.336 m` / `70'-0"` flat-to-flat)
   - No undocumented pixel-level dimensions were invented.
2. **Documented Interior Color Discrepancy (1989 HABS vs. 2025/2026 Restoration)**:
   - **HABS VA-1241 (1989)** records `"white plaster walls"` and `"green, trompe-l'oeil marbleized"` fluted Ionic columns flanking the pulpit.
   - **Current 2025/2026 Historic Richmond & DHR photos** show **soft blush-rose / dusty warm pink-terracotta** upper plaster walls above cream wainscoting, **deep cobalt/slate-blue** fluted Ionic columns, pilasters, and apse entablature frieze with white Ionic capitals and white cap rails, and **off-white/cream paneled box pews with dark walnut/mahogany cap rails**.
   - This refinement adopts the **2025/2026 restored palette** (`plaster_blush` `#d9beb6`, `apse_cobalt` `#2b4363`) so the interior matches contemporary reference photography, while retaining the documented 1989 HABS variance explicitly here and in code comments.

---

## Reference-to-Model Comparison

| Architectural Element | Reference Source (HABS VA-1241 / Photos) | Implemented in `monumental_church_builder.gd` |
| --- | --- | --- |
| **Octagonal Footprint** | `21.336 m` (`70'-0"`) flat-to-flat; GIS ID `224530979` | Preserved verbatim (`ROT_APOTHEM = 10.67`, `SIDE_OUT = 8.839`) |
| **Watertable, Stringcourses & Cornice** | Stone watertable; 1F/2F stringcourses; stepped eave entablature | Molded stone watertable + dark cap rail (`y = 0.91`); 2-tier stringcourse (`y = 5.25`); architrave + frieze + projecting cornice cap at `EAVE_Y = 11.00`; corner pilaster plinths & capitals |
| **SW Funerary Portico Columns** | Latrobe/Soane Greek Doric *in antis* fluted at base and capital necking only | Entasis-tapered Doric shafts (`partial_flute = true`) with fluted collar bands at base and necking only, smooth center drum, echinus & square abacus; paneled corner piers w/ molded bases & caps |
| **Portico Frieze, Pediment & Ceiling** | Lachrymatory (Roman tear-phial) reliefs on frieze; pediment acroteria; Adamesque ceiling medallion | Shaped tapered teardrop lachrymatory reliefs on SW front (6) and NW/SE flanks (8); raking stone gable cornice moldings; sculpted apex + corner acroteria; standing-seam copper roof ribs; 3-ring Adamesque plaster medallion |
| **Funerary Monument & Urn** | Battered trapezoidal marble sarcophagus, flared cornice, corner acroteria ears, gadrooned urn, wreath/handles, flame finial, spearhead picket fence | Replaced rectangular box with explicit battered quad sarcophagus, carved frieze band, flared molded cap, 4 upturned corner acroteria, stepped pedestal, gadrooned bowl + fluted collar, paired side handles, domed lid + flame finial, spearhead tips on iron fence (`fhw = 1.42`, solid inner collision box preserved) |
| **Windows (Diagonal Faces `1, 3, 5, 7`)** | 1F tripartite `20/20` + `8/8`; 2F `10/10` + `4/4`; incised strips w/ corner blocks; pedimental stone lintels w/ acroteria; East `i=1` clear glass, shorter 2F, no 2F pediment; wood window seats | Full muntin grid bars on 1F & 2F; vertical architrave strips + corner blocks; projecting sills; pitched triangular pediments w/ 3 acroteria (omitted on `i=1` East 2F per HABS); paneled interior window-seat backrests |
| **Main & Side Doors** | SW double doors (3-panel ext / golden-oak 6-panel int in 2026 DHR photo) + 4-panel transom; NW/SE entrance porches + lunette window | SW eared Greek Revival surround, swung-open dual-face leaves (dark exterior `door_wood` + golden-oak interior `oak_door`), 4-panel transom w/ 3 vertical mullions; NW/SE gallery paneled double doors; NW/SE outer lunettes w/ radial muntins; sloped stair handrails |
| **Sacristy Tower & Apse** | 3-story + 4th-level louvered belfry (rect + flanking circular); 7-ray fan lunette; apse skylight lunette | Framed 6 NE sash windows; belfry louvers w/ horizontal slats & circular rims; 7-ray fan lunette in gable; interior apse skylight w/ vertical mullions |
| **Dome & 10-Facet Cupola** | De l'Orme standing-seam copper saucer dome; 10-facet cupola, 16-light (4×4) windows, palmette cresting, conical copper roof & gilded finial | Radial standing-seam copper ribs (`copper_seam`) on dome + molded base flashing collar; interior cornice + oculus ring; cupola column bases/caps, 4×4 window muntins, scalloped/palmette cresting around rim, conical copper roof ribs, gilded ball-and-spire finial |
| **Interior Sanctuary, Gallery & Pulpit** | 7-sided gallery on 8 Doric colonnettes; open Greek Revival balustrade w/ triglyphs & newels; cobalt-blue Ionic columns & entablature (2025/2026 photos); elevated pulpit w/ white cap rails; 8 box-pew groups; 5 iron floor grills | Open balustrade (lower fascia w/ triglyphs + square newel posts + 20 vertical balusters + top handrail) with invisible full-height `_col_box` safety barrier; cobalt-blue Ionic shafts & pilasters w/ Attic bases & scrolled volutes; paneled pulpit base, white cap rails & sloped stair handrails; pew cap rails; framed iron grill lattice crossbars |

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

### Before vs. After Benchmark (`bench_monumental_church.gd`, Batched)

| Metric | Before (`68bfb92`) | After (`art/monumental-church-detail`) | Delta |
| --- | ---: | ---: | ---: |
| **Draw Meshes (Batched)** | `32` | `38` | `+6` |
| **Logical Primitives** | `1,407` | `2,444` | `+1,037` |
| **Triangles** | `14,002` | `31,748` | `+17,746` (`2.27×`) |
| **Avg Draw Calls (all views)** | `43.2` | `50.4` | `+7.2` |
| **Avg Frame Time (all views)** | `1.50 ms` | `1.73 ms` | `+0.23 ms` |
| **Avg FPS (all views)** | `665.9` | `579.6` | `-86.3` |
| **Static Memory** | `49.5 MB` | `61.9 MB` | `+12.4 MB` |
| **Cold Build Time** | `128.1 ms` | `345.9 ms` | `+217.8 ms` |
| **Collision Shapes** | `141` | `142` | `+1` |
| **Shadowed `OmniLight3D`s** | `0` | `0` | `0` |

Per-view batched AFTER (`1280×720`, Intel Arc 140V):
- `Exterior_SW`: `2.15 ms` / `53.0 dc` / `465.1 fps`
- `Portico_Urn`: `1.81 ms` / `52.0 dc` / `552.4 fps`
- `Sanctuary_Apse`: `1.65 ms` / `47.0 dc` / `604.9 fps`
- `Gallery_View`: `1.58 ms` / `47.0 dc` / `631.4 fps`
- `Sacristy_NE`: `1.43 ms` / `53.0 dc` / `699.7 fps`

### Live Cooked-City 59-Check Landmark Regression (`verify_combined_river_landmarks.gd`)
- **Result**: **`59 passed, 0 failed`** (`city_load_ms = 14,517.5`)
- **Auto-streaming & Neighbors**: `MonumentalChurchStreamer_224530979` mounted once; `EgyptianBuilding (224530980)` intact under `VCUHealthCampus`; `WickhamHouseStreamer_224601769` intact.
- **Interior Culling**: `interior_visibility_enabled = false`, `VisibilityController` inactive (`enabled = false, hidden_roots = 0`).
- **Cold / Warm Attach**: Cold `267.63 ms` vs. Warm **`4.76 ms`** (**`56.2×`** cache speedup).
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

- **Before PNGs**: `godot/station_trial/outputs/monumental_church_detail/before/01..07_*.png`
- **After PNGs**: `godot/station_trial/outputs/monumental_church_detail/after/01..07_*.png`
- **Side-by-Side Comparison PNGs**: `godot/station_trial/outputs/monumental_church_detail/comparison/cmp_01..07_*.png`
- **Hero 4×1 Comparison Sheet**: `godot/station_trial/outputs/monumental_church_detail/comparison/before_after_hero_sheet.png`
- **Walkthrough MP4 (22 s, H.264 1280×720)**: `godot/station_trial/outputs/monumental_church_detail/monumental_church_walkthrough.mp4`
- **Live Validation Report**: `godot/station_trial/outputs/landmarks_validation_071304a/validation_report.json`
