# Day One Combined River (`integration/day-one-combined-river`)

This candidate adds the unified James River work and the Belle Isle rapids to
the Day One combined freeway candidate. It is isolated from Day One Alpha,
shared cooked assets and `main`. The city is not rebaked and no other feature
is added.

## Inputs

- Base: `integration/day-one-combined-freeways` at `e511262`. This keeps the
  freeway repairs, landmarks (Monumental Church, Wickham House), save
  integrity and recovery, GPS, staged streaming, settings and pause menus,
  day/night and the build-integrity preflight.
- Merged branch: `feat/belle-isle-rapids` at `a3246b0`. This is the latest
  verified commit on the branch and it contains all of
  `feat/unified-james-river` (`8f03c71`).
- Foam correction: the four-line gentle-slope foam change from
  `feat/belle-isle-rapids` at `95c461c` is applied on top of the merge:
  `steep_drop` gate, `rapid_foam` speed onset `0.45..1.80` with gentle-slope
  damping, `drop_foam` gated by `steep_drop`, and `flow_streaks` gated by
  `smoothstep(0.85, 1.85, speed_mag)` and
  `smoothstep(0.32, 0.75, f_accel)`. All other shader code and the
  `DayNightCycle` bridge are kept.

## Merge result

- The merge of `a3246b0` into `e511262` had no text conflicts.
- River files from the merged branch:
  `james_water_shader.gd` (new shared turquoise water shader),
  `james_open_world.gd` (unified river mesh, east bend to Rocketts, rapids
  flow attributes), `james_river.gd`, `quarry_spring.gd`,
  `tools/rocketts_terminal.gd`, `tools/verify_unified_river_deep.gd`,
  `tools/capture_belle_rapids.gd`, `tools/capture_unified_river.gd` and
  `docs/UNIFIED_JAMES_RIVER_HANDOFF.md`.
- Rapids, turquoise water palette, shoreline geometry and mesh, kayak
  boundaries (`shore_info` clamp `x in [-3030, -540]`, `DOCKS`, turn-around
  prompts), kayak flow and obstacle collision are unchanged from `a3246b0`.
- These files have no diff against `e511262`: `pilot_session.gd`,
  `pilot_recovery.gd`, `day_night_cycle.gd`, `environmental_ambience.gd`,
  `free_drive.gd`, `gps_navigator.gd`, `gps_router.gd`,
  `test_pilot_save_integrity.gd`, `test_pilot_recovery.gd`,
  `tools/run_preflight.py`, `tools/godot_project_check.py`,
  `tests/test_godot_project_check.py`, `tests/test_build_integrity_preflight.py`,
  `data/richmond_free_drive.json`, `gis_pilot_stream.gd`,
  `tools/overpass_structure_pilot.gd`, `tools/downtown_expressway_cap.gd`,
  `tools/wire_freeway_corridors.gd` and `tools/build_gps_graph.py`.

## Water `light_scale` wiring

- `james_water_shader.gd` keeps the shader uniform `light_scale = 1.0`. The
  only shader code change in this candidate is the four-line foam correction
  from `95c461c`.
- New static helpers in `james_water_shader.gd`:
  - `light_scale_for_darkness(darkness)`: `1.0` at day, `0.22` at night,
    linear in `DayNightCycle.darkness_factor`.
  - `day_night_darkness(host)`: reads the existing `DayNightCycle` node
    (name `DayNightCycle`). It returns `0.0` when the cycle is missing or
    disabled.
  - `sync_day_night(mat, host)`: writes the `light_scale` shader parameter.
- `james_open_world.gd`, `quarry_spring.gd` and `tools/rocketts_terminal.gd`
  call `sync_day_night` each frame next to `sync_clock`. The standalone
  `james_river.gd` preview has no `DayNightCycle` and keeps `1.0`.
- Default daytime visuals are unchanged: with no `DayNightCycle`, or with it
  disabled, `light_scale` stays `1.0`. The afternoon preset (13.5 h) also
  gives `1.0`. Dusk (18.75 h) gives about `0.61` (handoff target ~0.55) and
  night (22.5 h) gives `0.22`.
- `tools/verify_unified_river_deep.gd` now drives the real `DayNightCycle`
  for its day/dusk/night captures when the node is present. The direct
  shader fallback stays for maps without it.

## Deterministic checks run on this candidate

These are source-level checks. They do not prove that the live cooked map works.

| Check | Result |
| --- | --- |
| `tools/test_river_day_night.gd` (headless) | 7/7 passed: no cycle, disabled cycle, afternoon, dusk, night, baseline restore, mapping endpoints |
| `test_day_night_cycle.gd` (headless) | passed (`DAY_NIGHT_TESTS_PASSED checks=all`) |
| `verify_day_night_audio_integration.gd` (headless) | 14 checks, 0 failures |
| `test_pilot_save_integrity.gd` (headless) | 53/53 passed |
| `test_pilot_recovery.gd` (headless) | 97/97 passed |
| Python unit tests: project check, build preflight, quality gate, freeway crossing diagnostics, GPS graph connectivity | 75 tests, OK, 5 skipped (real-map checks need local data) |
| `godot_project_check.py --project godot/station_trial` | exit 0, 0 problems; missing local assets are expected warnings |
| Godot `--check-only` on changed scripts | `james_water_shader.gd`, `quarry_spring.gd`, `day_night_cycle.gd`, `tools/rocketts_terminal.gd`, `tools/verify_unified_river_deep.gd`, `tools/test_river_day_night.gd`, river tool scripts: exit 0 |
| Godot `--check-only` on `james_open_world.gd` / `james_river.gd` | exit 1 only because `res://assets/ren/ren.glb` is not imported in this isolated worktree; `james_open_world.gd` parses clean with a temporary stub for that preload. Same `ren.glb` error on `e511262` |
| Godot `--check-only` on `free_drive.gd`, `assemble_free_drive.gd` | exit 1 only from missing local generated assets; same on `e511262` |
| `run_preflight.py` in this isolated worktree | not valid here: missing local GPS graph, launchers and `tools/export_road_chunk_collisions.gd` in HEAD; same as `e511262` |

## Local verification checklist

Run these steps on a machine with the local cooked city, a display/GPU and the
local generated assets. Use an independent copy of the cooked scene. Do not
edit shared assets in place. Steps 1 to 4 are the freeway checklist from
`docs/Day_One_Combined_Freeways.md`, kept here so this candidate has one list.

1. **Record the source scene hash and copy the cooked scene.**
   - Work in the local full checkout, not this isolated worktree.
   - Take `godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn`
     as the source copy.
   - Record its SHA-256 before and after the steps. The source file must not
     change.

2. **Wire an independent copy with `wire_freeway_corridors.gd`.**
   - Run:
     `godot --headless --path godot/station_trial --script res://tools/wire_freeway_corridors.gd -- <copy-src.tscn> <copy-wired.tscn>`
   - Expect `WIRE_FREEWAYS_DONE added=2`.
   - Run the tool again with the wired copy as input to a second output.
     Expect `WIRE_FREEWAYS_DONE added=0` and identical bytes.
   - A missing anchor must stop the tool with exit code 2 or 3 and write no
     output file.

3. **Verify the wired copy in Godot (GPU).**
   - Run:
     `godot --path godot/station_trial --script res://tools/verify_integrated_freeways.gd -- <path-to-copy-wired.tscn>`
   - Expect `overall_pass: true`, `generation free_drive_f79f3ddfd1a21456`,
     both auto-built freeway nodes, VA-195 EB/WB drives, I-95 SB under Broad
     St, both cap surfaces, streaming and day/night present.
   - Note: the tool writes its report to a hardcoded local folder
     (`...\Day-One-Freeways\reports\integrated_freeways_verification.json`),
     not into the clone. Copy it to the local report folder if needed.
   - Run the street completion verifier on the same copy:
     `RVA_FREE_DRIVE_TEST_SCENE=<path-to-copy-wired.tscn> godot --path godot/station_trial --script res://tools/verify_street_completion.gd`
     Confirm the overpass exception counts only covered probes and missing
     structures stay flagged.
   - Run `verify_downtown_expressway_cap.gd` and
     `verify_sheppard_i195_underpass.gd` in the local checkout after the wired
     scene is installed at the expected local scene path.

4. **Verify the river, rapids and water lighting (GPU).**
   - Run `tools/verify_unified_river_deep.gd` in `after` mode against the
     wired copy scene:
     `godot --path godot/station_trial --rendering-driver opengl3 --resolution 1280x720 --script res://tools/verify_unified_river_deep.gd -- after <out_dir>`
   - Confirm no water seam or flicker at Quarry Spring and the z=990 junction,
     Belle Isle rapids whitewater is present, and the shoreline and bridges
     match the saved seam and flyover frames.
   - Confirm the `tod_*_day.png`, `tod_*_dusk.png` and `tod_*_night.png`
     captures get darker in order and the river stays turquoise in daylight.
   - Confirm the `KAYAK_AUDIT` and `BOUNDARY` lines match the pre-merge
     values: `shore_info` is invalid outside `x in [-3030, -540]`, the dock
     launch and land points are unchanged, and the bridge collision ray hits.
   - In the live scene, open the day/night control (F6 menu or
     `RVA_TIME_OF_DAY=night` with `RVA_DAY_NIGHT_ENABLED=1`) and compare the
     river at afternoon, dusk and night. The river must dim with the rest of
     the city and come back to the authored daytime look on baseline.
   - Confirm pause, settings, save/load, GPS routing, landmarks and freeways
     still load with the river merged.

5. **Refresh the build fingerprint after the wired scene is accepted.**
   - Put the accepted wired scene into the local checkout only.
   - Update the scene hash pin in `integration.json`:
     `sha256["assets/rva_gis/pilot/richmond_free_drive.tscn"]`.
     Keep `generation` as `free_drive_f79f3ddfd1a21456` unless the scene
     metadata changed, and keep the GPS graph hash if the graph did not change.
   - Regenerate the GPS audit report so its scene hash matches:
     `python tools/audit_gps_connectivity.py --out reports/gps_connectivity_report.json`
   - Run `python alpha_inputs.py` to check the pins.
   - Run `python tools/run_preflight.py --root <local-checkout> --out <dir>`.
     Confirm `preflight-validate.json` is valid and record the new
     `release-manifest.json` and `fingerprint.json`.
   - Run `godot --path godot/station_trial --script res://tools/verify_integrated_freeways.gd`
     without an argument in the local checkout to confirm the installed scene
     still passes.

Source-level tests cannot verify the live cooked map. Steps 2 to 5 need the
local cooked city and GPU, and they were not run for this candidate.
