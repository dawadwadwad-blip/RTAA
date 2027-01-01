# VCU Historic Campus Detail Integration (`validation/vcu-historic-campus-detail`)

- **Branch**: `validation/vcu-historic-campus-detail`
- **Base Commit**: `68bfb92` (`Record landmark integration ac49517 (from d6511ca) in integration.json`)
- **Integrated Commits**:
  - `eba9f1c` ← `539a611` (`Refine Monumental Church architectural detail from HABS VA-1241 and photos`)
  - `cc25e3a` ← `fc34c2e` (`Refine Monumental Church per HABS VA-1241 report and dome drawing`)
  - `eabad7d` ← `e8bebc2` (`Refine Egyptian Building (224530980) exterior detail from DHR 127-0087`)
- **Worktree**: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Historic-Campus-Detail`
- **Independent Cooked-City Copy**: `5.014 GB` / `6,718` files copied from `Monumental-Church-Detail/godot/station_trial/assets` (+ `66.06 MB` `.godot/` import cache). Zero shared asset edits; playable baseline untouched.
- **Status**: Validated and committed for visual approval (**not** merged into `main`).

## Reproducible Integration Fixes Applied

1. **Egyptian Building fence curb & obelisk pier terrain skirts (`godot/station_trial/tools/egyptian_building.gd`)**:
   - Live-city ground raycasts showed the real cooked terrain slopes down below `y_avg = 38.55` at the East court (`y = 36.48`–`36.79`) and North Marshall St margin (`y = 38.18`–`38.28`).
   - Extended the East court granite curb (`2.84 m` tall, `-2.4 m` skirt) and granite obelisk pier plinth skirts (`3.12 m` tall, `-2.4 m` skirt), and extended the North margin granite curb (`1.24 m` tall, `-0.8 m` skirt) so the fence sits flush on the sloped terrain with zero floating gaps. Central East pedestrian walkway remains wide open (`hit_dist=99.00m`).
2. **Live-city streaming settle in `verify_egyptian_building.gd`**:
   - When run against the live cooked city without `--standalone`, the harness previously left the player vehicle at spawn so `TerrainCollision` around the Egyptian Building had not streamed in (causing 4 ground probe failures). Moving `Truck` to the College St midpoint `(-698.0, 40.5, -854.0)` and settling 90 physics + 30 process frames prevents premature `pilot_recovery` teleportation and lets all 13 checks pass cleanly.

## Validation Results (Independent Live Cooked City)

| Suite | Command / Script | Result |
| --- | --- | --- |
| Existing 59-check landmark suite | `verify_combined_river_landmarks.gd` | **`59 passed, 0 failed`** |
| Egyptian Building live-city suite | `verify_egyptian_building.gd -- --mode=after` | **`13 passed, 0 failed`** (`live_city=true`) |
| Combined campus validation (Before) | `verify_vcu_historic_campus.gd --disable-vsync -- --mode=before` | **`20 passed, 0 failed`** (`city_load_ms=21220.9`) |
| Combined campus validation (After + Walkthrough) | `verify_vcu_historic_campus.gd --disable-vsync -- --mode=after --walkthrough` | **`20 passed, 0 failed`** (`city_load_ms=22000.9`) |

### Geometry & Lighting Delta (`live_city=true`)

| Landmark | Metric | Before (`68bfb92`) | After | Delta |
| --- | --- | ---: | ---: | ---: |
| Monumental Church (`224530979`) | Draw meshes | `29` | `36` | `+7` |
| Monumental Church (`224530979`) | Triangles | `13,942` | `35,156` | `+21,214` |
| Monumental Church (`224530979`) | Collision shapes | `140` | `141` | `+1` |
| Monumental Church (`224530979`) | Shadowed omnis (`total`) | `0` (`6`) | `0` (`6`) | `0` |
| Egyptian Building (`224530980`) | Draw meshes | `15` | `23` | `+8` |
| Egyptian Building (`224530980`) | Triangles | `37,296` | `46,906` | `+9,610` |
| Egyptian Building (`224530980`) | Collision shapes | `20` | `20` | `0` |
| Egyptian Building (`224530980`) | Shadowed omnis (`total`) | `0` (`0`) | `0` (`0`) | `0` |

### Matched Uncapped Live-City Performance (`1280×720`, OpenGL 3.3 Compatibility, Intel Arc 140V, VSync Disabled, 48 samples / 16 warmup after streaming settles)

| View | Before (`avg ms` / `p95` / `fps` / `dc` / `prims`) | After (`avg ms` / `p95` / `fps` / `dc` / `prims`) |
| --- | --- | --- |
| `Broad_Both_Hero` | `13.31` / `33.16` / `75.2` / `712.0` / `2,216,769` | `14.17` / `32.18` / `70.6` / `735.0` / `2,269,954` |
| `College_Corridor` | `16.26` / `31.73` / `61.5` / `750.0` / `2,354,553` | `12.49` / `28.85` / `80.0` / `770.0` / `2,424,583` |
| `Marshall_Egyptian` | `17.25` / `43.02` / `58.0` / `1,089.0` / `5,505,062` | `18.36` / `49.11` / `54.5` / `1,131.0` / `5,589,567` |
| `Monumental_Portico_Steps` | `15.51` / `36.74` / `64.5` / `715.0` / `3,542,812` | `11.48` / `22.37` / `87.1` / `745.0` / `3,596,562` |
| `Egyptian_Portico_Fence` | `15.43` / `48.93` / `64.8` / `1,018.0` / `5,178,542` | `14.86` / `33.38` / `67.3` / `1,060.0` / `5,252,912` |
| `Campus_Aerial_Rooflines` | `12.78` / `49.56` / `78.2` / `803.0` / `3,103,175` | `15.22` / `45.06` / `65.7` / `827.9` / `3,147,003` |

Mean draw-call overhead across all 6 views is `+30.2 dc` (Monumental Church `+7` meshes + Egyptian Building `+8` meshes + shadow passes), with primitives increasing ~`1.5–3.0%` (`+44k` to `+84k`) and uncapped frame rates remaining **`54.5–87.1 fps`** (overall 6-view avg **`14.43 ms` / `69.3 fps`** vs. `15.09 ms` / `66.3 fps` before; run-to-run variance on Intel Arc laptop thermals is larger than the landmark delta).

### Collision, Sidewalk & Neighbor Checks (`after`)

- `vcu_campus_mounted`: PASS
- `monumental_count_1`, `egyptian_count_1`, `wickham_intact_1`: PASS (`1` each)
- `monumental_zero_shadowed_omnis` (`omnis=6`), `egyptian_zero_shadowed_omnis` (`omnis=0`): PASS
- `egyptian_core_wall_solid`: PASS (`(-672.15, 47.55, -875.235)`)
- `egyptian_gate_and_portico_clear`: PASS (`hit_dist=99.00m`)
- `college_corridor_no_overlap`: PASS (`hit=clear`)
- `ground_broad_st_south`: PASS (`y=39.50`)
- `ground_college_corridor`: PASS (`y=38.97`)
- `ground_marshall_st_north`: PASS (`y=38.28`)
- `ground_egyptian_east_court`: PASS (`y=36.48`)

## Generated Review Media (Gitignored `godot/station_trial/outputs/vcu_historic_campus_detail/`)

- `before/01_broad_both_hero.png` – `06_campus_aerial_rooflines.png` + `report.json`
- `after/01_broad_both_hero.png` – `06_campus_aerial_rooflines.png` + `report.json`
- `comparison/compare_01_broad_both_hero.png` – `compare_06_campus_aerial_rooflines.png` (`2560×720` side-by-side)
- `comparison/campus_before_after_sheet.png` (6-row combined before/after sheet)
- `vcu_historic_campus_walkthrough.mp4` (`1280×720`, 24 fps, 200 frames, H.264, `8.33 s`, continuous E Broad → College → E Marshall Street walkthrough)
