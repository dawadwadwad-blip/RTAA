# Richmond development automation

The controller runs the next ready tasks from `data/development_tasks.json`. It reuses the Godot verification scripts, the façade compiler and the Windows packaging workflow. It records dependency fingerprints, restricted retries, elapsed time, verification evidence and reported AI usage under `outputs/automation`. The queue gives blocked work room to wait while independent tasks proceed.

## Run the queue

Use the repository's existing Python environment. From the root of RTAA-EastMain:

```powershell
& outputs/facades/venv/Scripts/python.exe tools/richmond_controller.py run --limit 3
& outputs/facades/venv/Scripts/python.exe tools/richmond_controller.py status
```

Open `outputs/automation/index.html` for local results, work remaining and the latest verified Windows package. A subsequent run reuses completed tasks whose fingerprints and evidence match. Use `--retry TASK` to rerun a recorded failure after correcting the cause. An interrupted run leaves a persistent record and the saved evidence directory.

The default queue uses local commands. It reaches an owner decision before further geographic expansion. The $0 workflow uses the existing Windows Godot binary, local caches and Python environment.

On Windows, open `Run Richmond Development.cmd` and choose **W** to refresh the cooked world and asset index during editing. Choose **Q** to run the development queue after a batch. From PowerShell, `--target` selects a task and its prerequisites. Repeat it for several tasks.

```powershell
& '.\Run Richmond Development.cmd' world
& outputs/facades/venv/Scripts/python.exe tools/richmond_controller.py run --target facades --target drive-walk --limit 8
& '.\Run Richmond Development.cmd' queue
```

The world refresh rechecks the existing street, scene assembly and façade stage caches before indexing changed assets. These caches compare source and generated artifact fingerprints. An unchanged refresh reuses the index. The controller also checks declared artifact hashes before reusing a task. The **W** command stops after indexing. The queue runs applicable gameplay suites and packaging after the world is ready.

## Focused verification

Run only the suites relevant to a change. Repeat `--suite` to group several in one run.

```powershell
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py playtest --suite drive --suite walk
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py playtest --suite tour
& outputs/facades/venv/Scripts/python.exe tools/richmond_controller.py run --retry visual-audit --render
```

The local playtester records a JSON summary and separate engine logs. It uses the original Godot verifiers for driving, walking, façades, opening, Franklin, sessions, the local tour and Night Shift. The package task runs the whole grouped suite on the extracted Windows game. Each save test uses an isolated profile.

The visual audit compares four fixed Church Hill cameras. It checks matching pose, light and viewport before comparing pixels and same-adapter rendering counters. It fingerprints the source scene and the cooked assets that back each capture, and defers a stale capture until the rendered command is run. The fresh capture stayed within thresholds for all four views. An archived before-and-after comparison flagged three views. Image changes are review signals. The thresholds do not measure artistic quality or fun.

The photo quality job reads the existing candidate crops with OpenCV. It measures sharpness and median color and flags likely near-duplicates within each building. These flags can reduce review time. They do not certify the building identity, remove a crop, or determine façade accuracy.

## Context, assets and work orders

- `AGENTS.md` contains repository rules. The queue lists the small set of files relevant to each task. The static indexer writes `REPO_MAP.json` and per-task context under `outputs/automation`. The existing pilot design and story documents remain the design sources.
- The cooked world index fingerprints streamed scenes, authored dependencies, façade overlays, roof mesh swaps and photographic textures. It reports direct changes separately from dependent cells. The existing world and façade compilers still own generation. Fine-grained regeneration of every city asset category remains a later compiler project.
- `data/pilot_work_orders.json` authors the existing playable district choices, prerequisite types, reviewers and receipts. The compiler validates these against the shipped scene and emits a Godot catalog. The existing Tour state machine continues to implement the local mission steps and save rules. New objective behaviors need corresponding runtime logic.
- `outputs/automation/state.json` is the machine-readable queue state. The dashboard counts verified local work and grouped checks from actual reports. Elapsed task time is measured. Human attention and subjective progress require separate instrumentation.

## Optional bounded Codex work

### Shockoe façade packets

Use one packet per worker. The tool selects a block from the active corridor inventory and prepares up to three walls by default. A worker with image input reads `TASK.md`, `review.jpg`, and `packet.json`, then returns the packet's `edits.json`. A confirmed wall needs visible opening evidence. A held wall needs a short reason. The packet contains the imagery needed for review, so a remote worker can return edits without the local GIS, Blender, or Godot installation.

```powershell
$py = '.\outputs\facades\venv\Scripts\python.exe'
& $py -m tools.shockoe_facade_batch prepare
& $py -m tools.shockoe_facade_batch run $batchFolder
```

Use the `batch` path returned by preparation as `$batchFolder`. The `worker-packet.zip` has the four files for a worker. Copy the returned `edits.json` into the same local folder. Choose a street with `--street`, or supply specific wall IDs with repeated `--wall-id`. A focused projection index can be supplied with `--evidence`. For a measured roof fit that already passed owner review, specify its building ID with `--fit-roof` during preparation.

On the owner machine the runner validates the packet, evidence IDs, opening bounds, and façade plan. It then runs the existing Blender and Godot preview and asset gate. `--plan-only` runs the planner before spending time rendering. An all-held batch records the reasons and exits before invoking Blender or Godot. The compact `result.json` gives the disposition and paths to the comparison and logs. A rendered comparison still needs a visual review for identity, alignment, and art quality.

Automatic selection skips completed worker reviews when the GIS snapshot and the two evidence images still match. New imagery can put a wall back into selection. Explicit wall IDs allow another review of the same evidence. The first three-wall packet fits into an 85 KB ZIP. Replaying two existing approved layouts through this workflow produced four Godot captures and passed the local asset gate. That replay measured the deterministic workflow. It did not measure model token usage or review accuracy.

Open RTAA-EastMain as the Codex project for routine RVA work. On Windows, use
`Run RVA Codex.cmd` to start a CLI session with GPT‑6 Luna and low reasoning.
The repository config in `.codex/config.toml` provides the same default when
Codex loads trusted project settings. Use one block and a focused verifier per
task. Run Python, Blender and Godot directly for repeatable work.

Choose GPT‑6.2 Sol for an ambiguous photo match, a representative art pass
or production integration. Run `& '.\Run RVA Codex.cmd' sol` for a CLI session
with Sol and medium reasoning. Façade image requests already select Sol explicitly in the
[façade workflow](Richmond_Facade_Workflow.md#freebuff-east-broad-batch).
Freebuff can support a supervised standalone preview or a fixture check with
its own workspace and acceptance criteria. Record its handoff before integration.

The optional CLI path is gated by `--allow-ai` and a local ChatGPT CLI login. The seeded queue summarizes the local visual report only when it flags views. The controller explicitly selects GPT‑6 Luna unless `--ai-model` overrides it. It consumes `codex exec --json` usage events. `--ai-calls` bounds calls per invocation and `--token-budget` stops additional calls once reported usage reaches the threshold. A running call is time-bounded. Its actual token usage is known after the terminal event. A usage error or missing telemetry stops new AI calls for that invocation. [Codex non-interactive mode](https://learn.chatgpt.com/docs/non-interactive-mode)

An explicitly queued AI edit requires a clean source checkout, an exact path allowlist and an existing verifier. It runs in a detached Git worktree. The controller permits one repair if the call and time budgets allow it, verifies the changes locally and commits a checkpoint in the isolated worktree. Runtime checks that need ignored assets require those local inputs in the worktree. The verified checkpoint path was tested in a temporary Git repository using simulated CLI output. The current batch ran no live nested Codex calls.

## Scope for the playable slice

This pass delivers the queue, local playtester, cooked dependency index, source map, first mission catalog, visual and photo audits, and dashboard. Procedural vehicle and pedestrian families, a general objective engine, tile-level regeneration across all asset categories and a parallel worker pool remain later vertical-slice work. The current controller is deliberately serial and can resume between runs.

## Verified run

On November 28, 2026, nine local queue tasks passed without a model call. Godot 4.7.2 passed all 43 build and verification steps and checked the hashes of all 23 listed files in the offline Windows package. The package is 189,542,749 bytes. Five protected GIS, street data and scene inputs match the previous release. [Windows ZIP](../outputs/development/20261128-183102-build-fk__k2_3/RVA-Richmond-Free-Drive-Windows.zip) · [Build report](../outputs/development/20261128-183102-build-fk__k2_3/summary.json)

The warm world index reused 161 assets. The local photo audit scored 19 cached crops and flagged three for review. The dashboard links each verification run and the current ZIP. [Dashboard](../outputs/automation/index.html)
