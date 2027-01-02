# Richmond Street Signage Kit (`art/richmond-street-signage`)

Standalone, reference-backed visual kit and verified Church Hill / Shockoe Bottom pilot candidate for **RTAA** (`RVA: Aggressive Altruism`).

## Branch Isolation
- **Branch**: `art/richmond-street-signage` (isolated worktree `Richmond-Street-Signage`)
- **Base commit**: `2df4836` (`integration/pilot-ua3`)
- **Unified build status**: Unchanged. Neither `integration/pilot-unified-alpha` nor `integration/pilot-ua3` was modified, and no existing road network or cooked city assets were altered.

## Contents
- `godot/station_trial/assets/richmond_street_signage/richmond_street_signage_kit.gd` — Reusable batched low-poly builder (`build_from_json()`, `set_night_factor()`, `stats`).
- `godot/station_trial/assets/richmond_street_signage/textures/`
  - `atlas_sign_faces.png` (`2048x2048`) — Crisp text atlas baked offline using project fonts (`BarlowCondensed-SemiBold.ttf`, `BarlowCondensed-Medium.ttf`).
  - `atlas_sign_faces_emissive.png` (`2048x2048`) — Retroreflective ASTM Type IV night emissive mask.
  - `atlas_sign_hardware.png` (`512x512`) — Shared trim sheet (galvanized steel, extruded aluminum, cast iron, brass/gold trim).
- `godot/station_trial/assets/richmond_street_signage/atlas_uv_map.json` — Atlas UV coordinates keyed by sign identifier.
- `godot/station_trial/assets/richmond_street_signage/pilot_source_extract.json` — Connected Shockoe Bottom / Church Hill subset (`23` junctions, `180` edges, `4` freeway ways).
- `godot/station_trial/assets/richmond_street_signage/pilot_placements.json` — Verified placements (`37` assemblies total, `0` invented names, `skipped_uncertain: 0`).
- `godot/station_trial/tools/bake_richmond_signage_kit.gd` — Offline baker script (zero external Python dependency; runs directly in Godot 4.7.2).
- `godot/station_trial/tools/verify_richmond_street_signage.gd` — Standalone daylight/night verification and capture harness.
- `godot/docs/richmond_street_signage/metrics.json` — Exact kit stats and measured rendering deltas.
- `godot/docs/richmond_street_signage/captures/` — Eight `1280x720` captures covering Wilson walking (`1.62 m` eye, `60°` FOV) and SUAV driving (`2.35 m`, `68°` FOV) views in daylight and night.

## Verified Data Sources
- `street_completion_inputs.json` (`19,324` edges, `2,547` junctions) — Street names, approaches, directions, and widths.
- `rva_gps_graph.json` (`rva-gps-graph/1`, `expanded_scene`, `gen=free_drive_f79f3ddfd1a21456`) — Cross-check reference.
- `i95_corridor_extended_route.json` (`rva-i95-corridor-extended/1`) — Verified I-95 (`38232910`, `45088311`) and ramp (`38232901`, `38232909`) alignments.
- No street names were invented; `Unnamed public street` segments were excluded. Minimum road clearance is `3.35 m` for street-name assemblies (`1.25 m` curb setback for R6-1 one-way signs, `2.4 m` for historic wayfinding totems/blades).

## Measured Rendering Cost (Intel Arc 140V, GL Compatibility, 1280x720)
- **Geometry**: `37` assemblies (`23` street-name, `7` ONE WAY, `5` historic wayfinding, `2` freeway directional) totaling `2,760` triangles (`2,520` hardware, `240` sign faces).
- **Batching**: `2` `ArrayMesh` nodes / `2` shared materials (down from an estimated `196` unbatched draw calls, a `99.0%` reduction).
- **Incremental frame cost** (including directional shadow passes on hardware only):
  - Baseline: `15` draw calls, `15` objects, `3,610` primitives, `16.64 ms` avg frame time.
  - With signage: `21` draw calls (`+6`), `21` objects (`+6`), `16,450` primitives (`+12,840`), `16.66 ms` avg frame time (`+0.02 ms`).

## Daylight & Night Readability Captures
- `wilson_intersection_day.png` / `wilson_intersection_night.png` — Wilson walking camera (`1.62 m` eye, `60°` FOV) at E Franklin St & N 23rd St.
- `suav_oneway_day.png` / `suav_oneway_night.png` — SUAV driving camera (`2.35 m`, `68°` FOV) approaching East Cary St R6-1 ONE WAY sign.
- `wilson_historic_wayfinding_day.png` — Wilson walking camera at Church Hill historic wayfinding totem.
- `suav_freeway_directional_day.png` / `suav_freeway_directional_night.png` — SUAV driving camera approaching I-95 Exit 74C Broad St overhead gantry.
- `pilot_overview_day.png` — Elevated corridor overview.
