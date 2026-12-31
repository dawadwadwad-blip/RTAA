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

## Tests

- `godot/station_trial/tools/verify_streaming_priority.gd` (headless,
  synthetic cells): tier ordering vs distance, dependency unlocking,
  signals/metrics, unload-band and minimum-age hysteresis. 25 checks pass.
- `tests/test_benchmark_streaming.py`: wrapper report flattening/markdown
  and CLI defaults. 4 tests pass.
- Existing `verify_hill_cache.gd` passes; short `profile_free_drive.gd`
  prefix run passes with the required summary keys.


## Expanded whole-circle map (Freebuff build)

Integrated on isolated branch `perf/expanded-streaming-integration`
(worktree `.ai/worktrees/expanded-streaming`) on top of Freebuff's
committed expanded-map repair head `4eddc3e` (`RTAA-StreetCompletion`,
working tree clean; nothing merged, main checkout untouched). The
integration diff is limited to the proven changes: the priority streamer
(`tools/gis_pilot_stream.gd`), the shader-prewarm gap-fill and the
debug-only `DevTeleport` hook in `free_drive.gd`. Batching and atlas
experiments are excluded (no `static_batching`, atlas code or
`RVA_BATCH`/`RVA_ATLAS` toggle in the integration diff; the streamer blob is
byte-identical to proven commit `8412c57`). The road-elevation repair edits in
`free_drive.gd`/`metro_network.gd` are preserved unchanged.

- **Map**: `richmond_free_drive.tscn`, sha256 `e7351e568549e5b2c6d1df1298ac988fb27a9f9578adc8eec8c18cd7aaebe079`,
  3321 cells (terrain 1042, street 2115, facade 119, buildings 21, paths 12,
  dressing 6, landmark 2, viaducts 1, corner 1, streetscape 1, building 1);
  chunk bounds 8.29 x 7.25 km (60.0 km2 bounding rectangle). Chunk grid is
  the same 252 m grid (origin -1377.8059, -938.60925) as the cooked map.
- **Baseline**: separate worktree `.ai/worktrees/expanded-baseline` at the
  same `4eddc3e` map with only the observational benchmark harness and the
  `DevTeleport` hook (no priority streamer, no prewarm gap-fill).
- **Harness**: `tools/benchmark_streaming.py` + `tools/benchmark_streaming.gd`
  extended to sample `RENDER_VIDEO_MEM_USED`, `RENDER_TEXTURE_MEM_USED`,
  `OBJECT_COUNT`, `OBJECT_NODE_COUNT`, `OBJECT_RESOURCE_COUNT` and
  `OBJECT_ORPHAN_NODE_COUNT` per frame and per teleport jump, written to
  CSV/JSON/Markdown. `dev_teleport.gd` now carries poses on the expanded
  map's road centre-lines (verified on road collision with ray probes) and
  guards `driver.games` (absent from the expanded `FreeDrive`). The
  `teleport` scenario visits: Start, Shockoe Bottom, Downtown/Broad,
  VCU/West Broad, Museum/Monument, Hermitage/Northside, West Cary/Fan,
  Forest Hill/Semmes, Maury St/Manchester, Nine Mile/East End,
  Government Rd/East End, Start - a ~19.7 km straight-line tour spanning
  5.95 x 5.05 km; the `drive60` circuit is unchanged (900 m from spawn).
- **Conditions**: 1280x720, vsync off, `Engine.max_fps=60`, traffic off,
  Intel Arc 140V; runs alternated base1 -> cand1 -> base2 -> cand2 in
  separate processes. Each run passes (`exit 0`).

### Drive60 (900 m, identical circuit)

| Run | p50 ms | p95 ms | p99 ms | Worst ms | >33 | >50 | >100 | Hitch excess >50 ms | Peak RAM MB | Peak VRAM MB | Chunks max | Buildings attach max | Terrain attach max | Wanted->attached p95 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| base1 | 16.90 | 51.24 | 68.32 | 1517 | 212 | 134 | 8 | 4.1 s | 749.1 | 613.4 | 200 | 1479 ms | 140.5 ms | 1382 ms |
| cand1 | 16.57 | 52.72 | 71.21 | 1730 | 241 | 129 | 9 | 4.6 s | 738.3 | 615.9 | 200 | 1559 ms | 40.8 ms | 1318 ms |
| base2 | 16.60 | 49.13 | 66.45 | 1726 | 190 | 105 | 12 | 4.2 s | 749.1 | 626.2 | 200 | 1563 ms | 133.6 ms | 1438 ms |
| cand2 | 16.07 | 49.07 | 68.69 | 1610 | 129 | 71 | 12 | 4.2 s | 738.7 | 632.9 | 200 | 1460 ms | 27.1 ms | 1124 ms |

Sustained driving frame time is unchanged within Arc 140V thermal noise
(p95/p99/p50 and hitch-excess totals overlap). Candidate terrain attaches
are bounded to 27-41 ms (baseline 134-140 ms) and requested->attached
latency has a measured p50 of 32-39 ms (baseline has no request signal).
The same heavy `buildings` cells
(`buildings_rva_church_hill_ep000_nm001.scn` alone costs 1.46-1.56 s on the
main thread; `..._np000.scn` adds 0.61-0.66 s) remain in both builds and
dominate the worst frame; that hitch is pre-existing and not introduced by
this integration.

### Teleport tour (12 jumps, ~19.7 km)

| Run | Frames | Scenario wall s | Sum jump wall s (mean) | Max jump ms | Worst frame ms | p50 ms | p95 ms | p99 ms | >50 | >100 | Hitch excess >50 ms | Sum settle ticks |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| base1 | 1872 | 63.6 | 26.64 (2220) | 6380 | 6349 | 16.26 | 50.97 | 146.85 | 103 | 22 | 30.2 s | 360 |
| cand1 | 1285 | 55.4 | 6.05 (504) | 730 | 1512 | 25.75 | 91.24 | 458.96 | 341 | 48 | 17.2 s | 994 |
| base2 | 1922 | 63.7 | 26.81 (2234) | 6335 | 6309 | 16.22 | 51.42 | 148.79 | 105 | 22 | 29.3 s | 360 |
| cand2* | 1556 | 53.1 | 5.57 (464) | 690 | 1487 | 19.62 | 69.66 | 270.93 | 268 | 31 | 13.1 s | 894 |

`base*` jumps block the main thread synchronously (`load_now`) for
0.8-6.4 s per jump. `cand*` `load_now_critical` attaches only collision
cells synchronously (0.05-0.77 s) and finishes decorative cells on worker
threads while the player is already on the ground (settle 30-252 ticks;
same 153 resident chunks after the return jump). The candidate's worst
teleport frame drops from ~6.3 s to ~1.5 s, total jump freeze drops ~4.5x,
and total hitch excess above 50 ms drops from 30 s to 13-17 s. Teleport
window p95/p99 are *higher* than baseline because the async settle frames
are now sampled and expose the pre-existing church-hill/shockoe `buildings`
attach hitches (up to 1.45-1.62 s) instead of hiding them inside a
multi-second synchronous jump call. `*` cand2 was re-run teleport-only
(cand2c) after its in-matrix teleport segment rendered zero frames while
the window was suspended; its jump/settle numbers match cand1.

Per-place jump wall ms (baseline runs base1,base2 / candidate runs cand1,cand2c): Start 325,311 /
153,50; Shockoe 819,770 / 159,185; Downtown 1937,2044 / 515,552;
VCU 2274,2353 / 648,508; Museum 2605,2512 / 728,589;
Hermitage 1764,1958 / 493,513; West Cary 2245,2360 / 530,527;
Forest Hill 2406,2279 / 619,567; Maury 1618,1671 / 566,512;
Nine Mile 2597,2655 / 730,690; Government Rd 1670,1559 / 351,359;
return to Start 6380,6335 / 559,520.

### Memory, leaks and distance degradation

| Run | Startup objects / nodes / resources / VRAM MB | After teleport objects / nodes / resources / VRAM MB | Orphans | Run peak RAM MB | Run peak VRAM MB | Peak textures MB |
|---|---|---|---|---|---|---|
| base1 | 62130 / 42336 / 1332 / 582.7 | 62148 / 42336 / 1332 / 590.0 | 0 | 749.1 | 613.4 | 428.3 |
| cand1 | 62129 / 42336 / 1332 / 569.9 | 62145 / 42336 / 1332 / 592.1 | 0 | 738.3 | 615.9 | 428.3 |
| base2 | 62130 / 42336 / 1332 / 572.0 | 62146 / 42336 / 1332 / 602.8 | 0 | 749.1 | 626.2 | 428.3 |
| cand2 | 62131 / 42336 / 1332 / 601.9 | 62147 / 42336 / 1332 / 609.2 | 0 | 738.7 | 632.9 | 428.3 |

- **No leak with exploration distance.** After the final jump back to
  Start at the end of the ~19.7 km tour, the far neighborhoods are culled
  and the Start state is restored: node and resource counts return exactly
  to startup, orphan nodes stay 0, and the
  retained-object delta is +16..+18 in both baseline and candidate (the
  same handful of objects, not growth per jump). Candidate per-jump VRAM
  tracks only the active neighborhood (598.8 -> 537.2 -> 470.0 -> 459.6 ->
  469.7 -> 444.1 -> 457.8 -> 464.9 -> 449.8 -> 464.2 -> 424.1 -> 592.1 MB)
  and never accumulates across the middle eight jumps (52-68 resident
  chunks). RAM peaks are ~10 MB lower with the priority streamer
  (738-739 MB vs 749 MB); VRAM peaks overlap within thermal/allocation
  variance (~616-633 MB; 421.9 MB textures, identical both builds).
- **No distance-dependent slowdown.** Drive60 attach latency and frame
  percentiles in run 2 match run 1 for both builds; wanted->attached p95
  is 1318/1124 ms (candidate) vs 1382/1438 ms (baseline), dominated in
  both by the heavy 1.5 s `buildings` cell.
- **Remaining reproducible hitch (both builds, not a regression).**
  Attaching `buildings_rva_church_hill_ep000_nm001.scn` costs 1.45-1.62 s
  on the main thread, `buildings_rva_church_hill_ep000_np000.scn`
  0.58-0.75 s, `buildings_rva_shockoe_bottom_em001_np000.scn`
  0.59-0.63 s and the landmark `main_street_station.scn` 0.12-0.16 s in
  baseline and candidate alike. It shows up as the 1.5-1.7 s drive60 worst
  frame and as candidate teleport settle frames. Fixing it would require
  changing how those authored building cells are loaded/assembled (out of
  scope for this integration and risky against the road-elevation repair
  work); it is documented here as the next streaming target, with no
  change made.
- **Startup**: load-to-initialized varies 13.1-30.4 s across processes in
  both builds (base1/base2 13.1/30.4 s, cand1/cand2 26.8/23.8 s, cand2c
  26.0 s), dominated by OS file cache state; the prewarm gap-fill adds only
  a few tiny startup triangles, so no startup regression is attributed to
  it.

Verdict: keep the priority streamer and prewarm gap-fill on the isolated
expanded branch (commit on top of `4eddc3e`); do not merge into main.
