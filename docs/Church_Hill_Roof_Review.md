# Church Hill roof segmentation and review

S2-234–S2-253 continue the existing ten-building pilot. This pass adds automated roof evidence and an offline Godot inspector for the held cases.

- [x] **S2-234** Freeze the starting release and protected source hashes.
- [x] **S2-235** Reconcile the stepped reference house ID with the ten-building scope.
- [x] **S2-236** Validate the cached roof cells against building IDs, signatures and terrain.
- [x] **S2-237** Separate connected roof groups by physical adjacency and elevation.
- [x] **S2-238** Reject sparse groups and report their sampled area.
- [x] **S2-239** Fit roof planes and report slope and residuals.
- [x] **S2-240** Check alternating-cell stability for each useful group.
- [x] **S2-241** Compare retained groups with whole-footprint roof heights.
- [x] **S2-242** Record uncovered footprint area and limits on inferred boundaries.
- [x] **S2-243** Produce a ten-building roof contact sheet and prioritized review queue.
- [x] **S2-244** Bind the survey to incremental world-build dependencies.
- [x] **S2-245** Bake an offline inspector catalog with source crop attribution.
- [x] **S2-246** Add Godot navigation through all ten building review positions.
- [x] **S2-247** Provide street and elevated cameras plus procedural/Hybrid switching.
- [x] **S2-248** Display measured roof cells with a reversible overlay.
- [x] **S2-249** Display cached reference images, evidence status and measured heights.
- [x] **S2-250** Render and inspect representative roof overlays and controls.
- [x] **S2-251** Verify segmentation regressions, deterministic rebuilds and inspector navigation.
- [x] **S2-252** Package the inspector and run grouped Windows gameplay checks.
- [x] **S2-253** Deliver the inspector, measurements, comparisons and next decisions.

## Delivered workflow

The ten buildings now have an automated segmentation report and an offline Godot inspector. It groups adjacent 2 m roof cells when their medians differ by at most 0.55 m, then fits each group's plane. Groups with fewer than eight samples or an underdetermined plane stay flagged as sparse. Plane residuals, slope, alternating-cell medians and sampled footprint area accompany every group. Adjacency can connect a gradual slope, so each group needs inspection before a roof replacement.

The current inspection includes the apartment block at 2001 East Apartments (`252837453`), with major roof groups at 42.423 m and 39.223 m in game coordinates. Their fitted slopes are about 0.1° and 0.2°. The blue house at 2102 East Broad (`746447658`) has a 20-cell connected group with a 3.7° fitted slope and approximately 0.17 m p90 residual. Those measurements support further segmented fitting. Sparse end samples require review.

The previously fitted stepped house with chimneys is `746447813`. It is a separate reference building from `746447658`. The earlier reference geometry continues to appear in the comparison scene. The new segmentation targets the fixed ten-building list. [Ten-building survey](../outputs/facades/church_hill/roof-segments/ten-building-survey.png) · [Prioritized queue](../outputs/facades/church_hill/roof-segments/queue.json)

## Use the inspector

Extract the new Windows ZIP and open **Inspect Church Hill Roofs.cmd**. Use Left/Right or Previous/Next to select a building, V to switch street/elevated cameras, F6 to compare procedural and Hybrid modes, O to toggle the measured samples and Tab to hide the panel. Escape closes the inspector. Markers use x-ray rendering so roof measurements below an existing shell remain visible. Marker colors identify connected groups. Their coordinates show sample medians, with small crosses for legibility.

Each building shows its cached street crop, creator, Mapillary image identifier, original shell elevation, registered roof median, group count and review status. Crop licensing and provenance travel in **Sources/Roof Inspection.json**. The inspector uses an isolated profile directory and fixed cameras. The ordinary comparison launcher remains available for driving.

## Rebuild

From the repository root with the existing local GIS, point-cloud and imagery caches:

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/church_hill_roof_segments.py --sheet
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

The normal build checks the evidence scope, footprint signature and terrain hash, writes `assets/church_hill_facades/roof_review.json`, and copies the ten selected reference crops. Its dependencies include registry creator data, saved views, the roof plan, measurements and crop bytes. The survey and queue use cached inputs. The complete inspector catalog is about 0.6 MB before packing. The cell-area estimate clips sample grid squares to the footprint, and can include unsampled portions of a square. Group boundaries, roof hardware and chimneys still require review.

The four new segmentation regression tests cover adjacent plateaus, a gradual slope, disconnected same-height groups, sparse evidence and malformed or duplicate samples. Eight roof-plan tests and 23 existing façade/world pipeline tests also passed.

## Timing and current exceptions

Two ten-building segment runs took 0.225 and 0.236 seconds and produced identical hashes. The catalog contains 31 groups with enough samples for plane inspection. It occupies 554,274 bytes, with 2,322,691 bytes of selected JPEG crops before Godot import. The engine's imported textures add to the portable package size. [Repeatability](../outputs/facades/church_hill/roof-segments/repeatability.json)

The existing three roof corrections continue to be the geometric comparison controls. This pass delivers measurement and inspection tools for the remaining holds. The apartment block needs a bounded split between its two major roof groups. The blue-house sample group supports a longitudinal rise, while its end conditions remain uncertain. Both require geometry review before applying new roofs.

The source inspector test visited twenty camera configurations, loaded all ten cached references, exercised procedural/Hybrid switching and toggled the overlay. [Inspector test](../outputs/facades/church_hill/roof-segments/inspector-test.json) · [Apartment inspector screenshot](../outputs/facades/church_hill/roof-segments/screenshots/building-1.png) · [Blue-house inspector screenshot](../outputs/facades/church_hill/roof-segments/screenshots/building-9.png)

## Verified Windows delivery

[Portable Windows ZIP](../outputs/development/20261128-095215-build-mg9c69wj/RVA-Richmond-Free-Drive-Windows.zip) · [Build summary](../outputs/development/20261128-095215-build-mg9c69wj/summary.json) · [Release verification](../outputs/facades/church_hill/roof-segments/release-verification.json)

Godot 4.7.2.stable.official.ed1daf0bf passed all 40 grouped stages. The extracted inspector loaded all ten reference images and checked twenty camera configurations, mode switches and sample toggles. Free Drive, walking, save reloads, route checks, façade switching and the source Night Shift drive passed. All 21 payload file hashes matched the package manifest. The portable ZIP grew by 6,312,329 bytes for the inspector, report and imported reference textures.

**Status** — S2-234–S2-253 complete. This batch provides automated segmentation and inspection of the remaining roof holds. Further roof geometry fitting needs review of the measured groups and their uncertain boundaries.

The [roof-plane proposal pass](Church_Hill_Roof_Proposals.md) adds fitted surface previews to the inspector.
