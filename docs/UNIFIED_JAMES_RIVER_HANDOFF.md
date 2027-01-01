# Unified James River — Handoff Note (`feat/unified-james-river`)

**Branch:** `feat/unified-james-river`  
**Worktree:** `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Unified-James-River`  
**Base commit:** `53f8c54` (`checkpoint/the-pilot-20261230`)  
**Commits:**
- `74eaa51` — Unify James River water shader and extend continuous east bend to Rocketts
- `547e1e8` — Blend east-bend wave/flow/foam seamlessly at z=990, add `light_scale`, and add deep flyover verification

## Visual & Performance Summary (Intel Arc 140V, Godot 4.7.2 `gl_compatibility`, 1280×720)
- **Artistic standard:** Crystal-clear turquoise Belle Isle water shared across Belle Isle, Quarry Spring (`y = 15.08 m`), the extended east bend (`0.85 m → 0.64 m`), Rocketts Landing (`z = 990..4150`), and the standalone river preview (`james_river.gd`).
- **Uncapped 120-sample route benchmark** (V-sync disabled, `Engine.max_fps = 0`):
  - Before (`RTAA-EastMain` baseline): mean `11.46 ms`, p50 `7.85 ms`, p95 `31.64 ms`, p99 `45.72 ms`, max `50.64 ms`
  - After (`feat/unified-james-river`): mean `12.03 ms`, p50 `8.09 ms`, p95 `33.01 ms`, p99 `54.48 ms`, max `60.00 ms` (**+0.57 ms mean / +0.24 ms median**)
- **Seam stability (static hold, 2 frames apart):**
  - `seam1_quarry_low`: `avg_diff = 0.0044`, `0.43%` changed
  - `seam2_z990_low`: `avg_diff = 0.0009`, `0.25%` changed
  - `seam2_z990_east_bank`: `avg_diff = 0.0001`, `0.04%` changed
- **Flyover video:** `outputs\river-unify\james_river_flyover_36s.mp4` (360 frames @ 10 fps = 36 s, H.264 `yuv420p`)

## Known Follow-Ups (Intentional Scope Boundaries)
1. **`light_scale` not yet wired to `DayNightCycle`:** `godot/station_trial/james_water_shader.gd` exposes `uniform float light_scale = 1.0` (verified at `1.0` day / `0.55` dusk / `0.22` night), and preserves the default daytime turquoise Belle Isle appearance untouched. Connecting `light_scale` to the integrated `DayNightCycle` was follow-up integration work. It is now wired in `integration/day-one-combined-river` (`docs/Day_One_Combined_River.md`).
2. **Eastern water reach is visually continuous but not yet kayak-accessible:** The new cubic Bezier east-bend extension (`x = -250` to Rocketts Landing `z = 990`) closes the visual gap with zero seam or flicker, while existing kayaking and water-interaction boundaries (`shore_info` clamping to `x ∈ [-3030, -540]`, `DOCKS`, and turn-around prompt at `x <= -3029` / `x >= -541`) remain intentionally unchanged.

## Combined Candidate Foam Correction (`95c461c`)
- `integration/day-one-combined-river` merges `a3246b0` and then applies the
  four-line gentle-slope foam correction from `feat/belle-isle-rapids` at
  `95c461c` in `godot/station_trial/james_water_shader.gd`.
- Applied lines: `steep_drop = smoothstep(0.14, 0.52, f_drop)`; `rapid_foam`
  with `smoothstep(0.45, 1.80, speed_mag)` and gentle-slope damping
  `mix(0.42, 1.0, max(steep_drop, f_chute))`; `drop_foam` gated by
  `steep_drop` with onset `smoothstep(0.42, 0.78, ...)`; `flow_streaks` gated
  by `smoothstep(0.85, 1.85, speed_mag)` and
  `smoothstep(0.32, 0.75, f_accel)`.
- The `DayNightCycle` bridge in the same file is kept unchanged.
- The final river/rapids input commit `3a3d88b` only updates this handoff and
  adds the playtest checklist; no code changes from it are needed. The three
  live playtest items (matched performance run, fresh integrated video,
  drops-versus-pools visual check) are still open and need the local cooked
  city and GPU. They are listed in `3a3d88b` and summarized in
  `docs/Day_One_Combined_River.md`.

## Untouched Branches / Assets
- `integration/day-one-alpha` (`Day-One-Alpha`), `feat/save-integrity` (`RTAA-EastMain`), `main`, and shared cooked assets (`assets/rva_gis`) were left unmodified.
