# Church Hill roof and frontage continuation

S2-179–S2-213 continue the 35-card request from the [previous verified pass](Church_Hill_Followups.md). The pilot stays on the same ten IDs. Visual corrections are optional Hybrid art, with the established scene, terrain, roads and collision used as controls.

## Source locking and elevation evidence

- [x] **S2-179** Lock the starting package, scene, footprint and terrain hashes.
- [x] **S2-180** Confirm the official Richmond LiDAR source and vertical delivery.
- [x] **S2-181** Select only tiles intersecting the ten footprints and local ground-control halo.
- [x] **S2-182** Cache the selected tiles under a bounded budget and pin each local checksum.
- [x] **S2-183** Verify compound CRS, units and point counts in every LAS header.
- [x] **S2-184** Validate native-to-Godot XY and preserve the saved axis and origin contract.
- [x] **S2-185** Filter withheld samples and separate ground from building returns.
- [x] **S2-186** Sample nearby class-2 ground against the cooked terrain and report the local offset for each building.
- [x] **S2-187** Aggregate interior class-6 returns by physical cells to limit scan-density bias.
- [x] **S2-188** Measure roof coverage, spread and split repeatability for the ten IDs.
- [x] **S2-189** Compare measured bands with tags or district-default shells and rank important mismatches.

## Roof and frontage interpretation

- [x] **S2-190** Measure returns behind individual walls and separate setback roofs from the overall footprint statistic.
- [x] **S2-191** Profile both American Tobacco Center corner walls into the footprint.
- [x] **S2-192** Require independent, compatible front roof bands before fitting a shared roof level.
- [x] **S2-193** Map rooftop-height variation and delimit the connected high frontal block.
- [x] **S2-194** Check the selected footprint sector against occupied points and guard the low rear roof.
- [x] **S2-195** Review the lower North 21st storefront and office roofs as separate cases.
- [x] **S2-196** Record actionable roof candidates and explicit holds for ambiguous or downward replacements.
- [x] **S2-197** Test the already fitted blue house and 2101 E Broad roofs against the data without transferring unrelated roof levels.

## Hybrid model and evidence

- [x] **S2-198** Produce a versioned visual massing plan tied to source and footprint signatures.
- [x] **S2-199** Add a bounded visual wall volume and capped roof for the approved front block.
- [x] **S2-200** Refit the commercial piers and glazing across shell-scaled levels inside the measured front height.
- [x] **S2-201** Carry the same datum and material around both documented corner walls.
- [x] **S2-202** Keep the old direct-photo wall available in Photo mode and the revised geometry in Hybrid.
- [x] **S2-203** Keep new meshes on the existing footprint and outside the collision graph.
- [x] **S2-204** Capture matched baseline and final street views for both corners.
- [x] **S2-205** Inspect the height change and rear boundary from elevated views.
- [x] **S2-206** Compare the corrected shape with the two existing source crops and record remaining inferred details.

## Offline verification and delivery

- [x] **S2-207** Bind generated mesh inputs to cache and reject malformed or stale massing decisions.
- [x] **S2-208** Repeat the local point and plan pipeline and compare output hashes.
- [x] **S2-209** Time this prospective workflow at the roof preparation and bake stages and document the limits of the historical timing comparison.
- [x] **S2-210** Verify terrain, roads, shells and collision against the starting build.
- [x] **S2-211** Run the grouped extracted Windows and Night Shift checks.
- [x] **S2-212** Verify package file hashes and carry compact roof provenance with the built asset.
- [x] **S2-213** Deliver the package, matched comparisons, roof evidence and the current exceptions.

## What changed

The American Tobacco Center (`osm/way/207771778`) now has a higher street-corner block in Hybrid mode. Its top rises from approximately **30.90 m to 41.22 m in game coordinates**, a **10.31 m** increase. The four full window rows share the same elevation on both street walls. The street photographs establish the light piers, horizontal brick courses and base glazing. Exact window sizes, pier widths and trim are procedural estimates. The cap and plain brick return walls are likewise inferred. The rear retains the original massing.

The two wall bands returned median elevations of 41.169 m and 41.260 m after local terrain registration. In the 676.953 m² front sector, 179 of 180 occupied 2 m cells supported the new height within 0.75 m. The 179 supporting cells form one connected group. Another 612 lower cells lay outside the sector. Applying the front height to the entire footprint would cover those lower roof returns. [Roof survey](../outputs/facades/church_hill/roof-evidence/commercial-roof-survey.png) · [Ten-building point report](../outputs/facades/church_hill/roof-evidence/roof-report.json)

The local 3DEP terrain sat a median 1.385 m above nearby classified ground for this building, with a p10–p90 spread of 0.178 m across ground cells. That observed local offset registers the LiDAR to the game surface. The source CRS is NAD83(HARN) / UTM 18N with NAVD88 GEOID18 elevations in metres. The project uses EPSG:26918 and east/up/south game axes from its saved origin. The ten test coordinates round-tripped within 0.102 mm through PROJ. This checks the coordinate handling and gives no estimate of the survey's absolute accuracy. [NOAA collection and tiles](https://noaa-nos-coastal-lidar-pds.s3.amazonaws.com/laz/geoid18/14835/index.html) · [NOAA collection metadata](https://noaa-nos-coastal-lidar-pds.s3.amazonaws.com/laz/geoid18/14835/metadata_va2025_richmondforHumans.html)

| Holds | Finding |
| --- | --- |
| WRVA office `365615576` | Coherent roof about 9.73 m below its current shell. A correction needs a shell replacement. |
| Painted N 21st storefront `371544517` | Coherent roof about 2.87 m below its shell. A correction needs a shell replacement. |
| 2101 E Broad `252837453` | Mixed roof levels. The whole-footprint median cannot size the dark upper storey. |
| Blue house `746447658` | Mixed return heights with 0.44 m separation between the alternating cell samples. The prior stepped interpretation stays in use. |
| Remaining five | Mixed or sparse data prevented a single defensible correction in this pass. |

[Fixed-camera before/after sheet](../outputs/facades/church_hill/roof-evidence/matched-roof-comparison.jpg) includes two street and two elevated angles plus the blue-house control. [Source/Photo/Hybrid sheet](../outputs/facades/church_hill/roof-evidence/commercial-source-comparison.jpg) uses the two cached Mapillary images already linked to this corner. The fixed Godot cameras give comparable street angles. Perspective and lighting differ from the source crops.

## Rebuild locally

From the repository root, use the existing GIS and façade authoring caches. Install the pinned point-cloud readers into the pilot-only authoring folder. Use the index and tile URLs listed in the [source lock](../outputs/facades/church_hill/roof-evidence/source-lock.json) or in **Sources/Measured Roof Evidence.json** in the release. Save the index as `tile-extents.csv` and the three LAZ files by their recorded names under `outputs/facades/church_hill/roof-evidence/noaa`. Verify the saved files against the recorded SHA-256 values. The three tiles total 96,123,732 bytes. The authoring script rejects a tile set over 160 MiB and checks its locally pinned hashes on subsequent runs. The run reads from the cache after the one-time download.

```powershell
& outputs/facades/venv/Scripts/python.exe -m pip install --target outputs/facades/church_hill/roof-evidence/python-deps laspy==2.6.1 lazrs==0.7.0
& outputs/facades/venv/Scripts/python.exe tools/build_church_hill_roof_evidence.py
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/render_church_hill_roof_review.py --render
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

The roof stage writes a compact, versioned catalog tied to the selected scope, terrain manifest and footprint. The Godot bake limits raised panels to the two reviewed walls and closes the raised roof with two plain returns. The normal package works offline with the baked assets. Removing this building's review in `data/church_hill_roof_reviews.json` and rebuilding returns it to the underlying roof height. Fixed camera definitions are stored in `data/church_hill_roof_views.json`. Matched historical images use the captured baseline frames in the report folder.

## Measured cost

Two repeat runs produced identical roof evidence, source lock and plan decisions. Local point preparation took 5.54 and 5.67 seconds. The changed plan stage took 0.047 seconds and the Godot bake took 0.674 seconds in the normal world build. The prior hand-fit pass lacks matching task timings. [Repeatability and timing](../outputs/facades/church_hill/roof-evidence/repeatability.json)

On the Intel Arc 140V, fixed-camera counters increased by 6–9 draw calls and about 4,100–8,000 visible triangles where the new corner is in view. The blue-house control matched the prior draw and triangle counts. Reported graphics memory increased by about 125 KiB. These snapshots do not measure frame time. [Prior render counters](../outputs/facades/church_hill/roof-evidence/before/render-report.json) · [Updated render counters](../outputs/facades/church_hill/roof-evidence/after/render-report.json)

## Verified Windows release

[Portable Windows ZIP](../outputs/development/20261128-090033-build-rcr48_4a/RVA-Richmond-Free-Drive-Windows.zip) · [Build summary](../outputs/development/20261128-090033-build-rcr48_4a/summary.json) · [Release integrity report](../outputs/facades/church_hill/roof-evidence/release-verification.json)

Extract the ZIP and open **Compare Church Hill Facades.cmd**. It starts in Hybrid mode. Use **F6** to cycle the three modes.

Godot 4.7.2 completed 39 grouped stages, including the extracted Windows Free Drive lap, on-foot interaction, façade mode switching, route and save checks, and the source Night Shift drive. The 18 extracted payload files passed checksum verification. The road and building source files, cooked street graph, base scene and terrain hashes matched the locked baseline. The packed façade audit verified the roof mesh height and zero added collision objects. SHA-256 for the ZIP is `278c2dc44b58259d33d451a8f88a83f0e859b2d3138e91edb7bdf0f8d843754a`.

The ZIP is 18,317 bytes larger than the previous release. It carries the roof decision and NOAA source hashes in **Sources/Measured Roof Evidence.json**. All five roof tests and 23 existing façade/world pipeline tests passed.

**Status** — S2-179–S2-213 complete. A follow-up on the WRVA office and the painted storefront can test a reversible visual shell replacement against the existing collision bodies. The Broad Street upper storey and blue house need segmented roof evidence before further height edits.

The [lower roof replacement pass](Church_Hill_Short_Roofs.md) follows up on the WRVA and painted storefront measurements.
