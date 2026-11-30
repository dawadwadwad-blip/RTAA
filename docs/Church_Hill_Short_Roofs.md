# Church Hill lower roof replacements

This continuation covers S2-214–S2-233 from the [previous roof pass](Church_Hill_Roof_Continuation.md). It uses the same playable area and archived LiDAR.

- [x] **S2-214** Lock the prior playable release, cooked base scene and source hashes.
- [x] **S2-215** Audit the WRVA and painted storefront point coverage, spread and registered roof heights.
- [x] **S2-216** Capture matched prior street and elevated cameras for both buildings and a control.
- [x] **S2-217** Trace the original batched shell meshes and imported collision ownership.
- [x] **S2-218** Add explicit, evidence-gated downward decisions to the roof catalog.
- [x] **S2-219** Bind decisions to frozen footprint, terrain and registered roof heights.
- [x] **S2-220** Match roof triangles to both mapped footprints and the original elevation.
- [x] **S2-221** Match wall triangles, detect ambiguous ownership and validate coverage.
- [x] **S2-222** Bake shorter visual meshes while preserving foundations, materials and surrounding triangles.
- [x] **S2-223** Keep obsolete sign geometry from floating over either corrected roof.
- [x] **S2-224** Switch replacement meshes reversibly in Hybrid with streaming support.
- [x] **S2-225** Fit existing reviewed frontage finishes to the shorter walls and review the source limitations.
- [x] **S2-226** Keep the existing raised American Tobacco block active as a control.
- [x] **S2-227** Capture matched final Hybrid and procedural views and inspect the differences.
- [x] **S2-228** Check packaged mesh switching, original collision identity and reattachment.
- [x] **S2-229** Run targeted evidence-gate tests and pipeline regression tests.
- [x] **S2-230** Check the bake is reproducible and measure its incremental size and cost.
- [x] **S2-231** Run grouped gameplay and Night Shift checks in Godot 4.7.2.
- [x] **S2-232** Verify release checksums and provenance.
- [x] **S2-233** Deliver the portable build, comparisons and handoff.

## Visual result

Hybrid mode now uses shorter render meshes for two existing buildings. Both elevations are game-world Y coordinates derived from the archived NOAA class-6 returns and local ground registration.

| Building | Prior Y | Measured Y | Change | Occupied roof cells | p10–p90 spread |
| --- | ---: | ---: | ---: | ---: | ---: |
| WRVA Building, North 22nd Street (`365615576`) | 59.878 m | 50.152 m | −9.726 m | 233 | 0.07 m |
| Painted storefront, North 21st Street (`371544517`) | 33.074 m | 30.202 m | −2.872 m | 75 | 0.06 m |

The WRVA comparison corrects bulk and retains the reviewed brick finish. Its cached street crop is heavily tree-obscured, so façade openings remain unverified. The short storefront uses painted block and a roll-up shutter. The photo supports the opening type, while the size, position and slat count are inferred. The American Tobacco Center is the raised-roof control. [Matched street and elevated comparisons](../outputs/facades/church_hill/short-roofs/matched-comparison.jpg) · [Street references and mode comparison](../outputs/facades/church_hill/short-roofs/street-comparison.jpg) · [NOAA collection](https://noaa-nos-coastal-lidar-pds.s3.amazonaws.com/laz/geoid18/14835/index.html)

## Bake and runtime

The roof planner checks the original footprint and terrain signatures, the previous roof height, the ground registration, the point count, the coverage and both subsamples. The Godot bake resolves the combined shell by matching its roof triangles by plan area and every wall edge by projected span. It retains the source vertex and index layout, materials, LOD index tables and foundation elevations. Only the accepted wall-top and roof vertices move. The WRVA sign submesh would float above the new roof, so Hybrid hides that billboard.

The two visual meshes are compiled locally. Each uses the same node and placement as its original mesh and swaps in when the Hybrid mode is active. The original collision shape still reports the original rooftop elevation. The F6 cycle restores the original visual meshes and sign in the other modes. The runtime reapplies the correct mesh when a local building cell reloads. In the targeted Godot verification, 94 WRVA and 37 storefront vertices matched the intended old and new heights, and the collision probes hit their original elevations. [Targeted Godot report](../outputs/facades/church_hill/short-roofs/verified.json)

The bake consumed the saved Church Hill point report and existing mesh assets. Two fresh Godot bake invocations took 1.336 and 0.946 seconds. Both reproduced the roof plan, mesh index and the two replacement mesh hashes. The replacement meshes total 257,161 bytes on disk before packaging. [Repeatability and mesh hashes](../outputs/facades/church_hill/short-roofs/repeatability.json)

Fixed-camera snapshots on the Intel Arc 140V ranged from two fewer draw calls to nine more. Reported graphics memory was 4.8–15.5 MB higher across the views, with both original and swapped meshes available in Hybrid. These counters describe the captured frames. [Render counters](../outputs/facades/church_hill/short-roofs/render-delta.json)

## Reproduce

Retain the existing authoring caches and the data from the previous roof pass. From the repository root:

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/render_church_hill_roof_review.py --short-roofs --render
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

The screenshot command uses `data/church_hill_short_roof_views.json`. Its matched historical comparison uses the preserved baseline frames. To reverse one replacement at build time, remove its row from `lower_reviews` in `data/church_hill_roof_reviews.json` and rebuild.

## Verified Windows release

[Portable Windows ZIP](../outputs/development/20261128-093103-build-p1dmlrmz/RVA-Richmond-Free-Drive-Windows.zip) · [Build summary](../outputs/development/20261128-093103-build-p1dmlrmz/summary.json) · [Release integrity report](../outputs/facades/church_hill/short-roofs/release-verification.json)

Extract the ZIP and open **Compare Church Hill Facades.cmd**. It starts in Hybrid mode. Use **F6** to cycle modes.

Godot 4.7.2 passed all 39 grouped checks, including the extracted Free Drive lap, walking, F6, shell reattachment, save reloads and the source Night Shift drive. All 18 packaged payload files passed checksum verification. The original road and building data, terrain manifest, street graph and base scene match the protected baseline hashes. The ZIP grew by 260,813 bytes and includes both downward decisions and the raised-roof control in **Sources/Measured Roof Evidence.json**. Eight roof tests and 23 façade/world pipeline tests passed.

**Status** — S2-214–S2-233 complete.

The [roof segmentation and offline inspector](Church_Hill_Roof_Review.md) continues with evidence review for the remaining ten-building holds.
