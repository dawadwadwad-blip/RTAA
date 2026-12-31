# The Pilot

[The Pilot story guide](docs/RVA_PILOT_STORY.md) governs all story, dialogue and gameplay design. Wilson White runs Richmond's Utopia Pilot Program with one year, one dollar and SUAV (Sport Utility Administrative Vehicle), a secondhand kei truck. He needs neighborhood signatures on a Compromise Map while keeping his public pledge to protect homes, parking spots and porches.

The playable project is Godot 4.7.2 in [godot/station_trial](godot/station_trial), starting at `pilot_start.tscn`. Follow the [open-world priorities](docs/Richmond_Open_World_First.md) for Church Hill and Shockoe Bottom. Keep archived materials, standalone regression fixtures and older engine prototypes out of narrative decisions.

[Free-roam games and mission tone](docs/Pilot_Office_Hours.md) · Stop SUAV and press G for Hill Roll or B for Coffee Run.

## Development status

- Active playable scope: Church Hill and Shockoe Bottom Free Drive in Godot 4.7.2.
- Current source work: The Pilot story/opening rename, Free Drive world and review tools, and expanded Richmond traffic.
- Verified on 30 December 2026:
  - GPS navigation: 47 checks passed, 0 failed (`tools/verify_gps_navigation.gd`).
  - Expanded ambient traffic: 22 checks passed, 0 failed (`tools/test_expanded_traffic.gd`).
  - Traffic simulation: 132 checks passed, 0 failed (`tests/run_traffic.gd`).
  - Python checks: 53 passed in the targeted suite; `test_world_pipeline` needs `cv2` and `test_vehicle_drive_recovery` reports a pre-existing `ACCELERATION` mismatch.
- Remaining work: visual review of new facades, roofs, traffic and GPS overlays in the running game; target-device performance checks; full playthrough checks. Tests do not replace those reviews.

## Branch inventory

Published branches:

| Branch | Scope | Notes |
| --- | --- | --- |
| `feat/gps-navigation` | GPS routing, map and navigation | Draft PR #36; 47 checks passed. |
| `checkpoint/the-pilot-20261230` | The Pilot docs/rename, Free Drive world tools, tests and authoring records | Draft PR #37 stacked on `feat/gps-navigation`; generated assets, meshes, imagery, recordings, caches and credentials excluded. |
| `feat/expanded-ambient-traffic` | Expanded Church Hill, Shockoe and Downtown traffic and pedestrians | Draft PR #38 stacked on the checkpoint branch; 22 checks passed. |
| `codex/street-network-completion` | Whole-circle Free Drive street build and terrain join | Draft PR #39; one pre-existing Python network test still fails. |
| `codex/rva-gis-east-main-dressing` | Streamed East Main storefronts and props | Updated draft PR #26. |
| `codex/provider-neutral-quality-gates` | Quality gates and acceptance contract | Updated draft PR #27; 11 local commits published. |
| `codex/quality-gate-local-integration` | Quality gate check against the local Church Hill demo | Draft PR; depends on `codex/provider-neutral-quality-gates`. |
| `antigravity/r-tr-02-church-hill-traffic` | Standalone traffic preload path fix | Draft PR #40; 132 checks passed. |
| `freebuff/sp03-birdie-mission-12` | Mission 12 Birdie free-drive entry and exit | Draft PR #41 stacked on `freebuff/sp03-birdie-house`. |
| `perf/render-batching-pilot`, `perf/streaming-chunk-priority`, `perf/texture-atlas-pilot` | Streaming and rendering measurements | Pushed as reference experiments. |

Local-only work and publishing notes:

- `RTAA-Freebuff-R-GD-05` has no GitHub remote yet. Its branch is `codex/r-qg-05-receipt-index` at `9e52334`. Review the three uncommitted handoff changes, then run:
  ```shell
  cd RTAA-Freebuff-R-GD-05
  git add AGENTS.md docs/Remote_Development_Queue.md "ai_coordination/FREEBUFF_HANDOFF (1).md"
  git commit -m "Record the R-GD-05 handoff and queue update"
  git remote add github https://github.com/dawadwadwad-blip/RTAA.git
  git push -u github codex/r-qg-05-receipt-index
  ```
- Detached audit worktrees under `.ai/worktrees/` keep unfinished local work. They are not branches and are not published.
- Local generated GIS scenes, large meshes, recordings, Street View sources and caches stay outside Git.

## Historical GIS setup

## Run the first-drive audit

Use Python 3.11+ from the project root. Place the existing `Richmond_Unreal_First_Drive.zip` and optional `Richmond_Driving_Test.html` in `inputs/`. Keep the original download notices with both files.

```shell
python tools/run_task.py S0-01 -- python -m unittest discover -s tests -v
python tools/run_task.py S0-01 -- python tools/baseline_inventory.py --bundle inputs/Richmond_Unreal_First_Drive.zip --html inputs/Richmond_Driving_Test.html
```

`reports/baseline.json` gives the exact bundle hash, member list, route length and data counts. Repeating the audit gives the same inventory for the same input bytes. Attempts and their logs accumulate in `reports/runs/` and the runner refreshes `DEV_STATE.md` automatically.

The [pilot data contract](docs/Pilot_Data_Contract.md) records east-side coverage, source licenses, projection grids and three street controls. **S1-01** begins with two adjacent terrain tiles. **S0-03** is the separate Unreal smoke test on the target PC.
