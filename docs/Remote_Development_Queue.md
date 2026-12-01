# Remote development queue

Start from the repository default branch, `main`. Work on a task branch and cite these IDs in the PR. Check the latest Freebuff handoff before claiming an overlapping card. The remote checkout includes source and fixtures. Use Python 3.11+, Godot 4.7.2 and the pinned GIS requirements for the remote gates. Full-map evidence stays with the owner-machine run.

| ID | Status | Work and verification |
| --- | --- | --- |
| R-GD-01 | Ready · remote | Compare the portable Work Order lifecycle with the playable campaign ledger. Keep The Pilot's Ren Marlowe campaign and save format authoritative. Add mapping fixtures for saved choice, repeat interaction and relaunch. Run both gameplay-core Godot fixture suites. |
| R-GD-02 | Ready · remote | Exercise the Freebuff road-state, escort and arrival rules against an additional authored route fixture. Keep integration with Richmond GIS for the owner-machine run. Run `run_systems.gd`. |
| R-GD-03 | Ready · remote | Add façade layout fixtures for adjacent bays, differing grades and uncertain opening inference. Run `test_facade_layout.py`. Real-world street imagery and Godot screenshots require local validation. |
| R-GD-04 | Ready · remote | Extend project checks to classify declared GIS and bake dependencies separately from missing checked-in assets. Run `test_godot_project_check.py`. |
| R-GD-05 | Depends on R-GD-01 | Wire one reviewed portable work-order adapter into the playable Godot scene. Owner-machine replay must verify migration, both choices, restore and movement. |
| R-GD-06 | Owner-machine | Verify the full offline Windows package and inspect fixed player-height renders. Preserve the last verified archive and inspect both route branches. |
| R-GD-07 | Owner-machine | Collect new in-bounds façade evidence and reopen held-out coverage only with verifiable source provenance and matching. Geographic expansion needs owner approval. |
| SP-01 | Remote verified · owner review pending | Shared set-piece core (objectives, difficulty, checkpoints, receipts), campaign ledger with payout-once receipts and mutually exclusive outcomes, three playable scenes and a deterministic playtester in `godot/gameplay_core/setpieces`. Covered by the `setpieces` gate: `python tools/quality_gate.py --gate setpieces`. All routes synthetic; no rendered frame. See [Signature_SetPieces.md](Signature_SetPieces.md). |
| SP-02 | Owner-machine | Open `setpieces/retreat/retreat.tscn`, `setpieces/birdie/birdie.tscn` and `setpieces/craving/craving.tscn`; play each with the documented controls and record frame cost, handling, legibility and tone. Replace the authored routes with production geometry and confirm the same rules still pass. |
| SP-03 | Owner-machine | Wire `RVASetPieceLedger` receipts into the campaign save and verify across a real relaunch that an outcome cannot pay out twice. Balance values (flood speed, rescue cost, meter rate, trust/scandal effects) need playtest approval. |

| ART-01 | Remote verified · owner review pending | Deterministic procedural art factory in `godot/gameplay_core/art` (90 assets, eight families), 17 shared animation clips, eight showcase scenes, catalogue exporter and a 77-check headless suite behind `python tools/quality_gate.py --gate art-assets`. No Blender and no third-party assets; outlines/halftone reserved but not rendered. See [Art_Asset_Factory.md](Art_Asset_Factory.md). |
| ART-02 | Owner-machine | Open the eight `godot/gameplay_core/art/showcase/*.tscn` scenes, capture fixed-camera images and review silhouette, colour balance and gameplay-distance readability. Record what fails; do not treat the headless pass as visual acceptance. |
| ART-03 | Ready · remote | Tune provisional triangle budgets and add LOD or cached-resource variants only after ART-02 shows a real cost problem; keep shared materials and the existing palette. |
| ART-04 | Ready · remote | Wire `RVAArtFactory` vehicles, wheels, markers and pedestrian presets into the existing driving, traffic and pedestrian consumers behind their current interfaces; run the traffic gate and both fixture suites. The factory itself does not change those controllers. |
| ART-05 | Owner review | Printed graphic and UI language (theme, dialogue panels, receipts, forms, posters) including a licensed font decision. Civic props currently provide flat printed surfaces only. |
| ART-06 | Owner review | Screen-print shader pass for selective outlines and restrained halftone, reusing existing experimental shaders if present; the recorded outline/halftone parameters are inputs to that work. |

The [Church Hill development backlog](Church_Hill_Sol_Next_100.md) contains local verification and capture work. Historical Unreal cards remain archival.

## Required quality gate workflow

All new cards follow [Quality Gates](Quality_Gates.md). Before marking a task complete, record applicable gates, run them, repair and retest, then checkpoint and continue. A remote-only pass is provisional where owner-machine evidence is required.

| ID | Status | Work and verification |
| --- | --- | --- |
| R-QG-01 | Verified in Codex Cloud | The harness unit tests and remote assets, fixtures and geo gates passed with Godot 4.7.2 and the pinned GIS requirements. Repeat these checks for future integration changes. |
| R-QG-02 | Owner-machine · pending | On unchanged verified Church Hill demo, run `python tools/quality_gate.py --profile local --record-baseline`; review screenshot and route evidence; explicitly approve performance baseline before promotion. Run local comparison again. |
| R-QG-03 | Ready · remote | Freebuff: select next unblocked remote card; run applicable targeted gates and task tests, repair/retest, checkpoint and record pending local gates. Repeat until blocked or quota reached. |
