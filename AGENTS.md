# RVA agent instructions

- Build the active game in Godot 4.7.2 with GDScript. Treat Unreal source and Unreal-specific task cards as legacy.
- Start with DEV_STATE.md and docs/Remote_Development_Queue.md. Use godot/station_trial for playable game changes and godot/gameplay_core for fixture-based portable logic.
- Use docs/RVA_PILOT_STORY.md and data/pilot_work_orders.json as the campaign authority. Older Mara and v2 mission records are historical or fixture input.
- Scope work to Church Hill and Shockoe. Favor recognizable individual buildings and late PS2 to early PS3 art. Keep gameplay offline.
- Verify remote work with the headless fixtures and targeted Python tests. Describe any GIS-dependent validation still needed on the owner machine.
- Keep local work, upstream branch history and previous verified packages intact. Coordinate overlapping work with the agent handoffs before editing the same systems.
- Keep GIS bundles, raw or derivative imagery, model caches, generated bakes, local reports, exports and tokens outside Git. Record provenance of any shared source asset.
- Use tools/richmond_development.py for grouped Windows checks with a complete local bundle. Author neighborhood choices in data/pilot_work_orders.json and validate with tools/compile_pilot_work_orders.py.
- Mandatory quality gates: read docs/Quality_Gates.md; establish task-specific acceptance criteria and run `python tools/quality_gate.py` (remote) or `python tools/quality_gate.py --profile local` (owner machine), using documented targeted gates for bounded tasks. Run task-specific tests as well. Repair and retest before marking complete; blocked/review and omitted gates are not passes. Never weaken checks or rebaseline to manufacture a pass. Preserve report paths, exact commands, scope and pending local verification in the handoff. Claim, implement, validate, repair, checkpoint and continue to the next unblocked task; use existing ownership/worktrees. No automatic merging.
