# Pilot Save Integrity and Recovery

This note describes how The Pilot campaign profile saves are written,
checked and recovered. It applies to `godot/station_trial/pilot_campaign.gd`.
The save format is unchanged: a `ConfigFile` with a `[pilot]` section and a
`state` dictionary (version 4), plus the legacy `[franklin_loading_bay]`
`outcome` value when an outcome exists.

## Files next to a profile save

| File | Purpose |
| --- | --- |
| `<profile>.cfg` | Main save (the active record). |
| `<profile>.cfg.tmp` | Temporary file for the next save, or for a restore copy. Never read as a save. |
| `<profile>.cfg.bak` | Last known good save. Only written after a new main save is installed and checked. |
| `<profile>.cfg.bak.tmp` | Temporary file for the backup refresh. |
| `<profile>.cfg.old` | Short-lived copy of the previous main save during a platform fallback swap. |

All three files stay in the same folder, so every rename stays on one volume.

## What counts as a usable save

A file is usable when all of these are true:

1. It exists and `ConfigFile.load()` returns `OK`.
2. It holds `[pilot] state`, and the state decodes to a valid campaign record
   (`_decode_stored()` / `valid()`), including older versions 1 to 4 that are
   migrated on read.
3. Or, for legacy saves written before the state section, it holds the
   `[franklin_loading_bay]` section that the reload path reads.

An empty file, an unrelated config file, a truncated file or a config file
with an invalid state is not usable. It is left on disk unchanged when no
backup exists, so it can be inspected.

## Load and recovery on start

`reload()` runs `_ensure_loadable()` first:

- Main save usable: load it normally.
- Main save not usable, backup usable: copy the backup to `<profile>.cfg.tmp`,
  rename it onto the main save, then load. The backup is not modified.
- Main save not usable, backup missing or not usable: if the main file is
  missing, start fresh. If the main file exists, mark the profile
  `writable = false`, set `error`, and keep the file for inspection. A
  rejected profile cannot be saved over.

## Save order

`persist(candidate)` runs these steps in order:

1. Refuse when the profile is not writable or `candidate` fails `valid()`.
2. Call `_ensure_loadable()`.
3. Load the current main config, set the new state and `saved_unix`.
4. Save to `<profile>.cfg.tmp`.
5. Check the written file with `_save_written_usable()`.
6. Install the temporary file as the main save (`_install_save()`). If a
   platform refuses to replace an existing file, the old main save is moved
   to `*.old`, the new file is renamed in, and `*.old` is removed. If the swap
   fails, `*.old` is renamed back.
7. On success: update the in-memory state, refresh the backup, emit `saved`.
8. On failure at steps 3 to 6: remove the temporary file, keep the in-memory
   state unchanged, restore the backup over the main save when the backup is
   usable, set `error`, and emit `save_failed`.

The backup is refreshed only from a main save that was just installed and
checked. A failed save, a corrupt main save or a partial temporary file can
never replace the backup. If the backup refresh itself fails, the new main
save stays in place and the backup keeps the previous known good record until
the next successful save.

`_copy()` and `_rename()` are thin wrappers around the `DirAccess` calls.
They compare the returned `Error` with `OK` and let tests inject a failure at
one step without touching the other steps.

## Duplicate rewards

Rewards are recorded inside the persisted state. A reward that was not saved
leaves the in-memory state unchanged, so a retry applies it once. Repeating an
action that is already recorded (`listen()`, `commit_outcome()`, `act()`)
returns without applying its effect again.

## Manual recovery

If a game shows "The local save could not be read. Progress is protected.":

1. Close the game.
2. In the game data folder, go to `pilot_saves` (and the legacy
   `franklin_permit.cfg` next to it).
3. Keep a copy of `<profile>.cfg` for inspection.
4. If `<profile>.cfg.bak` exists, rename it to `<profile>.cfg` and start the
   game. The saved progress from the last good save returns.
5. If no backup exists, the profile cannot be restored automatically. Choose
   another profile or start a new game. Do not edit the state by hand.

## Tests

Deterministic headless suite (uses temporary `user://save_integrity_<n>`
folders only; real player saves are never touched):

```
godot --headless --path godot/station_trial --script res://tools/test_pilot_save_integrity.gd
```

The suite covers: missing save, first save and backup, backup equals the main
save, unparseable main, missing main, empty main, valid config with an invalid
state, each with and without a backup, leftover `.tmp`, older version
migration, repeated save and load cycles, duplicate actions, and injected
failures at the temporary write, the final rename and the backup refresh. The
failure cases check that disk files and in-memory state stay unchanged, that
`save_failed` is emitted, and that a retry saves and applies the reward
exactly once.

## Day-one integration check

The candidate branch `integration/day-one-save-integrity` merges this work with
`integration/day-one-alpha` at `ddaf3d6`. The merge had no conflicts. The pause
and session lifecycle in `pilot_session.gd` uses the same campaign methods
(`persist`, `reload`, `save_path`, `error`, `writable`) and the same save signals
(`saved`, `save_failed`), so its behavior is unchanged.

Checked on the candidate branch with Godot 4.7.2, headless:

- `tools/test_pilot_save_integrity.gd`: 53 of 53 checks passed.
- `tools/test_pilot_recovery.gd`: 97 of 97 checks passed. This test now removes
  the profile backup and temporary sidecar files too, so an old backup cannot
  change the next run.
- A disposable profile (`user://day_one_save_integrity_probe.cfg`) passed a
  save, a reload from disk, a failed write with an unchanged memory state, a
  retry, and a repeated `commit_outcome("keep")` that kept Trust at 54. The
  probe and its files were removed after the run.

Limitation: a full in-game session check with the cooked city scene was not run
on the candidate branch. The cooked scene and import cache are large,
untracked build outputs that exist only in the main worktree. The windowed
verifiers also use real `user://` profiles. No real save data was touched.
