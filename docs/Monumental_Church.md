# Monumental Church — 1224 East Broad Street, Richmond, VA

**Branch:** `feat/monumental-church` (branched off `checkpoint/the-pilot-20261230` at `53f8c54`)  
**GIS Building ID:** `224530979` (`data/vcu_health_campus_buildings.json`, schema `rva-vcu-health-campus/1`)  
**Primary Reference:** HABS VA-1241 (`HABS VA,44-RICH,24-`, NRIS `69000326`), Library of Congress item [`va1448`](https://www.loc.gov/item/va1448/) — *va1448data.pdf* (16 pages, compiled 1989 by Kevin Kandt / HABS).  
**Architect / Builder:** Robert Mills (1812–1814); Isaac Sturtevant of Boston. Owner: Historic Richmond Foundation (since 1983).  
**Scope:** Isolated, independently explorable exterior and interior module with a prepared GIS placement adapter (`MonumentalChurchStreamer`). Surrounding city, terrain, adjacent buildings, and `main` are untouched. No paid assets, no story additions, no citywide rebakes. Visual approval is left to the reviewer.

---

## 1. HABS VA-1241 Basis & Measured vs. Inferred Breakdown

The 16-page HABS VA-1241 historical report (`godot/station_trial/outputs/monumental_church/habs/va1448data.pdf`, gitignored locally) was downloaded and extracted before modeling (`tools/extract_va1448_text.py`).

### Important Octagon Reconciliation

The HABS VA-1241 narrative text states the octagonal sanctuary is *"about 35' on a side."* A regular octagon with 35' (`10.668 m`) sides would span **`25.755 m` (`84.50'`) flat-to-flat** and cover **`549.5 m²`** *before* adding the SW funerary portico, NW/SE entrance blocks, or NE sacristy tower — exceeding both the actual GIS polygon and the historic lot width.

A regular octagon with **`70'-0"` (`21.336 m`) flat-to-flat** (apothem `10.668 m`, side `8.838 m / 28.99'`, area `377.1 m²`) matches the GIS polygon's flat-to-flat spans (SW→NE `~21.5 m`, NW→SE `~21.2 m`) and fits cleanly inside the documented **`94'-1" × 135'-2"` (`28.68 m × 41.20 m`)** lot. The model therefore uses **`21.336 m` (`70'-0"`) flat-to-flat** as its geometric truth.

### Measured / Documented vs. Inferred

| Element | Basis | Classification | Notes |
| --- | --- | --- | --- |
| Footprint & site orientation | GIS ID `224530979` (`area = 735.6 m²`, `h = 14.0 m`, `y_avg = 39.05 m`, `num_pts = 21`) | **Measured (GIS)** | SW portico edge `9->10` is `11.738 m` at `39.71°` |
| Lot dimensions | HABS VA-1241 text: `94'-1" × 135'-2"` (`28.68 m × 41.20 m`) | **Documented (HABS)** | Consistent with portico-aligned GIS span (`32.37 m × 40.09 m` incl. steps/projections) |
| Octagonal sanctuary plan | Regular octagon, `21.336 m` (`70'-0"`) flat-to-flat, `8.838 m` side | **Reconciled (GIS + HABS)** | Replaces narrative `"about 35' on a side"` estimate; preserves true GIS footprint |
| Foundation thickness & masonry | HABS: `2'` (`0.61 m`) brick foundation; stuccoed brick scored/painted to simulate ashlar | **Documented (HABS)** | Modeled in *The Pilot*'s clean stylized material palette |
| SW funerary portico | HABS: gray-brown Aquia Creek sandstone, 4 corner piers, Doric columns *in antis* on 3 sides, lachrymatory frieze, pediment acroteria, carved marble monument + cinerary urn + iron fence, Adamesque ceiling medallion | **Documented (HABS) / Proportions Inferred** | Exact cornice/urn profiles inferred from HABS prose & Classical proportions |
| NW & SE entrance blocks | HABS: projecting 2-story blocks, flat-roof paired-Doric porches, 2 stone steps, lunette windows, foyers with cantilevered curved double staircases | **Documented (HABS) / Stair Rise Inferred** | Step count & curved stringer geometry tuned for reliable Wilson White traversal |
| NE sacristy tower | HABS: 3-story tower (4 levels incl. belfry), 7 sash windows, louvered 4th-level belfry, radiating fan-like lunette, broad apse skylight lunette | **Documented (HABS) / Height Inferred** | Tower height balanced against GIS `14.0 m` datum and cupola silhouette |
| Dome & cupola | HABS: De l'Orme shallow saucer dome clad in standing-seam copper; 10-facet cupola with 10 fixed windows, engaged Doric columns, conical copper roof | **Documented (HABS) / Curvature Inferred** | Standing-seam ribs simplified to stay within real-time triangle budget |
| Interior sanctuary & apse | HABS: white plaster over wainscoting, wood floor, 5 ornamental iron floor grills, 8 historic pew-box groups, 7-sided gallery on 8 Doric colonnettes with Greek Revival balustrade & 4 pew tiers, 2 monumental fluted green trompe-l'oeil marbleized Ionic columns framing pulpit-platform with twin curving stairs (restored 1976) | **Documented (HABS) / Ornament & Pew Spacing Inferred** | Pew aisles kept wide for smooth third-person walking and camera clearance |
| Windows | HABS: tripartite double-hung sash (1F `20/20` flanked by `8/8`, clear east & stained N/S/W, window seats; 2F `10/10` flanked by `4/4`, pedimental stone lintels with acroteria) | **Documented (HABS) / Stained Palette Inferred** | Exact glazing tint and mullion thickness stylized for GL Compatibility |
| Art-style lighting & palette | *The Pilot* `art_style.gd` (`A`/`B`/`C` profiles, `jackson_ward_sincere`) | **Inferred (Art Direction)** | Tuned for daytime clarity with zero shadowed `OmniLight3D`s |

---

## 2. GIS Placement Adapter & Untouched Neighbors

`godot/station_trial/interiors/monumental_church/monumental_church_streamer.gd` (`class_name MonumentalChurchStreamer`) provides the drop-in adapter replacing **only** GIS ID `224530979`.

### Local-to-World Transform (`BUILDER.world_transform()`, `det = 1.0000`)

Computed by `tools/compute_mc_transform.py` from SW portico edge `9->10` (`(-732.99, -828.11) → (-723.96, -820.61)`, length `11.738 m`):

- **Origin:** `Vector3(-728.475, 39.05, -824.360)`
- **`basis.x` (local `+X`, NW):** `Vector3(-0.7693, 0.0, -0.6389)`
- **`basis.y` (up):** `Vector3(0.0, 1.0, 0.0)`
- **`basis.z` (local `+Z`, NE inward toward apse):** `Vector3(0.6389, 0.0, -0.7693)`

### Streaming & Day-Night Behavior (Wickham House Pattern)

- **Load radius:** `65.0 m` (`LOAD_RADIUS_M`)
- **Unload radius:** `90.0 m` (`UNLOAD_RADIUS_M`, hysteresis prevents boundary thrashing)
- **Occupancy lock:** `AABB(Vector3(-17.8, -0.5, -1.2), Vector3(35.6, 22.0, 41.8))` — stays loaded while player is inside
- **Doorway proximity hint:** `5.0 m` (`DOOR_HINT_RADIUS_M`) emitting `doorway_proximity_changed` and calling `FreeDrive.show_interaction(...)` when mounted
- **Check cadence:** `0.20 s`
- **Day-night hook:** connects to `DayNightCycle.state_changed` if present, scaling non-shadowed `OmniLight3D` energy (`1.55×` portico, `1.38×` interior at full night)

### Preserved Adjacent Buildings (Within 65 m — Untouched)

| GIS ID | Name | Distance | Height | `y_avg` |
| --- | --- | --- | --- | --- |
| `224530980` | Egyptian Building | `44.2 m` | `20.3 m` | `38.55 m` |
| `224530981` | Beers-Newton House | `29.9 m` | `13.0 m` | `35.36 m` |
| `224530982` | Molecular Medicine Building | `42.7 m` | `32.7 m` | `40.84 m` |
| `224530983` | Hermes A. Kontos Medical Sciences Building | `55.5 m` | `44.1 m` | `40.47 m` |

---

## 3. Lightweight Batching & Performance Benchmarks

Following Wickham House (`feat/wickham-house-interior`), `monumental_church_builder.gd` merges static geometry into `ArrayMesh` batches grouped by material and shadow-casting flag (`SurfaceTool`).

Measured with `godot/station_trial/tools/bench_monumental_church.gd` on **Intel(R) Arc(TM) 140V GPU (16GB)**, Godot `4.7.2`, OpenGL API `3.3.0` (`gl_compatibility`), `1280×720`, VSync disabled:

| Metric | Unbatched | Batched | Delta |
| --- | --- | --- | --- |
| Build time | `111.5 ms` | `183.4 ms` | `+71.9 ms` (one-time load) |
| Draw meshes | `1,405` | `32` | **-97.7%** |
| Logical primitives | `1,405` | `1,405` | Identical |
| Triangles | `13,978` | `13,978` | Identical |
| Static memory | `51.5 MB` | `48.9 MB` | **-2.6 MB** |
| Avg draw calls (all views) | `1,498.8` | `43.2` | **-97.1% (34.7× fewer)** |
| Avg frame time (all views) | `4.91 ms` | `2.42 ms` | **2.03× faster** |
| Avg FPS (all views) | `203.5 FPS` | `412.8 FPS` | **2.03× higher** |

### Per-View Breakdown

| Camera View | Unbatched (ms / FPS / draws) | Batched (ms / FPS / draws) |
| --- | --- | --- |
| `Exterior_SW` | `6.51 ms` / `153.7 FPS` / `2019.0` | `1.86 ms` / `536.6 FPS` / `46.0` |
| `Portico_Urn` | `6.06 ms` / `165.1 FPS` / `1949.0` | `2.87 ms` / `348.2 FPS` / `44.0` |
| `Sanctuary_Apse` | `3.04 ms` / `328.8 FPS` / `784.0` | `2.47 ms` / `404.6 FPS` / `40.0` |
| `Gallery_View` | `2.94 ms` / `339.6 FPS` / `723.0` | `2.79 ms` / `358.2 FPS` / `40.0` |
| `Sacristy_NE` | `6.02 ms` / `166.2 FPS` / `2019.0` | `2.11 ms` / `473.1 FPS` / `46.0` |

**Lighting budget (GL Compatibility):** `1` orthogonal `DirectionalLight3D` sun with shadows enabled; `6` interior/portico `OmniLight3D`s with **`shadow_enabled = false`** (`0` shadowed omnis).

---

## 4. Verification Suite (`verify_monumental_church.gd`)

Run command:
```powershell
godot --path godot/station_trial res://tools/verify_monumental_church.gd --rendering-method gl_compatibility --resolution 1280x720 -- --capture
```

**Result:** **`PASS=33, FAIL=0`**

- **Build stats:** `batched = true`, `collision_shapes = 139`, `draw_meshes = 32`, `logical_primitives = 1405`, `triangles = 13978`, `omni_lights = 6`, `shadowed_omnis = 0`, `gis_id = 224530979`.
- **Floor raycasts:** SW sidewalk `y = 0.000 m`; portico step 1 `y = 0.150 m` (`<= 0.29 m` step-up); portico podium `y = 0.450 m`; sanctuary center `y = 0.450 m`; gallery SW `y = 4.650 m`; pulpit platform `y = 1.650 m`; NW/SE foyers `y = 0.450 m`.
- **Walk & camera clearances:** SW portico → sanctuary clear; NW/SE porches → sanctuary clear; sanctuary camera headroom clear to `5.2 m`; marble monument collision solid at `(0.0, 1.4, 4.555)`; side aisle around monument clear.
- **GIS transform:** `det = 1.0000`, origin `(-728.475, 39.05, -824.36)`.
- **Streamer lifecycle:** unloaded at `120 m`, loaded at `55 m`, collision ready, hysteresis holds at `78 m`, occupancy lock keeps loaded inside bounds, unloads beyond `90 m`.

### Wilson White Player Asset Note

`_spawn_wilson()` loads `res://on_foot.gd` with `res://assets/ren/ren.glb` when both are present and imported. In this isolated worktree, `assets/ren/` is gitignored and unimported (and `on_foot.gd` references `res://assets/mara/worker.glb` which is not committed here), so standalone verification cleanly falls back to the exact-scale capsule/figure fallback (`MAX_SPEED = 3.5`, `RUN_SPEED = 7.0`, `JUMP_VELOCITY = 6.4`, `CAPSULE_RADIUS = 0.30`, `CAPSULE_HEIGHT = 1.72`). When mounted inside the full *The Pilot* project with imported assets, real `on_foot.gd` + `ren.glb` activates automatically.

---

## 5. Walkthrough Route & Standalone Controls

Open `res://interiors/monumental_church/monumental_church.tscn` in Godot (`gl_compatibility`). Wilson spawns on the **East Broad Street sidewalk** (`(0.0, 0.05, -3.35)`) facing the SW funerary portico (`+Z`).

### Recommended Walkthrough Route

1. **East Broad St sidewalk → SW funerary portico** (steps up to `y = 0.45 m`, pause at the carved marble monument & cinerary urn).
2. **SW portico side aisle → octagonal sanctuary** (observe the 8 pew-box groups, 5 floor grills, stained N/S/W windows, clear east windows).
3. **NE apse & pulpit-platform** (step up to `y = 1.65 m` past the twin green marbleized Ionic columns).
4. **NW or SE entrance foyer & double curved staircases** (walk up onto the **7-sided gallery**, `y = 4.65 m`).
5. **Exterior orbit around NW entrance block & NE sacristy tower** (inspect the 10-facet cupola, saucer dome, and louvered belfry).

### Controls

- `WASD` — Walk
- `Shift` — Sprint
- `Space` — Jump (fallback walker)
- `Q` / `E` or Left/Right Mouse Drag — Orbit camera
- `R` — Reset Wilson & camera to East Broad Street spawn
- `V` — Cycle *The Pilot* art-style variant (`A` / `B` / `C`)
- `1`–`7` — Showcase camera presets:
  1. SW Exterior Hero
  2. Funerary Portico & Urn
  3. Sanctuary → Apse & Pulpit
  4. Up into Saucer Dome & Cupola
  5. Gallery Balcony Overlook
  6. NW Entrance Block
  7. NE Sacristy Tower & Dome

---

## 6. Local Renders & Comparison Page (Gitignored)

Generated locally under `godot/station_trial/outputs/monumental_church/` (excluded from git by `.gitignore`):

- `comparison.html` — Side-by-side HABS VA-1241 notes and `1280×720` render review sheet
- `renders/01_exterior_sw_hero.png`
- `renders/02_portico_monument_urn.png`
- `renders/03_sanctuary_apse_pulpit.png`
- `renders/04_dome_and_cupola_interior.png`
- `renders/05_gallery_balcony_overlook.png`
- `renders/06_nw_entrance_block.png`
- `renders/07_ne_sacristy_tower.png`
- `habs/va1448data.pdf`, `va1448data.txt`, `va1448data_clean.txt`

---

## 7. Follow-Up Audit: Octagon Resolution, Static Cache & GIS Hook

### HABS VA-1241 Measured Drawing Sheet Status
- All **21 public-domain measured drawing sheets** (`HABS VA,44-RICH,24-`, sheets 1–21 of 21, ~14,480 × 9,632 TIFFs) are confirmed listed on [Wikimedia Commons: Category:Monumental Church](https://commons.wikimedia.org/wiki/Category:Monumental_Church) as well as Library of Congress (`loc.gov/resource/hhh.va1448.sheet/`).
- Automated bulk/API download of the raw sheet images (`api.php` / `thumb.wikimedia.org`) was blocked by environment policy in this session, so pixel-level tracing of individual HABS drawing sheets `5, 6, 8–11, 13–14` **remains unverified** here.

### Definitive Resolution of the `~35' on a side` vs. `70'-0"` Discrepancy
- **Independent historical confirmation:** Historic Richmond Foundation ([historicrichmond.com/monumental-church](https://historicrichmond.com/monumental-church/)) explicitly states: *"Monumental's octagonal auditorium measures seventy feet in diameter."*
- **Exact geometric comparison** (visualized in `plan_gis_overlay.png` / `.svg`):

| Plan / Source | Flat-to-Flat | Side Length | Octagon Area | Total w/ Wings | Span w/ NW+SE Blocks |
| --- | --- | --- | --- | --- | --- |
| **GIS ID `224530979`** (21 pts) | `~21.3 m` | — | — | **`735.6 m²`** | `32.37 m` |
| **Historic Lot (HABS)** | — | — | — | — | `28.68 m` (`94'-1"`) |
| **Model (`70'-0"` flat-to-flat)** | **`21.340 m` (`70.01'`)** | `8.839 m` (`29.00'`) | `377.3 m²` | **`661.4 m²`** | `30.20 m` (`99.1'`) |
| **Rejected (`35'-0"` side)** | `25.755 m` (`84.50'`) | `10.668 m` (`35.00'`) | `549.5 m²` | **`833.7 m²`** | `34.61 m` (`113.6'`) |

- **Conclusion:** The 1989 HABS narrative phrase *"about 35' on a side"* conflates the **35'-0" radius** (`70' diameter / 2 = 35'`) with the side length. The `35'`-side octagon slices straight through the SW portico, NE sacristy tower, and both NW/SE entrance blocks and exceeds both the GIS polygon (`+98.1 m²`) and the historic lot width. **No geometry scaling change is warranted** on the octagon. Minor residual uncertainty noted in the GIS overlay: the aerial GIS polygon shows a slight `+Z` shift/skew on the NW/SE entrance wings relative to our symmetric Robert Mills layout.

### Static Resource Cache & GIS `224530979` Hook
- **`monumental_church_builder.gd`:** Added static material (`_shared_mats`) and batched mesh/collider (`_batch_cache`) caching matching the Wickham House integration pattern (`clear_static_cache()` exposed for clean benchmarking).
- **`tools/vcu_health_campus.gd`:** Hooked `survey_id == 224530979` directly to `MonumentalChurchStreamer_224530979`, preserving Egyptian Building (`224530980`) and all adjacent buildings untouched. **`Pilot-RC` was not modified.**

### Cold vs. Warm Attachment & Day/Night Verification (`verify_monumental_cold_warm.gd`)
- **Result:** **`COLD_WARM SUMMARY: pass=15 fail=0`** (Godot `4.7.2`, headless)
- **Cold attach (`mesh_cached=false`):** **`156.45 ms`** (`mats=0.19 ms`, `build=68.23 ms`, `flush=6.43 ms`, `29` batched draw meshes w/ `streetscape=false`, `138` collision shapes)
- **Warm re-entry attach (`mesh_cached=true`):** **`4.71 ms`** (`mats=0.00 ms`, `build=0.00 ms`, `flush=0.95 ms`) — **`33.3×` speedup**
- **Static memory (`MEMORY_STATIC`):** baseline `24.44 MB` → cold load `27.41 MB` → cold unload `26.93 MB` → warm load `27.41 MB` → warm unload `26.94 MB` (**`+2.50 MB` retained, zero leak**)
- **Day/night lighting hook:** Portico `0.850 → 1.317` (`1.55×`), Sanctuary `0.850 → 1.173` (`1.38×`), all `6` `OmniLight3D`s remain `shadow_enabled=false`.
- **Standalone regression (`verify_monumental_church.gd`):** **`VERIFY SUMMARY: pass=26 fail=0`** (`gl_compatibility`, `1280×720`, Intel Arc 140V).

### Remaining Unverified Items
1. **Pixel-level HABS sheet overlays:** Raw sheets `5, 6, 8–11, 13–14` from Wikimedia Commons / LOC require direct download outside this environment's URL policy to verify exact cornice, stair-run, dome-rib, and sacristy heights against our inferred values.
2. **Full cooked Richmond city run (`richmond_free_drive.tscn`):** The `3.77 GB` `assets/rva_gis` tree and imported `assets/ren/ren.glb` + `assets/mara/worker.glb` reside in read-only `Pilot-RC` and were not duplicated into this worktree. Live East Broad Street sidewalk step-height, production `on_foot.gd` traversal inside the full city, and live-city A/B frame-time benchmarks remain to be run once mounted into an isolated full-city copy with those cooked assets.

