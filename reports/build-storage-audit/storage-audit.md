# The Pilot - Build Storage Audit

- Generated: 2027-01-01T15:27:02Z (read-only audit; no assets deleted or modified)
- Workspace: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game`
- Repository: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain`
- Actual usage source: GetCompressedFileSizeW

## Summary

| Metric | Value |
| --- | --- |
| Git worktrees (registered / unregistered) | 66 / 8 |
| Dirty worktrees (protected) | 34 |
| Export directories scanned | 2 |
| Files inventoried / logical bytes | 388003 / 168.0 GiB (180354118613 B) |
| Unique actual bytes on disk | 164.4 GiB (176506805135 B) |
| Duplicate hardlink bytes avoided | 3.6 GiB (3233 multi-link files) |
| Files with links outside scanned scope | 183566 |
| Junctions/symlinks not traversed | 51 |
| Protected / Review / Cleanup candidates | 81 / 573 / 194 |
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
| worktree | 74 | 157.5 GiB | 157.5 GiB | 0 | 0 B | 0 B | 47 | 27 |

_The `worktree` category includes nested generation and cache items, so category rows are not additive; use the Summary totals for unique actual bytes._

## Active Playable Dependency Chains (protected)

19 worktrees have both an active launcher and a readable active scene; all are protected.

| ID | Worktree | Branch | Launcher | Active generation | Dirty | Missing deps |
| --- | --- | --- | --- | --- | --- | ---: |
| wt001 | RTAA-EastMain | feat/save-integrity | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | yes | 0 |
| wt005 | Day-One-Alpha | integration/day-one-alpha | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | yes | 0 |
| wt006 | Day-One-Freeways | integration/day-one-freeways | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 1 |
| wt013 | GPS-routing-hardening | feat/gps-routing-hardening | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | no | 0 |
| wt014 | Graphics-settings | feat/graphics-settings | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | no | 0 |
| wt018 | Monumental-Church-Detail | art/monumental-church-detail | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt019 | Monumental-Pilot-Integration | integration/monumental-church-pilot | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | no | 0 |
| wt022 | Pilot-RC | rc/the-pilot-20261230 | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | yes | 0 |
| wt023 | Pilot-River | integration/river-playable-checkpoint | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt026 | Pilot-Unity | integration/pilot-unified-alpha | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | yes | 0 |
| wt037 | landmarks-validation-071304a | validation/landmarks-combined-river-071304a | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt038 | player-vehicle-recovery | feat/player-vehicle-recovery | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | no | 1 |
| wt055 | Traffic-Soak-Validation | validation/combined-traffic-soak | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt059 | VCU-Complete-Campus | integration/vcu-complete-campus | Play-The-Pilot-RC.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt060 | VCU-Historic-Campus | integration/vcu-historic-campus | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt061 | VCU-Historic-Campus-Detail | validation/vcu-historic-campus-detail | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt063 | VCU-Modern-Campus | validation/vcu-modern-campus | Play-The-Pilot-Alpha.cmd | `free_drive_f79f3ddfd1a21456` | no | 0 |
| wt065 | Wickham-Pilot-Integration | perf/interior-visibility | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | yes | 0 |
| wt066 | Pause-lifecycle | feat/unified-pause-session-lifecycle | Play-The-Pilot-RC.cmd | `free_drive_43432375149e9e72` | yes | 1 |

Detailed dependency tables for 3 representative chain(s) (one per launcher/generation pair); every active chain is in the JSON report.

### RTAA-EastMain (`wt001`)

- Path: `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain`
- Branch: `feat/save-integrity` @ `09f742d1415297a8aa163ac35c3b214089b2a2a6` | active launcher: `Play-The-Pilot-RC.cmd`
- Classification: **protected** - uncommitted work present (modified=32, staged=0, untracked=66); never treat as cleanup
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

### Pilot-River (`wt023`)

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

### VCU-Complete-Campus (`wt059`)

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
| Pilot-UA1 | **cleanup_candidate** | 5.2 GiB | 0 B | old export (2027-01-01T13:55:54Z) is not referenced by any active launcher or integration pin and predates latest checkpoint HEAD commit (2027-01-01T15:06:47Z) |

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
| cleanup_candidate | old_export | Pilot-UA1 | 5.2 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-UA1` | old export (2027-01-01T13:55:54Z) is not referenced by any active launcher or integration pin and predates latest checkpoint HEAD commit (2027-01-01T15:06:47Z) |
| cleanup_candidate | cooked_gis_generation | free_drive_43432375149e9e72 | 3.6 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_43432375149e9e72` | superseded cooked GIS generation free_drive_43432375149e9e72; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_f79f3ddfd1a21456 | 3.6 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_f79f3ddfd1a21456` | superseded cooked GIS generation free_drive_f79f3ddfd1a21456; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |
| cleanup_candidate | cooked_gis_generation | free_drive_e6f14b29fe6c17cc | 3.6 GiB | 0 B | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\godot\station_trial\assets\rva_gis\pilot\free_drive_e6f14b29fe6c17cc` | superseded cooked GIS generation free_drive_e6f14b29fe6c17cc; not referenced by active scene or launcher; active generation is none; worktree RTAA-StreetCompletion is clean |

## Review Items (preserve until reviewed)

Showing 10 of 573 by logical bytes (full list in JSON).

| Category | Name | Logical | Path | Reason |
| --- | --- | ---: | --- | --- |
| worktree | RTAA-StreetCompletion | 23.8 GiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | RTAA-SP03-Birdie | 3.2 GiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-SP03-Birdie` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | expanded-streaming | 568.5 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\expanded-streaming` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | Pilot-River-Validation | 563.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-River-Validation` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | Unified-James-River | 433.0 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Unified-James-River` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| worktree | Belle-Isle-Rapids | 257.6 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Belle-Isle-Rapids` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| import_cache | Pause-lifecycle/.godot/imported | 201.0 MiB | `C:\Users\dan-w\Pause-lifecycle\godot\station_trial\.godot\imported` | regenerable godot_import_cache in worktree with uncommitted work (modified=0, staged=0, untracked=1); preserve until local work is committed or reviewed |
| worktree | expanded-visual-baseline | 124.3 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\.ai\worktrees\expanded-visual-baseline` | clean Git checkout; remove only after branch/publication review, not as a storage-only deletion |
| cooked_gis_generation | free_drive_df2bf7c6e1022e20 | 119.9 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\rva_gis\pilot\free_drive_df2bf7c6e1022e20` | inactive cooked GIS generation free_drive_df2bf7c6e1022e20 in worktree with uncommitted work (modified=32, staged=0, untracked=66); preserve until local work is committed or reviewed |
| cooked_gis_generation | free_drive_807e94730ac16959 | 119.9 MiB | `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial\assets\rva_gis\pilot\free_drive_807e94730ac16959` | inactive cooked GIS generation free_drive_807e94730ac16959 in worktree with uncommitted work (modified=32, staged=0, untracked=66); preserve until local work is committed or reviewed |

## Hardlinks and Links Not Traversed

- Multi-link files observed: 3233; avoided duplicate accounting: 3.6 GiB
- Files with links outside scanned scope (not reclaimable): 183566
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-Alpha-Windows\The-Pilot-Alpha.pck` (nlink=3, observed=1, actual=5.1 GiB)
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-UA1\The-Pilot-UA1.pck` (nlink=2, observed=1, actual=5.1 GiB)
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-Alpha-Windows\The-Pilot-Alpha.exe` (nlink=3, observed=1, actual=172.5 MiB)
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Pilot-UA1\The-Pilot-UA1.exe` (nlink=2, observed=1, actual=172.5 MiB)
  - `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-StreetCompletion\outputs\neighborhoods_circle\streets.json` (nlink=3, observed=1, actual=131.7 MiB)
  - ... 183561 more in JSON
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
