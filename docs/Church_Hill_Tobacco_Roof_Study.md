# American Tobacco Center roof study

S2-484–S2-523 continue the ten-building Church Hill pilot. This study fits candidate roof patches outside the previously improved American Tobacco Center street corner and shows them in Godot's offline roof inspector.

## Source controls

- [x] **S2-484** Verify the Bellevue School archive used as the starting release.
- [x] **S2-485** Identify the American Tobacco Center's existing mapped footprint.
- [x] **S2-486** Review both cached street photographs for the existing corner and farther return.
- [x] **S2-487** Plot measured heights against the original massing and corner boundary.
- [x] **S2-488** Protect the approved corner with an explicit footprint buffer and plan signature.
- [x] **S2-489** Require the ten-building audit hash to match the active visual roof plan.
- [x] **S2-490** Carry the registered ground controls into the patch analysis.
- [x] **S2-491** Align the sampling grid to the existing long wall.
- [x] **S2-492** Exclude roof edge and neighbor samples and count protected corner cells.
- [x] **S2-493** Constrain the study to the known building and current footprint signature.

## Fit and score patches

- [x] **S2-494** Separate alternating training and evaluation cells.
- [x] **S2-495** Identify modes from the training elevation histogram.
- [x] **S2-496** Exclude plausible open areas and extreme high returns from the training height bands.
- [x] **S2-497** Vote for a supported height band in each one-metre grid cell.
- [x] **S2-498** Remove grid cells that touch the protected corner or cross the footprint.
- [x] **S2-499** Find the largest connected solid rectangle for each band.
- [x] **S2-500** Reject thin or small rectangles.
- [x] **S2-501** Rank candidate patches deterministically and cap the preview size.
- [x] **S2-502** Require enough training and held-out samples inside each candidate.
- [x] **S2-503** Apply the held-out error and agreement limits.
- [x] **S2-504** Check footprint containment, pairwise overlap and corner clearance.
- [x] **S2-505** Score the fitted and current heights on the same held-out samples.
- [x] **S2-506** Locate the connected low group for courtyard review.
- [x] **S2-507** Locate the connected high group for ownership and rooftop-equipment review.
- [x] **S2-508** Report measured candidate area against the remaining mapped footprint.

## Rebuild and inspect

- [x] **S2-509** Write compact proposal data with source and geometry signatures.
- [x] **S2-510** Add a cached study stage and attach current candidate data to the inspection catalog.
- [x] **S2-511** Add the **T** control to the existing inspector.
- [x] **S2-512** Make the control contextual and frame the whole building at the elevated camera.
- [x] **S2-513** Render height-band patches and mark held groups with crosses.
- [x] **S2-514** Verify switching between overlays and model isolation.
- [x] **S2-515** Verify the new inspector using the prior catalog.
- [x] **S2-516** Capture the same Godot camera with and without the overlay.
- [x] **S2-517** Generate a plan sheet linking the survey, original corner and numbered patches.
- [x] **S2-518** Run patch, roof, world and automation regressions.
- [x] **S2-519** Verify identical study bytes and measure warm cache reuse.
- [x] **S2-520** Check protected GIS inputs and original cooked visual assets.
- [x] **S2-521** Run the full extracted Windows verification and Night Shift.
- [x] **S2-522** Check the ZIP, payload hashes and packaged preview provenance.
- [x] **S2-523** Deliver the verified build, evidence and reproduction commands.

## Findings

The accepted study has **12 patches covering 915 m²**, about 30% of the 3,053 m² outside the protected corner. On the 1,836 held-out cells inside those patches, the 90th-percentile height error falls from **9.87 m to 0.35 m**, with 96.8% within 0.60 m. The alternate cells are from the same survey. The study measures heights within the proposed rectangles and leaves their masonry edges, trim and wall joins open.

The review flags two main groups. The low group sits around 26 m in one connected hollow and could indicate a courtyard or another open area. The high group sits around 55 m and needs an ownership or rooftop-equipment check. Both are marked with crosses. The cached corner photographs show the window bays and the lower return farther along the street. They do not establish the interior boundaries. The inspector previews the proposed caps while the game uses the previous roof geometry, including the approved corner.

The study reran in 0.46 seconds and produced the same 11,414 bytes. The warm offline world run reused all 18 stages in about 4.8 seconds. The 163 indexed assets retained their hashes from the school build. [Study data](../outputs/facades/church_hill/tobacco-roof/study.json) · [Repeatability](../outputs/facades/church_hill/tobacco-roof/repeatability.json)

## Rebuild and review

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/report_church_hill_tobacco_roof.py --capture
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

Extract the Windows archive and open **Inspect Church Hill Roofs.cmd**. American Tobacco Center is the first stop. Press **T** to toggle the proposed roof patches. Press **V** for street/elevated cameras, **R** for height differences or **M** to isolate the existing fitted review models.

[Survey and patch map](../outputs/facades/church_hill/tobacco-roof/patch-map.png) · [Matched Godot views](../outputs/facades/church_hill/tobacco-roof/godot-comparison.jpg) · [Full inspector capture](../outputs/facades/church_hill/tobacco-roof/screenshots/proposed.png)

## Verified Windows build

Godot 4.7.2 completed all 43 build and verification steps. The extracted inspector checked 20 views and all 12 patches. The source Night Shift drive passed. The new inspector also passed all 20 views with the prior catalog. Sixty checks passed in the grouped Python roof, world and automation suites. [Build report](../outputs/development/20261128-230742-build-olwukhll/summary.json) · [Prior catalog test](../outputs/facades/church_hill/tobacco-roof/legacy-check/inspection.json)

All 23 payload hashes matched. The ZIP is 8,815 bytes larger than the school release. The baked roof plan matches that release byte for byte. The 12 candidates and their study checksum ship in `Sources/Roof Inspection.json` for offline review. [Windows ZIP](../outputs/development/20261128-230742-build-olwukhll/RVA-Richmond-Free-Drive-Windows.zip) · [Release verification](../outputs/facades/church_hill/tobacco-roof/release-verification.json)

**Status** — S2-484–S2-523 complete.

The [2209 East Grace Street roof fit](Church_Hill_Grace_Roof.md) continues with S2-524–S2-563.
