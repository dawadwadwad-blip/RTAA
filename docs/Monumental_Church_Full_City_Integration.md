# Monumental Church — Full-City Integration Report (`integration/monumental-church-pilot`)

**Base:** `32902a3` (`Pilot-RC` **untouched**) + merged `feat/monumental-church` (`9529dc9`)  
**Worktree:** `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Monumental-Pilot-Integration`  
**GIS Anchor:** `224530979` — 1224 East Broad Street, Richmond, VA (`origin = (-728.475, 39.05, -824.360)`, `det = 1.0000`)

## Key Results

- **Regression suite count `33 → 26` resolved:** Confirmed all 7 missing checks are the `-- --capture` screenshot assertions in `verify_monumental_church.gd` (lines 161–184). Re-running with `-- --capture` gave **`VERIFY SUMMARY: pass=33 fail=0`** with **production Wilson White active (`uses_on_foot=true`, `on_foot.gd` + `ren.glb`)**.
- **Reusable `InteriorVisibilityController` (`ed5b57b`):** Verified all 4 Wickham production suites passed (`18/18`, `22/22`, `20/20`, `18/18`), imported `interiors/common/interior_visibility_controller.gd`, and wired `sanctuary_main`, `nw_foyer`, and `se_foyer` (portico kept unculled). In the live cooked city, `sanctuary_main` looking inward culls **`far_viaduct` + `mid_city` (`hidden_root_count=13`)**, looking out `sw_front_door` keeps `mid_city` visible, and stepping outside restores all outdoor groups.
- **Asset staging note:** Windows sandbox denied NTFS junctions (`New-Item -ItemType Junction` and `mklink /J` → `Access is denied`), so `Pilot-RC\godot\station_trial\assets` was copied via `robocopy` (`ROBOCOPY_EXIT=1`) and `.godot` (`68.6 MB`) was copied to guarantee zero writes to `Pilot-RC`.
- **Day/night, pause/resume, teleportation, 3× reload/unload:** All passed (`0` shadowed omnis at night, clean pause/resume, teleport `220 m` unloads, 3× cycles keep collision ready).

## Live-City A/B Benchmark (Intel Arc 140V, GL 3.3 Compatibility, `1280×720`, VSync OFF)

| Arm | Run | `avg (ms)` | `p50 (ms)` | `p95 (ms)` | `p99 (ms)` | `max (ms)` | Draw Calls | Primitives |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **A (GIS proxy `224530979`)** | Run 1 | `5.78` | `3.99` | `10.97` | `40.50` | `40.50` | `301.7` | `1,100,268` |
| **B (Detailed batched)** | Run 1 | `6.28` | `4.46` | `12.32` | `40.07` | `40.07` | `362.3` | `1,135,038` |
| **A (GIS proxy `224530979`)** | Run 2 | `5.10` | `4.44` | `12.09` | `14.30` | `14.30` | `301.7` | `1,100,268` |
| **B (Detailed batched)** | Run 2 | `6.90` | `5.21` | `11.68` | `42.70` | `42.70` | `362.3` | `1,135,038` |

- **Cold / warm attachment:** Run 1 `237.09 ms → 5.63 ms` (**`42.1×`**), Run 2 `193.09 ms → 5.38 ms` (**`35.9×`**).
- **Retained static memory (`MEMORY_STATIC`):** `+0.92 MB` across both runs (`708.25 → 709.17 MB`).
- **Detailed church steady-state overhead:** `+60.6` draw calls, `+34,770` primitives, `+0.47` to `+0.77 ms` median (`p50`).

## Open Diagnostic Items (`pass=30 fail=2`)
When `richmond_free_drive.tscn` spawns at the default East Main Street start, the streamed terrain/sidewalk cell at `(-728.5, 39.05, -824.4)` and the adjacent Egyptian Building (`224530980`) cell were not yet streamed into the physics tree (wide `±30 m` raycast returned `none`). Live sidewalk-to-portico step-drop verification should be re-run after physically moving `FreeDrive`'s player body to `1224 East Broad Street`.

## Walkthrough Captures (Gitignored)
7 screenshots saved in `godot/station_trial/outputs/monumental_church_city/`:
`01_city_broad_st_approach.png`, `02_city_portico_step_seam.png`, `03_city_sanctuary_apse.png`, `04_city_gallery_overlook.png`, `05_city_night_portico.png`, `06_city_nw_block_neighbors.png`, `07_city_ne_sacristy_egyptian.png`.
