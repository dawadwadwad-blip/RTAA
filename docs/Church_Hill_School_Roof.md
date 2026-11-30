# Bellevue School roof fit

S2-454–S2-483 add a visual roof to Bellevue School, the existing `osm/way/266890325` footprint. The district nomination identifies the 1912 Tudor Revival school at 2301 East Grace Street and records brick, stone and gabled parapets. The older Bellevue School on East Broad is a separate building. [Historic district nomination, page 10](https://www.dhr.virginia.gov/wp-content/uploads/2018/04/127-0192_St._Johns_Church_HD_1990_Final_Nomination_Amendment.pdf#page=10)

## Checklist

- [x] **S2-454** Lock the starting Windows ZIP and GIS/scene controls.
- [x] **S2-455** Identify the school footprint and distinguish it from Old Bellevue.
- [x] **S2-456** Review the two cached photographs and their mapped wall assignment.
- [x] **S2-457** Capture the same street-side and elevated cameras before fitting.
- [x] **S2-458** Verify the local NOAA tiles and reuse the terrain registration.
- [x] **S2-459** Set the fit axes from the long mapped wall.
- [x] **S2-460** Exclude footprint edges and mapped-neighbor returns from fitting.
- [x] **S2-461** Cache 0.50 m school samples with their source and geometry signatures.
- [x] **S2-462** Estimate a flat perimeter elevation from its sample median.
- [x] **S2-463** Fit the first observed interior pitch.
- [x] **S2-464** Fit the opposing pitch and reject incorrect directions.
- [x] **S2-465** Intersect the pitch planes at the measured ridge.
- [x] **S2-466** Retain both lower entrance pockets at their existing elevation.
- [x] **S2-467** Search bounded transitions using the training cells.
- [x] **S2-468** Compare the original, flat-only and fitted roofs on held-out cells.
- [x] **S2-469** Clip the three raised surfaces to the mapped footprint and triangulate them.
- [x] **S2-470** Close outer and internal steps without duplicating equal-height seams.
- [x] **S2-471** Validate mesh area, height range and stale footprints.
- [x] **S2-472** Bind the survey and authored review to the incremental world build.
- [x] **S2-473** Apply consistent masonry and roof materials to the geometry.
- [x] **S2-474** Move the street-facing trim to the new eave after inspecting the first render.
- [x] **S2-475** Keep the original-height finish available in the other comparison modes.
- [x] **S2-476** Teach the roof inspector to measure the new cap triangles.
- [x] **S2-477** Verify that a ray at the new ridge still hits the original collider.
- [x] **S2-478** Capture four matched views and record rendering counters.
- [x] **S2-479** Run school, roof, façade and world pipeline tests.
- [x] **S2-480** Repeat the fit and compare streamed mesh signatures with the prior package.
- [x] **S2-481** Run the extracted Windows gameplay suite and Night Shift.
- [x] **S2-482** Verify the archive, packaged roof provenance and protected inputs.
- [x] **S2-483** Deliver the render comparisons, build and rebuild commands.

## Result

Hybrid now has a perimeter roof at **58.88 m** in game coordinates and two interior slopes meeting at **61.46 m**. Both measured slopes are about 26.5°. The two retained entrance pockets total 63.78 m². The fitted sections cover 2,016.22 m². The classroom window layout and parapet detailing remain separate evidence work. The updated street-facing masonry and eave trim are approximations based on the photographed palette.

On 3,781 held-out cells from the same survey, the 90th-percentile absolute height error was 5.77 m for the original shell, 1.86 m for a flat raise and **0.65 m** for the fitted roof. Across all 7,644 eligible cells, it fell from 5.79 m to **0.68 m**, with 89.3% within 0.60 m. A ray from above the 61.46 m ridge hit the original **54.22 m** collision roof in Godot. [Fit and render measurements](../outputs/facades/church_hill/school-roof/review.json)

Matched render counters on the same adapter show 4–10 additional draws and 140–350 additional primitives per camera. Byte-level chunk fingerprints changed during the grouped bake. A separate comparison of Godot mesh buffers, instance transforms and material properties found four changed or new optional visual chunks. Two fit repeats produced identical plan hashes. [Mesh comparison](../outputs/facades/church_hill/school-roof/mesh-changes.json) · [Repeatability](../outputs/facades/church_hill/school-roof/repeatability.json)

## Rebuild and view

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/report_church_hill_school_roof.py --capture
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

In the extracted game, open **Inspect Church Hill Roofs.cmd**, select Bellevue School at stop 3, then use **F6** for the original/Hybrid comparison and **R** for height differences. The grouped Godot 4.7.2 build completed 43 steps, including the extracted roof and gameplay checks and the source Night Shift run.

[Windows ZIP](../outputs/development/20261128-192357-build-j6g9hzjh/RVA-Richmond-Free-Drive-Windows.zip) · [Build report](../outputs/development/20261128-192357-build-j6g9hzjh/summary.json) · [Matched Godot views](../outputs/facades/church_hill/school-roof/godot-comparison.jpg) · [Cached source views](../outputs/facades/church_hill/school-roof/source-and-godot.jpg) · [LiDAR roof profile](../outputs/facades/church_hill/school-roof/fitted-profile.png)

The [American Tobacco Center roof study](Church_Hill_Tobacco_Roof_Study.md) continues with S2-484–S2-523.
