# East Broad Street at North 26th

The playable Free Drive edge is 204588078/5. Princess Anne and Mosby intersect in the GIS source but neither street appears in the cooked network. The nearest East Marshall coverage had trees across several façades and an uncertain street-to-parcel match. The East Broad row gave four contiguous, identifiable fronts on one existing block.

## Reference log

The links open the source panoramas. The local Mapillary metadata snapshot supplied creator and UTC capture date. Only original kit geometry and materials appear in the game.

| Mapillary image | Contributor | Captured | Evidence used |
| --- | --- | --- | --- |
| [1276978690775218](https://www.mapillary.com/app/?pKey=1276978690775218) | mhpob | 2025-09-01 | North 26th corner, first tower and end return |
| [1303275384726395](https://www.mapillary.com/app/?pKey=1303275384726395) | mhpob | 2025-09-01 | Frontal register, bay order, both spires and paired upper lights |
| [787782113730265](https://www.mapillary.com/app/?pKey=787782113730265) | mhpob | 2025-09-01 | Reverse angle on porch posts, stoop rise and door spacing |
| [1898444697392538](https://www.mapillary.com/app/?pKey=1898444697392538) | mhpob | 2025-09-01 | Eastern check on the end bay and boundary with the next group |

The [Virginia DHR district inventory, section 7, continuation sheet 10](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0192_St._John%27s_Church_HD_1991_Final_Nomination_Amendment.pdf#page=14) identifies all four as 1895 Queen Anne brick rowhouses with false mansards. Current panoramas supplied the projected bays, entry sequence, upper windows and roof profiles.

## Building matches

Facing southwest, North 26th is at image right. I projected the geolocated panorama toward the front walls and checked both ends against the 26th Street corner, the four consecutive footprints, the sequence of doors and the two terminal spires. Camera positions are approximate. The building order and continuous frontage were more reliable than individual projected pixel boundaries. All four targets use ring 0, edge 0.

| Address | OSM way | Width / main roof above grade | Render review |
| --- | --- | --- | --- |
| 2601 | 751156502 | 5.83 / 9.42 m | Corner view shows the exposed return, projecting three-face bay, green skirt, spire and raised entry. The tree conceals the side openings, so the return stays plain. |
| 2603 | 751156426 | 7.11 / 9.49 m | Row view shows the first low cap beside the corner spire, angled sash faces, paired lights above the door and a separate portico. |
| 2605 | 751156359 | 6.43 / 9.49 m | The next low cap, stacked bay windows and left-hand entry continue the row across the former blank shell. The oblique image resolves the porch behind the parked pickup. |
| 2607 | 751156407 | 5.69 / 9.60 m | Transfer view shows the second spire and narrower bay. Added after the three-house render using only the endpoint, grade, roof and spire parameters. The adjacent tree-obscured frontage stays unchanged. |

The model uses the existing Richmond street-detail kit, its brick, painted trim, slate, copper and glass. The two prior partial overlays at 2601 and 2603 are hidden only on the resident cell. The pre-existing GIS shells remain. No new source imagery, photos on materials or city rebake.

Dimensions are modeling estimates. The local profile generator uses a 9.3 m district default above footprint grade for these untagged house heights. The main roof figures use that shell relative to each frontage midpoint. The modeled eave is about 8.0 m, with the two finials about 2.3 m above the main roof. The upper sash sill is at 5.33 m. Bays project 0.86 m and span about 2.93–4.35 m. Porticos are about 2.2 m wide and 1.8 m deep above stoops roughly 1 m high. Parked vehicles conceal some lowest risers. Exact step counts, hidden masonry, rear elevations and measured roof heights remain unverified.

## Frame times

Windows, Intel Arc 140V, Godot 4.7.2 OpenGL Compatibility, 1280 × 720. Each view used the same camera, light, 24 warm-up frames and 60 measured frames per pass. Results are milliseconds per frame.

| View | Median before | Median after | Change | p95 before | p95 after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Corner | 32.88 | 32.67 | −0.21 | 34.34 | 33.59 |
| Full row | 32.61 | 32.78 | +0.17 | 34.44 | 34.98 |
| 2607 | 33.11 | 32.76 | −0.35 | 34.37 | 34.26 |

The short samples show no consistent direction. The renderer could not write its shader cache in either pass. Measurements cover fixed views only. The 30 fps clip is a scripted moving camera sampled over the actual road surface. The walk controller covered the sidewalk in both directions without stalls or lost ground contact. The row unloaded and returned once on a cell round trip. Vehicle handling, entry into the houses and a packaged build were not tested.
