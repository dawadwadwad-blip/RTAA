# Church Hill follow-up batch

Scope is the same ten buildings. Use the existing Church Hill assets and cache. This batch continues the six open cards in the [Sol checklist](Richmond_Realism_Sol_Backlog.md) and adds the 24 cards below. The starting package is [the verified 4.7.2 build](../outputs/development/20261127-223102-build-32md_r6n/summary.json).

## Carryover cards

| Card | Deliverable |
| --- | --- |
| S2-124 | Execute the attribute run on all ten building IDs and audit evidence, measured versus inferred features and review effort. |
| S2-128 | Model the blue siding and trim to metre scale and compare its seam from both available oblique directions. |
| S2-135 | Review the visible fallback families and record material decisions with building and source IDs. |
| S2-136 | Compare masonry and siding in controlled light and shade with consistent physical repeat. |
| S2-138 | Clip side finishes at adjoining shells and preserve narrow mapped gaps. |
| S2-149 | Measure cold and warm offline effort, memory and disk and quantify limits on manual-cost estimates. |

## Evidence and review

- [x] **S2-155** Record the exact baseline package, scope and asset hashes.
- [x] **S2-156** Inventory all 35 street-facing walls by building, extent, height source and current treatment.
- [x] **S2-157** Report angular source sampling per metre and five-ray plan visibility per candidate.
- [x] **S2-158** Meter projected obstruction regions, available crop extent and false material evidence on the most obstructed walls.
- [x] **S2-159** Count independent camera groups and make near-duplicates visible in the report.
- [x] **S2-160** Check image-to-wall labels and carry the evidence for each accepted material choice.
- [x] **S2-161** Measure likely wall visibility from the nearby permitted roads using neighboring footprints and heights.
- [x] **S2-162** Surface actionable review cases ahead of unchanged rejections and show why each wall is held.

## Geometry and materials

- [x] **S2-163** Derive a per-wall projection limit from outward clearance samples, with diagnostics for adjoining walls.
- [x] **S2-164** Continue the blue cladding and corner trim across the supported plane, recording the hidden return separately.
- [x] **S2-165** Use a physical repeat and shared vertical datum for the exposed brick and painted masonry.
- [x] **S2-166** Compare a restrained painted-masonry fallback with the light storefront crop.
- [x] **S2-167** Render the same materials under matched sunlit and shaded camera setups.
- [x] **S2-168** Replace the repeated residential-window fallback where verified building use and source review support a more conservative family.
- [x] **S2-169** Prepare a modelled alternative for the rejected commercial photo patch, based on its visible pier and window pattern.
- [x] **S2-170** Compare commercial photo mode with the alternative from two angles and retain the difference in the playable comparison.
- [x] **S2-171** Check the stepped reference roof and 2101 E Broad corner at the saved cameras after the bake.
- [x] **S2-172** Audit the existing hybrid sidewalk infill for protected overlaps, edge joins and terrain error.
- [x] **S2-173** Give the ten-building contact sheet stable view positions and labelled before, photo and hybrid columns.

## Verification and handoff

- [x] **S2-174** Bind material choices and asset dependencies to the reproducible bake and test a change confined to that stage.
- [x] **S2-175** Compare repeated no-download runs, including cache bypass and missing output recovery.
- [x] **S2-176** Verify unchanged source terrain, roads and building shells, and check that new finish decisions stay inside the ten IDs.
- [x] **S2-177** Run the extracted Windows package through the grouped gameplay, mode and save checks with Night Shift.
- [x] **S2-178** Deliver the verified package, rendered comparisons, exact rebuild command and evidence for every remaining blocker.


## Results

The batch covers 101 outer walls on the ten fixed buildings. The evidence inventory identifies 35 street-facing walls. The local detector returned 31 window candidates over ten building records. Candidate boxes, crop labels, camera groups, angular sampling and road visibility remain distinct observations. The 19 obstruction reviews include both union coverage and the proportion of each wall projection inside the source crop. No new opening anchors were marked. [Wall evidence](../outputs/facades/church_hill/followups/wall-evidence.json) · [Attribute and effort report](../outputs/facades/church_hill/followups/attribute-and-effort-summary.json) · [Obstruction review](../outputs/facades/church_hill/ten-building-batch/obstruction-review/report.json)

The material pass baked 12 reviewed wall decisions. The American Tobacco Center has a two-level, shell-scaled brick and concrete grid in Hybrid. The source shows a taller building with more levels. Photo mode retains the legacy image band for comparison. The light North 21st storefront now has a warm painted-block treatment. Its entrance and roof height remain unresolved. School and office walls with uncertain opening layouts use restrained masonry in the reviewed locations. These art choices contribute no new source-supported metric coverage. [Ten-building comparisons](../outputs/facades/church_hill/followups/ten-building-comparison.jpg) · [Mode and oblique comparisons](../outputs/facades/church_hill/followups/oblique-comparisons.jpg) · [Reviewed choices](../data/church_hill_finish_reviews.json)

Blue siding now uses continuous 0.19 m courses across the fitted plane and three plain returns. The tight Blue House and 2105 E Broad side gaps measure about 0.44 m and 0.27 m on the sampled rays. The affected finishes use projection budgets of about 0.15 m and 0.09 m. Two oblique cameras show the accessible seam and siding transition. Neighboring footprints still obscure parts of the return, and the sampled permitted roads show no clear ray to the fitted blue side. The hidden architectural projection remains unresolved. The stepped reference house and 2101 E Broad wrap are present from their saved control cameras. [Roof and corner controls](../outputs/facades/church_hill/followups/roof-and-corner-controls.jpg)

Masonry uses a 2.10 m brick repeat and a shared vertical datum. Painted-block courses use a 0.20 m repeat. Under the controlled light angle, the painted finish produces visible mortar lines with zero white clipping in the selected sample. The photograph exposures are unknown, so the color check is qualitative. [Source and lighting comparison](../outputs/facades/church_hill/followups/materials-light-and-shade.jpg) · [Material sample](../outputs/facades/church_hill/followups/material-samples.json)

The three existing infill patches total 28.54 m². Each joins the cooked sidewalk within the audit tolerance, and none overlaps a protected road, curb or building footprint within 0.0001 m². Maximum terrain interpolation error measured below 0.001 m. The façade check also verifies per-wall projection limits and collision-free chunks. [Frontage audit](../outputs/facades/church_hill/followups/frontage-audit.json) · [Godot finish check](../outputs/facades/church_hill/followups/targeted-godot.json)

The two memoized world-data builds took 3.77 and 3.97 seconds. A forced stage run took 21.65 seconds. All reused the existing local inputs, and the four hashed outputs matched. On a separate four-view cold detector run the Python worker used about 2.15 GB peak working set and took 26.6 seconds. The warm equivalent took about 1.58 seconds at 150 MB. A simulated missing mask recovered the same fitted meshes. The local panorama cache is about 254 MB and the optional façade folder is about 8.1 MB before packing. A paint-tint edit rebuilt only the Godot bake and reused eleven earlier stages. The timing comparison covers automated work. The legacy workflow has no comparable manual timing log, and this run has no newly accepted source-supported walls for a per-wall cost. S2-124 and S2-149 remain partial for those reasons. [World repeatability](../outputs/facades/church_hill/followups/rebuild-evidence.json) · [Detector recovery](../outputs/facades/church_hill/ten-building-batch/offline-retry.json) · [Material cache trial](../outputs/facades/church_hill/followups/material-cache-trial.json)

## Reproduce

From the repository root with the existing GIS and imagery caches and Godot 4.7.2:

```powershell
& outputs/facades/venv/Scripts/python.exe tools/church_hill_followup_evidence.py
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/church_hill_followup_views.py --render
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

## Verified Windows release

[Download the portable ZIP](../outputs/development/20261127-225552-build-z6hykv28/RVA-Richmond-Free-Drive-Windows.zip). After extracting, start **Compare Church Hill Facades.cmd**. Use **F6** to switch the comparison mode.

The build checked 17 package files and recorded 39 grouped stages. The extracted pack passed Free Drive, walking, F6, the Church Hill showcase and save reloads. Night Shift passed in the source project. The frozen terrain manifest, road data, building footprint data, cooked street graph and base scene match the baseline hashes. The build includes the reviewed finish catalog in **Sources/Finish Decisions.json**. [Build summary](../outputs/development/20261127-225552-build-z6hykv28/summary.json) · [Release integrity report](../outputs/facades/church_hill/followups/release-verification.json)

**Delivery status** is 28 complete and two partial. The two remaining timing fields need comparable human review records or a new prospective exercise with accepted metric wall results.

The [roof and frontage continuation](Church_Hill_Roof_Continuation.md) records the subsequent LiDAR pass for these ten buildings.
