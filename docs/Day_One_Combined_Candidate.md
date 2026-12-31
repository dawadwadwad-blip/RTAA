# Day One Combined Candidate (`integration/day-one-combined-candidate`)

This candidate combines the Day One build-integrity branch with the combined
landmark staging branch. It is isolated from Day One Alpha and `main`.

## Inputs

- Base: `integration/day-one-build-integrity` at `859172a`. This includes the
  Day One save-integrity recovery work (`a92777e`, `09f742d`), the unified
  pause/audio/day-night integration (`ddaf3d6`), the build-integrity preflight
  tool (`fa0e095`) and the strengthened project check (`ca4519e`, `859172a`).
- Merged branch: `integration/deferred-landmark-staging` at `9690aee`. This
  includes Monumental Church (`224530979`), Wickham House (`224601769`), the
  reusable `InteriorVisibilityController`, the staged cell job/stale-owner
  guard updates, and the read-only I-95-under-Broad freeway crossing
  diagnostic tool.

## Integration result

- The merge of `9690aee` into `859172a` had no textual conflicts.
- Save integrity and recovery are unchanged from `859172a`:
  `pilot_session.gd`, `pilot_recovery.gd` and `test_pilot_save_integrity.gd`
  have no diff against the base.
- The strengthened preflight and project check are unchanged from `859172a`:
  `tools/run_preflight.py`, `tools/godot_project_check.py`,
  `tests/test_build_integrity_preflight.py` and
  `tests/test_godot_project_check.py` have no diff against the base.
- `vcu_health_campus.gd` now mounts `MonumentalChurchStreamer_224530979` and
  `WickhamHouseStreamer_224601769` for their GIS footprints. All other campus
  buildings are unchanged.
- Interior culling is opt-in. `InteriorVisibilityController.enabled`,
  `WickhamHouseStreamer.enable_visibility_culling` and
  `MonumentalChurchStreamer.interior_visibility_enabled` default to `false`.
  Turn it on with the streamer export or with
  `set_visibility_culling_enabled(true)` / `set_interior_visibility_enabled(true)`.
  The culling verifier (`verify_monumental_full_city.gd`) checks the default
  and enables culling explicitly before its culling checks.

## Deferred work

- Freeway integration is deferred until its separate candidate is ready. Only
  the read-only diagnostic tool from `9690aee` is included; no freeway
  gameplay or geometry is integrated.
- River integration is deferred until its separate candidate is ready. Nothing
  from a river branch is included.

## Deterministic checks run on this candidate

| Check | Result |
| --- | --- |
| `python -m unittest tests.test_godot_project_check tests.test_build_integrity_preflight tests.test_quality_gate tests.test_freeway_crossing_diagnostics` | 46 passed (15 project check, 6 preflight, 12 quality gate, 13 freeway diagnostics) |
| `godot --headless --path godot/station_trial --script res://tools/test_pilot_save_integrity.gd` | 53/53 passed |
| `godot --headless --path godot/station_trial --script res://tools/test_pilot_recovery.gd` | 97/97 passed |
| `python tools/godot_project_check.py` | exit 0, `problem_count` 0 |
| Godot `--check-only` on the edited scripts | exit 0 for all 5 |

## Requires local cooked-city verification

The cooked city scene, GPS graph, launchers and generated assets are local and
not in a clean checkout. These checks need a machine with the local cooked
city assets and a display/GPU, and they did not run for this candidate:

- `godot --path godot/station_trial --script res://tools/verify_interior_visibility.gd`
  (full cooked `richmond_free_drive.tscn`; confirms culling ON/OFF, portals,
  restore on unload, and matched screenshots)
- `godot --path godot/station_trial --script res://tools/verify_monumental_full_city.gd`
  (live cooked city: East Broad Street terrain, raycasts, culling opt-in and
  explicit enable, pause/resume, teleport unload, 3x reload, optional
  `-- --capture` screenshots)
- `godot --path godot/station_trial --script res://tools/verify_monumental_cold_warm.gd`
  (cooked city mount hook plus cold/warm attach)
- `godot --path godot/station_trial --script res://tools/verify_wickham_full_city.gd`
  (Wickham House in the cooked city)
- `godot --path godot/station_trial --script res://tools/verify_wickham_integration.gd`
  (Wickham House integration and attach timing; GPU run)
- `godot --path godot/station_trial --script res://tools/verify_wickham_house.gd`
  (standalone interior checks; headless is possible on a machine with the
  local generated `assets/ren/ren.glb`)
- `godot --path godot/station_trial --script res://tools/bench_monumental_church.gd`,
  `bench_wickham_house.gd`, `bench_wickham_ab.gd`,
  `verify_streaming_priority.gd` and `capture_acceptance_clip.gd`
  (GPU benchmarks and staged-cell visual acceptance)
- `python tools/run_preflight.py --out <dir>` in the full local checkout.
  In this isolated worktree it exits 1 for missing local inputs only:
  `tools/export_road_chunk_collisions.gd` in HEAD, the generated GPS graph,
  and the `Play-Current-Richmond.cmd` / `Play-Richmond-Free-Drive.cmd`
  launchers. The base branch `859172a` gives the same result.
- `godot --path godot/station_trial --script res://tools/verify_pilot_recovery.gd`
  and the full `alpha_test.py` entry point (need local assets and a display).

Run these against the local cooked city before promoting this candidate.
