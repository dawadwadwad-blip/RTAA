# Remote development queue

Start from `codex/godot-source-integration`. Work on a task branch and cite these IDs in the PR. Check the latest Freebuff handoff before claiming an overlapping card. The remote checkout includes source and fixtures. Full-map evidence stays with the owner-machine run.

| ID | Status | Work and verification |
| --- | --- | --- |
| R-GD-01 | Validated · remote | Compare the portable Work Order lifecycle with the playable campaign ledger. Keep The Pilot's Ren Marlowe campaign and save format authoritative. Add mapping fixtures for saved choice, repeat interaction and relaunch. Run both gameplay-core Godot fixture suites. Mapping contract: [Portable Work Order ↔ Pilot ledger](Portable_Work_Order_Mapping.md). Freebuff: 109 + 291 checks, 0 failures; playable adapter remains R-GD-05. |
| R-GD-02 | Validated · remote | Exercise the Freebuff road-state, escort and arrival rules against an additional authored route fixture. Keep integration with Richmond GIS for the owner-machine run. Run `run_systems.gd`. Freebuff: synthetic alternate route fixture added; 109 + 321 checks, 0 failures. Owner-machine GIS route remains pending. |
| R-GD-03 | Validated · remote (synthetic) | Added `tests/fixtures/facade_layout_row.json` and row layout/validation for shared party walls, explicit grade steps and reviewed/inferred/unknown opening evidence. `python -m unittest discover -s tests -p test_facade_layout.py -v`: 18 tests, 0 failures. Real-world street imagery and Godot screenshots remain local validation. |
| R-GD-04 | Validated · remote | `godot_project_check.py` now separates missing GIS cook, bake, other local-only and checked-in assets; only missing checked-in assets fail. `python -m unittest discover -s tests -p test_godot_project_check.py -v`: 10 tests, 0 failures. Real-world imagery and owner-machine assets remain local validation. |
| R-GD-05 | Depends on R-GD-01 | Wire one reviewed portable work-order adapter into the playable Godot scene. Owner-machine replay must verify migration, both choices, restore and movement. |
| R-GD-06 | Owner-machine | Verify the full offline Windows package and inspect fixed player-height renders. Preserve the last verified archive and inspect both route branches. |
| R-GD-07 | Owner-machine | Collect new in-bounds façade evidence and reopen held-out coverage only with verifiable source provenance and matching. Geographic expansion needs owner approval. |

The [Church Hill development backlog](Church_Hill_Sol_Next_100.md) contains local verification and capture work. Historical Unreal cards remain archival.

## Required quality gate workflow

All new cards follow [Quality Gates](Quality_Gates.md). Before marking a task complete, record applicable gates, run them, repair and retest, then checkpoint and continue. A remote-only pass is provisional where owner-machine evidence is required.

| ID | Status | Work and verification |
| --- | --- | --- |
| R-QG-01 | Validated · remote; geo blocked | Run `python -m unittest discover -s tests -p test_quality_gate.py -v` and `python tools/quality_gate.py` in a real remote checkout. Resolve any integration defects without weakening tests. Freebuff: 12 harness tests passed; assets passed for committed references only (17 declared local assets absent and not verified) and fixtures passed; geo blocked because three building-height tests skipped on absent rasterio/laspy/scipy. Report: `outputs/quality-gates/run-w21g9xey/summary.json` (local). The ambient-Python geo defect is repaired. Owner-machine GIS/performance evidence remains pending. |
| R-QG-02 | Owner-machine · pending | On unchanged verified Church Hill demo, run `python tools/quality_gate.py --profile local --record-baseline`; review screenshot and route evidence; explicitly approve performance baseline before promotion. Run local comparison again. |
| R-QG-03 | After R-QG-01 | Freebuff: select next unblocked remote card; run applicable targeted gates and task tests, repair/retest, checkpoint and record pending local gates. Repeat until blocked or quota reached. |
