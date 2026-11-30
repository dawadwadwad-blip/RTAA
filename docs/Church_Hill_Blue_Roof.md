# 2102 East Broad Street roof and siding

S2-374–S2-413 continue the existing Church Hill pilot.

- [x] **S2-374** Lock the previous Windows archive.
- [x] **S2-375** Check the original GIS, road and playable scene hashes.
- [x] **S2-376** Identify the blue house by mapped ID and address.
- [x] **S2-377** Confirm the separate stepped-roof reference house.
- [x] **S2-378** Review both cached street crops.
- [x] **S2-379** Capture matched prior street and elevated views.
- [x] **S2-380** Check the local LiDAR file hashes.
- [x] **S2-381** Decode classified building returns from the cached tiles.
- [x] **S2-382** Clip returns to the blue-house footprint inset.
- [x] **S2-383** Register roof returns to the existing terrain.
- [x] **S2-384** Align samples to the photographed wall.
- [x] **S2-385** Aggregate half-metre cell medians.
- [x] **S2-386** Compare the fine profile with the previous 2 m analysis.
- [x] **S2-387** Identify four coherent street-side sections.
- [x] **S2-388** Record the ambiguous rear strip.
- [x] **S2-389** Estimate three transitions from adjacent support bounds.
- [x] **S2-390** Check paired station support.
- [x] **S2-391** Quantify model residuals for each section.
- [x] **S2-392** Ground the lower end roofs in measured bands.
- [x] **S2-393** Fit a level eave over the photographed wall.
- [x] **S2-394** Fit the rising central roof plane.
- [x] **S2-395** Partition the mapped footprint into four regions.
- [x] **S2-396** Triangulate each region.
- [x] **S2-397** Define the wall closures at changes of elevation.
- [x] **S2-398** Move the original visual shell to the lowest end level.
- [x] **S2-399** Preserve its original collision shell.
- [x] **S2-400** Adapt the window pattern to fit under the new eave.
- [x] **S2-401** Close subsidiary walls with matching blue siding.
- [x] **S2-402** Remove obsolete horizontal trim.
- [x] **S2-403** Bind local extraction and mesh authoring to the build cache.
- [x] **S2-404** Integrate the revised plan into Hybrid mode.
- [x] **S2-405** Capture matched final street and elevated views.
- [x] **S2-406** Compare the final silhouette with the cached crops.
- [x] **S2-407** Verify roof sections and retained collision in Godot.
- [x] **S2-408** Check repeat fits and warm cache reuse.
- [x] **S2-409** Run targeted fitting and pipeline regression tests.
- [x] **S2-410** Verify the extracted Windows mode switch and streamed geometry.
- [x] **S2-411** Run grouped gameplay, saves and Night Shift checks.
- [x] **S2-412** Verify the archive and its roof provenance.
- [x] **S2-413** Deliver the build, comparison, decision report and handoff.

## Roof and façade

Hybrid mode now models the blue house with low roofs at both ends and two taller sections in between. The left and right ends are about 34.92 m and 35.42 m in game elevation. The photographed wall has a level 41.63 m eave. Beyond it, the roof rises from 42.05 m to 42.51 m. The old shell roof was 38.78 m. The transitions are inferred at stations 2.46 m, 13.70 m and 24.73 m along the surveyed wall.

The previous 2 m sample mixed the high core and lower ends. Reprocessing the locked NOAA tiles retained 2,867 class-6 returns as 380 occupied half-metre cells. The four street-side fits use 14, 102, 101 and 19 cells, with p90 residuals of 0.03, 0.10, 0.04 and 0.11 m. Narrow higher returns near the rear boundary have uncertain ownership and remain an open evidence item.

The current siding and three window rows follow the cached street reference. Along-wall spacing comes from the earlier opening fit. Position and height were adjusted to fit the new eave, and the unphotographed walls receive inferred siding. Roof transitions and decorative details are approximations. The original collision roof remains at 38.78 m.

## Rebuild and view

The existing world build now verifies the cached tiles, clips the returns and fits the four sections. The fine extraction is independently cached. All preprocessing uses the saved local LiDAR, terrain and imagery. Roof and façade changes use the established offline comparison path.

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

In the portable game, open **Inspect Church Hill Roofs.cmd**, press Left once from the initial building to select 2102 East Broad, and use **V** for street and elevated views. **F6** switches between the procedural shell and Hybrid. **Compare Apartment Roof.cmd** provides a playable start in the same area on North 21st Street.

The finer extraction and measured roof sections exercise the proposed automation strategy within one playable change. Build-stage timings and machine-readable roof exceptions are intended to make the next measured roof pass easier to scope.

## Review evidence and timings

[Matched Godot views](../outputs/facades/church_hill/blue-roof/matched-comparison.jpg) · [Cached photographs alongside the Godot views](../outputs/facades/church_hill/blue-roof/street-comparison.jpg) · [Measured and fitted roof profile](../outputs/facades/church_hill/blue-roof/fitted-profile.png) · [Fine LiDAR profile](../outputs/facades/church_hill/blue-roof/fine-profile.png)

An independent rebuild of the fine tile sample took 3.55 seconds. Two repeats of the fitting stage took 0.004 and 0.003 seconds and produced the same decision hash. The warm extraction cache check took under 1 ms, and the complete warm world build took 2.98 seconds. The report has blank fields for human review time and AI usage because no reliable per-task measurement was available. [Repeatability and timings](../outputs/facades/church_hill/blue-roof/repeatability.json)

The focused Godot audit checked the baked roof caps and the low shell swap, including Hybrid selection, restoration in the other modes, streaming and the original collision elevation. The grouped Python checks passed 23 roof tests and 23 existing façade and world pipeline tests. [Focused Godot audit](../outputs/facades/church_hill/blue-roof/verified.json)

Run the fixed camera comparison tool with `--blue-roof --render` to regenerate the current frames. The matched report uses the archived prior Hybrid frames.

## Verified Windows delivery

[Windows ZIP](../outputs/development/20261128-180738-build-cbjv8h3n/RVA-Richmond-Free-Drive-Windows.zip) · [Build summary](../outputs/development/20261128-180738-build-cbjv8h3n/summary.json) · [Package verification](../outputs/facades/church_hill/blue-roof/release-verification.json)

Godot 4.7.2 passed all 41 grouped checks, including Free Drive, walking, route and save checks, the inspector and Night Shift. All 23 payload checksums matched. The archived roof evidence includes all four fitted blue-house sections. The extracted build verified the original collision elevation and restored the original mesh in the comparison modes.

**Status** — S2-374–S2-413 complete.

The [ten-building roof-height audit](Church_Hill_Roof_Residuals.md) compares the current blue-house fit and the other Hybrid roofs against finer LiDAR cells in the offline inspector.
