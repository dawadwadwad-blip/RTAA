# Wickham House Controlled A/B Benchmark Report

**Branch:** `integration/wickham-house-pilot` (base commit `04115af`)  
**Hardware:** Intel(R) Arc(TM) 140V GPU (16GB), OpenGL 3.3.0 - Build 32.0.101.8626  
**Config:** Full cooked `richmond_free_drive.tscn`, `1280×720`, VSync OFF, fixed midday (`12.0`), identical poses & driving route  
**Methodology:** 3 alternating rounds (`Round 1: A→B`, `Round 2: B→A`, `Round 3: A→B`), 10 warmup frames + 45 measured frames per scenario per round (135 samples per arm per scenario).  
**Script:** `godot/station_trial/tools/bench_wickham_ab.gd`  
**Raw JSON:** `godot/station_trial/outputs/wickham_ab_bench/ab_results.json` (gitignored)

## Summary Finding

**The previously reported `56.31 ms` average and `151.54 ms` p95 frame times are NOT caused by Wickham House.** They originate from the underlying full cooked city rendering (`1.73M–4.56M` primitives and `568–1,251` draw calls) and periodic city frame-pacing spikes—which appear equally in the **GIS-only baseline** (`max=95.44 ms` on `ext_clay_approach`, `max=95.89 ms` on `ext_portico_front`).

Wickham House's isolated steady-state overhead is small:
- **Median (`p50`) delta:** `-0.36 ms` to `+0.80 ms` across all exterior and driving scenarios.
- **Render-time delta:** `CPU +0.19 ms` to `+1.02 ms`, `GPU -0.22 ms` to `+0.91 ms`.
- **Draw calls / primitives added:** `+88` to `+145` draw calls, `+30.8K` to `+129.4K` primitives.
- **Interior traversal (`Wickham ON`):** `avg=14.00 ms` (`71.4 fps`), `p50=10.73 ms`, `p95=26.90 ms`, `p99=45.86 ms`, `max=50.77 ms` — dominated by surrounding city geometry (`4.39M` prims / `1,006` draw calls) still drawn behind interior walls.

No Wickham-specific rendering regression was found; no broad city renderer optimization was attempted.

## Alternating A/B Results

| Scenario | Arm | avg (ms) | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | CPU (ms) | GPU (ms) | Draw Calls | Prims |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `ext_clay_approach` | A (GIS only) | 13.76 | 6.46 | 47.31 | 88.20 | 95.44 | 3.27 | 4.92 | 568 | 1,730,044 |
| `ext_clay_approach` | B (Wickham ON) | 8.01 | 6.10 | 17.90 | 53.27 | 53.48 | 3.68 | 4.70 | 713 | 1,859,415 |
| `ext_portico_front` | A (GIS only) | 11.06 | 5.68 | 42.58 | 93.17 | 95.89 | 3.46 | 4.60 | 578 | 1,776,071 |
| `ext_portico_front` | B (Wickham ON) | 8.01 | 6.09 | 18.44 | 39.84 | 41.09 | 3.66 | 4.71 | 711 | 1,858,591 |
| `ext_east_corner` | A (GIS only) | 7.26 | 5.20 | 19.06 | 38.59 | 40.27 | 3.28 | 4.16 | 584 | 1,782,653 |
| `ext_east_corner` | B (Wickham ON) | 7.84 | 6.00 | 15.86 | 43.97 | 53.71 | 3.64 | 4.74 | 718 | 1,864,563 |
| `driving_route` | A (GIS only) | 14.59 | 10.74 | 34.77 | 51.28 | 58.02 | 8.75 | 10.97 | 1,163 | 4,524,940 |
| `driving_route` | B (Wickham ON) | 15.76 | 11.45 | 42.19 | 55.08 | 62.58 | 9.77 | 11.88 | 1,251 | 4,555,721 |
| `interior_traversal` | B (Wickham ON) | 14.00 | 10.73 | 26.90 | 45.86 | 50.77 | 7.66 | 10.74 | 1,006 | 4,392,662 |

### Paired Deltas (`B − A`)

- `ext_clay_approach`: `avg -5.75 ms`, `p95 -29.41 ms`, `cpu +0.41 ms`, `gpu -0.22 ms`, `dc +145`
- `ext_portico_front`: `avg -3.05 ms`, `p95 -24.14 ms`, `cpu +0.19 ms`, `gpu +0.11 ms`, `dc +133`
- `ext_east_corner`: `avg +0.58 ms`, `p95 -3.20 ms`, `cpu +0.36 ms`, `gpu +0.58 ms`, `dc +134`
- `driving_route`: `avg +1.17 ms`, `p95 +7.43 ms`, `cpu +1.02 ms`, `gpu +0.91 ms`, `dc +88`

## Attachment Latency & Static Memory

- **City load:** `15,945.3 ms`
- **Cold attach:** **`126.18 ms`** (`mats_ms=29.58`, `build_ms=42.29`, `flush_ms=2.62`, `mesh_cached=false`)
- **Warm re-entry attach:** **`4.64 ms`** (`mats_ms=0.01`, `build_ms=0.00`, `flush_ms=1.84`, `mesh_cached=true`)
- **Static memory (`MEMORY_STATIC`):**
  - Baseline (unloaded): `703.82 MB`
  - After cold load: `706.44 MB`
  - After cold unload: `708.75 MB` (`+4.92 MB` retained — static material/mesh/collider cache)
  - After warm load: `713.27 MB`
  - After warm unload: `717.81 MB` (`+13.99 MB` total vs. baseline; includes ongoing city chunk/texture streaming during the settle frames)

## Preserved Behaviors & Known City Warnings

- Original GIS ID `224601769` replacement, adjacent buildings (`224601768`, `822816386`, `224601770`), verified East Clay Street `CitySidewalkApron` (`0.23 m` final step drop `<= 0.29 m`), and continuous collision remain intact.
- Non-blocking pre-existing city warning observed on load: `ERROR: Missing Belle Isle 3DEP strip`.
