# Provider-neutral quality gates

Use Python 3.11+ and the project's existing dependencies. No model/API calls, new dependencies, network downloads, or paid services. Use one isolated worktree per writer. Do not run multiple validators against the same Godot import/cache/output tree.

## Single command
- Remote (Freebuff): `python tools/quality_gate.py`
- Owner machine (Codex): `python tools/quality_gate.py --profile local`
- Focused: `python tools/quality_gate.py --gate assets --gate fixtures`
- Focused local movement: `python tools/quality_gate.py --gate gameplay --suite walk`
- Local performance baseline candidate: `python tools/quality_gate.py --gate performance --record-baseline`
- Harness tests: `python -m unittest discover -s tests -p test_quality_gate.py -v`

Specify `--godot PATH` or GODOT if not found automatically. Use the existing GIS and facade Python environments; install only existing requirements as necessary. `--gis-python PATH` or `RVA_GIS_PYTHON` selects the existing GIS interpreter; the harness also discovers `.tools/rva-gis-python` and `outputs/facades/venv`. The local profile assumes a prepared Church Hill demo, generated assets and a rendering-capable desktop. It does not download/rebuild world data. The existing development prepare/build commands remain authoritative. Remote fixture success does not verify the playable build.

Each invocation writes outputs/quality-gates/run-*/summary.json and detailed gate logs. Keep them local; share compact redacted evidence. Exit 0 means selected objective gates passed, 1 means at least one failed, 2 means at least one is blocked or needs review (without failures). Omitted gates are listed, not silently passed. A targeted pass applies only to selected checks. Visual artistic quality remains unverified even if the image comparison passes.

## Gates

- assets: existing godot_project_check; missing references classified as GIS cook, bake, other local-only or missing checked-in; only the last fails.
- fixtures: import portable gameplay core and run both Godot fixture suites.
- geo: existing road topology, projection control and building-height fixture tests, run with the existing GIS Python. These do not establish ground truth for all buildings. A missing GIS interpreter, or a module whose tests skip because an optional GIS package is absent, reports blocked (not passed and not a product failure). Local gameplay verifies actual supported traversal; observed facade accuracy still needs source comparison.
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

Twelve harness unit tests pass in the Freebuff worktree. The R-QG-01 run at `dfba07e` plus the provider-neutral repair found a real integration defect: geo invoked the ambient Python, where a missing `numpy` was reported as a failed gate. The gate now uses the existing GIS interpreter and classifies skipped GIS checks as blocked. In the real checkout, `python -m unittest discover -s tests -p test_quality_gate.py -v` passed 12 tests; the run report is `outputs/quality-gates/run-w21g9xey/summary.json` (local, not committed). `python tools/quality_gate.py` exited 2: fixtures passed (109 + 321 checks), assets passed for committed references only, and geo blocked. The assets gate listed 17 expected absences (7 GIS cook outputs, 6 bake outputs and 4 other local-generated files), so those files were not verified; fixtures do not exercise the playable build. The existing GIS Python had numpy, shapely and pyproj, but rasterio, laspy and scipy were absent, so three building-height tests skipped. No gate failed; skipped checks are not a pass. A fresh engine, screenshot or owner-machine frame benchmark has not been claimed. R-GD-01 adds the Pilot-ledger mapping fixture; R-GD-02 adds the alternate route fixture. Both portable suites pass (109 + 321). R-GD-03 adds a synthetic adjacent-frontage fixture (shared party walls, explicit grade steps and reviewed/inferred/unknown opening evidence); its façade suite passes 18 tests. R-GD-04 classifies those absences as GIS, bake, other local-only or missing checked-in; only a missing checked-in asset fails. Its project-check suite passes 10 tests. The R-GD-04 checkpoint at `1d984da` reproduced the same three-gate result (12 harness tests; assets and fixtures passed; geo blocked); report `outputs/quality-gates/run-68j7ul75/summary.json` (local). The next owner-machine item remains the performance baseline run.
