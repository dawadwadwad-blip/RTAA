# East Franklin block dressing review

**Scope:** North 20th–North 21st, including the uphill North 21st bank. This work uses the existing Free Drive footprint and does not add playable territory. The changes are local, offline and reproducible from `data/richmond_free_drive.json` with the existing Godot 4.7.2 assembly and façade bake tools.

## Implemented

- Dressed the exposed East Franklin ground strip with the existing ground finish.
- Added a two-segment, terrain-following walk from North 21st toward the hillside. The ramp surface follows the cooked DEM. Collision remains part of the existing streamed road and terrain layers; no new prop colliders were added.
- Added nine placed trees and batched crown foliage. Two bank-edge placements and the larger tree sizes are estimates from cached wider street views; they add trees along the slope edges and leave its open center visible.
- Added two photo-reviewed walls at 2101 East Franklin (`osm/way/822722116`, ring 0 edges 0 and 2). Mapillary images `1634894217434965` and `895594862197371` support the red-brick finish and the observed window rhythms. Opening dimensions are approximate and fitted to the existing GIS shell; edge 0 is partly perspective-obscured and both edges remain approximate rather than survey-grade.
- Connected confirmed `reviewed` facade observations to the offline street-detail baker. It now places opening geometry from wall-relative photo fractions on a matching OSM wall ID; unmatched, inferred-only, or unreviewed walls continue through the procedural fallback. For the 2101 corner, the result now follows four openings per floor on the wider plane and two per floor on the narrow plane.
- Applied the same profile flow to confirmed walls at 1717 East Franklin (two shopfronts and observed upper sash rows), 1716 East Franklin (round-headed rowhouse openings), 1806 East Franklin (four upper windows and two visible display bays), and both reviewed elevations at 103 North 18th. The 103 North 18th corner wall also gets its photographed iron balcony rail. Occluded areas remain blank where the source review says openings cannot be established.
- Changed the 2010 East Franklin brick-loft template to derive its floor count from the LiDAR-fitted wall height rather than forcing every loft to four floors. The current shell is about 18 m tall, so the rendered template produces a six-floor rhythm. This is a geometry-informed estimate, not a newly confirmed photo classification.
- Added photo-informed wall treatments for `osm/way/225586245` (2005 East Franklin, paneled apartment façade) and `osm/way/207771777` (2010 East Franklin, brick loft). The source views are partial and obstructed. These treatments retain the existing building shells, roof heights and collisions, and should be read as approximate materials/opening rhythms rather than fully measured façade reconstructions.
- Verified a second elevation of 2005 East Franklin, `osm/way/225586245` ring 0 edge 5 on North 21st, from Mapillary `575872211533896`. Its near-frontal crop shows red-orange end fields, pale center panels, a narrow dark balcony bay, four window rows, and a narrow stone-and-glass stair/elevator tower above the main roof. The model now uses those panel widths, approximate opening centers, a narrower balcony bay, and the observed tower as a visual-only detail. The LiDAR shell and collision roof remain unchanged; the photo crops the wider roof mass and the traced openings are approximate.
- Added the North 18th wall at 1718 East Franklin (`osm/way/266954822`, edge 2) as a per-wall override, using Mapillary `8414039758703744` to identify the blue mural surface. The rendered wall keeps the blank-wall silhouette and approximate blue ground with a non-literal, geometric color-field mural; it deliberately does not recreate the recognizable artwork. The composition remains a visual approximation, not a photo match.

Cached Mapillary view IDs used to guide this local dressing are `895594862197371`, `1634894217434965`, `474300055637760`, `445349498013055`, and `1446516786017545`. The reference contact sheets are `outputs/realism-review/east-franklin-block-dressing/bank-survey.jpg` and `source-survey.jpg`. They support the grassy bank, stair approach, mature trees and contrasting brick / metal apartment frontage. No reference pixels are baked into the new building materials.

## Fixed-camera render review

The same camera fixtures in `outputs/realism-review/east-franklin-block-dressing/views.json` produced the before and after images. The original is preserved in `before-dressing.tscn`.

- [Across the junction](../outputs/realism-review/east-franklin-block-dressing/after/from-across-the-junction.png)
- [Looking uphill along North 21st](../outputs/realism-review/east-franklin-block-dressing/after/up-north-21st.png)
- [East Franklin toward North 20th](../outputs/realism-review/east-franklin-block-dressing/after/along-franklin-to-20th.png)
- [Looking back downhill](../outputs/realism-review/east-franklin-block-dressing/after/look-back-from-uphill.png)
- [2101 East Franklin wall match](../outputs/realism-review/east-franklin-block-dressing/after/2101-confirmed-wall-match.png)

The render confirms that the bank has a grass surface and a visible uphill walk, and that selected walls now have photo-informed openings and material variation. The 2101 source-to-model comparison is `../outputs/realism-review/east-franklin-block-dressing/2101-reference-vs-model.jpg`; the frontage contact sheet is `../outputs/realism-review/east-franklin-block-dressing/after/east-franklin-reviewed-frontages.jpg`. The current 2005 North 21st comparison is `../outputs/realism-review/east-franklin-block-dressing/2005-source-vs-model.jpg`, with the game capture at `../outputs/realism-review/east-franklin-block-dressing/after/2005-east-franklin-north21-photo-reviewed.png`. Its roof tower now matches the photographed skyline break more closely, but the materials remain flat and opening positions are approximate. The 1718 mural comparison is `../outputs/realism-review/east-franklin-block-dressing/after/1718-east-franklin-blue-wall.png`; the source artwork is not reproduced and the current result is an abstract approximation, not an accurate mural façade. The larger bank trees improve the slope silhouette, but the canopy still does not match the density of the reference photos. The current active-corridor inventory spans six named streets, 43 buildings and 55 street-facing wall segments: 42 have cached camera candidates and 22 have reviewed photo-guided profiles. Those counts describe coverage inputs, not verified photographic coverage; some views are heavily obstructed or show multiple adjacent buildings. On East Franklin alone, 23 wall segments span 21 buildings; only five are currently reviewed profiles. This pass does not complete both sides of the wider corridor. Along this surveyed block, the far side of Franklin is the open grassy bank rather than a building frontage. The rendered comparison is a developer review, not owner approval. No FPS or memory benchmark was recorded.

## Checks

- Rebuilt the offline free-drive scene: 71 street layers, 20 styled façade layers and 192 total layers.
- Refreshed the active corridor inventory: 55 wall segments across 43 buildings and six streets; 42 have cached candidate imagery and 22 have reviewed photo-guided profiles.
- Rebaked façade chunks: 4 photographic walls and 186 procedural substrates in 11 chunks; no collision changes.
- Focused Godot dressing audit: passed; nine trees, 918 batched crown instances, all three selected building IDs, no new prop colliders, four walk support probes, max drape error `0.000045 m`.
- Focused free-drive network unit tests: 9 passed.
- Asset integrity quality gate: passed.
- The grouped `drive`, `walk`, `night-shift` and `facades` suites passed before these recent profile edits in `outputs/development/20261212-132734-playtest-t33iafmh/summary.json` (99.96 seconds). After the latest edits, scene assembly and thirteen fixed-camera captures passed; grouped gameplay suites were not rerun.

## Next

Continue east and west along the active six-street inventory. Prioritize East Franklin, where only four of 23 wall segments have reviewed profiles, and North 19th–21st, where candidate views are sparse or tree-obstructed. Match each candidate view to its building and wall before adding an observation; several panoramas show multiple adjacent buildings, and proximity alone is not enough. Keep the bank open and use its photos for the park edge, not invented buildings. Render both street sides after each grouped pass, then request owner review of street-level recognizability and art direction. Do not treat the number of modeled walls or candidate images as a substitute for accurate facade coverage.

## North 20th to North 21st frontage review

The active GIS inventory assigns eight wall segments to block `East Franklin Street/49619592/569028311`, including the attached corner pair by North 21st. The Wall column uses the OSM way number and ring 0 edge index. Camera-facing sides follow the wall exterior normals. The bank beyond the junction remains open space.

| Side of Franklin | Wall | Evidence and disposition |
| --- | --- | --- |
| North | 207771802, edge 0 | Held. The city parcel query put this footprint on parcel E0000190017, associated with 2006 East Franklin. The original-resolution crops overlap mature trees and nearer masonry. The two 1987 architectural review slides show the historic warehouse and an older street-level frontage. The current opening layout remains uncertain. |
| North | 207771777, edge 0 | Photo-guided. The owner's 2020 corner photo shows the adjoining red-brick 2010 building with three upper window rows and two ground-floor storefront sections. The GIS tags independently record four stories. The Mapillary wall projection overlaps 2020 and was rejected as an opening trace. |
| North | 207771791, edge 0 | Existing custom Free Drive shell for 2020. The reviewed gable, attic openings and door position are visible in the current street capture. |
| South | 207771785, edge 3 | Partial. The property manager's photo shows the blue brick, recessed entrance, industrial sash and address plate at 2001 East Franklin. The full far end and high corner remain cropped. The Mapillary crops are blocked by nearer cladding and vegetation. |
| South | 225586245, edge 10 | Held. The west frontage is obscured by trees. The close red panel crop belongs to a nearer section of the complex and lacks the target wall ends. |
| South | 225586245, edge 6 | Partial. The oblique Mapillary view supports the red field, dark balcony bays and four window bands, with estimated spacing and patchy lower-wall visibility. |
| South | 822722116, edge 5 | Photo-guided. The closer original shows the paired entrances and pale sash trim. The building seam and opening dimensions are estimates. |
| South | 822722117, edge 5 | Photo-guided. The adjoining half is visible in the same panorama. The far-left wall and grade are partly obscured. |

The configured Windows user token returned 24 panoramas and zero ordinary frames for the bounded query. The acquisition and review scripts, sanitized metadata, guides and fixed cameras are under `outputs/realism-review/east-franklin-block-dressing/`. They selected 13 thumbnail views and four larger originals for the distant-framing check, using about 17.2 MB of new data. Gameplay uses the cooked wall geometry.

Secondary references for the block are [The Masonry exterior photos](https://themasonryapts.com/p/unique-buildings/), the [city parcel map](https://geodev.richmondgov.com/map/rest/services/Energov/Ener/MapServer/0), and the [Virginia historic district inventory](https://www.dhr.virginia.gov/wp-content/uploads/2018/04/127-0344_TobaccoRowShockoeValleyHD_2015_NRHP_update_FINAL.pdf#page=25). The property photo served as a visual reference for modeled geometry.

The [1987 west angle](https://scholarscompass.vcu.edu/rca/7393/) and [1987 east angle](https://scholarscompass.vcu.edu/rca/7394/) come from the Richmond Commission of Architectural Review Slide Collection, M 388, Virginia Commonwealth University Libraries. Use them to identify historic features only where contemporary imagery corroborates them.

Godot 4.7.2 assembled 194 layers, including 22 façade detail layers, and captured seven views in `outputs/realism-review/east-franklin-block-dressing/segment-after/`. The asset gate passed in `outputs/quality-gates/run-iuzo59xb/summary.json`. The fixed views verify rendering and permit visual comparison. The pass leaves two inventory walls without photo-guided treatment, and the Bobber and 2005 return profiles cover only visible details.

Luna review covered `osm/way/746447813/ring/0/edge/3` at 2300 East Grace. The numbered entrance, three openings in each of two upper rows, and two basement openings support the current revision. The model's raised door has no visible stairs or portico, and its brick weathering is heavier than the source. The comparison remains a preview with approximate dimensions. See `outputs/richmond_facade_workflow/cartoon/walls-3b7ff607347e/source-and-model.jpg`.
