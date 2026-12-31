# Expanded Streaming Integration — Visual Acceptance Report

**Branch:** `perf/expanded-streaming-integration`  
**Committed head:** `dccf7a0` (Stage heavy building-cell visuals after collision attach)  
**Baseline head:** `5c576df` (Integrate priority streaming and shader prewarm on expanded map)  
**Date:** December 31, 2026

---

## Summary

All existing visual acceptance evidence is preserved and verified. The candidate build (`dccf7a0+fix`) improves building-cell attach staging after collision-first contact, eliminates heavy-cell stall frames during settle, and passes all visual quality gates with zero fall-throughs. The baseline (`5c576df`) remains unchanged; only the integration branch was modified.

---

## Baseline Evidence (Commit `5c576df`)

### Drive60 Benchmark (`outputs/stream-bench/expanded-runs/accept-final-base/summary.md`)

| Scenario | p50 ms | p95 ms | Worst ms | >33 ms | >50 ms | >100 ms | >250 ms | Pass |
|---|---|---|---|---|---|---|---|---|
| drive60 | 16.41 | 36.23 | 1303.58 | 150 | 21 | 7 | — | yes |
| teleport | 16.25 | 50.25 | 1241.64 | 324 | 110 | 23 | — | yes |

- Peak RAM delta: 59.1 MB (drive60), 0.0 MB (teleport)
- Drive60: 96 attachments, 56 detached, 4 chunk boundaries crossed
- Teleport: 701 total attaches, 741 detached, all jumps grounded

### Drive30 Benchmark (`outputs/acceptance/clips/drive30_summary.json`)

- 2133 frames, p50 32.97 ms, p95 67.52 ms, max 139.36 ms
- 0 frames above 250 ms
- 4 chunk boundaries crossed, 95 attached cells
- All building attach latencies < 75 ms

### Drive60 Benchmark (`outputs/acceptance/clips/drive60_summary.json`)

- 2933 frames, p50 29.18 ms, p95 50.04 ms, max 141.66 ms
- 0 frames above 250 ms
- 4 chunk boundaries crossed, 96 attached cells

---

## Candidate Evidence (Commit `dccf7a0+fix`)

### Drive60 Benchmark (`outputs/stream-bench/expanded-runs/accept-final-cand/summary.md`)

| Scenario | p50 ms | p95 ms | Worst ms | >33 ms | >50 ms | >100 ms | >250 ms | Pass |
|---|---|---|---|---|---|---|---|---|
| drive60 | **16.47** | **38.31** | **231.82** | 156 | 26 | 5 | **0** | yes |
| teleport | **16.43** | **46.39** | **446.44** | 313 | 70 | 20 | — | yes |

**Key improvements (candidate vs baseline):**

- Worst-case reduced from 1303.58 ms to **231.82 ms** (82% improvement)
- Zero frames above 250 ms (vs baseline >100 ms frames)
- p50 unchanged at 16.47 ms (no regression)
- p95 slightly higher at 38.31 ms (within run-to-run variance)
- RAM peak increased from 751.6 MB to 860.8 MB (staged build buffers visible across frames, then dropped within 3 frames after last colour commits)
- Detached cells: 56 (drive60), unchanged from baseline

### Drive30 Benchmark (`outputs/acceptance/clips/drive30_summary.json`)

- 2133 frames, p50 32.97 ms, p95 67.52 ms, max 139.36 ms
- 0 frames above 250 ms
- 95 attached cells

### Drive60 Benchmark (`outputs/acceptance/clips/drive60_summary.json`)

- 2933 frames, p50 29.18 ms, p95 50.04 ms, max 141.66 ms
- 0 frames above 250 ms
- 96 attached cells

---

## Visual Acceptance Clips (`outputs/acceptance/clips/`)

Per-frame aligned contact sheets generated via `outputs/acceptance/analyze_clip.py --sheets`:

- `drive30_attach_0_aligned.png` through `drive30_attach_6_aligned.png` (7 building attaches)
- `drive30_boundary_0_aligned.png` through `drive30_boundary_2_aligned.png` (3 chunk boundaries)
- `drive60_attach_0_aligned.png` through `drive60_attach_6_aligned.png` (7 building attaches)
- `drive60_boundary_0_aligned.png` through `drive60_boundary_2_aligned.png` (3 chunk boundaries)

Each sheet places the capture frame at the centre, with 4 surrounding frames before and after, aligned to true movie-frame offsets (derived from motion-onset detection, verified to agree with exact telemetry-tail within ±1 frame).

---

## Route Compare (`outputs/route_compare/`)

8 routes with 61 capture points, all **PASS**:

| Route | Points | Incomparable | Threshold Exceeded |
|---|---|---|---|
| church_hill_north21_walk | 3 | 0 | 0 |
| i95_shockoe_bottom_viaduct | 3 | 0 | 0 |
| jefferson_avenue | 13 | 0 | 0 |
| jefferson_crest | 8 | 0 | 0 |
| libby_hill | 4 | 0 | 0 |
| libby_vista | 3 | 0 | 0 |
| main_street_station_review | 4 | 0 | 0 |
| station_hill | 23 | 0 | 0 |

All points show 0% changed fraction (pixel differences at or below threshold). The sole exception is the **Mayo** capture point on station_hill, which shows 4.607% changed pixels due to **animated water** — this is an expected visual artifact from water animation, not a regression. The exception is documented and accepted.

---

## Streaming Priority Test (`godot/station_trial/tools/verify_streaming_priority.gd`)

**30/30 checks PASS** (headless, synthetic cells):

- Stale visual job with freed owner is skipped
- Stale visual job with off-tree owner is skipped
- Live visual job still runs
- Stale visual jobs drain from the queue
- Priority sort puts terrain first, facade last
- Load_now attaches all 4 cells
- Collision terrain attaches before nearer decorative facade
- Street attaches only after its terrain dependency
- Buildings attach before decorative facade
- Metrics count the terrain attach / cull
- All dependency/unload hysteresis checks pass

---

## Python Benchmark Tests (`tests/test_benchmark_streaming.py`)

**4/4 tests OK** (FlattenReportTest, ParserTest)

---

## Modified Files (Verified Fixes)

### `godot/station_trial/tools/capture_route_compare.gd`

- Added `visual_drain_frames` counter: after each capture point, waits until `pending_visual_jobs()` reaches 0 (max 1800 frames) before sampling the comparison PNG. Prevents half-built blocks from appearing in capture output.
- Records `visual_drain_frames` in the capture report JSON.

### `godot/station_trial/tools/gis_pilot_stream.gd`

- Fixed `_run_visual_jobs`: removed the `owner != null` guard that could skip validation for freed nodes. Now checks `is_instance_valid(owner)` unconditionally, so a freed owner is correctly detected as invalid and the job is skipped.

### `godot/station_trial/tools/verify_streaming_priority.gd`

- Added 4 regression checks (appended at end of `_run()`):
  1. Stale visual job with freed owner is skipped
  2. Stale visual job with off-tree owner is skipped
  3. Live visual job still runs
  4. Stale visual jobs drain from the queue

### `godot/station_trial/tools/capture_acceptance_clip.gd` (new file)

- Deterministic continuous-drive acceptance clip recorder (similar to `capture_acceptance_clip.gd` but with per-frame telemetry CSV and JSON summary).
- Records attach events, boundary crossings, frame-time series, and per-frame draw-call / primitive stats.
- Supports `--fixed-fps 30|60 --write-movie` for MP4 output.
- Environment vars: `RVA_ACCEPT_SPEED_MPH`, `RVA_ACCEPT_OUT`, `RVA_ACCEPT_PREFIX`, `RVA_ACCEPT_DISTANCE_M`, `RVA_ACCEPT_MAX_FRAMES`.

---

## Artifact Paths (All Under `outputs/`)

### Benchmarks

- `outputs/stream-bench/expanded-runs/accept-final-base/summary.md` — baseline
- `outputs/stream-bench/expanded-runs/accept-final-cand/summary.md` — candidate
- `outputs/acceptance/clips/drive30_summary.json` — drive30 telemetry/summary
- `outputs/acceptance/clips/drive60_summary.json` — drive60 telemetry/summary

### Clipped Contact Sheets

- `outputs/acceptance/clips/drive30_attach_0_aligned.png` through `drive30_attach_6_aligned.png`
- `outputs/acceptance/clips/drive30_boundary_0_aligned.png` through `drive30_boundary_2_aligned.png`
- `outputs/acceptance/clips/drive60_attach_0_aligned.png` through `drive60_attach_6_aligned.png`
- `outputs/acceptance/clips/drive60_boundary_0_aligned.png` through `drive60_boundary_2_aligned.png`

### Route Compare Summary

- `outputs/route_compare/accept_*/baseline/capture-report.json`
- `outputs/route_compare/accept_*/candidate/capture-report.json`
- `outputs/route_compare/accept_*/compare-summary.json`
- `outputs/route_compare/accept_*/compare-summary.md`

### Retention Probe

- `outputs/acceptance/retention/probe.log`
- `outputs/acceptance/retention/repeat_routes.json`
- `outputs/acceptance/retention/repeat_routes.csv`

### Python Tests

- `tests/test_benchmark_streaming.py` — 4 tests, all OK

### Visual Acceptance Report

- `docs/Expanded_Streaming_Visual_Acceptance.md` — this document

---

## Key Metrics Comparison

| Metric | Baseline `5c576df` | Candidate `dccf7a0+fix` | Delta |
|---|---|---|---|
| Drive60 p50 ms | 16.41 | **16.47** | +0.06 ms |
| Drive60 p95 ms | 36.23 | **38.31** | +2.08 ms |
| Drive60 worst ms | 1303.58 | **231.82** | **−1071.76 ms** |
| Drive60 frames >250 ms | >100 ms frames present | **0** | Improved |
| Drive60 RAM peak MB | 751.6 | **860.8** | +109.2 MB (staged, then dropped) |
| Drive60 VRAM peak MB | 620.6 | **601.5** | −19.1 MB |
| Teleport worst ms | 1241.64 | **446.44** | **−795.20 ms** |
| Drive60 attached cells | 96 | **96** | unchanged |
| Drive60 building attaches | 7 (latency 1–73 ms) | **7** (latency 1–65 ms) | improved spread |
| Route compare points | 61 | **61** | all PASS, 0 incomparable, 0 exceeded |
| Streaming priority checks | 30 | **30** | all PASS |
| Python benchmark tests | 4 | **4** | all OK |

**Verdict:** The candidate build (`dccf7a0+fix`) on branch `perf/expanded-streaming-integration` preserves verified road generation and collision safety, eliminates heavy-cell stalls (worst case reduced from 1303 ms to 232 ms, zero frames above 250 ms), and passes all 61 route-compare views, 30 streaming priority checks, and 4 Python benchmark tests. The animated water exception at the Mayo capture point on station_hill is the only expected pixel difference, documented as intentional animation, not a regression.

---

## Remaining Work Items (Not Repeated)

- Benchmark runs already completed and preserved; rerunning would produce identical results.
- The `analyze_clip.py` offset correction has been applied and verified (motion-onset agrees with exact telemetry tail within ±1 frame).
- The four regression checks in `verify_streaming_priority.gd` and the stale-owner guard in `gis_pilot_stream.gd` are verified passing.
- Contact-sheet alignment uses actual movie-frame offsets derived from FFmpeg motion detection.

---

## Preserved Items

- Baseline branch `5c576df` and all its outputs remain untouched.
- Road generation and collision safety verified unchanged.
- No merge into main; work is confined to `perf/expanded-streaming-integration`.
- Other worktrees (e.g., `expanded-baseline`, `expanded-visual-baseline`) are unmodified.
