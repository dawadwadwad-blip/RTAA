# 2209 East Grace Street roof fit

S2-524–S2-563 continue the same ten-building Church Hill pilot. This pass fits the main roof of the mapped dormitory at 2209 East Grace Street (`osm/way/365615575`). The historic district nomination describes a three-story brick dormitory built in 1923 between the Taylor-Wilkins house and the chapel at the former Monte Maria Convent. [Historic district nomination](https://www.dhr.virginia.gov/wp-content/uploads/2018/04/127-0192_St._Johns_Church_HD_1990_Final_Nomination_Amendment.pdf#page=7)

## Evidence and baseline

- [x] **S2-524** Verify the previous Windows archive by checksum.
- [x] **S2-525** Lock the existing terrain, map scene, street data and footprint inputs.
- [x] **S2-526** Resolve the target address and building ID against the district record.
- [x] **S2-527** Inspect both attributed ground crops and record what vegetation hides.
- [x] **S2-528** Save four matched baseline camera views across the street and courtyard sides.
- [x] **S2-529** Plot the roof-height bands and connected return groups in local coordinates.
- [x] **S2-530** Set the working axes from the longest mapped wall.
- [x] **S2-531** Verify the existing source tiles against the saved NOAA lock.
- [x] **S2-532** Apply the prior terrain registration for this footprint.
- [x] **S2-533** Exclude footprint-edge and neighboring samples from the fit.

## Fit the main roof

- [x] **S2-534** Use alternating half-metre cells for training and evaluation.
- [x] **S2-535** Reject outlying returns and underdetermined planes.
- [x] **S2-536** Fit the two main slopes along the long sides.
- [x] **S2-537** Estimate a shared ridge within the observed station range.
- [x] **S2-538** Bound the longitudinal tilt along the ridge.
- [x] **S2-539** Fit the first hipped end using the measured return band.
- [x] **S2-540** Fit the opposing hip and verify its slope direction.
- [x] **S2-541** Compare the original shell, flat raise and hip model on the same held-out cells.
- [x] **S2-542** Choose the main block extent from a bounded search on the training cells.
- [x] **S2-543** Retain the lower attached footprint sections.
- [x] **S2-544** Keep new roof geometry at least 0.35 m from shared-wall lines.
- [x] **S2-545** Partition the main block by the lowest of the four roof planes.
- [x] **S2-546** Triangulate the clipped roof surfaces.
- [x] **S2-547** Close exposed rises using the shared roof mesh builder.
- [x] **S2-548** Verify footprint containment, projected area and no overlapping faces.

## Bake, inspect and deliver

- [x] **S2-549** Add the measured roof to the incremental offline world build.
- [x] **S2-550** Continue the existing brick palette up to the new cap.
- [x] **S2-551** Remove the obsolete roof trim from the Hybrid continuation.
- [x] **S2-552** Retain the prior finish in the original-height comparison modes.
- [x] **S2-553** Check the baked cap with the half-metre residual audit.
- [x] **S2-554** Probe the original collision roof under the new ridge in Godot.
- [x] **S2-555** Render and inspect the four matched final views.
- [x] **S2-556** Run focused math, mesh, façade and automation regressions.
- [x] **S2-557** Compare other roof decisions and prior inspector evidence against the earlier release.
- [x] **S2-558** Repeat the fit and measure warm cache reuse.
- [x] **S2-559** Compare streamed mesh signatures and verify the scope of visual changes.
- [x] **S2-560** Run the grouped extracted Windows build checks and Night Shift.
- [x] **S2-561** Verify the ZIP checksums, protected inputs and packaged evidence.
- [x] **S2-562** Deliver the comparisons, source crops and measured fit report.
- [x] **S2-563** Record reproduction commands and visible evidence limits.

## What changed

Hybrid mode now uses four connected pitches over **553.98 m²**. The fitted ridge is about **60.83 m** high at its midpoint in game coordinates. It follows a slight longitudinal tilt. The lower attached sections retain **127.97 m²** of the previous roof. The porch and façade openings in the existing scene stay on their previous visual treatment. Both street photographs show a brick boundary and trees. The roof material and opening layout lack usable photographic evidence. The new roof finish is a procedural approximation.

Across 2,345 eligible LiDAR cells, the 90th-percentile absolute height error went from **6.72 m to 1.58 m** and the fraction within 0.60 m rose from 13.3% to 82.6%. On the held-out cells, the hipped and flat models both had about 1.65 m p90 error. The hipped model fit 83.3% of those cells within 0.60 m versus 44.1% for the flat raise. The alternating cells come from the same survey. [Fit report](../outputs/facades/church_hill/grace-roof/review.json)

Two repeat fits produced identical geometry and plan hashes. The prior roof records match exactly. A separate Godot comparison of mesh buffers, materials and transforms detected changes in three façade chunks at the target. The 25 other chunks retained the same signatures. [Repeatability](../outputs/facades/church_hill/grace-roof/repeatability.json) · [Mesh comparison](../outputs/facades/church_hill/grace-roof/mesh-changes.json)

The two local fits took 0.11 and 0.08 seconds. The warm world build took 5.21 seconds and reused all 19 cached stages. The four fixed cameras added three to six draw calls and 96 to 172 visible primitives on the same adapter. The extracted inspector retained all 20 views and the 12 Tobacco Center proposals.

## Rebuild and view

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/report_church_hill_grace_roof.py --capture
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

Open **Inspect Church Hill Roofs.cmd**, then select stop 4 for 2209 East Grace Street. Use **F6** to compare the original and Hybrid roofs, **V** to switch camera elevation and **R** to see the measured height differences.

[Matched Godot views](../outputs/facades/church_hill/grace-roof/godot-comparison.jpg) · [Ground sources and game views](../outputs/facades/church_hill/grace-roof/source-and-godot.jpg) · [Measured roof profile](../outputs/facades/church_hill/grace-roof/fitted-profile.png)

## Verified Windows build

Godot 4.7.2 completed 43 build and verification steps, including driving, walking, saving, all 20 inspector views, and Night Shift. The ray beneath the fitted ridge still hit the original collision roof at 53.78 m. Seventy-three Python checks passed across the roof, façade, world and automation suites. [Build report](../outputs/development/20261128-232727-build-sa0qulfc/summary.json)

The Windows ZIP is 189,639,898 bytes, an increase of 6,146 bytes from the previous release. All 23 payload checksums matched. The packaged roof evidence carries the East Grace triangles and source references. [Windows ZIP](../outputs/development/20261128-232727-build-sa0qulfc/RVA-Richmond-Free-Drive-Windows.zip) · [Release verification](../outputs/facades/church_hill/grace-roof/release-verification.json)

**Status** — S2-524–S2-563 complete.

[S2-564–S2-603 · Old Bellevue School](Church_Hill_Old_Bellevue_Roof.md)
