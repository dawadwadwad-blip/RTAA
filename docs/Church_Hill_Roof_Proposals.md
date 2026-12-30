# Church Hill roof-plane preview pass

S2-254–S2-283 extend the inspector with automatic measured-plane proposals.

- [x] **S2-254** Lock the previous Windows ZIP.
- [x] **S2-255** Check the protected terrain and scene inputs.
- [x] **S2-256** Reuse the ten-building roof samples.
- [x] **S2-257** Retain stable group identifiers.
- [x] **S2-258** Define a twelve-cell proposal threshold.
- [x] **S2-259** Reject high plane residuals.
- [x] **S2-260** Bound accepted proposal slope.
- [x] **S2-261** Fit independent alternating-cell planes.
- [x] **S2-262** Detect missing split support.
- [x] **S2-263** Report disagreement between split planes.
- [x] **S2-264** Construct sampled-cell masks.
- [x] **S2-265** Clip masks to mapped footprints.
- [x] **S2-266** Preserve gaps in sampled coverage.
- [x] **S2-267** Triangulate polygons with holes.
- [x] **S2-268** Check generated triangle area.
- [x] **S2-269** Evaluate plane heights at triangle vertices.
- [x] **S2-270** Record rejection reasons per group.
- [x] **S2-271** Identify proposal boundaries as sample estimates.
- [x] **S2-272** Bind proposal code to build dependencies.
- [x] **S2-273** Bake proposals into the offline catalog.
- [x] **S2-274** Render proposal geometry in Godot.
- [x] **S2-275** Add a proposal visibility control.
- [x] **S2-276** Show proposal counts and status.
- [x] **S2-277** Inspect apartment and blue-house previews.
- [x] **S2-278** Check all ten inspector stops.
- [x] **S2-279** Test plateau, slope and sparse evidence gates.
- [x] **S2-280** Verify deterministic proposal output.
- [x] **S2-281** Run the extracted Windows inspector.
- [x] **S2-282** Complete grouped gameplay checks.
- [x] **S2-283** Deliver the review build and findings.

These are roof-surface proposals for inspection. The sampled grid defines their edges. They need boundary fitting and wall closure before adoption as buildings. Each candidate records that gameplay approval is pending.

Use **Inspect Church Hill Roofs.cmd**, select a building with Left/Right and press **P** or **Proposals** to show fitted planes. They use transparent x-ray rendering so measured roofs below the original shell can be compared. **O** toggles samples, **V** changes camera and **F6** compares modes.

Rebuild through the existing master command.

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

## Results and limits

The gates produced fourteen roof-plane previews across seven of the ten buildings. The other three buildings have no candidate that meets the support and fit thresholds. Many small disconnected sample groups stay held. These are groups of returns, and their count does not represent a count of real roofs.

The apartment block has two previews. The blue house has one small sloping preview. The previously corrected WRVA and painted storefront each have one nearly level proposal. They serve as controls. The preview masks retain holes and gaps in the measured cells and clip to the mapped footprints. The x-ray surfaces use group colors and transparency, which permits comparison with roof levels beneath the current shell.

Seven regression tests cover segmentation and proposals, including hole preservation, slope, noisy evidence and repeatability. Twenty-three existing façade/world pipeline tests passed. Two proposal runs over the saved ten-building groups reproduced the catalog exactly in about 0.18 seconds each. [Repeatability and building counts](../outputs/facades/church_hill/roof-proposals/repeatability.json)

[Apartment preview](../outputs/facades/church_hill/roof-proposals/screenshots/building-1.png) · [Blue-house preview](../outputs/facades/church_hill/roof-proposals/screenshots/building-9.png)

The next geometry step is to estimate bounded roof-region edges from these groups, then close the wall tops and compare silhouette against the street photographs. Sample-cell edges remain visibly stepped in this delivery.

## Verified delivery

[Windows ZIP](../outputs/development/20261128-095959-build-ultuoj0i/RVA-Richmond-Free-Drive-Windows.zip) · [Build summary](../outputs/development/20261128-095959-build-ultuoj0i/summary.json) · [Release verification](../outputs/facades/church_hill/roof-proposals/release-verification.json)

All 40 grouped stages passed on Godot 4.7.2.stable.official.ed1daf0bf. The extracted inspector verified twenty camera positions, sources, proposal counts and mode switches. Free Drive, walking, saves, routes and Night Shift passed. All 21 payload file checksums matched the manifest. The roof-preview catalog travels in **Sources/Roof Inspection.json**.

**Status** — S2-254–S2-283 complete. The proposals are inspector surfaces awaiting review of the boundaries and wall closures.

The [fitted roof review pass](Church_Hill_Fitted_Roofs.md) adds closed volumes and GLB exports.
