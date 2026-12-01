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
| R-AU-01 | Remote verified · owner integration pending | Portable Autumn campaign in `godot/gameplay_core`: data-driven A1–A5, interactive trial scene, seeded public-comment hearing, save/recovery, deterministic playtester and `campaign` gate. Keep the production version-4 save authoritative; the fixture record is separate. See [Autumn_Campaign.md](Autumn_Campaign.md). |
| R-AU-02 | Owner-machine | Wire the Autumn campaign into the playable station trial: map authored interactions to production NPC triggers, decide how engagement flags relate to the v4 profile, and verify movement, dialogue, both funding choices, save/recovery and the existing covenant. Visual review required; synthetic A2/A4/A5 locations stay synthetic until their maps exist. |
| R-TR-01 | Remote verified · owner integration pending | Portable traffic and pedestrians in `godot/gameplay_core`: lane-aware graph and routing, fixed-time signals and stop-all queues, seeded spawning against neighborhood/time-of-day demand, car-following and junction clearance, sidewalk crossings, distance LOD, deterministic replay and a measured benchmark. The synthetic grid and a pilot-export adapter hardened against a ragged second fixture (one-way ways, absent signal table, mixed lane counts, dangling references) are tested; `traffic/traffic_debug.tscn` renders the grid for inspection and `tests/run_traffic_scene.gd` place-checks it headlessly. The real export, player collision and visual review remain owner-machine. Run `python tools/quality_gate.py --gate traffic`. See [Traffic_Simulation.md](Traffic_Simulation.md). |
| R-TR-02 | Owner-machine | Open `godot/gameplay_core/traffic/traffic_debug.tscn` for a first visual check, then convert the local pilot street graph, author lanes/speeds/signals, render agents in the station trial with a fixed-step accumulator, tune LOD/spawn radii, check player collision policy, and measure frame cost and pedestrian crossings. Visual and gameplay acceptance required. |

The [Church Hill development backlog](Church_Hill_Sol_Next_100.md) contains local verification and capture work. Historical Unreal cards remain archival.

## Required quality gate workflow

All new cards follow [Quality Gates](Quality_Gates.md). Before marking a task complete, record applicable gates, run them, repair and retest, then checkpoint and continue. A remote-only pass is provisional where owner-machine evidence is required.

| ID | Status | Work and verification |
| --- | --- | --- |
| R-QG-01 | Verified in Codex Cloud | The harness unit tests and remote assets, fixtures and geo gates passed with Godot 4.7.2 and the pinned GIS requirements. Repeat these checks for future integration changes. |
| R-QG-02 | Owner-machine · pending | On unchanged verified Church Hill demo, run `python tools/quality_gate.py --profile local --record-baseline`; review screenshot and route evidence; explicitly approve performance baseline before promotion. Run local comparison again. |
| R-QG-03 | Ready · remote | Freebuff: select next unblocked remote card; run applicable targeted gates and task tests, repair/retest, checkpoint and record pending local gates. Repeat until blocked or quota reached. |
