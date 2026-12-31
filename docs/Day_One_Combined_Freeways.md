# Day One Combined Freeways (`integration/day-one-combined-freeways`)

This candidate adds the freeway work to the Day One combined candidate. It is
isolated from Day One Alpha, shared assets and `main`. River integration is
deferred to a separate merge.

## Inputs

- Base: `integration/day-one-combined-candidate` at `04aae70`. This keeps Day
  One save recovery, the build-integrity preflight, the Monumental Church and
  Wickham House interiors, GPS, staged streaming and day/night.
- Merged branch: `integration/day-one-freeways` at `b34d8c1`.

## Merge result

- The merge of `b34d8c1` into `04aae70` had no text conflicts.
- Both freeway builders are present:
  `godot/station_trial/tools/overpass_structure_pilot.gd` and
  `godot/station_trial/tools/downtown_expressway_cap.gd`.
- The targeted cooked-scene wiring tool is present:
  `godot/station_trial/tools/wire_freeway_corridors.gd`.
- `assemble_free_drive.gd` wires both `OverpassStructurePilot` and
  `DowntownExpresswayCap` into the corridor map.
- `verify_street_completion.gd` keeps the overpass exception gate. It accepts
  only probes covered by an existing overpass structure.
- `verify_integrated_freeways.gd` accepts a scene path as its first user
  argument. `verify_street_completion.gd` reads the optional
  `RVA_FREE_DRIVE_TEST_SCENE` environment variable.
- These files have no diff against `04aae70`: `pilot_session.gd`,
  `pilot_recovery.gd`, `day_night_cycle.gd`, `environmental_ambience.gd`,
  `test_pilot_save_integrity.gd`, `test_pilot_recovery.gd`,
  `tools/run_preflight.py`, `tools/godot_project_check.py`,
  `tests/test_godot_project_check.py`, `tests/test_build_integrity_preflight.py`,
  `data/richmond_free_drive.json`, `gis_pilot_stream.gd`,
  `vcu_health_campus.gd` and `tools/build_gps_graph.py`.

## Deterministic checks run on this candidate

These are source-level checks. They do not prove that the live cooked map works.

| Check | Result |
| --- | --- |
| Python unit tests: project check, build preflight, quality gate, freeway crossing diagnostics, GPS graph connectivity | 75 passed, 5 skipped (real-map checks need local data) |
| `test_pilot_save_integrity.gd` (headless) | 53/53 passed |
| `test_pilot_recovery.gd` (headless) | 97/97 passed |
| `godot_project_check.py` | exit 0, 0 problems; new freeway references are local-dependency or generated-asset warnings |
| Godot `--check-only` on 21 changed or preserved scripts | 19 exit 0; `assemble_free_drive.gd` and `pilot_session.gd` exit 1 only because local generated assets are absent (`shockoe_materials/*.tres`, cooked scene). `04aae70` gives the same result |
| `wire_freeway_corridors.gd` on a synthetic scene copy with both anchors | first run `added=2`, second run `added=0`, outputs identical bytes |
| `run_preflight.py` in this isolated worktree | not valid here: missing local GPS graph, launchers and `tools/export_road_chunk_collisions.gd` in HEAD; same as `04aae70` |

## Local verification checklist

Run these steps on a machine with the local cooked city, a display/GPU and the
local generated assets. Use an independent copy of the cooked scene. Do not
edit shared assets in place.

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
   - Check the wired copy has the `OverpassStructurePilot` and
     `DowntownExpresswayCap` nodes and both script `ext_resource` entries.
   - Run the tool again with the wired copy as input to a second output.
     Expect `WIRE_FREEWAYS_DONE added=0` and identical bytes.
   - A missing anchor must stop the tool with exit code 2 or 3 and write no
     output file.

3. **Verify the wired copy in Godot (GPU).**
   - Run:
     `godot --path godot/station_trial --script res://tools/verify_integrated_freeways.gd -- <path-to-copy-wired.tscn>`
   - Expect `overall_pass: true`, `generation free_drive_f79f3ddfd1a21456`,
     both auto-built nodes (`4` overpasses, `2` caps), VA-195 EB/WB drives,
     I-95 SB under Broad St, both cap surfaces, streaming and day/night present.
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

4. **Refresh the build fingerprint after the wired scene is accepted.**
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
     `release-manifest.json` and `fingerprint.json`. Note that the preflight
     fingerprint seals the GPS graph, scene generation tag and cooked chunks;
     the scene file hash pin lives in `integration.json`.
   - Run `godot --path godot/station_trial --script res://tools/verify_integrated_freeways.gd`
     without an argument in the local checkout to confirm the installed scene
     still passes.

Source-level tests cannot verify the live cooked map. Steps 2 to 4 need the
local cooked city and GPU, and they were not run for this candidate.
