# Richmond world pipeline

The current implementation extends the frozen ten-building Church Hill batch. It uses the acquired GIS, panoramas, local detector and Godot 4.7.2. It acquires no new data and makes no model/API calls. Other buildings in the existing inventory are indexed as context, not added to the playable territory.

## Run and resume

From the repository root in PowerShell:

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
```

`--stage fit-batch` is a compatibility alias for the same pipeline. Use `--building osm/way/746447658` to regenerate that building's parameter profile while retaining other generated profiles and all reviewed corrections. Unsupported buildings remain on fallback and appear in the exception queue. `--screenshots` captures ten matched hybrid views before and after the bake. `--no-bake` prepares data without updating Godot chunks. `--no-cache` forces local processing; it does not acquire imagery.

The normal `tools/richmond_development.py build` command also invokes this incremental stage after street preparation when the existing facade environment and frozen ledger are available, before packaging. Editing the source observations or corrections therefore reaches the portable game through the existing launcher.

Start a fresh chat from `outputs/facades/church_hill/world-pipeline/current.json`. Read `last-attempt.json` to distinguish a failed or interrupted attempt from the last successful build. Then read `review-packet.json` and `contact.jpg`. The packet contains at most eight pending decisions; the complete registry, exceptions and diagnostic logs are separate files. Saved review images are explicitly labelled when no fresh captures were requested. Saved Church Hill review cameras are checked against the cooked terrain and building footprints before rendering. Low or interior cameras move to a clear outward view at 1.65 m above the terrain. The before and after renders share those positions. The reason, original position and camera clearance are recorded in [review-views.json](../outputs/facades/church_hill/world-pipeline/review-views.json). On the frozen batch this corrected three views, including 2101 E Broad and the commercial corner. [Paired capture check](../outputs/facades/church_hill/world-pipeline/review-camera-check.jpg)

Suggested continuation prompt: "Read the world pipeline current state, last attempt and compact review packet. Work the next evidenced exception in the existing ten-building scope. Inspect individual source crops or registry rows only as needed. Change source observations, shared rules or reviewed corrections; regenerate outputs through the CLI. Return changed coverage, one comparison, the checks run and the next unresolved decision. Do not retry unchanged insufficient-evidence cases or expand the area."

## Source data and durable edits

`data/facade_observations.json` holds the existing source-pixel anchors, source IDs, opening order, template dimensions, alignment groups and optional foundation. The original two houses were migrated without changing their parameters. Add another evidenced house using a supported family here, instead of editing Python. Dimensions remain inferred unless independently established. The local detector proposes/refines candidates; it does not establish building identity. The fitter validates dimensions and produces separate generated profiles before applying reviewed edits.

`data/world_overrides.json` stores persistent corrections. Each entry in `patches` must have exactly these fields:

```json
{
  "wall_id": "osm/way/746447658/ring/0/edge/0",
  "geometry_signature": "COPY THE EXACT VALUE FROM registry.json",
  "reviewer": "review identity or documented review process",
  "evidence": ["path to the source comparison or review"],
  "set": {"downspout_x_m": 0.262}
}
```

This example describes the format; the shipped correction list starts empty. The source observations already reproduce the existing treatments. Corrections are absolute field replacements, not cumulative offsets. Removing a correction restores the generated value on the next run. Supported fields are listed in `PROFILE_FIELDS` in `tools/world_pipeline_core.py`. New profiles require a supported family, source IDs and metric openings. Invalid/outside/overlapping windows fail validation before publication. Geometry changes, including reversed wall endpoints, hold old corrections for review rather than guessing a new placement. Stale edits stay in the authored file.

The registry joins 78 existing buildings, their walls, source images, camera groups, height sources, addresses and inferred frontage-to-street relationships. Original wall IDs remain the runtime compatibility identity; a physical wall key and geometry signature detect changed geometry. Entrances are explicitly unknown until reviewed. No door position is invented from an address.

## Shared block alignment

`data/world_pose_anchors.json` accepts `rva-block-anchors/1` with an `anchors` array. Each anchor has `source_id`, `view_path` (the existing crop path in `openfacades-report.json`), `wall_id`, `geometry_signature`, `world_xyz` in local east/up/south metres, `image_xy` in that crop's pixels, `role` (`train` or `heldout`), `reviewer` and `evidence`. Different perspective crops from the same panorama have distinct image frames and cannot share pixel observations implicitly.

The solver fits one bounded physical camera translation and heading against multiple buildings visible in that crop. It requires at least four training anchors across two buildings and held-out controls for every training building. A fit must pass the absolute held-out error gate and avoid degrading a neighboring building beyond tolerance. Duplicate train/held-out points and stale geometry are rejected. Only accepted corrections alter wall projections used for rectification and fitting.

The current acquired evidence does not provide this independent reviewed anchor set. Consequently the shipped anchor list is empty and the production report correctly accepts zero camera corrections. Synthetic regression fixtures verify both recovery of a known camera perturbation and rejection of neighboring-building regression. District-default heights remain visible blockers in the exception queue; the solver does not turn them into measured roof heights.

## Shared frontage geometry

`data/world_pipeline.json` defines bounded residential/commercial frontage rules and alignment gates. The planner intersects outward wall rays with the actual cooked sidewalk triangles, builds gap strips sharing that edge, clips roads, curbs and footprints, and removes overlaps and disconnected pieces. It reuses the existing terrain-cell/diagonal draper and seals the visual infill edges. It preserves original road and curb geometry. Street-profile selection and finish are labelled inferred.

`assets/church_hill_facades/frontages.json` contains the plans, shared boundaries and generated mesh vertices. Godot batches the infill by material and 126 m cell into the optional Hybrid layer. It adds **visual surfaces only** and preserves collision, the original baseline and other F6 modes. It does not establish new walkable routes or measured curb-to-door access. Entrances, steps, planting, curb ramps and tree placement still require evidence and clearance review. The portable ZIP carries a copy as `Sources/Shared Frontages.json`.

## Incremental rebuilds and review costs

Stage records store named input hashes, code/runtime versions and output hashes. Camera ranking and wall diagnostics are reused when unchanged. Per-source detection caches include panorama, crop, pose, model revision and pixel anchors, and verify generated mask/rectification hashes. Per-building fitting depends on its own observations, measurements and mask/crop artifacts. Reviewed corrections are applied after generation; changing one correction does not rerun the detector. Only affected downstream profiles/assets need to change. Bake keys include profiles, frontage geometry, photo textures, relevant Godot scripts and executable. A corrupt output rebuilds its stage; an interrupted action cannot commit a successful cache record. Atomic writes preserve unchanged files and retry temporary OneDrive sharing conflicts.

The exception queue retains reasons and an evidence key. Unchanged insufficient-evidence cases remain visible but are not repeatedly sent through unsupported fitting. Priority uses frontage length, graph proximity and camera groups; it is a proxy, not a measured player-visibility score. New acquisition should target the exact evidence needed to unblock a visible frontage.

`data/world_visual_acceptance.json` accepts `rva-world-acceptance/1` and `reviews`. Each review records `wall_id`, current `geometry_signature`, `profile_signature` (the canonical fingerprint of the resolved profile, or null-profile fingerprint), `reviewer`, `evidence`, `status` (`source_supported`, `plausible` or `rejected`), `accepted_intervals_m` measured from wall endpoint A, and `correction_minutes`. Overlapping accepted intervals are counted once. Changed geometry/profile invalidates acceptance. Existing enhancements are not automatically certified as visually accepted.

Optionally supply `--usage-file PATH` with `{"schema":"rva-world-usage/1","total_tokens":1234,"source":"actual usage report reference"}`. The number is an example only. Missing usage remains null. Metrics separate enhanced frontage, visually accepted source-supported frontage and plausible frontage; tokens per accepted metre is undefined when accepted coverage or actual usage is unavailable.

## Validation

```powershell
& outputs/facades/venv/Scripts/python.exe -m unittest discover -s tests -p test_world_pipeline.py -v
& outputs/facades/venv/Scripts/python.exe -m unittest discover -s tests -p test_facade_pipeline.py -v
& outputs/facades/venv/Scripts/python.exe tools/verify_facade_dependencies.py
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

Use targeted geometry/camera checks while editing. Run the grouped packaged gameplay and save regressions once after a batch. Fixed screenshots and successful execution remain separate from visual acceptance. The current ten-building sample is too limited to estimate citywide production cost.

## First interval review

The corrected ten-view comparison supports visually plausible window spans on 2101 E Broad and the blue house, totaling 22.261 m across two walls. Dimensions, foliage and hidden endpoints remain uncertain. The commercial corner's single photographed band sits on a visibly short shell. That wall failed visual acceptance and retains its existing experimental photo patch. No reviewed section has source-supported metric acceptance. The review files are stored in the authored acceptance registry. [Review decisions](../data/world_visual_acceptance.json)

The camera and brick UV changes passed the extracted Windows checks, including Church Hill showcase, Free Drive, walking, save reloads and source Night Shift. [Verified build summary](../outputs/development/20261127-223102-build-32md_r6n/summary.json)
