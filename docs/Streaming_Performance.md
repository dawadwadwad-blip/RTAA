# Streaming performance: priority-based chunk streaming

Worktree branch `perf/streaming-chunk-priority` (not merged). Authored building
geometry, the map expansion and approved visual baselines were not touched.
The existing quality-gate performance contract (`profile_free_drive.gd`,
1920×1080 cold/warm laps, baseline comparison) is unchanged; a short-prefix
sanity profile under the new streamer still produces the required keys
(median 16.74 ms, p95 33.46 ms over a 220 m cold prefix).

## What changed

`godot/station_trial/tools/gis_pilot_stream.gd` (API-compatible; existing
`cell_ready`/`cell_attached`, `load_now`, `loaded_paths`, `resident_layer`,
`pending_count` preserved):

- **Priority tiers.** Cells are requested and attached collision-first:
  tier 0 `terrain`, `street`, `viaducts`, `buildings`, `building`,
  `landmark`, `corner`; tier 1 `paths`/unknown; tier 2 decorative `facade`,
  `dressing`, `streetscape`. Within a tier, nearer cells win. Dependencies
  still gate attachment.
- **Bounded work.** At most `async_attach_per_frame` attaches per frame
  (default 1) and attaching stops after `attach_budget_ms` (default 10 ms)
  of main-thread time, so one slow terrain attach cannot chain a second
  hitch into the same frame. Threaded requests are capped (6 in flight;
  terrain still at most 1) and now refill on every scan tick.
- **No drop-and-retry thrash.** Finished loads whose dependencies are not
  resident yet are held (`_ready_assets`) instead of being dropped and
  re-requested; held assets are pruned only outside the unload band.
- **Hysteresis.** Unload keeps the `unload_margin_m` band (120 m) and the
  gradual cull path additionally respects `min_resident_seconds` (1 s),
  culling farthest-first, one cell per scan. Turning around on a chunk
  boundary no longer cycles cells in and out.
- **`load_now_critical(at)`** for spawn/teleport landings: synchronously
  attaches only the collision tier within `critical_radius_m` (160 m) —
  in dependency order over multiple passes — and queues everything else on
  worker threads. Headless falls back to full `load_now` (threaded loads
  are unreliable with the dummy renderer). `dev_teleport.gd` uses it, so a
  jump lands on road/terrain/building collision while decoration streams
  in over the next seconds.
- **Observability.** New `cell_requested` / `cell_detached` signals,
  `is_streaming()` and `metrics()` (resident/pending by kind, attach/cull/
  request counts, pending max, slowest attach).

## Repeatable benchmark

```
python tools/benchmark_streaming.py --out outputs/stream-bench/<run>
```

Rendered Godot (`benchmark_streaming.gd`) on the cooked world at 1280×720,
traffic disabled, scenarios `drive60` (900 m circuit, 60 mph on straights),
`turnaround` (cross a 252 m chunk boundary, three-point turn, drive back),
`teleport` (7 DevTeleport jumps incl. a return across the map). Outputs
`benchmark.json`, `summary.md`, per-frame CSVs with draw/outside split.
Requires the local cooked map; there is no synthetic fallback report.
Known coverage hole: the "North 28th St" teleport place lies outside the
cooked cell bounds (0 cells within the load radius) — its landing is on
static collision, shown explicitly in the report.

## Before / after (Intel Arc 140V, 1280×720, Normal mode)

| Scenario | Metric | Before | After |
|---|---|---:|---:|
| drive60 | p50 / p95 / p99 ms | 16.5 / 38.2 / 53.9 | 16.5 / 40.7 / 50.8 |
| | worst ms | 224.8 | 156.4 |
| | frames >100 ms | 10 | 2 |
| | peak memory Δ | +121 MB | +62 MB |
| | latency wanted→attach p95 | 831 ms | 668 ms |
| turnaround | p50 / p95 / p99 ms | 16.4 / 39.7 / 51.9 | 16.5 / 38.3 / 50.7 |
| | worst ms | 125.2 | 127.6 |
| | latency p95 | 353 ms | 271 ms |
| teleport | worst ms | 3597 | 590 |
| | return-to-Start jump wall | 3586 ms | 348 ms |
| | Shockoe Bottom jump wall | 597 ms | 125 ms |
| | North 26th St jump wall | 516 ms | 60 ms |

All scenarios pass (no fall-throughs; reload counts unchanged: 0 / 6 / 12).
Caveats, honestly:

- Most remaining >33 ms frames in drive/turnaround are **draw-dominant**
  (147–187 of ~200 before; similar after): first-draw shader compilation
  for newly attached cells, not attach CPU. The streamer cannot fix those;
  they need shader prewarm/cache work. p95 differences of a few ms between
  runs are within observed run-to-run variance.
- Teleport dressing now attaches over ~3.5 s of settle instead of inside
  the jump; wanted→attach latency for decorative cells is therefore
  seconds on the return-to-Start jump (collision itself is synchronous).
- Slowest single attaches remain heavy cells: `terrain_252_0` (~113–118 ms
  despite the terrain cache), `buildings_rva_shockoe_bottom_em001_np000`
  (~582 ms, not in the hill cache), `main_street_station` (~136–174 ms).
  Baking more cells into `terrain_cache`/`hill_cache` is the follow-up;
  it was not done here because the cache lives in the shared assets tree.

Gameplay clip (11 s, 59 mph on East Main, from the benchmark drive):
`outputs/stream-bench/streaming_drive60.mp4` (local output, not committed).

## Cold vs warm shader/rendering follow-up

Method: `python tools/benchmark_streaming.py --scenarios drive60,teleport
--cold-warm` repeats each scenario in-process under `<name>-warm` labels.
Frame CSVs carry `draw_ms`/`outside_ms`/`vp_cpu_ms`/`vp_gpu_ms`; a material
probe enumerated every StandardMaterial3D permutation and ShaderMaterial in
the 322 cooked cells plus runtime-applied shaders.

Findings:

- **No compile spikes on hitch frames.** On >33 ms draw-dominant frames,
  `vp_cpu` stays ~5 ms (same as normal frames) while the draw span reaches
  40–47 ms and `vp_gpu` sits at ~16 ms. That is GPU queue backpressure at
  dense viewpoints (~1000–1450 draw calls, ~5M primitives), not shader
  compilation. Most hitches are also >10 frames away from any cell attach.
- **Prewarm gaps (fixed).** The existing startup prewarm missed two cell
  permutations (cull-disabled albedo+normal without roughness; cull-back
  normal-only — 24 surfaces) and four shaders applied to streamed cells
  (`clear_line_fill`, `street_foliage`, `station_masonry`,
  `station_apron`). `free_drive.gd` prewarm now compiles all of them on
  tiny triangles during startup; visuals unchanged. Startup cost is
  inside the existing load-to-initialized time (~22–24 s, variance swamps
  the sub-second delta); peak memory unchanged (~803 MB).
- **Cold/warm repeats are variance-dominated.** Three cold/warm runs gave
  drive60 p95 of 29.6/20.1 (cold/warm), 35.9/41.8 and 20.0/47.1 ms — the
  warm lap is sometimes better, sometimes worse, consistent with
  integrated-GPU thermals over back-to-back runs. There is no reliable
  residual cold-compile penalty to chase in percentiles; the remaining
  >33 ms frames in warm laps (44–246 depending on run) are the recurring
  GPU rendering cost above. Teleport cold vs warm is indistinguishable
  (its "cold" pass already inherits drive60's compiled programs).
- Physics/streaming outside-draw time shows no new spikes (p95 ~14 ms
  drive, ~21 ms teleport settle, attaches bounded as before).

Conclusion: keep the prewarm gap-fill (one-time compiles moved to
startup), but do not chase draw-call/primitive reduction here — that is
the next bottleneck and would require geometry/LOD changes with visual
risk, out of scope for this pass. Benchmarks above were on the current
cooked map (scene sha `1b3fcc3b…`); repeating on Freebuff's expanded map
is pending until that build is assembled and verified in this worktree.

## Rendering batching pilot (Church Hill / Shockoe)

Branch `perf/render-batching-pilot`. Per-chunk static batching
(`tools/static_batching.gd`, streamer `batch_static_geometry`, FreeDrive
opt-in via `RVA_BATCH`, default on; `RVA_BATCH=0` restores legacy):
opaque StandardMaterial3D surfaces merge per chunk by full material
equality + shadow/visibility/GI settings, vertices baked to layer-local
space. Runs time-sliced from the streamer's `_process` queue (never on
the attach tick; vertex caps skip uneconomic layers), and inside each
PhotoReconstruction LOD subtree via a throttled FreeDrive poll.
Collision nodes, shell anchors (`buildings` kind excluded except named
runtime subtrees), terrain and the authored building cell are untouched.
MultiMesh was not applicable: repeated props ship as unique baked
ArrayMesh resources per chunk, so there is no shared mesh to instance
without rebaking.

Profiling (raw cooked cells, surfaces mergeable by full material key):
facade 1273 surfaces → 130 saved (10%, per-building unique tints);
street 355 → 80; streetscape 36 → 32; landmark 77 → 37. At runtime the
big counts are runtime-added subtrees (PhotoReconstruction 408
instances, BroadTerrace 280, JeffersonAvenue 96 in the two resident
Church Hill cells), but they already sit behind authored visibility
ranges (75–170 m) and PhotoReconstruction LOD0/1/2 switching, so most
are culled at any given pose before draw submission.

Alternating A/B drive60 runs (baseline, batch, baseline, batch;
thermal variance between runs is large, matched pairs are the signal):

| Run | p95 ms | p99 ms | Worst ms | >33 ms | >100 ms | Draws median |
|---|---:|---:|---:|---:|---:|---:|
| baseline 1 | 51.9 | 61.5 | 236 | 285 | 9 | 885 |
| batch 1 | 24.9 | 49.3 | 731* | 49 | 7 | 904 |
| baseline 2 | 23.8 | 48.2 | 229 | 42 | 10 | 888 |
| batch 2 | 25.1 | 41.6 | 181 | 44 | 5 | ~891 |

\* pre-fix unbounded photo-poll spike, since fixed (8 ms poll budget).
Matched-pose draws (spawn / libby / broad_terrace / shockoe):
1105→1102, 1253→1247, 1137→1103, 1159→1157. Peak memory +~14 MB at
startup (merged copies coexist briefly); startup batching continues in
the background after `session_ready` (~6 s of settle in benchmarks).
Teleport scenario passes unchanged with batching on.

**Verdict:** the 25% draw-call aim is not reachable with per-chunk
material batching on this map — facade materials are per-building
unique and the dense prop counts are already range/LOD culled. What
would be needed (out of pilot scope, needs a rebake decision): texture
atlasing per block, or cross-cell neighborhood batching with
attach/detach rebuilds. No new LOD was introduced; the authored
visibility ranges and PhotoReconstruction LODs already cover the
proven-expensive geometry. Screenshots: `outputs/stream-bench/
capture-baseline2/` vs `capture-batch/` (PSNR ∞ on spawn and
broad_terrace, 56 dB libby, 47 dB shockoe — differences are sub-visible
shadow/AA noise in the latter two). Clip:
`outputs/stream-bench/streaming_batch_drive60.mp4`.

## Texture-atlas pilot (one Church Hill block) — measured, stopped

Branch `perf/texture-atlas-pilot`. Offline builder
`tools/atlas_pilot_build.gd` packs the pilot block's facade albedo
textures (Rect2(200,20,260,190): 26 facade cells, 351 surfaces) at
native resolution with 16 px edge-replicated padding into one
2048×1024 atlas (18 unique 320×320 textures, 49 KB PNG;
`tools/static_batching.gd` remaps UVs at batch time and clones the
representative material with the atlas albedo, keeping the shared
Bricks097 normal/roughness maps). Rooflines, geometry, collision, LOD
ranges and per-surface UV placement are unchanged; runtime regenerates
mipmaps over the bleed padding. Atlas output is gitignored
(`godot/station_trial/atlas_pilot/`); regenerate with the builder.
Runtime is opt-in (`RVA_ATLAS=1`, benchmark `--atlas`) — see verdict.

Results (alternating runs; matched pairs are the signal):

| Run | p95 ms | p99 ms | Worst ms | >33 ms | Draws median |
|---|---:|---:|---:|---:|---:|
| baseline 1 | 51.9 | 61.5 | 236 | 285 | 885 |
| batch | 25.1 | 41.6 | 181 | 44 | 895 |
| baseline 2 | 23.8 | 48.2 | 229 | 42 | 888 |
| atlas 1 | 21.6 | 50.6 | 224 | 54 | 917 |
| atlas 2 | 20.3 | 32.2 | 155 | 29 | 917 |

Matched poses (baseline → atlas draws): spawn 1105→1101, libby
1253→1247, broad_terrace 1137→1103, shockoe 1159→1157 — identical to
plain batching. Texture VRAM: atlas 11.2 MB vs 9.8 MB for the source
textures (+14%, padding/pow2 waste); disk PNG is 49 KB but the source
textures remain embedded in the cell scenes, so nothing is saved
citywide without a rebake. Screenshots (`capture-baseline2/` vs
`capture-atlas/`): spawn pixel-identical (PSNR ∞), libby 56 dB,
broad_terrace 48 dB, shockoe 47 dB — sub-visible mip/filter
differences only; no visible near-field degradation.

**Verdict: stop, do not scale up.** Only 23 of 351 block surfaces are
atlas-compatible and they sit 1–3 per cell with distinct tints, so
per-chunk atlas merging saves ~0–4 draws per cell; the shared
normal/roughness maps were already single textures. There is no
substantial performance benefit to pursue without a citywide rebake
(cross-cell atlasing + removing embedded textures), which is out of
scope. The pipeline code and tests remain as verified infrastructure,
default-off.

## Tests

- `godot/station_trial/tools/verify_streaming_priority.gd` (headless,
  synthetic cells): tier ordering vs distance, dependency unlocking,
  signals/metrics, unload-band and minimum-age hysteresis. 25 checks pass.
- `tests/test_benchmark_streaming.py`: wrapper report flattening/markdown
  and CLI defaults. 4 tests pass.
- Existing `verify_hill_cache.gd` passes; short `profile_free_drive.gd`
  prefix run passes with the required summary keys.
- `godot/station_trial/tools/verify_static_batching.gd` (headless,
  synthetic): material-group merging, transform baking, exclusions
  (transparent/visibility/singleton/shadow-mode), collision preservation,
  subtree filtering, time-sliced completion. Matched-pose captures via
  `tools/capture_dense_pose.gd`; A/B via `benchmark_streaming.py
  --batch/--no-batch`.
