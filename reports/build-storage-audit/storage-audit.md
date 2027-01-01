# The Pilot - Build Storage Audit

- Generated: 2027-01-01T16:12:52Z (read-only audit; no assets deleted or modified)
- Workspace: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game`
- Repository: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain`
- Actual usage source: GetCompressedFileSizeW

## Summary

| Metric | Value |
| --- | --- |
| Git worktrees (registered / unregistered) | 71 / 8 |
| Dirty worktrees (protected) | 35 |
| Export directories scanned | 2 |
| Files inventoried / logical bytes | 395515 / 171.8 GiB (184446044900 B) |
| Unique actual bytes on disk | 168.2 GiB (180598731422 B) |
| Duplicate hardlink bytes avoided | 3.6 GiB (3233 multi-link files) |
| Files with links outside scanned scope | 191491 |
| Junctions/symlinks not traversed | 51 |
| Protected / Review / Cleanup candidates | 82 / 577 / 194 |
| Cleanup candidates: logical / reclaimable actual | 32.8 GiB / 10.0 GiB |
| Scan errors | 0 |

Reclaimable actual bytes exclude any file whose link count is not fully accounted for inside cleanup candidates, so externally hardlinked files are never over-claimed. On OneDrive-backed workspaces, synced files commonly carry a staging hardlink under `.tmp.driveupload` outside this workspace; those files are counted once for actual usage but not as reclaimable.

Classifications are advisory. No cleanup was performed; repository policy to preserve local edits and previous verified Windows packages still applies.

### Categories

| Category | Items | Logical | Unique actual | Cleanup candidates | Cleanup logical | Cleanup reclaimable actual | Protected | Review |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| cooked_gis_generation | 720 | 91.0 GiB | 91.0 GiB | 168 | 21.2 GiB | 9.8 GiB | 34 | 518 |
| import_cache | 52 | 2.1 GiB | 2.1 GiB | 24 | 1.1 GiB | 164.6 MiB | 0 | 28 |
| old_export | 2 | 10.5 GiB | 10.5 GiB | 2 | 10.5 GiB | 0 B | 0 | 0 |
| worktree | 79 | 161.3 GiB | 161.3 GiB | 0 | 0 B | 0 B | 48 | 31 |

_The `worktree` category includes nested generation and cache items, so category rows are not additive; use the Summary totals for unique actual bytes._

## Dirty Worktree Reconciliation

35 dirty worktrees. Referenced by active launcher or integration candidate: 12; unresolved source work: 30; redundant-generated-only: 3; unpushed worktrees: 6 (258 commits); status errors: 0.

Triage path counts: 1364 redundant generated (R) / 548 generated evidence (E) / 14181 unresolved source-index (S). Priority mix: P0-blocking=9, P1-high=9, P2-medium=12, P3-low=2, P4-generated-only=3.

Refs: `L`=referenced by an active launcher, `I`=integration candidate, `i`=referenced by another integration candidate, `-`=none. S/U/N = staged / unstaged / untracked paths. Triage `R/E/S` = redundant generated (regenerable, untracked only) / generated evidence (reports, outputs, review) / unresolved source-index paths. `*` = no upstream; unpushed count is commits not reachable from any remote-tracking ref.

| Pri | ID | Worktree | Branch | HEAD | Upstream | S/U/N | Unpushed | Refs | R/E/S |
| --- | --- | --- | --- | --- | --- | --- | ---: | --- | --- |
| P0-blocking | wt005 | Day-One-Alpha | integration/day-one-alpha | `ddaf3d6bbeff` | none | 12/3/0 | 0* | LIi | 0/0/13 |
| P0-blocking | wt031 | Pilot-Unity | integration/pilot-unified-alpha | `34cede2c58ce` | none | 0/3/4 | 3* | LI | 0/0/7 |
| P0-blocking | wt020 | Monroe | feat/monroe-hotel | `112b169ef11c` | none | 0/7/3 | 2* | LI | 0/0/10 |
| P0-blocking | wt001 | RTAA-EastMain | feat/save-integrity | `09f742d14152` | origin/feat/save-integrity (up to date +0/-0) | 0/32/68 | 0 | Li | 2/1/97 |
| P0-blocking | wt032 | build-storage-audit | tools/build-storage-audit | `03dd07d703fd` | origin/tools/build-storage-audit (up to date +0/-0) | 0/3/0 | 0 | LI | 0/0/3 |
| P0-blocking | wt027 | Pilot-RC | rc/the-pilot-20261230 | `32902a33cca6` | none | 0/1/0 | 0* | LI | 0/0/1 |
| P0-blocking | wt053 | RTAA-Input-Bindings | feat/input-bindings | `fb3f13f0349e` | origin/feat/input-bindings (up to date +0/-0) | 0/0/28 | 0 | L | 1/0/27 |
| P0-blocking | wt070 | Wickham-Pilot-Integration | perf/interior-visibility | `ed5b57b71ea4` | none | 0/2/1 | 0* | L | 0/0/3 |
| P0-blocking | wt071 | Pause-lifecycle | feat/unified-pause-session-lifecycle | `ecfc783f3311` | origin/feat/unified-pause-session-lifecycle (up to date +0/-0) | 0/0/1 | 0 | L | 0/0/1 |
| P1-high | wt046 | street-jp-profile | detached | `3b596d588098` | none | 388/0/5 | 0* | - | 0/1/392 |
| P1-high | wt047 | street-jp-views | detached | `3b596d588098` | none | 388/0/7 | 0* | - | 0/2/393 |
| P1-high | wt048 | street-n21-stops | detached | `3b596d588098` | none | 388/0/6 | 0* | - | 0/3/391 |
| P1-high | wt049 | street-n21-walls | detached | `3b596d588098` | none | 388/0/3 | 0* | - | 0/1/390 |
| P1-high | wt050 | street-n26-grade | detached | `3b596d588098` | none | 388/0/7 | 0* | - | 0/2/393 |
| P1-high | wt044 | road-network-regression-tests | detached | `3b596d588098` | none | 388/0/7 | 0* | - | 1/0/394 |
| P1-high | wt072 | RTAA-Freebuff-R-GD-05 | codex/r-qg-05-receipt-index | `9e523342b49f` | none | 0/2/1 | 248* | - | 0/0/3 |
| P1-high | wt077 | RTAA-R-TR-02 | antigravity/r-tr-02-church-hill-traffic | `02df12855eaf` | none | 0/20/1 | 1* | - | 1/0/20 |
| P1-high | wt015 | First-in-Dright-Prototype | feat/first-in-dright-prototype | `8739ec1e855e` | origin/feat/first-in-dright-prototype (ahead +3/-0) | 0/5/2 | 3 | - | 0/0/7 |
| P2-medium | wt019 | HUD-review | review/hud-wayfinding | `3b596d588098` | none | 0/32/1825 | 0* | - | 169/102/1586 |
| P2-medium | wt025 | N28-review | review/n28-broad-marshall | `3b596d588098` | none | 0/31/3453 | 0* | - | 181/350/2953 |
| P2-medium | wt045 | streaming-perf | perf/texture-atlas-pilot | `472e7177b3c2` | origin/perf/texture-atlas-pilot (up to date +0/-0) | 0/52/4021 | 0 | - | 184/10/3879 |
| P2-medium | wt058 | Traffic-perf | perf/traffic-ambient-optimization | `3b596d588098` | none | 0/31/1728 | 0* | - | 169/12/1578 |
| P2-medium | wt059 | Traffic-review | review/church-hill-traffic-3int | `3b596d588098` | none | 0/31/1746 | 0* | - | 169/11/1597 |
| P2-medium | wt004 | Day-night-cycle | feat/day-night-cycle | `9f521b854519` | none | 0/0/8 | 0* | - | 0/2/6 |
| P2-medium | wt079 | RTAA-Unified-Demo | freebuff/integration-demo | `c9784bf45452` | origin/freebuff/integration-demo (up to date +0/-0) | 0/11/14 | 0 | - | 14/0/11 |
| P2-medium | wt014 | First-in-Dright-art-earls-mustard-brand-kit | art/earls-mustard-signage-prefabs | `87d0987c174d` | none | 0/0/14 | 0* | - | 0/0/14 |
| P2-medium | wt008 | Dright-Launch-Event | art/dright-launch-event | `6aeb15b21a2c` | origin/art/dright-launch-event (up to date +0/-0) | 0/0/27 | 0 | - | 22/0/5 |
| P2-medium | wt075 | RTAA-Godot-GitHub-Verification | codex/godot-source-integration | `d821d1711e88` | origin/codex/godot-source-integration (up to date +0/-0) | 0/0/8 | 0 | - | 7/0/1 |
| P2-medium | wt039 | expanded-baseline | perf/expanded-streaming-baseline | `4eddc3e5c203` | none | 0/1/4 | 0* | - | 0/0/5 |
| P2-medium | wt021 | Monumental-Church | feat/monumental-church | `9529dc99b7c3` | none | 0/1/0 | 0* | - | 0/0/1 |
| P3-low | wt016 | Floating-road-pilot | fix/floating-road-pilot | `6dd87d1ddc3b` | origin/fix/floating-road-pilot (up to date +0/-0) | 0/0/50 | 0 | LI | 0/50/0 |
| P3-low | wt052 | RTAA-fix-dev-tool-refs | fix/development-tool-references | `4f324c775bf3` | origin/fix/development-tool-references (up to date +0/-0) | 0/0/1 | 0 | LI | 0/1/0 |
| P4-generated-only | wt010 | Egyptian-Building-Detail | art/egyptian-building-detail | `e8bebc2766b3` | none | 0/0/266 | 1* | LI | 266/0/0 |
| P4-generated-only | wt076 | RTAA-Quality-Gate-Review | codex/provider-neutral-quality-gates | `9a490e29f0c4` | origin/codex/provider-neutral-quality-gates (up to date +0/-0) | 0/0/7 | 0 | - | 7/0/0 |
| P4-generated-only | wt069 | Wickham-House | feat/wickham-house-interior | `dbbc29ed0132` | none | 0/0/171 | 0* | - | 171/0/0 |

### Astra Prioritized Review List

Showing 12 of 35 in priority order (full ordered list in JSON).

| Rank | Priority | Worktree | Why | Recommended review |
| ---: | --- | --- | --- | --- |
| 1 | P0-blocking | Day-One-Alpha | active launcher Play-The-Pilot-Alpha.cmd; integration candidate; referenced by integration candidate; 12 staged; 3 unstaged; 13 unresolved source | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 2 | P0-blocking | Pilot-Unity | active launcher Play-The-Pilot-Alpha.cmd; integration candidate; 3 unstaged; 4 untracked; 7 unresolved source | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 3 | P0-blocking | Monroe | active launcher Play-The-Pilot-Alpha.cmd; integration candidate; 7 unstaged; 3 untracked; 10 unresolved source | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 4 | P0-blocking | RTAA-EastMain | active launcher Play-The-Pilot-RC.cmd; referenced by active launcher; referenced by integration candidate; 32 unstaged; 68 untracked; 97 unresolved source; 1 generated evidence; 2 redundant generated | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 5 | P0-blocking | build-storage-audit | active launcher Play-The-Pilot-Alpha.cmd; integration candidate; 3 unstaged; 3 unresolved source | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 6 | P0-blocking | Pilot-RC | active launcher Play-The-Pilot-RC.cmd; integration candidate; 1 unstaged; 1 unresolved source | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 7 | P0-blocking | RTAA-Input-Bindings | active launcher Play-The-Pilot-RC.cmd; 28 untracked; 27 unresolved source; 1 redundant generated | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 8 | P0-blocking | Wickham-Pilot-Integration | active launcher Play-The-Pilot-RC.cmd; 2 unstaged; 1 untracked; 3 unresolved source | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 9 | P0-blocking | Pause-lifecycle | active launcher Play-The-Pilot-RC.cmd; 1 untracked; 1 unresolved source | Review and preserve local edits now; resolve or explicitly hand off before unified build approval. Do not stash, reset, clean, or remove. |
| 10 | P1-high | street-jp-profile | 388 staged; 5 untracked; 392 unresolved source; 1 generated evidence | Inspect staged index / unpushed commits and unresolved source; assign owner or decision. Keep untouched until the unified build is approved. |
| 11 | P1-high | street-jp-views | 388 staged; 7 untracked; 393 unresolved source; 2 generated evidence | Inspect staged index / unpushed commits and unresolved source; assign owner or decision. Keep untouched until the unified build is approved. |
| 12 | P1-high | street-n21-stops | 388 staged; 6 untracked; 391 unresolved source; 3 generated evidence | Inspect staged index / unpushed commits and unresolved source; assign owner or decision. Keep untouched until the unified build is approved. |

### Advisory Cleanup Plan

- Status: **advisory_blocked_until_unified_build_approved** - advisory only; no actions performed.
- Safety: Read-only audit: nothing was modified, stashed, reset, removed or deleted. Every phase below is advisory and blocked until the owner/Astra approves the unified build.
0. **Freeze and preserve all dirty worktrees** - _blocked_pending_unified_build_approval_ - Treat all dirty worktrees as protected; no stash, reset, checkout, remove, clean or delete while the unified build is unapproved. Worktrees (35): Day-One-Alpha, Pilot-Unity, Monroe, RTAA-EastMain, build-storage-audit (+30 more).
1. **Resolve unresolved source/index work** - _advisory_pending_astra_review_ - Review linked/dirty work in priority order. Commit, hand off, or explicitly defer source work; keep staged and unpushed work intact. Do not discard local edits. Worktrees (30): Day-One-Alpha, Pilot-Unity, Monroe, RTAA-EastMain, build-storage-audit (+25 more).
2. **Review generated evidence** - _advisory_pending_astra_review_ - Confirm untracked reports/outputs/review artifacts are reproducible evidence before they are ever treated as disposable; preserve until reviewed. Worktrees (14): RTAA-EastMain, street-jp-profile, street-jp-views, street-n21-stops, street-n21-walls (+9 more).
3. **Post-approval regeneration of redundant generated files** - _blocked_pending_unified_build_approval_ - Only after unified build approval: regenerate or discard untracked caches, cooked GIS generations, .uid/.import metadata listed in triage. Never touch tracked/staged files or generated evidence. This audit performs no cleanup. Worktrees (15): RTAA-EastMain, RTAA-Input-Bindings, road-network-regression-tests, RTAA-R-TR-02, HUD-review (+10 more).
4. **Post-approval storage cleanup candidates** - _blocked_pending_unified_build_approval_ - The existing cleanup_candidates list (inactive generations, caches, archived exports) remains advisory until approval, backup/verification, and review of external hardlink accounting. No removal is performed by this tool.

## Active Playable Dependency Chains (protected)

19 worktrees have both an active launcher and a readable active scene; all are protected.

| ID | Worktree | Branch | Launcher | Active generation | Dirty | Missing deps |
| --- | --- | --- | --- | --- | --- | ---: |
| wt001 | RTAA-EastMain | feat/save-integrity | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | yes | 0 |
| wt005 | Day-One-Alpha | integration/day-one-alpha | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | yes | 0 |
| wt006 | Day-One-Freeways | integration/day-one-freeways | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 1 |
| wt017 | GPS-routing-hardening | feat/gps-routing-hardening | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | no | 0 |
| wt018 | Graphics-settings | feat/graphics-settings | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | no | 0 |
| wt022 | Monumental-Church-Detail | art/monumental-church-detail | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt023 | Monumental-Pilot-Integration | integration/monumental-church-pilot | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | no | 0 |
| wt027 | Pilot-RC | rc/the-pilot-20261230 | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | yes | 0 |
| wt028 | Pilot-River | integration/river-playable-checkpoint | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt031 | Pilot-Unity | integration/pilot-unified-alpha | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | yes | 0 |
| wt042 | landmarks-validation-071304a | validation/landmarks-combined-river-071304a | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt043 | player-vehicle-recovery | feat/player-vehicle-recovery | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | no | 1 |
| wt060 | Traffic-Soak-Validation | validation/combined-traffic-soak | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt064 | VCU-Complete-Campus | integration/vcu-complete-campus | Play-The-Pilot-RC.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt065 | VCU-Historic-Campus | integration/vcu-historic-campus | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt066 | VCU-Historic-Campus-Detail | validation/vcu-historic-campus-detail | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt068 | VCU-Modern-Campus | validation/vcu-modern-campus | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt070 | Wickham-Pilot-Integration | perf/interior-visibility | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | yes | 0 |
| wt071 | Pause-lifecycle | feat/unified-pause-session-lifecycle | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | yes | 1 |

Detailed dependency tables for 3 representative chain(s) (one per launcher/generation pair); every active chain is in the JSON report.

### RTAA-EastMain (`wt001`)

- Path: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain`
- Branch: `feat/save-integrity` @ `09f742d1415297a8aa163ac35c3b214089b2a2a6` | active launcher: `Play-The-Pilot-RC.cmd`
- Classification: **protected** - uncommitted work present (modified=32, staged=0, untracked=68); never treat as cleanup
- Active scene: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn` (generation `free_drive_43432375149e9e72`, manifest `825cc3b012e88920b5641ae3a9e26bb6b584b56b0d528b40d311fdd43b251a7d`)

| Role | Exists | Size | Path |
| --- | --- | ---: | --- |
| active_scene | yes | 10.4 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn` |
| cooked_generation_dir | yes | (dir/unknown) | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\rva_gis\pilot\free_drive_43432375149e9e72` |
| engine | yes | 172.5 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe` |
| gps_graph | yes | 2.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\rva_gis\pilot\rva_gps_graph.json` |
| project_dir | yes | (dir/unknown) | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial` |
| project_main_scene | yes | 166 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\pilot_start.tscn` |
| traffic_config | yes | 47.1 KiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\data\richmond_expanded_traffic.json` |

### Pilot-River (`wt028`)

- Path: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River`
- Branch: `integration/river-playable-checkpoint` @ `9a66a3799935b74e2bc037635a1c4341c0fc109c` | active launcher: `Play-The-Pilot-Alpha.cmd`
- Classification: **protected** - playable checkout: active launcher Play-The-Pilot-Alpha.cmd with active scene and generation
- Active scene: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River\godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn` (generation `free_drive_f79f3ddfd1a21456`, manifest `825cc3b012e88920b5641ae3a9e26bb6b584b56b0d528b40d311fdd43b251a7d`)
- integration.json pins: generation `free_drive_f79f3ddfd1a21456`, launcher `Play-The-Pilot-Alpha.cmd`, archived export `../Pilot-Alpha-Windows/The-Pilot-Alpha.exe`

| Role | Exists | Size | Path |
| --- | --- | ---: | --- |
| active_scene | yes | 10.2 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River\godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn` |
| cooked_generation_dir | yes | (dir/unknown) | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River\godot\station_trial\assets\rva_gis\pilot\free_drive_f79f3ddfd1a21456` |
| engine | yes | 172.5 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe` |
| gps_graph | yes | 2.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River\godot\station_trial\assets\rva_gis\pilot\rva_gps_graph.json` |
| project_dir | yes | (dir/unknown) | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River\godot\station_trial` |
| project_main_scene | yes | 172 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River\godot\station_trial\pilot_start.tscn` |
| traffic_config | yes | 47.1 KiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River\godot\station_trial\data\richmond_expanded_traffic.json` |

### VCU-Complete-Campus (`wt064`)

- Path: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Complete-Campus`
- Branch: `integration/vcu-complete-campus` @ `8b554da73587e55d87743793943cdb460b1785eb` | active launcher: `Play-The-Pilot-RC.cmd`
- Classification: **protected** - playable checkout: active launcher Play-The-Pilot-RC.cmd with active scene and generation
- Active scene: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Complete-Campus\godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn` (generation `free_drive_f79f3ddfd1a21456`, manifest `825cc3b012e88920b5641ae3a9e26bb6b584b56b0d528b40d311fdd43b251a7d`)

| Role | Exists | Size | Path |
| --- | --- | ---: | --- |
| active_scene | yes | 10.2 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Complete-Campus\godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn` |
| cooked_generation_dir | yes | (dir/unknown) | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Complete-Campus\godot\station_trial\assets\rva_gis\pilot\free_drive_f79f3ddfd1a21456` |
| engine | yes | 172.5 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe` |
| gps_graph | yes | 2.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Complete-Campus\godot\station_trial\assets\rva_gis\pilot\rva_gps_graph.json` |
| project_dir | yes | (dir/unknown) | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Complete-Campus\godot\station_trial` |
| project_main_scene | yes | 172 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Complete-Campus\godot\station_trial\pilot_start.tscn` |
| traffic_config | yes | 47.1 KiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\VCU-Complete-Campus\godot\station_trial\data\richmond_expanded_traffic.json` |

## Export Packages

| Name | Classification | Logical | Reclaimable actual | Reason |
| --- | --- | ---: | ---: | --- |
| Pilot-Alpha-Windows | **cleanup_candidate** | 5.3 GiB | 0 B | old Windows export archived as integration.json#archived_windows_before_streaming in 19 worktree(s) (Day-One-Alpha/integration.json#archived_windows_before_streaming, Day-One-Freeways/integration.json#archived_windows_before_streaming, Downtown-expressway-cap/integration.json#archived_windows_before_streaming, Egyptian-Building-Detail/integration.json#archived_windows_before_streaming, Floating-road-pilot/integration.json#archived_windows_before_streaming (+14 more)); explicitly superseded, and no active launcher or scene depends on it |
| Pilot-UA1 | **cleanup_candidate** | 5.2 GiB | 0 B | old export (2027-01-01T13:55:54Z) is not referenced by any active launcher or integration pin and predates latest checkpoint HEAD commit (2027-01-01T16:00:22Z) |

## Cleanup Candidates (explicit reasons; not executed)

Showing 20 of 194 by reclaimable actual bytes (full list in JSON).

| Classification | Category | Name | Logical | Reclaimable actual | Path | Reason |
| --- | --- | --- | ---: | ---: | --- | --- |
| cleanup_candidate | cooked_gis_generation | free_drive_4d6282c64d8e1917 | 3.6 GiB | 3.6 GiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_4d6282c64d8e1917` | superseded cooked GIS generation free_drive_4d6282c64d8e1917; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_2c22a7ae26e78b15 | 3.6 GiB | 3.6 GiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_2c22a7ae26e78b15` | superseded cooked GIS generation free_drive_2c22a7ae26e78b15; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_c47117c408916e0d | 510.3 MiB | 510.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_c47117c408916e0d` | superseded cooked GIS generation free_drive_c47117c408916e0d; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_e00fa344ece44f8a | 510.3 MiB | 510.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_e00fa344ece44f8a` | superseded cooked GIS generation free_drive_e00fa344ece44f8a; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_6a49c855fca0ea97 | 505.0 MiB | 505.0 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_6a49c855fca0ea97` | superseded cooked GIS generation free_drive_6a49c855fca0ea97; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_3aeec67e88e9253e | 503.9 MiB | 503.9 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_3aeec67e88e9253e` | superseded cooked GIS generation free_drive_3aeec67e88e9253e; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_9381b4d52c3b049b | 503.5 MiB | 503.5 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_9381b4d52c3b049b` | superseded cooked GIS generation free_drive_9381b4d52c3b049b; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_df2bf7c6e1022e20 | 119.9 MiB | 119.9 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_df2bf7c6e1022e20` | superseded cooked GIS generation free_drive_df2bf7c6e1022e20; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | cells_1795137847_366593 | 68.5 MiB | 68.5 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\cells_1795137847_366593` | superseded cooked GIS generation cells_1795137847_366593; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | import_cache | expanded-streaming/.godot/imported | 66.1 MiB | 66.1 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\expanded-streaming\godot\station_trial\.godot\imported` | regenerable godot_import_cache in clean inactive worktree expanded-streaming; rebuilds from source assets |
| cleanup_candidate | import_cache | RTAA-StreetCompletion/.godot/imported | 66.1 MiB | 66.1 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\.godot\imported` | regenerable godot_import_cache in clean inactive worktree RTAA-StreetCompletion; rebuilds from source assets |
| cleanup_candidate | import_cache | RTAA-SP03-Birdie/.godot/imported | 27.8 MiB | 27.8 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-SP03-Birdie\godot\station_trial\.godot\imported` | regenerable godot_import_cache in clean inactive worktree RTAA-SP03-Birdie; rebuilds from source assets |
| cleanup_candidate | cooked_gis_generation | free_drive_7fdb54a0288b5036 | 6.6 MiB | 6.6 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_7fdb54a0288b5036` | superseded cooked GIS generation free_drive_7fdb54a0288b5036; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | import_cache | expanded-streaming/.godot/shader_cache | 2.3 MiB | 2.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\expanded-streaming\godot\station_trial\.godot\shader_cache` | regenerable godot_shader_cache in clean inactive worktree expanded-streaming; rebuilds from source assets |
| cleanup_candidate | import_cache | RTAA-StreetCompletion/.godot/shader_cache | 2.3 MiB | 2.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\.godot\shader_cache` | regenerable godot_shader_cache in clean inactive worktree RTAA-StreetCompletion; rebuilds from source assets |
| cleanup_candidate | old_export | Pilot-Alpha-Windows | 5.3 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-Alpha-Windows` | old Windows export archived as integration.json#archived_windows_before_streaming in 19 worktree(s) (Day-One-Alpha/integration.json#archived_windows_before_streaming, Day-One-Freeways/integration.json#archived_windows_before_streaming, Downtown-expressway-cap/integration.json#archived_windows_before_streaming, Egyptian-Building-Detail/integration.json#archived_windows_before_streaming, Floating-road-pilot/integration.json#archived_windows_before_streaming (+14 more)); explicitly superseded, and no active launcher or scene depends on it |
| cleanup_candidate | old_export | Pilot-UA1 | 5.2 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-UA1` | old export (2027-01-01T13:55:54Z) is not referenced by any active launcher or integration pin and predates latest checkpoint HEAD commit (2027-01-01T16:00:22Z) |
| cleanup_candidate | cooked_gis_generation | free_drive_43432375149e9e72 | 3.6 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_43432375149e9e72` | superseded cooked GIS generation free_drive_43432375149e9e72; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_f79f3ddfd1a21456 | 3.6 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_f79f3ddfd1a21456` | superseded cooked GIS generation free_drive_f79f3ddfd1a21456; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_e6f14b29fe6c17cc | 3.6 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_e6f14b29fe6c17cc` | superseded cooked GIS generation free_drive_e6f14b29fe6c17cc; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |

## Review Items (preserve until reviewed)

Showing 10 of 577 by logical bytes (full list in JSON).

| Category | Name | Logical | Path | Reason |
| --- | --- | ---: | --- | --- |
| worktree | RTAA-StreetCompletion | 23.8 GiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | Mustard-Island-Campus | 3.7 GiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Mustard-Island-Campus` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | RTAA-SP03-Birdie | 3.2 GiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-SP03-Birdie` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | expanded-streaming | 568.5 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\expanded-streaming` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | Pilot-River-Validation | 563.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River-Validation` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | Unified-James-River | 433.0 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Unified-James-River` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | Belle-Isle-Rapids | 257.6 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Belle-Isle-Rapids` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| import_cache | Pause-lifecycle/.godot/imported | 201.0 MiB | `C:\Users\dan-w\Pause-lifecycle\godot\station_trial\.godot\imported` | regenerable godot_import_cache in worktree with uncommitted work (modified=0, staged=0, untracked=1); preserve until local work is committed or reviewed |
| worktree | expanded-visual-baseline | 124.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\expanded-visual-baseline` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| cooked_gis_generation | free_drive_df2bf7c6e1022e20 | 119.9 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\rva_gis\pilot\free_drive_df2bf7c6e1022e20` | inactive cooked GIS generation free_drive_df2bf7c6e1022e20 in worktree with uncommitted work (modified=32, staged=0, untracked=68); preserve until local work is committed or reviewed |

## Hardlinks and Links Not Traversed

- Multi-link files observed: 3233; avoided duplicate accounting: 3.6 GiB
- Files with links outside scanned scope (not reclaimable): 191491
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-Alpha-Windows\The-Pilot-Alpha.pck` (nlink=3, observed=1, actual=5.1 GiB)
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-UA1\The-Pilot-UA1.pck` (nlink=2, observed=1, actual=5.1 GiB)
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-Alpha-Windows\The-Pilot-Alpha.exe` (nlink=3, observed=1, actual=172.5 MiB)
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-UA1\The-Pilot-UA1.exe` (nlink=2, observed=1, actual=172.5 MiB)
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\outputs\neighborhoods_circle\streets.json` (nlink=3, observed=1, actual=131.7 MiB)
  - ... 191486 more in JSON
- Junctions/symlinks recorded and skipped (51; first 8 shown):
  - junction: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\.tools` -> `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\.tools`
  - junction: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\GPS-routing-hardening\godot\station_trial\assets\church_hill_architecture` -> `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\church_hill_architecture`
  - junction: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\GPS-routing-hardening\godot\station_trial\assets\church_hill_autumn_kit` -> `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\church_hill_autumn_kit`
  - junction: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\GPS-routing-hardening\godot\station_trial\assets\church_hill_facades` -> `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\church_hill_facades`
  - junction: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\GPS-routing-hardening\godot\station_trial\assets\church_hill_pilot_chunks` -> `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\church_hill_pilot_chunks`
  - junction: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\GPS-routing-hardening\godot\station_trial\assets\church_hill_review_chunks` -> `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\church_hill_review_chunks`
  - junction: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\GPS-routing-hardening\godot\station_trial\assets\church_hill_site_chunks` -> `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\church_hill_site_chunks`
  - junction: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\GPS-routing-hardening\godot\station_trial\assets\ch_photo` -> `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\ch_photo`
  - ... 43 more in JSON

## Scan Errors

None.

_This report only inventories data. No deletion, move, or cache purge was performed._
