# The Pilot — Integration Inventory (2026-12-31, Updated)

Project name: **The Pilot** (repository `dawadwadwad-blip/RTAA`). `origin/main` (`47cc962`) still carries the legacy title `# RVA: Aggressive Altruism` and has not been modified.

This inventory reflects live `origin` refs verified via `git ls-remote --heads origin` and local HEADs in `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain` as of **2026-12-31 15:31 EST**. No branches were deleted, force-pushed, rewritten, or merged into `main`, and no active worktrees were modified.

## Already Published & Verified on `origin` (Do Not Repush)

| Branch | Verified SHA | Notes |
| --- | --- | --- |
| `perf/expanded-streaming-integration` | `0a78116` | Priority streaming, shader prewarm & visual acceptance on expanded map |
| `codex/street-network-completion` | `8a3eb86` | Circle terrain/road repairs + I-95-under-Broad crossing diagnostic |
| `tools/freeway-crossing-diagnostics` | `8a3eb86` | Same commit as `codex/street-network-completion` |
| `feat/save-integrity` | `09f742d` | Hardened Pilot profile saves with backup recovery and failure tests |
| `fix/development-tool-references` | `4f324c7` | Classifies generated and development-tool references in Godot project check |
| `codex/build-integrity-preflight` | `dedc598` | Build-integrity preflight tool, fixtures and docs |
| `feat/unified-pause-session-lifecycle` | `ecfc783` | **Integrated into `integration/day-one-alpha` (`ddaf3d6`)** |
| `feat/graphics-settings` | `7ed52eb` | **Integrated into `integration/day-one-alpha` (`ddaf3d6`)** |
| `feat/input-bindings` | `fb3f13f` | **Integrated into `integration/day-one-alpha` (`ddaf3d6`)** |
| `feat/world-interaction` | `fbce276` | **Integrated into `integration/day-one-alpha` (`ddaf3d6`)** |
| `feat/player-vehicle-recovery` | `7905a30` | **Integrated into `integration/day-one-alpha` (`ddaf3d6`)** |
| `feat/gps-routing-hardening` | `ec42ec1` | **Integrated into `integration/day-one-alpha` (`ddaf3d6`)** |
| `feat/gps-navigation` | `949c130` | Base GPS navigation (PR #36) |
| `checkpoint/the-pilot-20261230` | `53f8c54` | Checkpoint base (PR #37) |

## Branches Pending Publication (Priority Order)

| Priority | Branch | Local HEAD | Remote HEAD | Status | Dependencies / Integrated Into | Remaining Blockers |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `integration/day-one-alpha` | `ddaf3d6` | Missing | **New** | Includes `rc/the-pilot-20261230`, `feat/unified-pause-session-lifecycle` (`ecfc783`), `feat/gps-routing-hardening` (`ec42ec1`), `feat/graphics-settings`, `feat/input-bindings`, `feat/world-interaction`, `feat/player-vehicle-recovery`, `feat/audio-settings`, and `feat/environmental-ambience` (`d8c97eb`) | Not yet containing `feat/save-integrity` (`09f742d`), `codex/build-integrity-preflight` (`dedc598`), `fix/development-tool-references` (`4f324c7`), or `integration/deferred-landmark-staging` (`9690aee`) |
| 2 | `integration/wickham-house-pilot` | `3f2d70e` | Missing | **New** | Built on `rc/the-pilot-20261230` + `feat/wickham-house-interior` (`dbbc29e`) | Included in `perf/interior-visibility` |
| 3 | `perf/interior-visibility` | `ed5b57b` | Missing | **New** | Built on `integration/wickham-house-pilot` (`3f2d70e`) | Verify portal culling across additional interiors |
| 4 | `integration/monumental-church-pilot` | `fad8860` | Missing | **New** | Merges `feat/monumental-church` (`9529dc9`); wires Monumental Church + `InteriorVisibilityController` | `perf/interior-visibility` (`ed5b57b`) is not an ancestor; staged inside `integration/deferred-landmark-staging` (`9690aee`) |
| 5 | `feat/monumental-church` | `9529dc9` | Missing | **New** | Base HABS VA-1241 / GIS 224530979 landmark | Ancestor of `integration/monumental-church-pilot` |
| 6 | `feat/wickham-house-interior` | `dbbc29e` | Missing | **New** | Base HABS VA-310 / GIS 224601769 interior & streamer | Ancestor of `integration/wickham-house-pilot`; 171 untracked `.uid` files preserved |
| 7 | `feat/day-night-cycle` | `9f521b8` | Missing | **New** | Branched from `checkpoint/the-pilot-20261230`; optional cycle + 12-light cap | 6 untracked files/review reports preserved; daytime default pending visual review |
| 8 | `feat/environmental-ambience` | `d8c97eb` | Missing | **New** | Includes `feat/audio-settings` (`65a04d3`); **integrated into `integration/day-one-alpha`** | Verify audio mix & day/night transitions in-game |
| 9 | `feat/audio-settings` | `65a04d3` | Missing | **New** | Built on `rc/the-pilot-20261230`; **integrated into `integration/day-one-alpha`** | Ancestor of `feat/environmental-ambience` |
| 10 | `integration/deferred-landmark-staging` | `9690aee` | Missing | **New** | Merges `fad8860`, registers both landmarks in VCU campus, adds `38d0052` freeway diagnostic, ports staged cell jobs/guard/visual drain from `0a78116` | Review/promote into next Day One Alpha candidate |
| 11 | `rc/the-pilot-20261230` | `32902a3` | Missing | **New** | Ancestor of `integration/day-one-alpha` | 3 dirty files preserved (`free_drive.gd`, `freeway_clearance.gd`, `verify_pilot_rc.gd`) |
| 12 | `perf/multi-district-streaming-fix` | `5cf8e3c` | Missing | **New** | Ancestor of `rc/the-pilot-20261230` | Push for history completeness |
| 13 | `feat/expanded-ambient-traffic` | `0c7a48e` | `92ee6d5` | **Ahead** | Ancestor of `perf/multi-district-streaming-fix` and `rc/the-pilot-20261230` | Fast-forward push pending |
| 14 | `docs/the-pilot-integration-inventory-20261231` | Updated HEAD | Missing | **New** | Branched from `checkpoint/the-pilot-20261230` (`53f8c54`) | Documentation branch in `Pilot-Docs-Sync` |

## Superseded, Alias & Experimental Branches (Retained, Not Deleted)

- `perf/expanded-streaming-baseline` (`4eddc3e`) — Superseded by `codex/street-network-completion` (`8a3eb86`); 5 dirty benchmark files preserved.
- `audit/gps-routing-hardening` (`6c0a8e5`) — Ancestor of synced `feat/gps-routing-hardening` (`ec42ec1`).
- `perf/render-batching-pilot` (`82a017d`, synced) — Experimental; do not merge (~1–6% fewer draw calls).
- `perf/texture-atlas-pilot` (`472e717`, synced) — Experimental; stopped, no benefit (680 dirty files preserved).
- `perf/streaming-chunk-priority` (`8412c57`, synced) — Already integrated into streaming branches.

## Prioritized Integration Queue for Astra

1. Publish the 14 pending branches above using existing Windows Git credentials (no `--force`).
2. Promote `integration/deferred-landmark-staging` (`9690aee`) onto the integration line once verified against `integration/day-one-alpha` (`ddaf3d6`).
3. Merge `feat/save-integrity` (`09f742d`), `codex/build-integrity-preflight` (`dedc598`), and `fix/development-tool-references` (`4f324c7`) so save protection, preflight checks, and tool-reference checks gate releases.
4. Run visual & audio acceptance (day/night lighting, streetlight cap, audio bus mix, graphics presets, Monumental Church + Wickham House portals, and I-95-under-Broad crossing) before opening any PR into `main`.
