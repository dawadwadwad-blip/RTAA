# VCU Complete Campus — Independent `Pilot-River` Verification

Branch: `integration/vcu-complete-campus` (continued from `07c95a6`, combining `dea6c04` + `241236b`).

## Verified Wired Cook Fingerprint
- Independent scene: `Pilot-River/godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn`
- `richmond_free_drive.tscn` SHA-256: `bc336324462624a36d434e28d7f4a85fdc6a82d2b88905c74ff23c5bcb61ca2f`
- Generation: `free_drive_f79f3ddfd1a21456`
- Note: `Pilot-RC` uses a different scene hash (`5241ff8f3bd0a642e1de8090d61d1c63c513bd165ccfd685ace60e2df79c242f`). All comparisons below were executed against the exact same `Pilot-River` (`bc336324…`) wired scene without modifying `Pilot-River`, rebaking, or changing collision.

## Historic Landmark Suite (`verify_vcu_historic_campus.gd --mode=after`)
Run against `Pilot-River/godot/station_trial`:
- **Result**: **`pass=20 fail=0`** (`city_load_ms=34377.8`)
- `monumental_count_1`: `PASS` (`140` collision shapes, `29` draw meshes, `6` omnis, `0` shadowed omnis, `13,942` tris)
- `egyptian_count_1`: `PASS` (`20` collision shapes, `15` draw meshes, `0` omnis, `37,296` tris)
- `wickham_intact_1`: `PASS`
- `egyptian_core_wall_solid`: `PASS` (`(-672.15, 47.55, -875.235)`)
- `egyptian_gate_and_portico_clear`: `PASS` (`hit_dist=99.00m`)
- `college_corridor_no_overlap`: `PASS` (`hit=clear`)
- Ground checks: `Broad St` (`39.50 m`), `College` (`38.97 m`), `Marshall` (`38.28 m`), `Egyptian east court` (`36.48 m`) — all `PASS`.

## Modern Campus Module Uniqueness & Collision Checks
Run against `Pilot-River/godot/station_trial` (`verify_vcu_modern_campus.gd`):
- `VCUAdultOutpatientPavilion`: `1`
- `VCUChildrensCampus`: `1`
- `VCUMainHospitalCampus`: `1`
- Preserved historic/system nodes: `VCUHealthCampus` mounted (`buildings=87`), `I95_VIADUCT_BUILT ways=117 segs=7078 piers=158`, `EXPWY_CAP_STATS caps_built=2`, `OVERPASS_PILOT_STATS edges_built=4`, `Patrick Henry` (`123` tris), `Monumental Church` (`121` tris), `Capitol Square` (`223` tris).
- Non-playable upper tower geometry preserved as documented:
  - `AOPCollision` (`layer=1`): intentionally simplified podium box (`44.60–74.60 m`)
  - `ChildrensCampusCollision` (`layer=1`): intentionally simplified podium box (`49.45–71.45 m`)
  - `MainHospitalCampusCollision` (`layer=17`): full-height roof slabs (`Gateway 94.48 m`, `Main 101.96 m`, `Main East 99.36 m`, `Critical Care 107.80 m`)

## Matched Settled Uncapped Performance Comparison (`Pilot-River` `bc336324…`)
View: `01_skyline_se_i95`, `60` settled frames, `Engine.max_fps = 0`, `VSYNC_DISABLED`, Godot `4.7.2.stable` (OpenGL 3.3.0 Compatibility, Intel Arc 140V).

| Metric | Baseline (`Pilot-River`) | Complete Campus (`Pilot-River` + Candidate) | Delta |
| --- | ---: | ---: | ---: |
| `fps_median` | `62.3 FPS` | `68.6 FPS` | `+6.3 FPS` |
| `frame_ms_p50` | `16.06 ms` | `14.58 ms` | `-1.48 ms` |
| `frame_ms_p95` | `45.88 ms` | `42.98 ms` | `-2.90 ms` |
| `frame_ms_p99` | `59.63 ms` | `51.54 ms` | `-8.09 ms` |
| `draw_calls` | `866` | `896` | `+30` |
| `objects` | `1,120` | `1,150` | `+30` |
| `primitives` | `5,974,693` | `5,985,081` | `+10,388` (`+0.17%`) |
| `video_mem_mb` | `381.0 MB` | `680.9 MB` | `+299.9 MB` |
| `static_mem_mb` | `825.4 MB` | `861.7 MB` | `+36.3 MB` |

Outputs:
- `VCU-Complete-Campus-work/pilot_river_before/`
- `VCU-Complete-Campus-work/pilot_river_after/`
