# The Pilot — Integration Inventory (2026-12-31)

Project name: **The Pilot** (repository `dawadwadwad-blip/RTAA`). `origin/main` (`47cc962`) still carries the legacy title `# RVA: Aggressive Altruism` and has not been modified.

This inventory records local verified work in `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game` against live remote refs on `origin` as of **2026-12-31**. No branches were deleted, force-pushed, rewritten, or merged into `main`, and no active worktrees were modified.

## Sandbox Publication Note

Direct `git push` from the sandbox environment failed with MSYS2 `sh.exe` access denial (`0xC0000022` on `\BaseNamedObjects\msys-2.0S5-...`), blocking `git credential-manager`. Run the exact push commands provided in the sync report from a standard Windows PowerShell or Terminal session with existing Git credentials to publish the remaining branches.

## Core & Target Feature Branches

| Branch | Local Commit | Remote Commit | Remote Sync | Verification Status | Dependencies | Remaining Blockers |
| --- | --- | --- | --- | --- | --- | --- |
| `codex/build-integrity-preflight` | `dedc598` | `dedc598` | Synced | Tool, fixtures & docs committed; clean worktree | `checkpoint/the-pilot-20261230` (`53f8c54`) | Locked worktree (`RTAA-Preflight-XG9BH`); integrate into CI/preflight flow |
| `feat/unified-pause-session-lifecycle` | `ecfc783` | `ecfc783` | Synced | Hook assertion fix committed; clean (prunable external path `C:\Users\dan-w\Pause-lifecycle`) | `feat/input-bindings` (`fb3f13f`) | Not yet ancestor of `integration/day-one-alpha` (`c247265` merged earlier; `ecfc783` pending) |
| `feat/graphics-settings` | `7ed52eb` | `7ed52eb` | Synced | Story-independent graphics settings & benchmarks committed; clean worktree | `rc/the-pilot-20261230` base (`f5a7d0f`) | Ancestor of `integration/day-one-alpha`; visual QA across presets on target hardware |
| `codex/street-network-completion` | `8a3eb86` | `99ef807` | **Ahead (push pending)** | Circle terrain/road repairs (`4eddc3e`) + I-95-under-Broad diagnostic tool (`8a3eb86`); clean worktree | `origin/codex/street-network-completion` (`99ef807`) | Not ancestor of `rc/the-pilot-20261230`; rebase/cherry-pick or merge review against expanded RC |
| `feat/expanded-ambient-traffic` | `0c7a48e` | `92ee6d5` | **Ahead (push pending)** | LOD overlap gate, spawn path guard & production soak tests; clean worktree | `checkpoint/the-pilot-20261230` (`53f8c54`) | Ancestor of `perf/multi-district-streaming-fix` and `rc/the-pilot-20261230` |
| `perf/multi-district-streaming-fix` | `5cf8e3c` | Missing | **New (push pending)** | Streaming priority + shader prewarm integrated onto expanded traffic; clean worktree | `feat/expanded-ambient-traffic` (`0c7a48e`) | Ancestor of `rc/the-pilot-20261230`; push for remote traceability |
| `perf/expanded-streaming-integration` | `0a78116` | Missing | **New (push pending)** | Priority streaming & shader prewarm on expanded map (`5c576df`) + visual acceptance (`0a78116`) | `codex/street-network-completion` (`4eddc3e`) | Worktree has 21 dirty probe/tool files (`_probe_*.gd`, modified tools) preserved untouched; verify dirty changes before closing |
| `feat/day-night-cycle` | `9f521b8` | Missing | **New (push pending)** | Auto-load saved day-night settings + hysteresis streetlight pool (12-light cap) | `checkpoint/the-pilot-20261230` (`53f8c54`) | 6 untracked files/review reports in `Day-night-cycle` preserved untouched; daytime default pending visual review |
| `feat/audio-settings` | `65a04d3` | Missing | **New (push pending)** | Unified audio settings, bus layout, pause menu & tests; clean worktree | `rc/the-pilot-20261230` (`32902a3`) | Ancestor of `feat/environmental-ambience` |
| `feat/environmental-ambience` | `d8c97eb` | Missing | **New (push pending)** | Procedural geographically dynamic ambience wired to day-night cycle; clean worktree | `feat/audio-settings` (`65a04d3`), `rc/the-pilot-20261230` | Integrated into `integration/day-one-alpha` (`ddaf3d6`); verify full audio mix in-game |
| `feat/wickham-house-interior` | `dbbc29e` | Missing | **New (push pending)** | Standalone interior, batched meshes, HABS VA-310 checks, proximity streamer & GIS 224601769 hook | `checkpoint/the-pilot-20261230` (`53f8c54`) | 171 untracked `.uid` files in `Wickham-House` preserved untouched; ancestor of `integration/wickham-house-pilot` |
| `integration/wickham-house-pilot` | `3f2d70e` | Missing | **New (push pending)** | Full-city integration, static cache, East Clay St sidewalk apron & A/B benchmark report | `rc/the-pilot-20261230` (`32902a3`), `feat/wickham-house-interior` (`dbbc29e`) | Pending review/merge into Day One Alpha or next integration branch |
| `perf/interior-visibility` | `ed5b57b` | Missing | **New (push pending)** | Reusable interior zone/portal visibility controller for GL Compatibility; clean worktree | `integration/wickham-house-pilot` (`3f2d70e`) | Verify portal culling across additional interiors (e.g., Monumental Church) |
| `feat/monumental-church` | `9529dc9` | Missing | **New (push pending)** | Explorable Monumental Church (HABS VA-1241, GIS 224530979), static cache, cold/warm + day/night checks; clean worktree | `checkpoint/the-pilot-20261230` (`53f8c54`) | Not yet integrated into `integration/day-one-alpha` or `perf/interior-visibility` |
| `rc/the-pilot-20261230` | `32902a3` | Missing | **New (push pending)** | Release candidate with whole-circle streets, GPS, traffic, RC verifier & corrected docs | `perf/multi-district-streaming-fix` (`5cf8e3c`) | 3 dirty files in `Pilot-RC` (`free_drive.gd`, `freeway_clearance.gd`, `verify_pilot_rc.gd`) preserved untouched |
| `integration/day-one-alpha` | `ddaf3d6` | Missing | **New (push pending)** | Latest integrated Alpha candidate: RC + GPS hardening + recovery + graphics + input + pause + ambience/audio/lighting + Windows packaging | `rc/the-pilot-20261230`, `feat/gps-routing-hardening`, `feat/graphics-settings`, `feat/input-bindings`, `feat/world-interaction`, `feat/environmental-ambience` | Confirm `ecfc783` test fix cherry-pick/merge, `codex/street-network-completion` parity, Monumental Church & Wickham House integration |

## Other Synced Feature Branches (Already on Remote)

- `checkpoint/the-pilot-20261230` (`53f8c54`) — Synced (PR #37 base).
- `feat/gps-navigation` (`949c130`) — Synced (PR #36).
- `feat/gps-routing-hardening` (`ec42ec1`) — Synced (aligned to RC map; ancestor of `integration/day-one-alpha`).
- `feat/player-vehicle-recovery` (`7905a30`) — Synced (ancestor of `integration/day-one-alpha`).
- `feat/world-interaction` (`fbce276`) — Synced (ancestor of `integration/day-one-alpha`).
- `feat/input-bindings` (`fb3f13f`) — Synced (1 untracked `godot/station_trial/assets/assets/` directory in worktree preserved).

## Superseded, Alias & Experimental Branches (Retained, Not Deleted)

- **Superseded / Alias local branches**:
  - `perf/expanded-streaming-baseline` (`4eddc3e`) — Exact duplicate commit of `codex/street-network-completion` before `8a3eb86`; 5 dirty benchmark files in `.ai/worktrees/expanded-baseline`.
  - `audit/gps-routing-hardening` (`6c0a8e5`) — Ancestor of `feat/gps-routing-hardening` (`ec42ec1`).
  - `perf/multi-district-streaming-fix` (`5cf8e3c`) — Superseded in `rc/the-pilot-20261230` and `integration/day-one-alpha` (retained for history/push).
  - `feat/audio-settings` (`65a04d3`) — Included inside `feat/environmental-ambience` (`d8c97eb`).
  - `feat/wickham-house-interior` (`dbbc29e`) — Included inside `integration/wickham-house-pilot` (`3f2d70e`).
- **Reference / Experimental branches (already on remote)**:
  - `perf/render-batching-pilot` (`82a017d`) — Runtime per-chunk batching pilot; minimal benefit (~1–6% fewer draw calls). Do not merge.
  - `perf/texture-atlas-pilot` (`472e717`) — Single-block texture atlas pilot; pipeline verified, no benefit, stopped. Worktree has 680 dirty files preserved.
  - `perf/streaming-chunk-priority` (`8412c57`) — Original priority/prewarm branch; integrated into `perf/multi-district-streaming-fix` and `perf/expanded-streaming-integration`.
- **Legacy review / detached worktrees at `3b596d5`** (do not delete; contain 344–392 dirty files each): `HUD-review`, `N28-review`, `Traffic-perf`, `Traffic-review`, and detached `.ai/worktrees/road-network-regression-tests`, `street-jp-*`, `street-n21-*`, `street-n26-grade`.
- **Secondary local clones (outside `RTAA-EastMain`)**:
  - `RTAA-Freebuff-R-GD-05` (`codex/r-qg-05-receipt-index` at `9e52334`, 3 dirty files; local `origin` points to `RTAA-Quality-Gate-Review`).
  - `RTAA-Unified-Demo` (`freebuff/integration-demo` at `c9784bf`, matches remote; 24 dirty files/UIDs).
  - `RTAA-Godot-GitHub-Integration` (`codex/quality-gate-local-integration` at `3442345`, matches remote).
  - `RTAA-Godot-GitHub-Verification` (`codex/godot-source-integration` at `d821d17`, matches remote; 8 untracked UID/tool files).
  - `RTAA-Godot-Fresh-Verification` (`codex/godot-source-integration` at `d821d17`, local origin points to `RTAA-Godot-GitHub-Integration`).

## Prioritized Integration Queue for Astra

1. **Publish remaining local branches from Windows PowerShell** (exact commands in handoff report) so remote matches local verified HEADs.
2. **Merge `codex/build-integrity-preflight` (`dedc598`)** into the integration line so build-integrity checks gate subsequent merges.
3. **Consolidate `integration/day-one-alpha` (`ddaf3d6`)**: pull in the `feat/unified-pause-session-lifecycle` test fix (`ecfc783`), and reconcile `codex/street-network-completion` (`8a3eb86`) + `perf/expanded-streaming-integration` (`0a78116`) terrain/freeway/streaming changes.
4. **Integrate Landmark Interiors + Portal Culling**: bring in `perf/interior-visibility` (`ed5b57b`, which carries `integration/wickham-house-pilot` and `feat/wickham-house-interior`) followed by `feat/monumental-church` (`9529dc9`).
5. **Visual & Audio Acceptance Gate**: run in-game checks for daytime/nighttime streetlight balance (`feat/day-night-cycle` / `feat/environmental-ambience`), audio bus mix, graphics presets, and I-95-under-Broad crossing before any PR into `main`.
