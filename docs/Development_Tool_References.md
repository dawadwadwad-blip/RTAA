# Development tool reference check

This document records the classification of missing-reference warnings reported by `tools/godot_project_check.py` for the `fix/development-tool-references` branch.

## Checker result

- Before: 124 broken references, 22 declared local-asset warnings.
- After: 0 broken references, 101 unique expected-absence warnings (230 reference sites).

## Classification

| Kind | Sites | Meaning |
| --- | --- | --- |
| `generated-asset` | 118 | Intentionally gitignored/generated asset or build output. Absent in a clean checkout until the relevant bake/GIS tool runs. |
| `local-dependency` | 106 | Declared local dependency (GIS export, facade bake, route cache, report output). |
| `development-tool` | 6 | Reference inside a development tool that uses a runtime format string or tool-local path. |

No placeholder assets were created. No gameplay code or cooked city geometry was changed. Genuine broken references would remain as `FAIL` entries; none remain.

A file committed in the current `HEAD` tree is always a required asset. If it is missing on disk, the checker reports a defect, even when its path or extension would otherwise look generated or tool-local. Generated, committed-once cooked assets are still listed with their kind, reference and owner in `warning_details`, so they are reported, not ignored.

## Remaining legitimate warnings

The remaining warnings are expected absences of generated and locally produced assets. They are not defects and are listed in `reports/godot_project_check.json`.

## Checkpoint availability

The reference checkpoint `ddaf3d6` (`integration/day-one-alpha`) is present in the local repository but is not available from `origin`; `git ls-remote origin` does not list `integration/day-one-alpha` and does not resolve `ddaf3d6`. Validation was therefore performed against the local commit only.