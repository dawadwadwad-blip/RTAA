# Old Bellevue School roof fit

S2-564–S2-603 continue the ten-building Church Hill pilot at 2120 East Broad Street (`osm/way/746447569`). The district nomination identifies the 1874 Old Bellevue School and describes tall arched sash, a low brick parapet, and a one-story rear service building added in 1905. The physical fit uses the current LiDAR and the existing mapped footprint. [Historic district nomination](https://www.dhr.virginia.gov/wp-content/uploads/2018/04/127-0192_St._Johns_Church_HD_1990_Final_Nomination_Amendment.pdf#page=6)

## Evidence and baseline

- [x] **S2-564** Recheck the previous Windows release against its archived checksum.
- [x] **S2-565** Compare the terrain heightmap, map scene, street cache, footprint and road hashes with the prior release.
- [x] **S2-566** Distinguish the 1874 school at 2120 East Broad from the later Bellevue School in the pilot.
- [x] **S2-567** Record documented brick, sash and service-wing features using the district nomination.
- [x] **S2-568** Inspect the two cached Mapillary crops for roof and frontage visibility.
- [x] **S2-569** Review the nearby annex and 2105 East Broad as alternate candidates.
- [x] **S2-570** Save the street, two elevated and overhead baseline views.
- [x] **S2-571** Define local roof coordinates using the longest mapped wall.
- [x] **S2-572** Verify the cached NOAA tile hashes against the source lock.
- [x] **S2-573** Use the existing terrain registration and check the ground-control spread.
- [x] **S2-574** Exclude footprint-edge and neighboring returns.
- [x] **S2-575** Partition alternating half-metre cells for fitting and validation.

## Fit and integrate

- [x] **S2-576** Measure the upper rear section.
- [x] **S2-577** Measure the main roof and identify the historic street wall that reaches it.
- [x] **S2-578** Measure the low side strip.
- [x] **S2-579** Anchor one segment boundary to the mapped end of the service wing.
- [x] **S2-580** Fit the other three cuts within configured search bounds.
- [x] **S2-581** Fit a two-level comparison on the same training cells.
- [x] **S2-582** Score both fits and the original shell on held-out cells.
- [x] **S2-583** Reject inadequate support, excessive level changes and insufficient wall clearance.
- [x] **S2-584** Clip the three height regions to the original footprint.
- [x] **S2-585** Triangulate the main and upper regions.
- [x] **S2-586** Close exterior rises and internal steps with the shared roof builder.
- [x] **S2-587** Add the lowest base to the existing streamed mesh swap.
- [x] **S2-588** Bake the upper sections into the optional Hybrid layer.
- [x] **S2-589** Verify the original collision height beneath the new sections.
- [x] **S2-590** Fit the existing brick frontage and procedural windows to the new roofline.
- [x] **S2-591** Keep the original-height meshes and window treatment available in F6 comparison modes.
- [x] **S2-592** Audit the rendered top elevation across all measured sections.

## Inspect and deliver

- [x] **S2-593** Add the survey to the incremental build and verify warm cache reuse.
- [x] **S2-594** Render the four saved cameras again and compare Godot counters.
- [x] **S2-595** Produce a measured profile and a Godot comparison alongside the source crops.
- [x] **S2-596** Run fit, mesh, world-pipeline, façade and automation regressions.
- [x] **S2-597** Compare streamed mesh fingerprints and the other nine roof records with the previous release.
- [x] **S2-598** Repeat the local fit and retain the evidence holds for the two alternate candidates.
- [x] **S2-599** Run the focused Godot offline façade, collision and mode-switching checks.
- [x] **S2-600** Finish the grouped Windows build and the Night Shift drive.
- [x] **S2-601** Compare archive hashes, extracted contents and packaged roof evidence.
- [x] **S2-602** Deliver the side-by-side images and fitted profile.
- [x] **S2-603** Record the reproduction commands, inspector controls and evidence limits.

## Result

The visual roof has a **44.93 m side strip**, **46.42 m main roof**, and **49.69 m upper rear section** in game elevation. The old shell used **47.75 m** across the footprint. The 90th-percentile absolute height error across 2,189 eligible LiDAR cells dropped from **2.135 m to 0.597 m**. The share within 0.60 m rose from 4.25% to 90.36%. The 1,095 held-out cells had a 0.588 m p90 error with three levels, versus 1.010 m with two. Both sets come from the same survey. The fit models broad height changes and estimates the seam locations. [Fit report](../outputs/facades/church_hill/old-bellevue-roof/review.json)

Tree cover hides most of the façade in both source crops. The roof uses procedural materials, and the street-wall openings remain a procedural approximation. The street view revealed that the initial roof swap hid the existing windows on the short Broad Street return. The final bake places that fallback façade under the fitted main roof and keeps the original template for comparison. [Mapillary crop by RichmondVA](https://www.mapillary.com/app/?pKey=2306959343018147) · [Mapillary crop by HKocen](https://www.mapillary.com/app/?pKey=1180981862977850)

The small annex (`osm/way/746447595`) had only 48 eligible LiDAR cells and 34 excluded edge cells. Its median return was 5.05 m below the original shell. At 2105 East Broad (`osm/way/746447571`), 57 eligible cells were above and 277 below the 0.60 m tolerance. Its shared walls and limited porch visibility leave the geometry uncertain. Both retain their prior treatments. [Annex height plot](../outputs/facades/church_hill/old-bellevue-roof/746447595-height-bands.png) · [2105 East Broad height plot](../outputs/facades/church_hill/old-bellevue-roof/746447571-height-bands.png)

Repeat fits took 0.02–0.04 seconds and produced identical plan hashes. Three façade chunk signatures changed in the target block and 27 matched the prior release. All nine other buildings retain identical roof records, the inspector retains its 12 Tobacco Center proposal previews, and the original terrain and map inputs matched their saved hashes. [Repeatability](../outputs/facades/church_hill/old-bellevue-roof/repeatability.json) · [Mesh comparison](../outputs/facades/church_hill/old-bellevue-roof/mesh-changes.json)

The warm world build took 3.88 seconds and reused all 20 stages. The four fixed views used 14–25 more draw calls and about 0.73 MiB more video memory on the same adapter. These are single-camera measurements. Seventy-seven Python checks passed across the roof, world, façade and automation suites.

## Rebuild and view

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/report_church_hill_old_bellevue.py --capture
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

The comparison command uses the saved previous-release renders in `outputs/facades/church_hill/old-bellevue-roof/before`. Removing `old_bellevue_roof_review` in `data/church_hill_roof_reviews.json` reproduces the previous roof plan on rebuild. In the Windows package, open **Inspect Church Hill Roofs.cmd** and press **Right Arrow** six times to reach stop 7. Press **F6** for the original and Hybrid versions, **V** to switch camera height and **R** for the LiDAR residual overlay.

[Matched Godot views](../outputs/facades/church_hill/old-bellevue-roof/godot-comparison.jpg) · [Street photographs and Godot renders](../outputs/facades/church_hill/old-bellevue-roof/source-and-godot.jpg) · [Fitted roof profile](../outputs/facades/church_hill/old-bellevue-roof/fitted-profile.png)

## Verified Windows build

Godot 4.7.2 completed 43 build and verification steps, including driving, walking, save and resume, the 20 roof inspector views, and the Night Shift drive. The packaged façade probe hit the original collision surface at 47.75 m, verified the Hybrid mesh swap after streaming, and restored the original visual mesh when switching modes. The packaged façade chunk fingerprints matched the current project. [Build report](../outputs/development/20261129-095142-build-97uhm0eu/summary.json)

The ZIP is 189,985,626 bytes, an increase of 345,728 bytes over the prior release. All 23 payload hashes matched both the archive and extracted files. [Windows ZIP](../outputs/development/20261129-095142-build-97uhm0eu/RVA-Richmond-Free-Drive-Windows.zip) · [Release verification](../outputs/facades/church_hill/old-bellevue-roof/release-verification.json)

**Status** — S2-564–S2-603 complete.
