# The Pilot — Integrated Release Candidate (`rc/the-pilot-20261230`)

Built in isolated worktree `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-RC` starting from `perf/multi-district-streaming-fix` (`5cf8e3c`). **Not merged into `main`.** Active checkout (`RTAA-EastMain`) and approved visual baselines were not modified.

## Source Commit Inventory

| Area | Source Branch / Commit | Status |
| --- | --- | --- |
| Base World, Belle Isle, Quarry Spring, Mayo Park, Sound, HUD, Facades, Opening Flow | `checkpoint/the-pilot-20261230` (`a9791d1`, already merged in `5cf8e3c`) | Included |
| GPS Navigation & Routing | `feat/gps-navigation` / `audit/gps-routing-hardening` (`949c130`, already in `5cf8e3c`) | Included |
| Expanded Ambient Traffic (CH, SB, DT) + LOD/Spawn Hardening | `feat/expanded-ambient-traffic` (`0c7a48e`) | Included |
| Priority-Based Chunk Streaming + Shader Prewarm | `perf/streaming-chunk-priority` (`5477bb1`, `8412c57`) via `perf/multi-district-streaming-fix` (`5cf8e3c`) | Included |
| Unsuccessful Rendering Pilots | `perf/render-batching-pilot` (`82a017d`), `perf/texture-atlas-pilot` (`472e717`) | **Excluded** |
| Divergent Older Street-Network Branch | `codex/street-network-completion` (`99ef807` — predates Belle Isle, GPS, audio, HUD, traffic) | **Excluded** |

## Active Map-Generation & GPS Fingerprints

- **Scene**: `res://assets/rva_gis/pilot/richmond_free_drive.tscn`
  - **SHA-256**: `1B3FCC3B3148822DA9FCD44234CE9845894B7BDE7CD5790F826B1E086F18F65E`
  - **Referenced generations**: `free_drive_df2bf7c6e1022e20`, `cells_1795137847_366593`
- **GPS graph**: `res://assets/rva_gis/pilot/rva_gps_graph.json`
  - **SHA-256**: `52257DB124FD38B9787344C7C52C1133EC26C9B04AA54433628AD5BFA2F34A45`
  - **Schema**: `rva-gps-graph/1` (`19,044` nodes, `20,097` edges, `377` streets)
- **Local edit preserved in `RTAA-EastMain`**: `tools/build_gps_graph.py` (uncommitted fingerprinting enhancement left untouched).

## Playable Launcher

Run `Play-The-Pilot-RC.cmd`. It verifies `free_drive_df2bf7c6e1022e20` is present in `richmond_free_drive.tscn` before launching Godot 4.7.2 (`gl_compatibility`) with expanded traffic enabled (`RVA_TRAFFIC_DENSITY=1.0`, configurable via environment variable).

## Review Checklist (Manual Inspection)

- [ ] Spawn in Church Hill (N 21st St) — verify road grounding, building façades, HUD, and ambient pedestrians.
- [ ] Drive continuously Church Hill → Shockoe Bottom → Downtown — check chunk transitions for stalls (>250 ms), wheel grounding, and turning arcs.
- [ ] Observe ambient traffic — confirm cars yield to pedestrians/player, respect one-way streets, and don't pop in directly ahead.
- [ ] Exit vehicle and walk across a curb/crosswalk, then re-enter vehicle — confirm clean transition and audio.
- [ ] Set a GPS waypoint across districts and follow route guidance.
- [ ] Use DevTeleport to jump between Church Hill and Shockoe Bottom — confirm collision-first landing with no fall-through.
- [ ] Check Belle Isle / Quarry Spring / Mayo Park access if inspecting riverfront areas.
