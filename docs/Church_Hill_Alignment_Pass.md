# Church Hill wall alignment pass

The work package covers the frozen ten-building batch. Use the same skyline and source images when repeating it.

1. Join the ledger, wall inventory and cached photo metadata for every building. Retain source IDs and licensing.
2. Project the selected wall into each candidate crop and record any mapped footprint across the sightline.
3. Review endpoints, roof alignment, visible returns and obstructions across both views where available. Use the images to qualify the fit, including when the right edge cannot be seen.
4. Correct the hybrid profiles wherever the review exposes an unsupported assignment. Preserve the previous render for comparison.
5. Bake once, capture all ten views and run the façade runtime check and Python pipeline tests.
6. Save the reviewed ledger, overlays and a before-and-after comparison that can be picked up in a later session.

Run `tools/review_facade_batch.py` with the existing façade Python environment. It writes the alignment report and crops to `outputs/facades/church_hill/ten-building-batch/wall-alignment`. Yellow lines represent the mapped shell under an approximate camera pose. Camera elevation is estimated from the wall base, and yaw and pitch come from the crop metadata and generation parameters. Roof heights are existing shell estimates. A footprint crossing marks possible occlusion. Trees and fences require visual inspection.

The blue wall's left edge agrees approximately across the two views. The right edge sits behind neighboring geometry and its exact width is open. The brick and metal upper story agrees broadly at the visible left corner. The grouped-window design from the previous pass showed a different return than the wall it was baked onto, so that prototype reverted to procedural fallback pending a reliable return-wall fit.

## Roadmap continuation

S2-65 through S2-69 completed the alternate-wall review. Pass repeated `--wall` arguments to write separate evidence in `ten-building-batch/alternate-wall-alignment`. The five reviewed walls produced ten overlays. For building 266890325, edge 7 is on the return side but the projected shell falls below the visible grouped glazing. Edge 4 does not corroborate the match. For 746447571, edge 4 projects near the brick face rather than across the visible porch. Retain both fallbacks. The two short blue-house edges project near or behind the red neighbor, so neither confirms the far endpoint.

### S2-70 through S2-75 · Blue wall and pose review

Read the 1024 × 720 source crops at row 360. These hand-read pixel spans are approximate and include intervening foreground occlusions where present.

| Mapillary image | Left blue edge | Right visible limit | Apparent span | Right mapped endpoint |
| --- | ---: | ---: | ---: | --- |
| 3788059554801533 | x≈46 | x≈750 at red neighbor | ≈704 px | Occluded |
| 1970510093416374 | x≈75 | x≈715 at projecting section | ≈640 px | Beyond visible main plane |

Both crops show two tall sash stacks to the left of the downspout and the smaller opening stack to its right. The projected wall corners preserve that left-to-right order. The mapped edge therefore remains a reasonable candidate. The visible spans end at different features and do not establish the full physical width.

The rerunnable alignment report now records maximum corner movement under separate camera perturbations. On these two views a ±0.5 m altitude change moves corners by up to 39.25 px vertically. A ±2° heading change moves them by up to 63.83 px horizontally. These are sensitivity checks, not calibrated error bounds.

The saved Orthofacade camera records provide SfM roll of about 4.5° and 3.9° and relative cloud camera heights of 3.39 m and 3.49 m. The raw crops leave roll uncorrected and the overlay assumes an eye height of 1.65 m above the mean mapped wall base. Both SfM records rejected map registration, so use their roll as evidence of image tilt and keep their global position and altitude provisional. The 12.61 m footprint remains unchanged.

### S2-76 through S2-100 · Opening fits and runtime review

Run the following in the existing façade Python environment from the repo root.

```powershell
$facadePython = 'outputs/facades/venv/Scripts/python.exe'
& $facadePython tools/review_facade_batch.py
& $facadePython tools/fit_facade_openings.py --update-profiles
& $facadePython tools/build_facades.py --stage integrate
```

The fit uses manually marked opening centers and the cached wall projection. It converts the horizontal coordinates to metres on the existing wall. The metal upper story uses its visible left corner, roof edge and masonry transition to identify the band. Its cropped sixth opening is held out. The two crops come from nearly identical positions, so their tiny agreement spread does not validate the absolute fit. For the blue wall, the two views put individual centers roughly 0.26–0.56 m apart horizontally. The estimated camera/base projection places one lower blue opening below grade, so the baked profiles use inferred story heights for all openings. Opening sizes remain inferred and the blue return is unresolved.

The Godot bake validates profile wall IDs and bounds before constructing meshes. It records source IDs and inferred dimensions in the baked wall nodes. There are five supported metal-band openings and eight blue-wall openings across two experimental profiles. The commercial corner keeps its existing partial patch. The porch, light storefront and grouped-window return lack an aligned fit and keep their respective fallback or partial-evidence statuses. The ledger covers all ten.

The ten-view comparison changed only the two fitted façades. The oblique checks show the blue opening order and the reference home's stepped skyline. The metal-band camera clips part of the far elevation, and the blue façade's unmodeled projection is still visible as a difference from the photo. Six added source-scene rays hit the existing collision shells at the two fitted walls. Nine Python tests and the Godot F6/offline/zero-added-collision checks passed.

The four baked Hybrid chunks total about 250 kB before cooking. Across three oblique views the full Hybrid mode adds 59–153 draw calls over the original procedural mode, with short stationary p95 frame intervals of 17.07–17.20 ms. These numbers include the existing photo and fallback layers. The 2880 × 1620 East Main control still reaches 185.73 ms at 4.18 s while stationary, with zero attachments. The matching 90 m run reaches 184.34 ms at 4.18 s. Over 182 ms of each worst interval falls between the draw signals, leaving the exact wait unresolved. The headless package suite ran concurrently with these captures, so the timings serve as a reproduction and rough cost check.

- [Fit provenance and per-opening spread](../outputs/facades/church_hill/ten-building-batch/opening-fit.json)
- [Ten-building comparison](../outputs/facades/church_hill/ten-building-batch/fitted-comparison.jpg)
- [Oblique comparison](../outputs/facades/church_hill/ten-building-batch/fitted-oblique-comparison.jpg)
- [Additional fitted-wall probes](../outputs/facades/church_hill/ten-building-batch/fitted-shells.json)
- [Chunk and timing measurements](../outputs/facades/church_hill/ten-building-batch/fitted-metrics.json)

### S2-101 through S2-104 · Delivery and decision

The Windows build passed all 37 grouped stages, including extracted-pack driving, walking, façade mode checks, the four local tours and fresh-process persistence, plus source Night Shift. The package contains 127 world layers and 14 verified payloads. The packed showcase also launched beside the reference house with an isolated profile.

Continue using the method for selected, visibly supported openings within the pilot. Two of ten buildings have inferred opening profiles, one retains an existing partial photo wall, and seven use fallback for this bake. The blue wall projection and the metal wall's near-duplicate views limit confidence in absolute dimensions. Wider use needs independently registered camera views and reliable evidence of wall endpoints and elevation.

- [Verified Windows ZIP](../outputs/development/20261127-132428-build-cetk54bc/RVA-Richmond-Free-Drive-Windows.zip)
- [Grouped report and payload verification](../outputs/development/20261127-132428-build-cetk54bc/summary.json)
