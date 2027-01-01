# VCU Main Hospital, Gateway Building & Critical Care Hospital

Isolated exterior reconstruction branch: `art/vcu-main-hospital-campus` (branched from `68bfb92`).

Strictly exterior only — no interior layouts are invented or modeled. Follows the modular `SurfaceTool` → `ArrayMesh` per-material batching, `MultiMeshInstance3D` streetscape props, and near/far LOD (`LOD0` `0–360 m`, `LOD1` `360–2600 m`) patterns established in `0974610` (Adult Outpatient Pavilion) and `f4e7297` (Children's Hospital of Richmond).

## Scope & Preserved Context

Replaced only the three intended structures and their two internal connectors:

| Building | GIS `survey_id` | Address | Baseline Roof Y | Reconstructed Roof / Penthouse Y |
| --- | --- | --- | --- | --- |
| Main Hospital | `224601746` | 1250 E Marshall St | 101.96 m (`42.86 + 59.1`) | 101.96 m roof / 102.45 m helipad / 108.36 m penthouse |
| Gateway Building | `224601747` | 1200 E Marshall St | 94.48 m (`47.18 + 47.3`) | 94.48 m parapet / 98.40 m mechanical screen |
| Critical Care Hospital | `224510152` | 1213 E Clay St | **84.22 m** (`35.22 + 49.0`) | **107.80 m** crown / **114.60 m** penthouse |

### Critical Care Hospital GIS Height Fix
In `data/vcu_health_campus_buildings.json`, `Critical Care Hospital` (`224510152`) has `y_avg = 35.22 m` because the eastern edge drops sharply down the I-95 hillside (`27.52 m` live raycast vs. `46.82 m` along East Clay St). Extruding `49.0 m` from `35.22 m` left the tower ~23.6 m too short. Public records and photography confirm 15 levels above East Clay St grade (`47.18 m`), rising taller than Main Hospital (`101.96 m`). The reconstruction anchors the tower to East Clay St (`47.18 m`), sets the 3-story blue-teal crown parapet at `107.80 m` and the white rooftop mechanical penthouse at `114.60 m`, and extends the dark brick foundation skirt down to `22.0 m` along the I-95 slope.

### Surgical Integration & Preserved Neighbors
- `godot/station_trial/tools/vcu_health_campus.gd`: Keeps `by_name` populated for external skybridges (`Gateway ↔ Nelson Clinic`, `Main ↔ West Hospital`, `Main ↔ McGlothlin`, `Gateway ↔ Sanger Hall`), skips proxy extrusion for `survey_id in [224601746, 224601747, 224510152]`, mounts `vcu_main_hospital_campus.gd` on `224601746`, and removes the two redundant internal `skybridge_pairs` entries.
- `godot/station_trial/tools/vcu_arrivals.gd`: Replaces `_gateway()`, `_critical()`, and `_main_signs()` while calling `_gateway_walk()` and `_clay_walk()` directly so `HospitalForecourts` collision, `West Hospital`, and `White House of the Confederacy` remain untouched.
- Sidewalks, roads, terrain, neighboring campus buildings (`North Hospital`, `West Hospital`, `Nelson Clinic`, `White House of the Confederacy`, `Sanger Hall`, `McGlothlin`), and existing world collision are unmodified.

## Architectural Grounding (Publicly Verified vs. Simplified)

### Coordinate Basis
Shared orthogonal campus basis anchored to `ORIGIN = Vector3(-700.0, 0.0, -1000.0)`:
- `U_EAST = Vector3(0.7926, 0.0, 0.6097)` (`+X`, roughly SE toward N 13th / I-95)
- `V_SOUTH = Vector3(-0.6097, 0.0, 0.7926)` (`+Z`, roughly SW toward E Marshall St)

### Building Highlights
- **Gateway Building (`1200 E Marshall St`)**: Cream/warm-gray precast concrete panels with horizontal reveals, seafoam/teal-green tinted curtain-wall bays with silver aluminum mullions, projecting east glass lift bay, cantilevered green-tinted glass entrance canopy on angled steel tension rods, twin door banks, cream cylindrical bollards (`MultiMeshInstance3D`), `1200` / `MAIN ENTRANCE` / `VCU Health | Gateway Building` signage, and monument sign.
- **Main Hospital (`1250 E Marshall St`)**: Stepped warm buff/tan brick massing with dark brown/slate podium base skirting down toward I-95, articulated E Marshall St bay pilasters matching the GIS polygon teeth, recessed dark charcoal north stair core, continuous dark horizontal window ribbons with limestone spandrels, upper gold `VCU Health` parapet signage, rooftop mechanical penthouses, and NW square rooftop helipad deck (dark pad, yellow safety ring, white cross/`H`, perimeter apron, corner red FAA beacons).
- **Critical Care Hospital (`1213 E Clay St`)**: Layered 15-story exterior matching elevation photography — dark charcoal/brown brick base and East Clay St lobby with projecting red `EMERGENCY` canopy, warm red-brown brick podium (levels 4–6) with vertical slot windows and white cornice, warm buff/amber brick shaft (levels 7–12) with 6 continuous blue-gray ribbon window bands and white stringcourses, signature 3-story blue-teal reflective glass crown (levels 13–15) with aluminum mullions and overhanging white parapet coping, and prominent white rectangular rooftop mechanical penthouse with FAA beacons.
- **Connectors**: Enclosed glass atrium seam between Gateway and Main Hospital (`x = -21.0`), plus elevated enclosed glass skybridge and lower podium connector between Main Hospital and Critical Care Hospital (`x = 51.0, z = -6.2`).
- **Simplified / Assumed**: Minor rooftop ductwork, window-blind variation, interior atrium depth behind glazing, and secondary loading-dock/service-alley geometry are simplified into batched box volumes.

## Verification Outputs

Rendered locally with Godot `4.7.2.stable` (OpenGL 3.3.0 Compatibility, Intel Arc 140V) against read-only `Pilot-RC/godot/station_trial`:
- **Before (`68bfb92`)**: `VCU-Main-Hospital-work/before/` (`01_marshall_gateway_front.png`–`08_distant_lod.png`, `walk/walk_00.png`–`walk_13.png`, `metrics.json`)
- **After (`art/vcu-main-hospital-campus`)**: `VCU-Main-Hospital-work/after/` (`01_marshall_gateway_front.png`–`08_distant_lod.png`, `walk/walk_00.png`–`walk_13.png`, `metrics.json`)

### Reproducible Command
```powershell
& "<godot_console_exe>" --path "Pilot-RC\godot\station_trial" `
  --script "VCU-Main-Hospital-Campus\godot\station_trial\tools\verify_vcu_main_hospital.gd" -- `
  --label=after --walk `
  --campus-script="VCU-Main-Hospital-Campus\godot\station_trial\tools\vcu_main_hospital_campus.gd" `
  --out="VCU-Main-Hospital-work\after"
```

## Cluster Stats & Collision Checks

`VCUMainHospitalCampus` node stats:
- `meshes`: `29` (batched per material across `LOD0` and `LOD1`)
- `multimeshes`: `3` (`GatewayBollards`, `CriticalCareBollards`, `CampusBeacons`)
- `labels`: `9` (`LOD0` only, `visibility_range_end = 170.0`)
- `colliders`: `4` simple `BoxShape3D` colliders under `MainHospitalCampusCollision` (`collision_layer = 17`)
- `approx_tri_verts`: `45,204`

### Roof Collider Checks (`collision_layer = 17`)
| Probe | Hit | World Y | Collider |
| --- | --- | --- | --- |
| `gateway_roof` | `true` | `94.48 m` | `MainHospitalCampusCollision` |
| `main_roof` | `true` | `101.96 m` | `MainHospitalCampusCollision` |
| `main_east_roof` | `true` | `99.36 m` | `MainHospitalCampusCollision` |
| `critical_care_roof` | `true` | `107.80 m` | `MainHospitalCampusCollision` |

### Perimeter Grade Raycasts (`collision_layer = 17`, identical Before vs. After)
| Sample | Before Y | After Y | Delta |
| --- | --- | --- | --- |
| `gateway_marshall_west` | `47.13 m` | `47.13 m` | `0.00 m` |
| `gateway_marshall_center` | `46.61 m` | `46.61 m` | `0.00 m` |
| `gateway_marshall_east` | `45.46 m` | `45.46 m` | `0.00 m` |
| `main_marshall_west` | `43.39 m` | `43.39 m` | `0.00 m` |
| `main_marshall_east` | `40.16 m` | `40.16 m` | `0.00 m` |
| `critical_clay_south` | `46.82 m` | `46.82 m` | `0.00 m` |
| `critical_clay_center` | `46.69 m` | `46.69 m` | `0.00 m` |
| `critical_clay_north` | `44.80 m` | `44.80 m` | `0.00 m` |
| `east_i95_slope` | `35.38 m` | `35.38 m` | `0.00 m` |
| `critical_east_slope` | `27.52 m` | `27.52 m` | `0.00 m` |

## Settled Live-City Performance Metrics

### `04_ne_aerial_cluster` (40 settled frames, all 3 buildings in view)
| Metric | Before (`68bfb92`) | After | Delta |
| --- | --- | --- | --- |
| `draw_calls` | `605` | `629` | `+24` |
| `objects` | `859` | `883` | `+24` |
| `primitives` | `4,565,712` | `4,583,528` | `+17,816` (`+0.39%`) |
| `frame_ms_p50` | `16.58 ms` | `16.68 ms` | `+0.10 ms` |
| `frame_ms_p95` | `26.36 ms` | `19.97 ms` | `-6.39 ms` |
| `frame_ms_p99` | `27.18 ms` | `21.94 ms` | `-5.24 ms` |
| `video_mem_mb` | `598.6 MB` | `595.4 MB` | `-3.2 MB` |
| `static_mem_mb` | `763.2 MB` | `768.7 MB` | `+5.5 MB` |

### Distant LOD (`08_distant_lod`, `LOD1` active) & Street Walkthrough (14 frames)
| View / Metric | Before | After | Delta |
| --- | --- | --- | --- |
| `08_distant_lod` `draw_calls` | `569` | `577` | `+8` |
| `08_distant_lod` `primitives` | `3,838,509` | `3,838,641` | `+132` |
| `01_marshall_gateway_front` `draw_calls` | `355` | `419` | `+64` |
| `01_marshall_gateway_front` `primitives` | `1,451,770` | `1,510,610` | `+58,840` |
| Walkthrough `frame_ms_p50` | `13.48 ms` | `13.11 ms` | `-0.37 ms` |
| Walkthrough `frame_ms_p95` | `38.10 ms` | `18.25 ms` | `-19.85 ms` |
| Walkthrough `draw_calls_median` | `367` | `460` | `+93` |
| Walkthrough `draw_calls_max` | `816` | `914` | `+98` |

Note: Because `Pilot-RC`'s cooked scene does not pre-mount the worktree's edited `vcu_health_campus.gd`, the `after` capture measures `VCUMainHospitalCampus` mounted alongside baseline scene geometry; net draw-call overhead once integrated with the proxy-skip hook will be lower.

## Reference Sources
- VCU Gateway Building (2011 Annual Report): https://annualreports.vcu.edu/archive/medical/2011/leadership/construction.html
- Baskervill Gateway Building project page: https://www.baskervill.com/projects/vcu-gateway/
- Critical Care Hospital topping-out: https://www.news.vcu.edu/article/Topping_out_marks_milestone_in_Critical_Care_Hospital_construction
- W.M. Jordan Critical Care Hospital project page: https://wmjordan.com/projects/vcuhs-critical-care-hospital/
- Axios Richmond aerial (Main Hospital / I-95): https://www.axios.com/local/richmond/sponsored/how-richmond-became-a-hub-for-complex-medical-care
- VCU News aerial (Main Hospital helipad & Gateway): https://news.vcu.edu/article/four_specialties_at_vcu_medical_center_recognized_in_us_news
