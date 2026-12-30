# Provider-neutral quality gates

Use Python 3.11+ and the project's existing dependencies. No model/API calls, new dependencies, network downloads, or paid services. Use one isolated worktree per writer. Do not run multiple validators against the same Godot import/cache/output tree.

## Single command
- Remote (Freebuff): `python tools/quality_gate.py`
- Owner machine (Codex): `python tools/quality_gate.py --profile local`
- Focused: `python tools/quality_gate.py --gate assets --gate fixtures`
- Focused local movement: `python tools/quality_gate.py --gate gameplay --suite walk`
- Local performance baseline candidate: `python tools/quality_gate.py --gate performance --record-baseline`
- Harness tests: `python -m unittest discover -s tests -p test_quality_gate.py -v`

Specify `--godot PATH` or GODOT if not found automatically. Use the existing GIS and facade Python environments; install only existing requirements as necessary. The local profile assumes a prepared Church Hill demo, generated assets and a rendering-capable desktop. It does not download/rebuild world data. The existing development prepare/build commands remain authoritative. Remote fixture success does not verify the playable build.

Each invocation writes outputs/quality-gates/run-*/summary.json and detailed gate logs. Keep them local; share compact redacted evidence. Exit 0 means selected objective gates passed, 1 means at least one failed, 2 means at least one is blocked or needs review (without failures). Omitted gates are listed, not silently passed. A targeted pass applies only to selected checks. Visual artistic quality remains unverified even if the image comparison passes.

## Gates

- assets: existing godot_project_check; committed references checked, declared local omissions listed separately.
- fixtures: import portable gameplay core and run both Godot fixture suites.
- geo: existing road topology, projection control and building-height fixture tests. These do not establish ground truth for all buildings. Local gameplay verifies actual supported traversal; observed facade accuracy still needs source comparison.
- facade-reference: existing Church Hill building specs validated against the address registry and reference imagery inventory. Address-matched, unobscured photos are required before custom architectural detail; other buildings must remain plain footprint shells. Flags obscured photos, address mismatches and unsupported roofline or façade details for review, writes a missing-photo list grouped by block, and preserves authored camera edits. Returns review while flags remain. See [Facade_Reference_Validation.md](Facade_Reference_Validation.md).
- road-network: intended road network validated against cooked Godot road chunks for missing road sections, disconnected intersections, elevation discontinuities, sidewalk gaps and road collision holes. Writes a JSON report and an annotated SVG map with street name, block, coordinates and affected chunks. Runs synthetic fixture regressions first; if cooked Church Hill assets and Godot are present, exports real chunk collision and runs real-map validation. Reports `fixtures_only` when real inputs are absent. It does not edit road geometry or rebake the city. See [Road_Network_Validation.md](Road_Network_Validation.md).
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

## Implementation verification

Eight harness unit tests were executed in a separate Python environment using synthetic fixtures and actual child-process exits. All passed. The GitHub checkout, installed Godot and generated owner-machine scene were unavailable in that environment; no fresh engine, geographic, screenshot or frame benchmark has been claimed. The next backlog item is the owner-machine baseline run.

## Local integration

The harness source follows GitHub PR #27, commit `dfba07e`. On the local Windows branch, the asset checker distinguishes declared generated inputs from missing checked-in resources, run-local temporary directories isolate tests and saves, and skipped GIS tests report blocked. The fixture project is present on the GitHub integration line. The Windows checkout also carries the pinned PR #27 portable fixture project as a standalone Godot project. Checkouts without it report the fixture gate blocked. Captures use a unique output directory per gate invocation, leaving the approved comparison images intact.

The first local baseline candidate completed the full cold and warm route on Windows with OpenGL Compatibility. Cold median, p95 and maximum were 35.535, 40.074 and 235.367 ms. Warm values were 36.213, 41.841 and 113.503 ms. Both laps had four intervals over 100 ms. These are measurements of the current local demo and its recorded scene hash. The candidate remains review-only. [Performance candidate](../outputs/quality-gates/run-cx8sqf2o/performance.json)

Owner-machine checks passed assets, portable fixtures and the geographic fixture groups. The focused population gameplay gate also passed. The fixed-camera gate rendered four comparable views and flagged three for graphics-memory increases. No pixel-change threshold was exceeded. The gate kept its review outcome and retained the existing baseline. [Objective checks](../outputs/quality-gates/run-npri8te_/summary.json) · [Population gate](../outputs/quality-gates/run-6r1lb64n/summary.json) · [Fixed-camera review](../outputs/quality-gates/run-cx8sqf2o/visual.json)
