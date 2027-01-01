# Build Storage Audit

`tools/build_storage_audit.py` is a read-only inventory of The Pilot's local build storage. It never deletes, moves, hydrates, or modifies assets; the only files it writes are the JSON and Markdown reports requested on the command line. It uses only the Python standard library (`ctypes` on Windows for actual allocation, with POSIX `st_blocks` fallbacks where available).

## What it inventories

- **Git worktrees and unregistered clones** discovered from `git worktree list --porcelain` plus top-level workspace checkouts. For each it records branch/HEAD, dirty state, staged/unstaged/untracked file counts, upstream tracking (`@{u}`), ahead/behind and unpushed commits, active launcher, active scene, and `integration.json` pins. Registered worktrees may live outside the workspace; they are reported at their actual paths.
- **Dirty worktree reconciliation** for every dirty worktree: branch, HEAD, upstream status, file counts, unpushed commits, active-launcher/integration-candidate references, file-level triage, an Astra prioritized review list, and an advisory cleanup plan. Only existing tracked refs are inspected; nothing is fetched, modified, stashed, reset, removed or deleted. Git read commands run with `GIT_OPTIONAL_LOCKS=0`.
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

## Dirty worktree reconciliation and Astra review

The `dirty_reconciliation` JSON block and Markdown section cover every dirty worktree without touching it:

- **Git state:** branch, HEAD, upstream name and status (`up_to_date`, `ahead`, `behind`, `diverged`, `gone`, `no_upstream`, `error`), staged/unstaged/untracked file counts (Git `-uall`, so nested untracked files are counted individually), and unpushed commits. With an upstream, unpushed equals commits ahead of it. With no upstream, unpushed counts commits not reachable from any remote-tracking ref (`unpushed_basis: any_remote`); this is read-only and does not contact a remote.
- **References:** `L` means referenced by an active launcher (its own launcher or an active dependency chain), `I` means this worktree is itself an integration candidate (`integration.json` or an `integration/*`/`rc/*` branch), and `i` means referenced by another integration candidate via dependency path or `integration.json#branch`. `referenced` combines these.
- **Path triage:** each status entry is assigned once to one of three buckets:
  - `redundant_generated` (R): untracked regenerable files only - `.godot`/Python caches, cooked GIS generation directories, `.uid` and `.import` metadata. Nothing tracked, staged or unstaged is treated as redundant.
  - `generated_evidence` (E): untracked `reports/`, `outputs/` and `review/` artifacts. These are generated but preserved until reviewed because they may be visual or validation evidence.
  - `unresolved_source` (S): all staged/unstaged tracked changes (including modified `.import`/`.uid` and deletions) plus untracked authored source, data, assets and unknown files. Staged index state and unpushed commits are always unresolved until explicitly reviewed.
- **Astra prioritized review:** dirty worktrees are ranked deterministically: `P0-blocking` (status error, or unresolved source work in an active/integration-referenced worktree), `P1-high` (unresolved source plus staged changes, unpushed commits or upstream behind/diverged/gone), `P2-medium` (unresolved source only), `P3-low` (generated evidence only or unknown), `P4-generated-only` (no unresolved source or evidence, only redundant generated files). Reasons, score, rank and recommended action are recorded for every dirty worktree.
- **Advisory cleanup plan:** carries status `advisory_blocked_until_unified_build_approved`, an empty `performed_actions` list, and phases for freezing all dirty worktrees, resolving source/index work, reviewing generated evidence, and only after unified-build approval regenerating/discarding redundant generated files or considering existing cleanup candidates. This tool never executes those phases.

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

- `--top-cleanup N` / `--top-review N` / `--top-astra N` - rows shown in Markdown (default 20 / 10 / 12; JSON always contains all items, including every dirty worktree reconciliation entry).
- `--fail-on-errors` - exit 1 if scan errors were recorded (default report still succeeds with errors listed).

Exit codes: `0` success, `1` only with `--fail-on-errors` and recorded scan errors, `2` fatal CLI/discovery error.

## Outputs

- JSON (`schema: pilot-build-storage-audit/1`): summary, `dirty_reconciliation` (reconciliation summary, all dirty worktrees with upstream/reference/triage fields, full ordered `astra_review` list, and `cleanup_plan`), active dependency chains for every playable worktree, all worktrees, all items with usage and reasons, cleanup candidates, review items, hardlink samples, skipped links, and scan errors.
- Markdown: concise human summary with category table, dirty worktree reconciliation table, top Astra prioritized review rows, advisory cleanup plan, compact overview of active playable worktrees plus representative dependency tables (one per launcher/generation pair), export table, top cleanup candidates, review samples, hardlink/link notes, and errors. Full per-worktree dependency and reconciliation detail always remains in the JSON report.

The generated workspace reports live at `reports/build-storage-audit/storage-audit.json` and `reports/build-storage-audit/storage-audit.md`.

Reports are generated on demand and are not a substitute for a backup. This tool performs no cleanup; any removal remains a separate, explicit manual decision after reviewing the report - especially dirty worktrees, untracked work, and externally linked files.

## Tests

`tests/test_build_storage_audit.py` builds a synthetic workspace with real Git worktrees, shared hardlinks (including one held outside the workspace), a Windows junction to an external directory, an active launcher/scene/generation chain (including a `findstr /C:"...%EXPECTED_GEN%..."` pin), a clean worktree with a newer generation, a dirty active worktree with staged/unstaged/untracked source plus untracked generated/evidence files, import caches, and referenced/archived exports. It verifies classification, dependency pins, hardlink deduplication/reclaimable accounting, junction skipping, dirty triage buckets, upstream ahead/behind/diverged/gone/no-upstream states, Astra priority/cleanup-plan advisory output, report generation, and that the audit is read-only.

```bat
python -m unittest tests.test_build_storage_audit -v
```
