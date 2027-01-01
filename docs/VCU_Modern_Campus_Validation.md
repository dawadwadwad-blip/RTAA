# VCU Modern Campus Integration Validation

Isolated validation candidate branch: `validation/vcu-modern-campus` (branched from `68bfb92`).

Integrates:
- **Adult Outpatient Pavilion** (`0974610` — `survey_id = 783435525`)
- **Children's Hospital of Richmond Tower & Pavilion** (`f4e7297` — `survey_id = 224510149, 224510150`)
- **Main Hospital, Gateway Building & Critical Care Hospital** (`4611449` — `survey_id = 224601746, 224601747, 224510152`)

## Integration Defects Found & Fixed
1. **`broad.frontage(b)` ordering in `vcu_health_campus.gd`**: In `4611449`, the skip block for `[224601746, 224601747, 224510152]` sat *after* `broad.frontage(b)`. All three replacement hooks (`783435525`, `[224510149, 224510150]`, `[224601746, 224601747, 224510152]`) are now placed **before** `broad.frontage(b)` while keeping `by_name` populated for external skybridges and `vcu_arrivals.gd`.
2. **Duplicate internal Children's skybridge**: Removed `["Children's Hospital of Richmond at VCU Inpatient Pavilion", "Children’s Hospital of Richmond at VCU", 22.0]` from `skybridge_pairs` (in addition to the two internal Main/Gateway/Critical Care pairs already removed by `4611449`). All 5 external campus skybridges remain intact.
3. **Preserved `vcu_arrivals.gd` forecourts**: Verified `_gateway()`, `_critical()`, and `_main_signs()` are skipped while `_gateway_walk()` and `_clay_walk()` remain active so `HospitalForecourts` collision, `West Hospital`, and `White House of the Confederacy` stay untouched.

## Verification Outputs (Uncapped, Settled)
Run via Godot `4.7.2.stable` (OpenGL 3.3.0 Compatibility, Intel Arc 140V) with `Engine.max_fps = 0` and `VSYNC_DISABLED` against read-only `Pilot-RC/godot/station_trial`:
- **Matched before/after skyline contact sheet**: `VCU-Modern-Campus-work/skyline_before_after_sheet.png`
- **Before (`68bfb92`)**: `VCU-Modern-Campus-work/before/` (6 skyline/hero PNGs, `walk/walk_00.png`–`walk_15.png`, `metrics.json`)
- **After (`validation/vcu-modern-campus`)**: `VCU-Modern-Campus-work/after/` (6 skyline/hero PNGs, `walk/walk_00.png`–`walk_15.png`, `metrics.json`)

### Module Uniqueness Check
- `VCUAdultOutpatientPavilion`: `1`
- `VCUChildrensCampus`: `1`
- `VCUMainHospitalCampus`: `1`

### Collision Audit (`collision_layer = 17`)
| Probe | Hit | World Y | Collider |
| --- | --- | --- | --- |
| `aop_roof` | `true` | `74.60 m` | `AOPCollision` |
| `childrens_tower_roof` | `true` | `71.45 m` | `ChildrensCampusCollision` |
| `gateway_roof` | `true` | `94.48 m` | `MainHospitalCampusCollision` |
| `main_roof` | `true` | `101.96 m` | `MainHospitalCampusCollision` |
| `main_east_roof` | `true` | `99.36 m` | `MainHospitalCampusCollision` |
| `critical_care_roof` | `true` | `107.80 m` | `MainHospitalCampusCollision` |

All 10 Main/Gateway/Critical Care street & I-95 hillside perimeter raycasts matched **0.00 m delta** between before and after (`aop_leigh` and `childrens_marshall` probes intersected `AOPCollision` and `ChildrensCampusCollision` podium tops cleanly).

### Uncapped Settled Live-City Benchmark (`01_skyline_se_i95`, 60 frames)
| Metric | Before (`68bfb92`) | After | Delta |
| --- | ---: | ---: | ---: |
| `fps_median` | `119.1 FPS` | `97.6 FPS` | `-21.5 FPS` |
| `frame_ms_p50` | `8.40 ms` | `10.25 ms` | `+1.85 ms` |
| `frame_ms_p95` | `26.26 ms` | `33.84 ms` | `+7.58 ms` |
| `frame_ms_p99` | `31.23 ms` | `58.37 ms` | `+27.14 ms` |
| `draw_calls` | `646` | `676` | `+30` |
| `objects` | `900` | `930` | `+30` |
| `primitives` | `5,084,986` | `5,095,374` | `+10,388` (`+0.20%`) |
| `video_mem_mb` | `591.8 MB` | `627.6 MB` | `+35.8 MB` |
| `static_mem_mb` | `749.9 MB` | `787.9 MB` | `+38.0 MB` |

### Campus-Wide Street Walkthrough (16 frames, uncapped)
| Metric | Before | After | Delta |
| --- | ---: | ---: | ---: |
| `frame_ms_p50` | `6.57 ms` | `5.27 ms` | `-1.30 ms` |
| `frame_ms_p95` | `41.04 ms` | `13.63 ms` | `-27.41 ms` |
| `draw_calls_median` | `280` | `416` | `+136` |
| `draw_calls_max` | `808` | `893` | `+85` |

Stopped for visual approval before any promotion or merge.
