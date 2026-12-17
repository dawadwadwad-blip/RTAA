# RVA agent instructions

- Build the active game in Godot 4.7.2 with GDScript. Treat Unreal source and Unreal-specific task cards as legacy.
- Start from the default branch (main). Read [DEV_STATE.md](DEV_STATE.md) and the [remote development queue](docs/Remote_Development_Queue.md). Use godot/station_trial for playable game changes and godot/gameplay_core for fixture-based portable logic.
- Use docs/RVA_PILOT_STORY.md and data/pilot_work_orders.json as the campaign authority. Older Mara and v2 mission records are historical or fixture input.
- Scope work to Church Hill and Shockoe. Favor recognizable individual buildings and late PS2 to early PS3 art. Use the [screen-print brief](docs/Richmond_Screen_Print_Experiment.md) for scoped art experiments. Keep gameplay offline.
- Verify remote work with the headless fixtures and targeted Python tests. Describe any GIS-dependent validation still needed on the owner machine.
- Keep local work, upstream branch history and previous verified packages intact. Coordinate overlapping work with the agent handoffs before editing the same systems.
- Keep GIS bundles, raw or derivative imagery, model caches, generated bakes, local reports, exports and tokens outside Git. Record provenance of any shared source asset.
- Use tools/richmond_development.py for grouped Windows checks with a complete local bundle. Author neighborhood choices in data/pilot_work_orders.json and validate with tools/compile_pilot_work_orders.py.
- Mandatory quality gates: read the [Ralph/Gauntlet workflow](docs/Quality_Gates.md#ralph--gauntlet-execution-contract-both-providers) and [local Gauntlet instructions](docs/Richmond_Gauntlet.md); establish task-specific acceptance criteria and run `python tools/quality_gate.py` (remote) or `python tools/quality_gate.py --profile local` (owner machine), using documented targeted gates for bounded tasks. Run task-specific tests as well. Repair and retest before marking complete; blocked/review and omitted gates are not passes. Never weaken checks or rebaseline to manufacture a pass. Preserve report paths, exact commands, scope and pending local verification in the handoff. Claim, implement, validate, repair, checkpoint and continue to the next unblocked task; use existing ownership/worktrees. No automatic merging.

## Context reset and autonomous work

- Start a new session with this file, DEV_STATE.md and the remote queue only. Read architecture, story, handoffs and source selectively for the claimed task. Git is the technical memory; do not replay entire chat histories or logs.
- Budget: no additional paid services, APIs, subscriptions or assets. Keep provider choice interchangeable; use routine coding agents for bounded implementation and reserve expensive reasoning for difficult architecture, debugging and visual review.
- Preserve the playable slice. GTA III is a minimum fidelity reference, not a ceiling; the current late PS2/early PS3 target and Richmond-specific proportions govern art. Measure performance on modest hardware rather than assuming it.
- Claim one task with base commit, branch, owned paths, dependencies and acceptance criteria. Check other agents' handoffs and open work before editing. Parallelize only independent ownership.
- Make routine implementation decisions autonomously. Escalate consequential story/art changes, destructive operations, permissions, unresolved blockers and owner-only visual/gameplay approval. After two failed repair attempts, record evidence and move to an independent task if possible.
- At every checkpoint update DEV_STATE.md and the existing queue as applicable: commit, changed paths, exact tests/results, pending local checks, blocker and next action. Keep summaries compact and link detailed evidence instead of copying logs. Never label a fixture pass as playable or visual acceptance.
