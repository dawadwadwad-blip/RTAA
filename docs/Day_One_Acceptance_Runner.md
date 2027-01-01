# Day One Acceptance Runner

`tools/day_one_acceptance.py` is a single Windows-compatible Python runner. It
reuses the existing verification scripts and preflight tools. It does not
change gameplay or shared assets.

## Branch and checkpoint

- Branch: `tools/day-one-acceptance-runner`
- Checkpoint base: `integration/river-playable-checkpoint` at `68bfb92`
- Pinned wired cooked scene SHA-256:
  `bc336324462624a36d434e28d7f4a85fdc6a82d2b88905c74ff23c5bcb61ca2f`
- Pinned scene generation: `free_drive_f79f3ddfd1a21456`
- Pinned GPS graph SHA-256:
  `5dc6e8ae6fa8b1d28bfe2aee883c08bf1579cdfdd6cbbd6c3429d11552b99394`

All live verifier commands use one independent wired scene copy under
`<out>/work/independent_wired_scene.tscn`. The runner copies the source scene,
runs `wire_freeway_corridors.gd` on the copy once, and verifies the copy hash and
generation. The shared scene is never changed.

## Existing validation evidence reused for 68bfb92

The branch incorporates the validation harness and report from
`validation/save-integrity-68bfb92` at `e233e7e`:

- `godot/station_trial/tools/verify_cooked_city_save_validation.gd`
- `docs/Save_Integrity_Validation_68bfb92.md`

That report records passing save-integrity, recovery, settings and Wilson/Gladys
evidence for this checkpoint, including the three-process cooked-city result
(phase 1 `26/26`, phase 2 `17/17`, phase 3 `14/14`) and existing suites such as
save integrity `53/53`, recovery `97/97` and real-scene recovery `52/52`.
Do not rerun those expensive suites just to duplicate this evidence. Full mode
runs the three-process save check again only when fresh reports are required.

## Launch locally

From the branch worktree:

    cd C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain/.ai/worktrees/day-one-acceptance-runner
    python -m unittest tests.test_day_one_acceptance tests.test_build_integrity_preflight -v
    python tools/day_one_acceptance.py --mode full --fresh --out C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain/.ai/worktrees/day-one-acceptance-runner/outputs/day-one-acceptance/full

The worktree has no cooked assets, so that full command must report `BLOCKED`
for all 15 tests and must not launch Godot.

Run the fixed preflight against the local full checkout (read-only for the
checkout, output goes to the branch worktree):

    cd C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain/.ai/worktrees/day-one-acceptance-runner
    python tools/run_preflight.py --root C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/Pilot-River --out C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain/.ai/worktrees/day-one-acceptance-runner/outputs/preflight-local

Full live acceptance needs a local full checkout that has the local cooked
assets and this branch's tools. Use the same Godot 4.7.2 console executable:

    cd C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain/.ai/worktrees/day-one-acceptance-runner
    python tools/day_one_acceptance.py --mode full --root C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/Pilot-River --godot C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --fresh --out C:/Users/dan-w/OneDrive/Documents/ChatGPT/Game/RTAA-EastMain/.ai/worktrees/day-one-acceptance-runner/outputs/day-one-acceptance/full-local

Useful options:

- `--root <checkout>` points at the local full checkout.
- `--scene <scene.tscn>` changes the cooked scene source for copy-based checks.
- `--only <test-id>` runs selected tests. Dependencies such as
  `full.wired_scene` are added automatically.
- `--list` prints test ids, areas and titles.
- `--fresh` discards saved results. `--rerun` reruns tests that already passed.

## Modes

- `quick` runs source and headless tests. It runs the Python unit suites, the
  Godot project check and the headless Godot suites for GPS, streaming, save
  integrity, recovery, river lighting, day/night, audio, pause and streaming
  priority. Cooked city assets are not needed.
- `full` runs live cooked-city checks for preflight, GPS, streaming, freeways,
  landmarks, river, lighting, pause, recovery and the three-process
  cooked-city save validation. It needs the local cooked scene, GPS graph, raw
  roads, street completion inputs, launchers, a display and a GPU. Missing
  files mark the affected test `BLOCKED`; the runner does not launch that test.

## Report checks, not exit codes alone

The live tests delete old reports before each run and reject missing or stale
reports. They also verify content:

- Integrated freeways: fresh report and `INTEGRATED_SUMMARY` JSON both show
  `overall_pass=true`, the pinned generation and the pinned scene SHA-256.
- Sheppard I-195: fresh report has `drive_fwd.ok=true`, `drive_rev.ok=true`,
  the pinned generation and the pinned scene SHA-256.
- Street completion: fresh report has `exit_code=0`, no errors, passing
  acceptance entries and the wired scene path.
- Combined landmarks/pause: fresh report has zero failed checks, at least one
  passing pause/resume check, and the pinned scene SHA-256/generation.
- Lighting: fresh report has all five phases and screenshots inside the
  isolated output folder.
- River: fresh metrics report exists in the isolated output folder.
- Preflight and GPS connectivity: fresh report files are checked for valid
  results.
- Save validation: fresh reports for all three phases are checked for exact
  `26/26`, `17/17` and `14/14` results, all checks passing, and required checks
  for profile creation, restart persistence, duplicate reward prevention,
  backup recovery and primary save restoration.

## Three-process cooked-city save validation

`full.cooked_city_save_validation` runs
`tools/verify_cooked_city_save_validation.gd` in three separate Godot process
launches: phase 1 creates the profile, phase 2 restarts and checks persistence,
and phase 3 restarts after the runner corrupts the primary `.cfg` so backup
recovery is tested. The runner checks the 26/17/14 phase results and fresh
reports before phase 3, verifies backup recovery, restart persistence and
duplicate reward prevention through the required report checks.

Each execution creates a unique disposable profile
(`user://pilot_saves/game_disposable_validation_<token>.cfg`) and a unique
isolated user Data folder
(`<out>/isolated/rtaa_validation_appdata_<token>`). `APPDATA`,
`LOCALAPPDATA`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`, `TEMP`
and `TMP` all point into that disposable folder from the first launch. Before
launching Godot, the runner checks that the folder is inside the run output,
is marked disposable, is not inside the real `APPDATA`/Godot user data, and
that the profile URI is unique and disposable. Any profile-isolation failure
marks the test `BLOCKED` before Godot starts. Real user save data is not used.

## Full-mode test mapping

| Test id | Existing tool or script | Area |
| --- | --- | --- |
| `full.preflight` | `tools/run_preflight.py` (fixed) | preflight |
| `full.gps_connectivity` | `tools/audit_gps_connectivity.py` | GPS |
| `full.wired_scene` | `tools/wire_freeway_corridors.gd` | preflight |
| `full.gps_live` | `tools/verify_gps_navigation.gd` | GPS |
| `full.streaming_live` | `tools/verify_alpha_stream.gd` | streaming |
| `full.freeways_live` | `tools/verify_integrated_freeways.gd` | freeways |
| `full.freeways_sheppard` | `tools/verify_sheppard_i195_underpass.gd` | freeways |
| `full.freeways_street_completion` | `tools/verify_street_completion.gd` | freeways |
| `full.landmarks_monumental` | `tools/verify_monumental_full_city.gd` | landmarks |
| `full.landmarks_wickham` | `tools/verify_wickham_full_city.gd` | landmarks |
| `full.river_live` | `tools/verify_unified_river_deep.gd` | river |
| `full.lighting_live` | `tools/capture_day_night.gd` | lighting |
| `full.pause_live` | `tools/verify_combined_river_landmarks.gd` | pause |
| `full.save_recovery_live` | `tools/verify_pilot_recovery.gd` | save recovery |
| `full.cooked_city_save_validation` | `tools/verify_cooked_city_save_validation.gd` | save validation |

## Results and resume

Each test gets one log file at `logs/<test-id>.log`. `summary.json` and
`summary.md` show the overall status and counts for `PASS`, `FAIL` and
`BLOCKED`. `results.json` stores each test result after it finishes.

Run the same command again to resume. Tests with a saved `PASS` and an
existing log are skipped and marked `resumed`. `FAIL` and `BLOCKED` tests run
again so a fixed prerequisite or defect can be checked.

Exit codes: `0` all PASS, `1` at least one FAIL, `2` no FAIL and at least one
BLOCKED, `3` runner usage or unsafe output path error.

## Safety

- The runner sets `APPDATA`, `LOCALAPPDATA`, `XDG_DATA_HOME`,
  `XDG_CONFIG_HOME`, `XDG_CACHE_HOME` and `TEMP` to folders inside the run
  output. Real player saves are not used. Parent `RVA_*` variables are removed.
- The shared cooked scene, GPS graph and six pinned assets are hashed before
  and after the run. A changed source asset is a `FAIL`.
- All live verifiers run against the independent wired copy in `work/`.
- The runner refuses an output folder inside `godot/station_trial/assets/`.
- The three-process save validation writes only inside its unique disposable
  profile and isolated `user://` directory.

## Runner tests

    python -m unittest tests.test_day_one_acceptance -v

The tests mock every subprocess command. They cover PASS, FAIL, BLOCKED,
timeouts, missing markers, resume, fresh/rerun, save isolation, profile
isolation blocking before launch, source asset integrity, shared wired scene
use, wrong scene hashes, stale reports, false passes, phase failures and the
three-process save validation.
