# Save Integrity & Cooked-City Validation Report (`68bfb92`)

- **Base commit:** `68bfb921e2836d9b1eb1ae9213f3bdbb2abbd69f` (`integration/river-playable-checkpoint`)
- **Validation branch:** `validation/save-integrity-68bfb92`
- **Validation worktree:** `Pilot-Save-Validation`
- **Engine:** Godot Engine `v4.7.2.stable.official.ed1daf0bf` (headless)
- **Diff check vs. `Pilot-River` HEAD (`9a66a37`):** only `docs/River_Playable_Checkpoint.md` (+8 lines); zero code or asset differences.
- **Data isolation:** All cooked-city and settings runs redirected `APPDATA` to disposable temp directories (`%TEMP%\rtaa_validation_appdata_68bfb92*`). Real user saves under `%APPDATA%\Godot\app_userdata\RVA Night Shift - Godot Trial\pilot_saves` remained untouched (`12/19/2026`). Shared cooked assets under `Pilot-River\godot\station_trial\assets` were read without modification (sandbox disallowed NTFS junctions/hardlinks).
- **Reproducible integration defects found:** **None (0)**. No game code, story, or mission design files were modified.

## Existing Save-Integrity, Recovery, Character, and Settings Suites

| Suite | Result | Exit |
| --- | --- | --- |
| `tools/test_pilot_save_integrity.gd` | **53/53 passed (0 failed)** | `0` |
| `tools/test_pilot_recovery.gd` | **97/97 passed (0 failed)** | `0` |
| `tools/verify_pilot_recovery.gd` (real cooked city) | **52/52 passed (0 failed)** | `0` |
| `tools/verify_gladys.gd` | **PASS** (badges, steering, wheel travel, brake/reverse lamps, driver visibility) | `0` |
| `tools/verify_wilson_motion.gd` (`--fixed-fps 60`) | **0 failures** | `0` |
| `tools/verify_pause_controller.gd` | **PASS** | `0` |
| `tools/verify_pause_menus.gd` | **PASS** | `0` |
| `tools/verify_audio_settings.gd` (real cooked city) | **55/55 passed (0 failed, 0 skipped)** | `0` |
| `tools/verify_graphics_settings.gd` | **48/48 passed (0 failed)** | `0` |
| `tools/verify_input_settings.gd` | **27/27 passed (0 failed)** | `0` |

## Multi-Process Cooked-City Validation (`tools/verify_cooked_city_save_validation.gd`)

Tested `res://pilot_start.tscn` with disposable profile `user://pilot_saves/game_disposable_validation_68bfb92.cfg` across three separate Godot process launches:

| Phase | Scope | Result | Exit |
| --- | --- | --- | --- |
| **Phase 1** (initial session) | Isolated `user://`, profile creation, cooked city load, initial Wilson & Gladys validation, opening progression (`opening_meet` → `opening_load`), failed-write injection (directory blocking `.cfg.tmp` — returns `false`, emits `save_failed`, keeps memory & disk unchanged), retry once, duplicate reward prevention (`commit_outcome("keep")` / `"close"` / repeated `listen`), pause menu open, Audio/Graphics/Input persistence, final persist & `.bak` parity | **26/26 passed (0 failed)** | `0` |
| **Phase 2** (full process restart) | Reload same profile in fresh Godot process, confirm campaign state (`stage=loaded`, `first=character`, `parcel=true`, `day_one_pledge=true`, `checkpoint=franklin`, `outcome=keep`, `Shockoe Bottom Trust=54`, `evt_val_unique` seen), duplicate reward prevention post-restart, Audio (`master=0.72`, `vehicle=0.45`, `muted=true`), Graphics (`render_scale=0.85`, `traffic_density=0.40`), Input (`controller_deadzone=0.28`, `controller_sensitivity=1.35`), Wilson & Gladys resumption, pause/resume unlock | **17/17 passed (0 failed)** | `0` |
| **Phase 3** (corrupted-primary backup recovery after full restart) | Primary `.cfg` overwritten with `[pilot\nstate=CORRUPT` before launch; fresh Godot process recovers automatically from `.cfg.bak`, restores primary `.cfg` on disk, preserves `.cfg.bak`, retains full campaign state & `writable=true`, resumes Wilson & Gladys in valid gameplay states | **14/14 passed (0 failed)** | `0` |

### Verified Wilson White & Gladys Gameplay States

- **Phase 1 initial (`church_hill`):**
  - **Gladys (SUAV):** upright (`up_y=1.000`), `wheels=4`, `pivots=2`, `pos=(-35.54353, 46.16438, -77.36348)`, valid road/terrain support (`ground_y=46.1236`).
  - **Wilson White:** `rig_ok=true`, `visible=true`, `parcel=false`, `pos=(-30.73995, 46.3755, -83.38142)`, valid ground pose (`ground_y=46.3749`).
- **Phase 2 post-restart & Phase 3 post-recovery (`franklin`, after `commit_outcome("keep")`):**
  - **Gladys (SUAV):** upright (`up_y=1.000`), `wheels=4`, `pivots=2`, `pos=(-304.0468, 15.02849, -136.7623)`, valid road/terrain support (`ground_y=15.0177`).
  - **Wilson White:** `rig_ok=true`, `parcel=true` (matches saved state), seated in Gladys (`walker.visible=false`, `gladys.driver.visible=true`).

### Note on Harness Correction

During the initial run of Phase 2, the new validation script asserted `session.checkpoint == "church_hill"` after calling `commit_outcome("keep")`, which failed because `pilot_campaign.gd:343` intentionally transitions `checkpoint` to `"franklin"` when committing the Franklin loading bay outcome. Updating the assertion to `d.session.checkpoint == "franklin"` resolved the mismatch (17/17 passed).
