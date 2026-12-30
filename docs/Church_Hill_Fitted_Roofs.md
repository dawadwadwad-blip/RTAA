# Church Hill fitted roof review

S2-284–S2-333 continue the fixed ten-building pilot.

- [x] **S2-284** Freeze the preceding release checksum.
- [x] **S2-285** Lock protected scene and GIS inputs.
- [x] **S2-286** Recheck the fixed ten-building scope.
- [x] **S2-287** Compare straight apartment split against measured labels.
- [x] **S2-288** Retain the split rejection evidence.
- [x] **S2-289** Reuse plane proposal support gates.
- [x] **S2-290** Define bounded region simplification.
- [x] **S2-291** Measure symmetric boundary-area error.
- [x] **S2-292** Measure maximum boundary displacement.
- [x] **S2-293** Clip fitted regions to building footprints.
- [x] **S2-294** Test a bounded convex envelope.
- [x] **S2-295** Retain observed interior holes.
- [x] **S2-296** Fall back when envelope topology fails.
- [x] **S2-297** Flag degenerate boundaries.
- [x] **S2-298** Triangulate fitted roof regions.
- [x] **S2-299** Evaluate plane heights at boundary vertices.
- [x] **S2-300** Reject insufficient wall headroom.
- [x] **S2-301** Derive a documented review foundation datum.
- [x] **S2-302** Generate outer wall closure.
- [x] **S2-303** Close interior hole walls.
- [x] **S2-304** Generate bottom caps.
- [x] **S2-305** Normalize triangle winding.
- [x] **S2-306** Check manifold edge counts.
- [x] **S2-307** Check opposite directed-edge pairing.
- [x] **S2-308** Calculate enclosed volume.
- [x] **S2-309** Record per-shell quality and hold reasons.
- [x] **S2-310** Export metric GLB review meshes.
- [x] **S2-311** Keep export coordinates tied to world origin.
- [x] **S2-312** Generate surface normals.
- [x] **S2-313** Assign separate roof and wall materials.
- [x] **S2-314** Record review-only export provenance.
- [x] **S2-315** Remove stale generated exports for held buildings.
- [x] **S2-316** Bind fitting code to incremental build inputs.
- [x] **S2-317** Add fitted shells to offline catalog.
- [x] **S2-318** Render solid shells in Godot.
- [x] **S2-319** Add isolated-model control.
- [x] **S2-320** Restore context rendering on toggle.
- [x] **S2-321** Reapply review visibility after streaming.
- [x] **S2-322** Show fitted model counts.
- [x] **S2-323** Exercise models at all ten inspector stops.
- [x] **S2-324** Capture apartment shell comparisons.
- [x] **S2-325** Capture WRVA control comparisons.
- [x] **S2-326** Inspect blue-house model hold.
- [x] **S2-327** Validate closed-shell geometry regressions.
- [x] **S2-328** Validate holes and invalid evidence.
- [x] **S2-329** Round-trip exported models through Godot.
- [x] **S2-330** Check deterministic catalog and model bytes.
- [x] **S2-331** Run extracted Windows inspector.
- [x] **S2-332** Run grouped gameplay and Night Shift checks.
- [x] **S2-333** Deliver build, models, report and remaining limitations.

These are closed review volumes with inferred vertical walls and foundation planes. Their boundaries still require architectural review before use as gameplay buildings.

## What this pass produces

The offline pipeline now closes fitted roof regions into review volumes. It generated thirteen watertight shells across seven buildings and exported seven GLBs, with each building's supported regions grouped in one file. Godot successfully imported all seven GLBs. The ten-stop inspector can isolate the solid models with **M**, restore their surrounding context with **M** again, and compare the measurements with **O** and **P**.

The apartment block's straight two-region classifier reached about 94% overall accuracy and 87% on its smaller roof class. That cut remains rejected. Its two closed regions use bounded sample masks. Their stepped boundaries remain visible. The WRVA and painted storefront controls accept simpler convex envelopes with small measured area changes. A convex envelope can move an edge by up to 2.5 m and add up to 30% relative mask area, so it remains an inferred review boundary.

Every retained shell passes edge pairing, consistent winding and nondegenerate triangle checks. It has separate roof, wall and underside surfaces. Its foundation is an inferred level plane 0.10 m below the lowest existing wall base. Its walls have no reconstructed windows or doors. The volumes can support future roof and wall fitting after review of their boundaries.

[Apartment model](../outputs/facades/church_hill/fitted-roofs/screenshots/fitted-1.png) · [WRVA control](../outputs/facades/church_hill/fitted-roofs/screenshots/fitted-4.png) · [Blue-house model](../outputs/facades/church_hill/fitted-roofs/screenshots/fitted-9.png) · [Quality, holds and repeatability](../outputs/facades/church_hill/fitted-roofs/quality.json) · [Godot GLB import check](../outputs/facades/church_hill/fitted-roofs/glb-roundtrip.json)

## Rebuild and inspect

Use the existing authoring environment and caches.

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage world-build
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

Extract the Windows ZIP and open **Inspect Church Hill Roofs.cmd**. Press **M** for isolated solid models, Left/Right to select a building, **V** to switch cameras, **P** for plane proposals, **O** for samples and **F6** for procedural/Hybrid context. Model isolation hides the surrounding building art in this inspector view. The ordinary driving comparison remains available through **Compare Church Hill Facades.cmd**.

Four new closed-model tests verify volume, hole preservation, missing-face rejection and byte-identical GLB export. Seven segmentation/proposal tests and 23 façade/world pipeline tests passed.

## Cost and visual review

Two full catalog/model rebuilds took 0.761 and 0.769 seconds and reproduced identical hashes. The seven GLBs total 172,712 bytes. The roof inspector uses the catalog's triangle data and builds the review meshes locally. The independent GLBs are supplied for subsequent Blender or Godot authoring.

[Source, context and fitted-model comparison](../outputs/facades/church_hill/fitted-roofs/model-comparison.jpg) · [GLB review bundle](../outputs/facades/church_hill/fitted-roofs/Fitted-Roof-Review-Models.zip)

The apartment block and blue house still show grid-derived edges. The models establish closed geometry and evidence limits, while architectural boundary fitting remains open. The WRVA control demonstrates the simpler bounded envelope. Its roof cap is visible after correcting the difference between glTF's and Godot's front-face conventions.

## Verified delivery

[Windows ZIP](../outputs/development/20261128-101523-build-lx0vou3z/RVA-Richmond-Free-Drive-Windows.zip) · [Build summary](../outputs/development/20261128-101523-build-lx0vou3z/summary.json) · [Release verification](../outputs/facades/church_hill/fitted-roofs/release-verification.json)

Godot 4.7.2.stable.official.ed1daf0bf passed 40 grouped stages. The extracted inspector verified all ten model stops, twenty camera configurations, source images, model visibility and comparison modes. Free Drive, walking, route checks, save reloads and the source Night Shift drive passed. All 21 payload hashes matched. Protected scene and GIS inputs matched the starting release.

**Status** — S2-284–S2-333 complete. The geometry is closed and exportable for review. Boundary fitting and architectural openings remain necessary before adopting these volumes as final buildings.

The [apartment roof integration](Church_Hill_Apartment_Roof.md) adds a playable comparison of the fitted two-level roof.
