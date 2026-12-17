# Provider-neutral quality gates

Use Python 3.11+ and the project's existing dependencies. No model/API calls, new dependencies, network downloads, or paid services. Use one isolated worktree per writer. Do not run multiple validators against the same Godot import/cache/output tree.

## Single command
- Remote (Freebuff): `python tools/quality_gate.py`
- Owner machine (Codex): `python tools/quality_gate.py --profile local`
- Focused: `python tools/quality_gate.py --gate assets --gate fixtures`
- Portable Autumn campaign: `python tools/quality_gate.py --gate campaign`
- Portable traffic and pedestrians: `python tools/quality_gate.py --gate traffic`
- Set pieces: `python tools/quality_gate.py --gate setpieces` (add `--gate setpieces --gate fixtures` for shared fixture work)
- Procedural art assets: `python tools/quality_gate.py --gate art-assets` (add `--gate assets` for shared project work)
- Focused local movement: `python tools/quality_gate.py --gate gameplay --suite walk`
- Local performance baseline candidate: `python tools/quality_gate.py --gate performance --record-baseline`
- Harness tests: `python -m unittest discover -s tests -p test_quality_gate.py -v`

Specify `--godot PATH` or GODOT if not found automatically. Use the existing GIS and facade Python environments; install only existing requirements as necessary. The local profile assumes a prepared Church Hill demo, generated assets and a rendering-capable desktop. It does not download/rebuild world data. The existing development prepare/build commands remain authoritative. Remote fixture success does not verify the playable build.

Each invocation writes outputs/quality-gates/run-*/summary.json and detailed gate logs. Keep them local; share compact redacted evidence. Exit 0 means selected objective gates passed, 1 means at least one failed, 2 means at least one is blocked or needs review (without failures). Omitted gates are listed, not silently passed. A targeted pass applies only to selected checks. Visual artistic quality remains unverified even if the image comparison passes.

## Gates

- art-assets: deterministic headless build and inspection of the procedural art library in `godot/gameplay_core/art` (vehicles, cast, pedestrian presets, street furniture, civic props, skeletons, vegetation, materials, shared animations, showcase scenes). Fails on a missing/empty report, zero checks, any failing check, a missing asset family, a missing licence or regeneration command, or a benchmark over its provisional budget. A pass proves geometry, metadata, determinism, node/rig contracts, budgets and scene construction only; no frame is rendered, so look and feel stay owner-machine review. See [Art_Asset_Factory.md](Art_Asset_Factory.md).
- assets: existing godot_project_check; committed references checked, declared local omissions listed separately.
- campaign: the portable Autumn campaign playtester and interactive trial scene in godot/gameplay_core. It requires the report to contain checks and no failures, and it never loads the Richmond scene or the production Pilot save. See [Autumn_Campaign.md](Autumn_Campaign.md).
- traffic: the portable lane-aware traffic, signal, spawning, pedestrian, density and level-of-detail simulation in godot/gameplay_core. It requires the report's checks, every acceptance group and its benchmark to pass, and it records benchmark timings and replay hashes. The test world is synthetic and no rendered or Richmond-geographic validation is implied. See [Traffic_Simulation.md](Traffic_Simulation.md).
- fixtures: import portable gameplay core and run both Godot fixture suites. An import whose only engine error is the missing system-font diagnostic (`Unable to load fontconfig`) is recorded as an environment diagnostic and the suites still run; any other engine error fails the gate.
- geo: existing road topology, projection control and building-height fixture tests. These do not establish ground truth for all buildings. Local gameplay verifies actual supported traversal; observed facade accuracy still needs source comparison.
- setpieces: deterministic input-driven playthroughs of the three signature set pieces in `godot/gameplay_core`. Fails when the report is missing, the suite has zero checks, any scenario fails, or the playthroughs do not cover all three prototypes. A pass proves reachability, consequences and replay determinism only; rendering, feel and comedy remain human review. The remote profile runs it after geo, without weakening the existing gates.
- gameplay: existing grouped source import/check/playtests plus Church Hill mobility check, or targeted existing playtest suites.
- performance: existing rendered Free Drive full cold and warm laps, CSV-backed max frame duration/hitch counts and profiler median/p95. Compare only on matched machine, GPU, render/route settings. Initial relative tolerance: 10% or 2 ms, whichever larger, for timings; 10% or 1 event for hitches over 100 ms. These are proposed conservative regression tolerances, not a frame-rate target or evidence that the current performance is good. Repeat noisy failures; do not relax criteria to pass.
- visual: existing fixed-camera renderer/comparator and its unchanged threshold configuration. Changed views are review flags, not proof of worse quality; incomparable views fail. Existing baseline and camera config are retained. Subjective authenticity and fun need independent review.

## Baseline and provenance

Historical Church Hill observations are documented in Richmond_Gauntlet.md: verified route 438.04 m, prior package 43 verification steps and 23 payload checksums, prior frozen cold peak 2.15–2.44 s and warm peak 109–128 ms. These are historical observations, not a fresh run of this harness and not approved numeric thresholds. The integration branch excludes the generated playable scene, imagery and local reports.

On the owner machine, use the unchanged last verified Church Hill demo and run the local profile with --record-baseline. This writes a performance candidate to that run's performance.json and returns review status rather than passing. Review the complete reports and reproduce the route/settings; only after explicit owner approval copy the candidate to outputs/quality-gates/approved-performance.json. Never overwrite an approved baseline automatically; preserve its original report, source commit, archive and hardware provenance. The visual comparison uses the existing data/visual_regression.json baseline, views and thresholds; if missing, recover the approved captures or capture/review a new reference with the existing workflow before claiming visual verification.

## Ralph / Gauntlet execution contract (both providers)

1. Read AGENTS.md, DEV_STATE.md, Remote_Development_Queue.md and current task ownership. Claim one unblocked task and record its base commit and applicable gate selection before editing.
2. Save baseline evidence; implement the smallest meaningful change in your branch.
3. Run the selected gates and any task-specific tests. Check exit and report, not the agent's prose. Record the exact commands, scope and results.
4. Repair failures and retest. Do not delete, skip or weaken tests, change thresholds, or promote a baseline to make failures disappear. Reassess after two unsuccessful attempts; retain logs and defer with precise next action.
5. Commit focused verified work. A blocked local gate leaves a remote change provisional (local verification pending); a review flag requires independent evidence before claiming visual acceptance. Record changed files and required owner-machine gates in the handoff.
6. Continue to the next eligible independent card. Completing one task is not completion of the overall goal. Stop on quota, permissions, conflicts, no eligible work or genuine blocker; checkpoint each iteration. Existing provider/controller limits apply. This is an agent workflow, not a new CLI that launches Freebuff.

Never edit shared thresholds or baseline without an explicit rationale and owner approval. No auto-merge. The integrator runs affected local checks before accepting remote work.

## Verification status

A fresh Codex Cloud checkout passed the harness unit tests and the assets, Godot fixture and geographic fixture gates. The local gameplay, performance and visual gates require the separately prepared Church Hill demo. Complete the owner-machine baseline run in the [remote queue](Remote_Development_Queue.md#required-quality-gate-workflow).

## Checkpoint evidence template

For every task record task ID, base and resulting commit, branch, changed paths, environment (Godot/Python and hardware for rendered tests), exact commands, exit codes, report paths, selected/omitted gates, failures and repair attempts, and next action. Distinguish source inspection, headless fixture pass, real-map integration pass, rendered visual review and owner gameplay acceptance. Never infer a later tier from an earlier one.

For performance comparisons record route, resolution/render settings, machine/GPU, cold/warm conditions and measured frame-time statistics; use existing approved thresholds only. For facade review retain matched camera/reference provenance and assess silhouette, openings, depth and recognizability, not pixel similarity alone. Keep private/local assets and full logs out of Git. Record compact results in DEV_STATE.md or the relevant task card; link existing reports rather than duplicating them.
