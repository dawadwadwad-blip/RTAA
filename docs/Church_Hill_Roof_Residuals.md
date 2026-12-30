# Church Hill roof-height checks

S2-414–S2-453 continue the existing [Church Hill pilot](Church_Hill_Blue_Roof.md). This pass compares LiDAR with the current Hybrid roof in each of the ten buildings. The comparison is available in the offline roof inspector.

## Source and scope

- [x] **S2-414** Verify the starting Windows archive against its release record.
- [x] **S2-415** Check the saved GIS, streets, terrain snapshot and playable scene hashes.
- [x] **S2-416** Match the ten building IDs across the survey, registry and visual plan.
- [x] **S2-417** Validate the three cached LAZ files against their recorded sizes and hashes.
- [x] **S2-418** Verify native coordinate systems, metre units and retained class counts.
- [x] **S2-419** Register returns with each building's saved terrain control.
- [x] **S2-420** Project the cached neighboring footprints to local game axes.
- [x] **S2-421** Separate returns near mapped neighbors from the usable building interior.

## Measure current roofs

- [x] **S2-422** Aggregate class-6 returns into half-metre medians.
- [x] **S2-423** Preserve local east, south and height coordinates and source hashes.
- [x] **S2-424** Compare the original shell with the same measured cells used for Hybrid.
- [x] **S2-425** Evaluate the fitted American Tobacco Center corner inside its actual boundary.
- [x] **S2-426** Evaluate both roof levels at 2001 East Apartments.
- [x] **S2-427** Sample the blue house's four piecewise roof sections through their triangles.
- [x] **S2-428** Verify the single lowered roof levels as controls.
- [x] **S2-429** Reject conflicting roof plans or uncovered sampled triangles.

## Rank findings

- [x] **S2-430** Report signed median, 90th-percentile absolute error and tolerance coverage.
- [x] **S2-431** Show edge counts while excluding those cells from interior statistics.
- [x] **S2-432** Group connected mismatches without joining separate height bands.
- [x] **S2-433** Check ground stability and alternating grid-cell support before ranking a group.
- [x] **S2-434** Quantify the main discrepancy on the school footprint.
- [x] **S2-435** Quantify the unresolved American Tobacco Center roof outside its fitted corner.
- [x] **S2-436** Check whether the blue house has a coherent interior group that supports further roof editing.
- [x] **S2-437** Rank the largest consistent groups and document the evidence needed to act on them.

## Offline Godot review

- [x] **S2-438** Select a bounded preview with samples from each available class.
- [x] **S2-439** Match the preview with the current roof and footprint signatures before packaging it.
- [x] **S2-440** Add the height difference control to the existing inspector and bind **R**.
- [x] **S2-441** Show magnitude, exclusion counts and a color key in the inspector.
- [x] **S2-442** Keep the selected roof and review overlay synchronized across saved cameras and stops.
- [x] **S2-443** Hide the overlay during model isolation and restore it on return.
- [x] **S2-444** Preserve inspection of older catalogs without the added measurements.
- [x] **S2-445** Capture and inspect paired Godot views at three fixed locations.

## Rebuild and verify

- [x] **S2-446** Bind the residual calculation to the incremental world build.
- [x] **S2-447** Run the world refresh and confirm the original cooked geometry hashes and cache reuse.
- [x] **S2-448** Measure local audit time and storage, and verify deterministic output.
- [x] **S2-449** Run the height, boundary, source-lock, segmentation and cache regression checks.
- [x] **S2-450** Run the extracted Windows verification once, including the ten inspection stops and Night Shift.
- [x] **S2-451** Check the new ZIP, packaged evidence and offline runtime payload.
- [x] **S2-452** Publish the ten-roof sheet, interactive inspector and review data.
- [x] **S2-453** Record rebuild commands, what the measurements support and the next in-area cases.

## Rebuild

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/report_church_hill_roof_residuals.py --capture
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

In the Windows build, open **Inspect Church Hill Roofs.cmd** and press **R**. Use Left and Right to browse the ten buildings and **V** to switch between street and elevated cameras. Orange markers sit above the Hybrid plan. Blue sits below, green is within 0.60 m, and sand marks edge cells. The line from a raised or lowered sample ends at the plan elevation. The displayed count comes from the full audit. The viewport draws up to 240 representative cells per building.

The audit uses 0.50 m cells from cached class-6 returns. It reuses the original per-building terrain registration. Cells within 0.75 m of a footprint edge or 0.35 m of a mapped neighbor stay available for inspection and are excluded from the interior error statistic. The connected-group gate requires at least eight eligible cells and checks alternating grid positions. Those positions sample the same survey. Agreement does not establish independent measurement, the roof's architectural boundaries or the identity of a chimney.

## What the measurements support

There were 41,063 occupied cells across the ten buildings. Of those, 3,558 are edge cells. In the remaining cells, 12,815 agreed with the Hybrid plan within 0.60 m, 20,613 were higher and 4,077 were lower. Larger buildings contribute more cells to these counts.

| Building | Original shell p90 error | Current Hybrid p90 error | Finding |
| --- | ---: | ---: | --- |
| WRVA | 9.77 m | 0.06 m | The lowered roof agrees closely with the interior sample. |
| 202 North 21st Street | 2.90 m | 0.04 m | The lowered storefront roof agrees closely with the interior sample. |
| 2102 East Broad | 3.90 m | 1.04 m | No coherent interior mismatch group passed the minimum size and height-continuity gates. |
| 2001 East Apartments | 5.32 m | 1.89 m | Both fitted roof levels appear in the returns. Connected lower areas need seam review. |
| School `266890325` | 5.79 m | 5.79 m | A connected group of 7,190 cells is a median 4.67 m above the current roof. Two smaller lower groups need their own boundaries. |
| American Tobacco Center | 10.34 m | 10.11 m | The existing corner aligns with a narrow part of the footprint. The largest remaining group is 5,069 cells with median residual +6.18 m. |
| 2209 East Grace Street | 6.72 m | 6.72 m | A connected group of 1,836 cells is a median 5.54 m above the current roof. |

At the blue house, the previously held rear strip has 92 higher edge cells and 38 higher eligible interior cells. The interior cells are split into small components by gaps or changes in height. The current four-section Hybrid plan stays in use. The school and the American Tobacco Center's remaining roof regions have the strongest signal for a follow-up visual fit. Check each boundary against the cached photographs before choosing a roof or deciding how it meets the walls below.

[Ten-roof comparison](../outputs/facades/church_hill/roof-residuals/ten-roof-comparison.png) · [Godot views](../outputs/facades/church_hill/roof-residuals/godot-comparison.jpg) · [Review report](../outputs/facades/church_hill/roof-residuals/review.json) · [Full audit](../outputs/facades/church_hill/roof-residuals/audit.json)

## Verified Windows build

The standalone repeat took 11.83 seconds and peaked at 169 MiB of working memory. It reproduced the audit byte for byte. A warm full world build took 4.57 seconds and reused all 16 cached stages. All 161 indexed gameplay assets matched the previous build. [Repeatability](../outputs/facades/church_hill/roof-residuals/repeatability.json)

Godot 4.7.2 completed 43 build and verification steps, with 41 passing and two cached. The extracted package exercised ten stops, 20 camera views, driving, walking, mode switches, mission and save flows. The source Night Shift run passed. The prior inspection catalog also passed all 20 views with the new packaged inspector. Sixty-one Python checks passed across roof, façade, world and automation suites. [Build summary](../outputs/development/20261128-185843-build-nw39i28k/summary.json) · [Prior catalog test](../outputs/facades/church_hill/roof-residuals/legacy-check/inspection.json)

All 23 listed files matched their recorded hashes. The 189,612,361-byte ZIP is 69,612 bytes larger than the previous build. It carries the compact inspector data and source checksums in `Sources/Roof Inspection.json`. The offline authoring cache holds the 96,123,732 bytes of NOAA tiles and 4,568,893-byte full audit. [Windows ZIP](../outputs/development/20261128-185843-build-nw39i28k/RVA-Richmond-Free-Drive-Windows.zip) · [Release verification](../outputs/facades/church_hill/roof-residuals/release-verification.json)

**Status** — S2-414–S2-453 complete.

The [Bellevue School roof fit](Church_Hill_School_Roof.md) carries the strongest discrepancy into the playable Hybrid layer. The [American Tobacco Center study](Church_Hill_Tobacco_Roof_Study.md) adds an offline preview outside its corrected corner.
