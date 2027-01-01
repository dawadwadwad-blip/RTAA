# Build Storage Audit

`tools/build_storage_audit.py` is a read-only inventory of The Pilot's local build storage. It never deletes, moves, hydrates, or modifies assets; the only files it writes are the JSON and Markdown reports requested on the command line. It uses only the Python standard library (`ctypes` on Windows for actual allocation, with POSIX `st_blocks` fallbacks where available).

## What it inventories

- **Git worktrees and unregistered clones** discovered from `git worktree list --porcelain` plus top-level workspace checkouts. For each it records branch/HEAD, dirty state, uncommitted counts, active launcher, active scene, and `integration.json` pins. Registered worktrees may live outside the workspace; they are reported at their actual paths.
- **Cooked GIS generations** (`free_drive_<16 hex>` and legacy `cells_<n>_<n>`) under `godot/station_trial/assets/rva_gis/pilot`.
- **Godot import/shader caches** under `godot/station_trial/.godot`.
- **Old exports** (top-level workspace directories containing `.pck`/`.exe` files).
- **Logical versus actual disk usage.** On Windows, actual allocation comes from `kernel32!GetCompressedFileSizeW`; on platforms exposing `st_blocks`, `st_blocks * 512` is used. If neither is available the report marks actual usage as unavailable and falls back to logical bytes.

## Accounting rules

- **Hardlinks** are deduplicated by filesystem file identity (`st_dev`, `st_ino` via `os.stat`). Duplicate links count once toward unique actual bytes and are reported in `hardlinks.groups_sample`. Reclaimable bytes are only credited when `st_nlink` equals the number of observed links *and* every observed scope is a cleanup candidate. A file with any link outside the scanned workspace (`external_links > 0`) is never counted as reclaimable. Such files appear in `hardlinks.external_links_sample`.
- **OneDrive staging links:** on OneDrive-backed workspaces, synced files commonly have a hardlink in `.tmp.driveupload` outside the workspace. Those files are counted once for unique actual usage but are conservatively excluded from reclaimable bytes because deleting the workspace link alone would not free the underlying allocation. The real workspace report shows this effect on the old export packages.
- **Junctions and symlinks** are detected without following them, recorded in `links_not_traversed`, and skipped. OneDrive/cloud placeholder reparse points (`0x9000xxxx`) are data placeholders, not links, and are traversed as normal files.
- **Symlink/junction targets** are not read or counted; a junction inside a candidate directory does not inflate its size.

## Classification

Every item gets one classification with explicit reasons in the report:

| Classification | Meaning |
| --- | --- |
| `protected` | Dirty worktree (uncommitted work, never a cleanup target), status check failure, active launcher/scene dependency chain, active scene generation, referenced export, or active `integration.json` pin. |
| `cleanup_candidate` | Clean inactive cooked GIS generation superseded by the active scene/integration generation; regenerable Godot import/shader cache (including active playable worktrees, noting reimport cost); export explicitly archived in `integration.json` or unreferenced and older than the latest checkpoint HEAD commit. |
| `review` | Inactive generation/cache in a dirty or broken worktree, missing worktree path, export newer than the latest checkpoint commit without an active reference, or a clean worktree itself (branch/publication review required before removing a checkout). |

A clean playable worktree itself is `protected`; only its superseded generations and regenerable caches may be cleanup candidates. A dirty worktree and everything inactive inside it is `protected`/`review`, never a cleanup candidate.

Classifications are advisory only: the audit performs no deletion or cache purge. Repository policy still requires preserving local edits and previous verified Windows packages until the owner explicitly approves removal, even when an archived export is listed as a cleanup candidate.

## Usage

Run from the repository (or pass any worktree with `--repo`). Defaults derive the workspace from the parent of the main worktree and the repository from the current directory.

### Windows (laptop) command

Run from whichever checkout has the branch (the main `RTAA-EastMain` checkout once merged, or the isolated worktree used for this change):

```bat
cd /d C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain
python tools\build_storage_audit.py ^
  --workspace C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game ^
  --repo C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain ^
  --json reports\build-storage-audit\storage-audit.json ^
  --markdown reports\build-storage-audit\storage-audit.md
```

For the isolated worktree used to produce the committed report, run the same command from `RTAA-EastMain\.ai\worktrees\build-storage-audit` with `python tools\build_storage_audit.py`. Omitting `--json`/`--markdown` prints only the summary line; no files are written.

Useful options:

- `--top-cleanup N` / `--top-review N` - rows shown in Markdown (default 20 / 10; JSON always contains all items).
- `--fail-on-errors` - exit 1 if scan errors were recorded (default report still succeeds with errors listed).

Exit codes: `0` success, `1` only with `--fail-on-errors` and recorded scan errors, `2` fatal CLI/discovery error.

## Outputs

- JSON (`schema: pilot-build-storage-audit/1`): summary, active dependency chains for every playable worktree, all worktrees, all items with usage and reasons, cleanup candidates, review items, hardlink samples, skipped links, and scan errors.
- Markdown: concise human summary with category table, compact overview of active playable worktrees plus representative dependency tables (one per launcher/generation pair), export table, top cleanup candidates, review samples, hardlink/link notes, and errors. Full per-worktree dependency detail always remains in the JSON report.

The generated workspace reports live at `reports/build-storage-audit/storage-audit.json` and `reports/build-storage-audit/storage-audit.md`.

Reports are generated on demand and are not a substitute for a backup. This tool performs no cleanup; any removal remains a separate, explicit manual decision after reviewing the report - especially dirty worktrees, untracked work, and externally linked files.

## Tests

`tests/test_build_storage_audit.py` builds a synthetic workspace with real Git worktrees, shared hardlinks (including one held outside the workspace), a Windows junction to an external directory, an active launcher/scene/generation chain (including a `findstr /C:"...%EXPECTED_GEN%..."` pin), a clean worktree with a newer generation, a dirty worktree with uncommitted work, import caches, and referenced/archived exports. It verifies classification, dependency pins, hardlink deduplication/reclaimable accounting, junction skipping, report generation, and that the audit is read-only.

```bat
python -m unittest tests.test_build_storage_audit -v
```
