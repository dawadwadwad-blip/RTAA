# Richmond Street Signage — Validation Candidate Report

Branch: `validation/richmond-street-signage-candidate` (worktree `RVA-StreetSignage-Validation`)
Base: latest verified playable checkpoint `integration/pilot-ua3` (`2df4836`), plus the visually approved signage kit `2abbc23` (`art/richmond-street-signage`).
The approved kit art, textures and placement authoring were not redesigned. No road geometry, shared cooked asset, active integration worktree or approved launcher was modified.

## 1. Candidate contents

- Independent copy of the cooked Richmond city assets (`godot/station_trial/assets/rva_gis/...`, copied from `Pilot-UA3`, ignored by git).
- Approved kit files unchanged under `godot/station_trial/assets/richmond_street_signage/`.
- Mounted pilot data: `pilot_placements_corrected.json` (34 live-verified assemblies with baked `ground_y`).
- Expansion data: `expansion/index.json` + 7 `chunk_*.json` files (13 assemblies on a 252 m grid).
- Runtime: `godot/station_trial/tools/richmond_signage_runtime.gd`, hooked into `free_drive.gd` with a minimal addition after `day_night.setup`.
- Pipeline, probes and verification tools under `tools/` and `godot/station_trial/tools/`.
- Reports and artifacts under `reports/signage_pilot/`.

## 2. Pilot placement (37 approved assemblies)

| Type | Approved | Mounted | Rejected |
| --- | ---: | ---: | ---: |
| Street-name assemblies | 23 | 20 | 3 |
| One-way signs | 7 | 7 | 0 |
| Historic signs | 5 | 5 | 0 |
| Freeway signs | 2 | 2 (deck gantries) | 0 |
| **Total** | **37** | **34** | **3** |

Rejected as duplicates of existing corridor signage (not removed or moved by this candidate):

- `49614001` — duplicate of existing 21st St corridor sign at about (-296.16, 17.98).
- `49615892` — duplicate of existing 19th St corridor sign at about (-454.38, -109.12).
- `49615895` — duplicate of existing 18th St corridor sign at about (-533.28, -172.24).

### Live placement verification

- Collision probes were run inside the cooked city (`richmond_free_drive.tscn`): `live_geometry_probe.json`, `clearance_probe.json`, `freeway_probe.json`, `freeway_final_probe.json`, `clearance_probe_expansion.json`.
- `validate_signage_live.gd`: **47/47 passed** (34 pilot + 13 expansion). Each record checks sidewalk footprint/base contact, no building or prop obstruction, no road overlap, no pairwise overlap, freeway legs on the same deck layer, facing traffic, and overhead clearance. See `live_validation.json`.
- `refine_signage_footprint.gd` moved 5 pilot posts by **0.25–3.50 m** after a live check found footprint-edge overlap with the sidewalk edge. Final positions are in `pilot_placements_corrected.json`; the five moves are recorded in `footprint_refinement.json`.
- `ground_y` is baked from live collision for every mounted assembly. No floating posts or buried bases remain in the final validation pass.

### Freeway signs

Both approved freeway panels are mounted as deck-mounted `overhead_gantry` structures at individually verified points:

| ID | Route / way | Position XZ | Ground Y | Yaw | Span | Panel clearance |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| `fw_i95_broad_exit_74c` | I-95 northbound, way `45088311` | (-731.0, -290.8) | 26.574 | -2.86° | 11.0 m | 5.4 m |
| `fw_va195_shockoe_approach` | VA 195 eastbound, way `175298361` | (-968.0, -192.5) | 28.593 | -122.74° | 8.0 m | 5.4 m |

Both gantry leg pairs sit on the same deck layer (layer 16) and the live checks confirm 5.4 m overhead clearance and correct facing toward traffic. The original roadside placements were not viable on the elevated decks, so the type was changed to the kit's approved gantry assembly.

### Sign content accuracy

- **Street names and N/S prefixes:** generated only from verified junction street names and the approved 20-name atlas. Junctions with ambiguous N/S prefixes, 1 or 3 street names, non-atlas names, inconsistent edge direction, no clear sidewalk, or duplicate nearby street pairs were rejected rather than guessed.
- **One-way arrows:** the 7 pilot one-way signs use verified edge travel direction; the arrow atlas key is selected from that direction.
- **Historic signs:** 5 individually verified locations (Church Hill / Shockoe corridor), not expanded automatically.
- **Freeway directions:** both panels face verified traffic direction on the correct route way. **Limitation:** the approved I-95 panel art reads "EXIT 74C / E Broad St / Downtown Expwy". The current GPS graph and existing city gantries show EXIT 74A Downtown Expwy / VA 195 / I-95 North and EXIT 74B Franklin St, and no 74C exit is present on the verified I-95 northbound way. The approved exit number/name and its ordering between the existing 74A and 74B gantries are **not confirmed** against current road/GPS data. The panel art was preserved because the brief required using the approved kit without redesign.

## 3. Runtime implementation

`godot/station_trial/tools/richmond_signage_runtime.gd`:

- Loads the pilot chunk and 7 expansion chunks by player focus (load radius 430 m, unload radius 560 m). One kit node is built per chunk with **2 meshes** (shared hardware mesh + shared face mesh), preserving the kit's two-mesh batching.
- Shares one hardware material and one face material across all chunks, using the approved 2K textures once instead of duplicating per chunk. The runtime override is applied after the kit builds its node; the kit source is unchanged.
- **Rendering fix:** the approved kit face quads use CCW winding and were back-face culled in Godot 4.7 GL Compatibility, producing blank sign faces. The runtime sets `cull_mode = CULL_DISABLED` on the shared face material. Text renders correctly day and night; the approved kit source still has the original winding.
- Night appearance follows `DayNightCycle.darkness_factor`: face emission energy is 0.05 in daylight and 1.15 at night, using the kit's approved emissive atlas/mask.
- `RVA_SIGNAGE_ENABLED=0` disables the runtime for A/B testing and gameplay.

Runtime check (`verify_signage_runtime.gd`, `runtime_check.json`): all 8 chunks / 47 assemblies build; pilot 34 assemblies = 2 meshes, 2532 triangles (hardware 2316, face 216); batched draw calls 2 vs 178 unbatched estimate (98.9% reduction); night/day emission 1.15 / 0.05; far chunks unload; expansion chunks load near their focus.

## 4. Matched screenshots and gameplay clip

- `captures/captures_manifest.json` records 7 views, each captured at day (13:30) and night (22:30), 1280x720 on Intel Arc 140V GL Compatibility:
  1. `pilot_main_n20` — street blade "N 20th ST / E MAIN ST" (6.69 m camera distance)
  2. `pilot_church_hill_totem` — historic totem (6.16 m)
  3. `pilot_oneway_cary` — ONE WAY right-arrow sign (5.15 m)
  4. `pilot_shockoe_blade` — Shockoe historic blade (5.72 m)
  5. `expansion_grace_n18` — expansion E Grace / N 18th blade (6.67 m)
  6. `pilot_i95_broad_exit_74c` — I-95 deck gantry (22.1 m)
  7. `pilot_va195_shockoe_approach` — VA 195 deck gantry (18.1 m)
- All 7 day/night pairs were inspected. Street names, ONE WAY arrows, historic totems and freeway panels are readable at normal gameplay distances; night faces are emissive and readable. The I-95 and VA 195 gantries show clear space under the panels and legs on the deck.
- Gameplay clip: `signage_clip.mp4` (30 fps, 1280x720, 26 s) — continuous drive on E Main (day 8 s, night 8 s) and walk on E Franklin sidewalk (day 5 s, night 5 s), rendered by `capture_signage_clip.gd` with deterministic 2-physics-tick frames. `clip_manifest.json` records frame counts, positions, loaded chunks and night factors. Traffic was disabled (`RVA_TRAFFIC_TRIAL=0`) for deterministic corridor testing.

## 5. Continuous drive and walk verification

`verify_signage_corridor.gd` (headless physics verification, results in `corridor_verification.json`):

| Phase | Route | Distance | Signs observed | Result |
| --- | --- | ---: | ---: | --- |
| `drive_day` | E Main, 29 route points, max speed 15.2 m/s | 801.4 m | 5 within range (nearest 9.0 m) | passed, 0 failures |
| `drive_night` | same route, night factor 1.0 | 801.4 m | 5 within range (nearest 9.0 m) | passed, 0 failures |
| `walk_day` | E Franklin sidewalk, 4 waypoints | 107.5 m | 3 | passed, 0 failures, 0 stuck ticks |
| `walk_night` | same route, night factor 1.0 | 107.5 m | 3 | passed, 0 failures, 0 stuck ticks |

Streaming stayed settled (`max_stream_pending = 0`) and the pilot chunk stayed loaded through all four phases. No obstruction to walking or driving was found along the tested routes.

## 6. Benchmark — Intel Arc 140V, GL Compatibility

Method (`benchmark_signage.gd`): rendered run at 1280x720, GL Compatibility, V-sync disabled (`vsync_mode=0`), `engine.max_fps=0`, fixed E Main/N20 viewpoint, HUD hidden in both conditions, streaming settled (90 stable frames), 90 warmup frames, 600 measured frames. Enabled run measured enabled, disabled-by-toggle (same process), and enabled repeat. A second process ran with `RVA_SIGNAGE_ENABLED=0` for fresh-start memory comparison. Full data: `benchmark_enabled.json`, `benchmark_disabled.json`, `benchmark_summary.json`.

Environment confirmed in both runs: `Intel(R) Arc(TM) 140V GPU (16GB)`, renderer `gl_compatibility`, vsync disabled, max FPS 0.

| Metric | Enabled | Disabled (same process toggle) | Disabled (separate process) |
| --- | ---: | ---: | ---: |
| Frame time p50 | 7.38 ms | 7.13 ms | 6.60 ms |
| Frame time p95 | 31.79 ms | 31.32 ms | 26.74 ms |
| Frame time p99 | 33.72 ms | 33.47 ms | 33.14 ms |
| Frame time mean | 10.58 ms | 10.45 ms | 9.44 ms |
| Draw calls p50 | 569 | 561 | 561 |
| Primitives p50 | 4,413,238 | 4,401,258 | 4,401,258 |
| Static memory max | 1023.59 MB | 1023.61 MB | 1021.04 MB |
| Texture memory max | 684.00 MB | 684.00 MB | 638.21 MB |
| Video memory max | 1134.13 MB | 1134.13 MB | 1088.05 MB |

Same-process enabled-minus-disabled deltas: p50 **+0.25 ms** (+0.12 ms on enabled repeat), p95 **+0.47 ms** (-0.31 ms on repeat), p99 **+0.25 ms**, mean **+0.13 ms**, draw calls **+8**, primitives **+11,980**. Separate-process deltas (enabled vs disabled runtime): p50 +0.78 ms, p95 +5.05 ms, p99 +0.58 ms, draw calls +8, primitives +11,980, static +2.55 MB, texture +45.79 MB, video +46.08 MB.

Notes:

- The primary frame-time comparison is the same-process toggle; separate processes include run-to-run machine load variation. Periodic ~31 ms frames appear in both conditions (background machine load / compositor pacing), affecting p95/p99.
- At the fixed viewpoint, 6 chunks (44 assemblies: 34 pilot + 10 expansion; 3452 triangles) are resident and expected to build 12 draw calls (2 per chunk). 4 of the 6 chunk sign-mesh pairs are inside the camera frustum, so rendered draw calls rise by 8 — exactly 2 per visible chunk. This preserves two-mesh batching.
- Fresh start memory overhead is about **2.55 MB static**, **45.79 MB texture**, **46.08 MB video** (the three shared 2K kit textures are loaded once and shared by all chunks).

## 7. Expansion pipeline and coverage

Data-driven pipeline `tools/richmond_signage_placement.py` uses the verified GIS junction/street inputs (`street_completion_inputs.json`) and the approved 20-name atlas. It rejects ambiguous locations instead of guessing. Stages: `pilot`, `expansion-candidates`, `expansion-final`, `apply-refinement`, `bake-ground`.

- **14 eligible candidate junctions → 13 accepted street assemblies across 7 chunks** (chunk-local JSON files; load/unload by focus; 252 m chunk grid).
- One candidate was rejected during live refinement as a duplicate street pair (`49612661`, within 18 m of `5515350462`).
- **287 candidate junctions rejected** (`rejection_report.json`):
  - 224 — street name not in approved atlas
  - 41 — junction has 1 or 3 street names instead of 2
  - 21 — ambiguous N/S prefix for a numbered/paired street
  - 1 — duplicate street pair within 18 m
- Expansion adds **street-name assemblies only**. Historic and freeway signs remain limited to their 5 + 2 individually verified pilot locations.
- Annotated coverage map: `coverage_map.png` (full cooked city extent with atlas-name streets, pilot corridor, 7 expansion chunks, accepted/rejected junctions, legend and stats; inset shows pilot corridor, both freeway gantries and chunk bounds). Data summary: `coverage_summary.json`.

## 8. Re-run commands (from `RVA-StreetSignage-Validation/`)

```bash
PY=../.tools/rva-gis-python/Scripts/python.exe
GODOT=../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe

# Placement data + reports (stages as needed; do not overwrite approved kit source)
$PY tools/richmond_signage_placement.py pilot
$PY tools/richmond_signage_placement.py expansion-candidates
$PY tools/richmond_signage_placement.py expansion-final
$PY tools/richmond_signage_placement.py apply-refinement
$PY tools/richmond_signage_placement.py bake-ground

# Live probes / validation / runtime check (headless; renderer script needs rendered exe)
RVA_TRAFFIC_TRIAL=0 $GODOT --headless --path godot/station_trial --script res://tools/validate_signage_live.gd
RVA_TRAFFIC_TRIAL=0 $GODOT --headless --path godot/station_trial --script res://tools/verify_signage_runtime.gd
RVA_TRAFFIC_TRIAL=0 $GODOT --headless --path godot/station_trial --script res://tools/verify_signage_corridor.gd

# Rendered captures, clip, benchmarks (run sequentially, no concurrent Godot)
RVA_TRAFFIC_TRIAL=0 $GODOT --path godot/station_trial --script res://tools/capture_signage_views.gd
CLIP_FRAMES="$(cygpath -m "$TEMP")/rva_signage_clip_frames"
RVA_TRAFFIC_TRIAL=0 RVA_CLIP_FRAMES_DIR="$CLIP_FRAMES" \
  $GODOT --path godot/station_trial --script res://tools/capture_signage_clip.gd
../.tools/ffmpeg/bin/ffmpeg.exe -y -framerate 30 -i "$CLIP_FRAMES/frame_%04d.png" \
  -c:v libx264 -pix_fmt yuv420p -crf 20 reports/signage_pilot/signage_clip.mp4
RVA_TRAFFIC_TRIAL=0 RVA_SIGNAGE_ENABLED=1 RVA_SIGNAGE_BENCH_LABEL=enabled \
  RVA_SIGNAGE_BENCH_OUT="$PWD/reports/signage_pilot/benchmark_enabled.json" \
  $GODOT --path godot/station_trial --script res://tools/benchmark_signage.gd
RVA_TRAFFIC_TRIAL=0 RVA_SIGNAGE_ENABLED=0 RVA_SIGNAGE_BENCH_LABEL=disabled \
  RVA_SIGNAGE_BENCH_OUT="$PWD/reports/signage_pilot/benchmark_disabled.json" \
  $GODOT --path godot/station_trial --script res://tools/benchmark_signage.gd

# Report summary + coverage map
$PY tools/summarize_signage_benchmark.py
$PY tools/build_signage_coverage.py
```

## 9. What was verified and what was not

**Verified:**
- 47/47 mounted assemblies (34 pilot + 13 expansion) pass live collision checks; 5 pilot posts were refined after live footprint checks.
- 34/37 pilot assemblies are mounted; 3 are documented duplicates of existing corridor signage.
- Matched day/night screenshots show readable street names, arrows, historic signs and freeway panels; night emissive appearance works.
- Continuous drive (801.4 m) and walk (107.5 m) routes pass in day and night with no failures, stuck states, or streaming backlog; overhead clearance is 5.4 m.
- Runtime builds all chunks with 2 meshes each and shared materials; benchmark measured on Intel Arc 140V GL Compatibility with V-sync off, unlimited FPS and settled streaming.
- Expansion pipeline runs from verified data, produces 13 chunk-local assemblies across 7 chunks, and rejects 287 ambiguous/ineligible candidates (plus 1 duplicate pair during refinement).

**Not verified / limitations:**
- The approved I-95 panel's "EXIT 74C / E Broad St / Downtown Expwy" text is not confirmed by current GPS graph or existing city gantries; it is preserved approved art and must be reviewed before treating freeway exit data as authoritative.
- The approved kit source still uses CCW face winding; the candidate fixes rendering only in the runtime material. Standalone kit harness captures may still show blank faces unless the kit source is separately fixed.
- Expansion covers only 13 eligible junctions where verified atlas names and clear junctions exist; it does not cover the rest of the playable map. No new historic or freeway signs were added outside individually verified pilot locations.
- Gameplay corridors were tested with traffic disabled for determinism; AI traffic interaction was not tested. No human subjective play-through was performed beyond the automated corridor checks and inspected rendered captures/clip.
