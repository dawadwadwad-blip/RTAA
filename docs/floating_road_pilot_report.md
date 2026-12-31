# Floating-Road Pilot Report (`a534460` / `free_drive_f79f3ddfd1a21456`)

- **Branch / Worktree:** `fix/floating-road-pilot` (`C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Floating-road-pilot`)
- **Base Checkpoint:** `a5344601a54a18e3a57ef143a0979fa43d8600b1`
- **Cooked Generation:** `free_drive_f79f3ddfd1a21456` (read-only; no shared cooked assets or integration branch modified)

## 1. Root Cause of All 30 Flagged Points

All 30 `gap_m > 1.25 m` probes (`1.282–4.698 m`) in `logs/road-live/points.json` collapse to **three real-world grade-separated freeway crossings** whose OpenStreetMap ways omit `bridge=yes`:

| Crossing | OSM Edge(s) | Probes | Gap Range (m) | Lower Corridor in Cooked Scene | Real-World Evidence |
| --- | --- | ---: | ---: | --- | --- |
| South 9th Street (US-60) | `osm/way/374729954/1`, `osm/way/38231001/1` | 18 | 1.355–4.698 | `I95ShockoeViaduct` (Downtown Expressway VA-195) at `Y = 20.72–22.43 m` | Cut-and-cover overpass trench over SR 195; OSM tags expressway `tunnel=yes, layer=-1` |
| South 10th Street | `osm/way/6038562/4` | 11 | 1.367–3.836 | `I95ShockoeViaduct` (Downtown Expressway VA-195) at `Y = 19.21–21.73 m` | Cut-and-cover overpass trench over SR 195; OSM tags expressway `tunnel=yes, layer=-1` |
| South Sheppard Street | `osm/way/266493115/2` | 1 | 1.282 | `I95ShockoeViaduct` (I-195 Beltline) at `Y = 60.27–61.76 m` (`I95DeckCollision` at `60.302 m` 10.8 m north) | Immediate south approach (3.7 m) to `osm/way/38173942` (`bridge=yes, layer=1`) |

### Confirmed Structural / Visual Defect
A 3D mesh audit (`tools/audit_crossing_structure.gd`) of the cooked `EastMainRoad` chunks (`neighborhood_-13_4`, `neighborhood_-12_4`, `neighborhood_-12_3`, `neighborhood_-41_17`) confirmed that these crossings are single-sided top ribbons with curb edges only (`0` underside faces on `neighborhood_-12_4`, `-12_3`, and `-41_17`; `2` on `-13_4` out of 3,753–4,920 faces). From below or alongside the trench, the deck has no box-girder soffit, side fascia, parapet railings, or abutment walls down to the trench slopes.

## 2. Pilot Fixes Applied (Isolated Branch)

1. **`godot/station_trial/tools/overpass_structure_pilot.gd`** — Builds grounded concrete overpass structure aligned directly to live `EastMainRoad` (`ROAD_MASK=2`) and `TerrainCollision` (`TERRAIN_MASK=1`) raycasts:
   - Solid double-sided box-girder deck soffit (`0.65 m` default depth, dynamically capped to preserve freeway headroom).
   - Outer concrete fascia beams and visual-only bridge parapets along elevated trench spans (`gap >= 0.85 m`).
   - Grounded abutment/wingwall skirts down to `terrain_y - 0.6 m` **strictly outside a `3.2 m` buffer around `METRO_MASK` (`16`)**.
   - **Zero** changes to road grades, terrain heights, GPS coordinates, or shared cooked assets.
   - Build metrics: `edges_built=4`, `deck_segments=29`, `parapet_segments=42`, `abutment_walls=38`, `abutments_blocked_by_metro=8`, `min_freeway_clearance_m=5.343 m`.

2. **`godot/station_trial/tools/verify_street_completion.gd`** — Added an explicit, evidence-backed `VERIFIED_OVERPASS_EDGES` allowlist covering only the four verified overpass/approach edges above. The global `gap > 1.25 m` check remains unchanged for all other roads.

## 3. Verification Results

- **Bidirectional production `FreeDrive` traversal (`tools/verify_floating_pilot.gd`) — 6/6 PASSED:**
  - `s9th_nb_374729954`: `54.45 / 56.26 m`, `on_floor_ratio=0.989`, `max_y_step_m=0.020`
  - `s9th_sb_38231001`: `57.42 / 59.27 m`, `on_floor_ratio=1.000`, `max_y_step_m=0.055`
  - `s10th_fwd_6038562`: `41.10 / 42.93 m`, `on_floor_ratio=1.000`, `max_y_step_m=0.078`
  - `s10th_rev_6038562`: `41.00 / 42.93 m`, `on_floor_ratio=1.000`, `max_y_step_m=0.069`
  - `ssheppard_fwd_266493115`: `18.83 / 20.73 m`, `on_floor_ratio=1.000`, `max_y_step_m=0.078`
  - `ssheppard_rev_266493115`: `18.79 / 20.73 m`, `on_floor_ratio=1.000`, `max_y_step_m=0.187`
- **I-95-under-Broad freeway crossing (`logs/road-live/i95.gd`) — PASSED:**
  - `[601103323, 38232904]`: `stopped=false`, `progress=474.46 / 477.10 m`, `vertical step=0.107 m`
  - `[102209643, 601107601, 601107600, 601107603]`: `stopped=false`, `progress=514.05 / 516.84 m`, `vertical step=0.022 m`
- **Matched before/after screenshots (1280×720 GL Compatibility, Intel Arc 140V):**
  - Localized structural changes only (`s9th_under_side.jpg` `1.38%`, `s10th_under_side.jpg` `1.12%`, `ssheppard_under_side.jpg` `0.85%`, `ssheppard_driver.jpg` `0.88%`, `s9th_trench_overview.jpg` `0.55%`, `s9th_driver.jpg` `0.37%`, `s10th_trench_overview.jpg` `0.35%`, `ssheppard_overview.jpg` `0.19%`, `s10th_driver.jpg` `0.13%`).

## 4. Repeatable Method for Remaining Locations

1. **Cluster flagged probes by OSM edge and spatial proximity** (`points.json` + `rva_roads.geojson`).
2. **Inspect the cooked scene before touching terrain or grades** using `tools/inspect_floating_crossings.gd` (multi-layer raycasts: `ROAD_MASK=2`, `TERRAIN_MASK=1`, `WALK_MASK=8`, `METRO_MASK=16`) and `tools/audit_crossing_structure.gd` (3D mesh face/normal/elevation audit).
3. **Classify using real-world evidence:**
   - If a lower roadway/rail corridor (`METRO_MASK`, `I95ShockoeViaduct`, `TargetAreaRoads`) or nearby `bridge=yes` span exists, treat it as a **grade-separated overpass** — never raise terrain into the trench or flatten road grades.
   - If no lower corridor exists, treat it as a **genuine terrain-gap defect** and align the local terrain/road edge without global terrain changes.
4. **Repair missing bridge structure** by adding the edge entry to `CROSSING_EDGES` in `overpass_structure_pilot.gd` so deck soffit, parapets, and `METRO_MASK`-buffered abutments are generated directly from live collider heights.
5. **Update `VERIFIED_OVERPASS_EDGES`** only for evidence-backed crossings, keeping the global `gap > 1.25 m` threshold intact.
6. **Re-verify:** run `verify_floating_pilot.gd` (matched screenshots + bidirectional `FreeDrive` traversal) and `logs/road-live/i95.gd` (freeway integrity).
