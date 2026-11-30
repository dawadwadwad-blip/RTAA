# Church Hill apartment roof integration

S2-334–S2-373 follow the fitted roof review for the existing pilot.

- [x] **S2-334** Verify the previous Windows archive hash.
- [x] **S2-335** Lock the protected world, terrain and road inputs.
- [x] **S2-336** Confirm the frozen ten-building scope.
- [x] **S2-337** Compare aperture and roof evidence for the apartment and blue house.
- [x] **S2-338** Plot measured cells in footprint coordinates.
- [x] **S2-339** Identify the apartment's two dominant height groups.
- [x] **S2-340** Check the near-level plane residuals.
- [x] **S2-341** Check the apartment's local ground registration.
- [x] **S2-342** Fit a footprint-aligned L-shaped seam.
- [x] **S2-343** Measure recall for each roof level.
- [x] **S2-344** Fit independently on alternating cells.
- [x] **S2-345** Measure held-out recall.
- [x] **S2-346** Measure seam repeatability.
- [x] **S2-347** Clip both roof regions to the mapped footprint.
- [x] **S2-348** Check coverage and partition area.
- [x] **S2-349** Check the boundary for invalid rings.
- [x] **S2-350** Check both reviewed street walls stay on the high region.
- [x] **S2-351** Check roof clearance above the mapped wall bases.
- [x] **S2-352** Triangulate the high cap offline.
- [x] **S2-353** Bind the reviewed decision to source imagery and the footprint signature.
- [x] **S2-354** Wire the split into the cached visual-roof plan.
- [x] **S2-355** Refit the lower shell to the rear height.
- [x] **S2-356** Close the upper step walls and cap.
- [x] **S2-357** Refit metal cladding and opening treatment to the high street roof.
- [x] **S2-358** Preserve reversible shell and original collision behavior.
- [x] **S2-359** Capture the original street and elevated views.
- [x] **S2-360** Capture matched updated street and elevated views.
- [x] **S2-361** Inspect the rear roof seam and street façade.
- [x] **S2-362** Compare the corrected silhouette with the cached street crop.
- [x] **S2-363** Verify generated high cap area in Godot.
- [x] **S2-364** Verify mode restoration and shell reattachment.
- [x] **S2-365** Check the other measured roofs as regression controls.
- [x] **S2-366** Add a playable North 21st Street comparison entry.
- [x] **S2-367** Verify the street entry is supported in Godot.
- [x] **S2-368** Run a targeted partition and stability regression.
- [x] **S2-369** Check repeat build hashes.
- [x] **S2-370** Verify the extracted Windows apartment entry.
- [x] **S2-371** Run grouped Free Drive and Night Shift checks.
- [x] **S2-372** Verify package checksums and provenance.
- [x] **S2-373** Deliver the package, measurements and comparisons.

## Playable result

The 2001 East Apartments building now uses a two-level Hybrid roof. The original shell was 44.511 m high in game coordinates. The updated street and main roof is 42.423 m, with a lower rear roof at 39.223 m. The 3.20 m step encloses an L-shaped lower portion of about 432 m².

The two measured groups contain 279 and 85 cells. Their near-level fits had p90 residuals of 0.069 m and 0.061 m. The matching search classified 278 of 279 high cells and all 85 low cells. The weakest held-out class recall was 95.8%. The three seam stations from the two alternating fits varied by at most 1 m.

The workflow used the mapped footprint and a rectilinear seam inferred from the isolated samples. The cached street crops establish the dark upper storey on the high street corner. Window proportions, brick spacing and roof materials are procedural approximations. The blue house still has a partial rising group with uncertain ends and retains its prior visual treatment. [Roof sample profiles](../outputs/facades/church_hill/roof-integration/profiles.png)

## View the comparison

Extract the archive and open **Compare Apartment Roof.cmd**. It starts on North 21st Street in Hybrid mode. Use **F6** to cycle the existing comparison modes. Press **E** to get out when stopped and right-drag to look. The revised volumes are visual and the underlying collision remains at the original shell.

Rebuild using the existing local evidence and the normal authoring command.

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

## Verified delivery

[Windows ZIP](../outputs/development/20261128-103741-build-m4p1fwv3/RVA-Richmond-Free-Drive-Windows.zip) · [Build summary](../outputs/development/20261128-103741-build-m4p1fwv3/summary.json) · [Package verification](../outputs/facades/church_hill/roof-integration/release-verification.json)

[Matched street and elevated views](../outputs/facades/church_hill/roof-integration/comparison.jpg) · [Street reference comparison](../outputs/facades/church_hill/roof-integration/street-reference.jpg) · [Measured seam](../outputs/facades/church_hill/roof-integration/apartment-seam.png) · [Repeatability report](../outputs/facades/church_hill/roof-integration/repeatability.json)

Godot 4.7.2 passed 41 grouped checks, including the extracted apartment launch, comparison switching, Free Drive and Night Shift. All 23 payload hashes matched. The upper area verified in Godot was 1,350.75 m². The extracted package verified collision behavior and streamed visual mesh restoration. Twenty-one roof tests and 23 existing pipeline tests passed. Two local fits took about 0.51 seconds each and produced identical decision hashes.

**Status** — S2-334–S2-373 complete.

The [2102 East Broad Street roof pass](Church_Hill_Blue_Roof.md) revisits the blue house with half-metre LiDAR samples.
