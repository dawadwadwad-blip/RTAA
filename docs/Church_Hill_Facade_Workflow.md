# Church Hill façade batch workflow

**Implemented pipeline:** use [Richmond World Pipeline](Richmond_World_Pipeline.md) and `tools/build_facades.py --stage world-build` for the existing frozen batch. It adds the registry, data-driven observations, persistent corrections, dependency caches, shared frontage infill and compact review packets. Start from `outputs/facades/church_hill/world-pipeline/current.json`. The packets below describe the review process; they do not imply that the frozen ten have all passed visual review.

Use this runbook for the next ten additional buildings. Start from the existing playable area and cached imagery. The reference house is `osm/way/746447813`. Its side windows and stepped roof make it a useful regression check. Exclude it from the ten.

Before laying out façade details, follow the [building proportions check](Richmond_Facade_Workflow.md#check-building-proportions-before-detailing). Include the source and modeled height bands, main projections, and any unresolved discrepancy in the existing batch ledger.

Use the [street-photo feature review](Richmond_Facade_Workflow.md#model-and-review-details-from-verified-street-photos) for every reference-matched wall. Write the localized source and render verdicts in the batch ledger. Use the visible architecture in the photos to select and adapt modules, with GIS and LiDAR supplying site registration and secondary measurements.

## Model and division of work

Use GPT-6.2 Sol with low reasoning in Codex as the default operator. Python handles inventory joins, projection, image masks, opening measurements and repeatable reports. Godot bakes and renders the result. Spend model context on choosing a supported architectural family, inspecting mismatches and editing shared code. Keep inference local and gameplay offline. A second model per building is unnecessary.

## One batch, three work packets

1. **Select ten and establish evidence.** Inspect the working tree first. Under `outputs/facades/church_hill`, join the existing `buildings.json`, `coverage.csv` and `openfacades-attributes.json` by building or wall ID as appropriate. Select ten distinct in-area IDs, record previous work, and freeze the list before scoring. Include difficult frontage where available. Save a batch ledger and camera list under a new batch directory. Capture the current procedural views with those cameras once. Reuse old baseline frames when the camera and scene match.
2. **Fit two, then apply the working method to eight.** Start with a clear façade and an obstructed or corner case. For each street-facing wall, inspect a compact crop with its projected wall outline and immediate neighbors. Check the endpoints, shared walls, left/right order and visibility. A camera near the building can still show its neighbor. Use cached independent views to corroborate ambiguous matches. Record material, story and bay counts, entrance position and side openings only as far as the evidence supports. Fit metric positions from calibrated views. Use the existing local detectors for candidates. Keep hidden returns and uncertain measurements explicitly inferred or unknown.
3. **Bake and review together.** Apply supported profiles to the measured frontage, adjusting bay spacing to its actual width. Use geometry for openings, porch depth, steps and visible changes in roof height. Retain the existing procedural shell for unsupported features. Preserve source IDs, attribution and asset provenance. Review all ten at the same street cameras before and after, plus an oblique view where the side or roof contributes to recognition. Run one grouped integration and gameplay check after the changes. If several buildings show the same error, correct the shared fitter and rerender affected views.

### What already works and where code may be needed

Use `tools/facade_quality.py` for the current photo gates and `tools/facade_side_profile.py` for the reference house's side fit. The latter assumes five roof runs. Apply that family only where independent views support the sequence. A stepped silhouette alone does not establish the slope or shape of the hidden roof deck. The terrain elevation comes from LiDAR. Check the source of each building height before using it as roof evidence.

The existing Godot baker consumes its own manifest. A batch ledger is a review artifact. General attribute-to-module dispatch for arbitrary houses still needs implementation. If a new family is needed, add the smallest reusable case through the quality/manifest stage and `godot/station_trial/tools/bake_facades.gd`. Verify the two example buildings and the existing reference house before applying it to eight more. Keep low-confidence features procedural. Reserve rectified photo patches for walls that pass the existing gates.

### Minimal ledger

One record per building. Include stable building and wall IDs, source image IDs, camera/view file, selected family, status, rejection reason and paths to comparison frames. For each feature record value, units where applicable, evidence status (observed, inferred or unknown), and source views. Example: three aligned side windows may be observed while the unseen opposite wall stays unknown. Record reused template dimensions as inferred. Keep the list of ten as the denominator even when several require fallback.

### Commands and review

Run from the repository root in PowerShell. After profile changes, these existing stages refresh the shared quality manifest and bake. They operate across the current manifest. Preserve local edits and compare unrelated entries before accepting generated changes.

```powershell
$facadePython = 'outputs/facades/venv/Scripts/python.exe'
& $facadePython tools/build_facades.py --stage quality
& $facadePython tools/build_facades.py --stage integrate
& $facadePython -m unittest discover -s tests -p test_facade_pipeline.py
```

For batch-specific screenshots, reuse `capture(mode, label, views)` in `tools/build_facades.py` with distinct batch output labels for procedural and hybrid. Match the camera file format in `outputs/facades/church_hill/roofline/views.json`. Run the existing `res://tools/verify_facades.gd` through the same driver's Godot helper after the bake. Keep the initial reference and before frames for comparison.

Make one contact sheet with a source crop, baseline and hybrid render per ID. Zoom only the questionable rows. A visual pass requires the correct building, left/right opening order, credible scale, a source-consistent visible silhouette and acceptable obstruction handling. Record partial matches and fallback separately. Report runtime verification separately from visual acceptance.

## Copy into a fresh Codex task

> Work the next authorized packet in docs/Church_Hill_Facade_Workflow.md. Read the batch ledger first, or create it during selection. Use the existing Church Hill cache and preserve local changes. Start with the named inputs and inspect individual crops or code paths only as needed. Complete the packet, update the ledger, and return counts, changed paths, one comparison sheet when available, and the next unresolved decision. Keep unsupported features procedural. Keep all ten original IDs in the results.

For model calibration, give two models the same saved evidence packet and score them against the same reviewed building identities, window order and roof transitions. Count wrong-building approvals, unsupported detail, missed usable façades, retries and correction minutes. Record actual token usage when exposed and compare tokens per visually accepted building alongside total acceptance. A run with zero accepted buildings has no defined per-acceptance cost.
