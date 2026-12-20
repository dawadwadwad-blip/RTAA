# Libby Hill   /   East Franklin at 29th

## In the cooked map

Three adjacent missing houses on terrain already in the playable map. The [Virginia inventory, section 7, sheet 21](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0192_St._John%27s_Church_HD_1991_Final_Nomination_Amendment.pdf#page=25) identifies the pair and separate corner address. Projected [OpenStreetMap](https://www.openstreetmap.org/copyright) ways 751156491–493 register the footprints. The current cook had neither visible shells nor building hits here. The full porch projection sits inside each front boundary. Rear massing follows the wing step without guesses about hidden windows.

| Mapillary | Render | Detail review |
|---|---|---|
| 1343528470821931 and 1668726237129156 | Porches | The taller red pair shares a bracketed cornice and a shallow continuous roof above two adjoining stair runs. Branches hide part of 2818, so the paired rhythm is estimated. |
| 1668726237129156 and 1740559163273203 | Corner | Lower roof, left gable with round vent above paired sash, single right window, pediment, brick-based posts and a right stair. Fine trim and hardware simplified. |
| 1092646152848528 and 1362255625471898 | Return | Broad blank brick return with a low door and the three visible upper openings. Rear faces and small obscured lights omitted. |

Widths about 6.76, 5.24 and 6.63 m in street order. The local GIS profiles give grade around 48.3 m, with generated roof values near 57.96, 57.80 and 55.21 m. No independent roof survey. The photo pair reads as one parapet, modeled 9.56 m above grade with upper sills at 5.23 m. At 2822 the low profile value better approximates the eave. The modeled eave is at 7.24 m and ridge at 8.89 m with upper sills at 4.95 m. The pair and corner porches span approximately 11.9 and 6.4 m, projecting 2.14 m with decks at 1.28 and 1.41 m and eaves at 4.51 and 4.18 m. These are model estimates. No clear matching Zillow imagery was found.

## Walk and camera

Three lines at 3.5 m/s each covered 26.28 m eastward and about 24.79 m returning with zero airborne ticks. The drive-by follows an eye-height camera along 39 m of road with a road hit at each of 324 frames. This checks the sidewalk and views, excluding individual stair access and vehicle handling. The bright ground and unfinished neighbors remain from the surrounding map. Paired captures use data/route_compare_libby_corner.json with only these houses disabled for the control. Both logged 1,777 road ways and 16,190 segments.

## Separate traffic circle asset

[OSM way 266890330](https://www.openstreetmap.org/way/266890330) near 29th and Libby Terrace is centered around local XZ (322.67, 527.35). The cooked terrain ends at Z 503.39. The nearest loop centerline is Z 516.80 and the approach and circle lack road collision there. There is no live placement or route expansion. Island.png shows godot/station_trial/libby_circle.tscn alone. No substitute map was used.

1237672227322642 and 1286723426585305 show the directional arrow, planting bed, clipped corners and light curb. 717605977978603 shows the pavers and 545983791127340 the lamp and flowers. Planting density varies by date. Road width, planting and curb radii are visual estimates. The standalone asset has local +Z down 29th. All 144 evenly spaced downward probes at radius 10.56 m hit its road surface. Probes confirmed three curb openings and the closed park side. Grade, joining pavement, vehicle circulation and navigation are unverified and require terrain and road coverage.

## Frame times

Same Windows PC and Intel Arc 140V, Godot 4.7.2 OpenGL Compatibility, 1280 × 720. Each camera warmed up for 24 frames before 60 timed samples. Compare within each pair only. Video uses fixed time steps.

| Camera | Median ms | p95 ms | Draw calls |
|---|---|---|---|
| 2818 and 2820   ·   Shared porch | 32.42 → 32.20 | 33.64 → 33.94 | 145.00 → 269.00 |
| 2822   ·   Gable and stair | 32.49 → 32.58 | 34.93 → 34.26 | 157.00 → 281.00 |
| 29th Street   ·   Side elevation | 34.59 → 34.57 | 36.40 → 36.05 | 385.00 → 510.00 |

## Mapillary references

Includes screening and rejected views. No photographic textures or source files in the commit. Stations are approximate local metres south along 27th and east along Broad from Riverbend, computed in EPSG 26918.

| Image | Contributor | UTC date | Station |
|---|---|---|---|
| [1092584089197189](https://www.mapillary.com/app/?pKey=1092584089197189) | RichmondVA | 2024-09-10 | (367.3, 212.3) |
| [1092646152848528](https://www.mapillary.com/app/?pKey=1092646152848528) | mhpob | 2025-09-16 | (216.2, 206.0) |
| [1103894704681942](https://www.mapillary.com/app/?pKey=1103894704681942) | HKocen | 2024-09-10 | (248.0, 210.2) |
| [1157893756393539](https://www.mapillary.com/app/?pKey=1157893756393539) | mhpob | 2025-09-16 | (350.1, 189.9) |
| [1224438392036442](https://www.mapillary.com/app/?pKey=1224438392036442) | HKocen | 2024-09-10 | (264.6, 209.8) |
| [1226396935957088](https://www.mapillary.com/app/?pKey=1226396935957088) | mhpob | 2025-09-16 | (237.1, 185.1) |
| [1237672227322642](https://www.mapillary.com/app/?pKey=1237672227322642) | RichmondVA | 2024-09-10 | (344.1, 209.1) |
| [1250259426307975](https://www.mapillary.com/app/?pKey=1250259426307975) | RichmondVA | 2024-09-10 | (236.8, 259.0) |
| [1256696276257016](https://www.mapillary.com/app/?pKey=1256696276257016) | mhpob | 2025-09-16 | (363.8, 211.8) |
| [1286723426585305](https://www.mapillary.com/app/?pKey=1286723426585305) | mhpob | 2025-09-16 | (352.9, 196.1) |
| [1292954245041277](https://www.mapillary.com/app/?pKey=1292954245041277) | RichmondVA | 2024-09-10 | (361.9, 214.3) |
| [1303210841591544](https://www.mapillary.com/app/?pKey=1303210841591544) | mhpob | 2025-09-16 | (237.1, 206.2) |
| [1329084462225472](https://www.mapillary.com/app/?pKey=1329084462225472) | mhpob | 2025-09-16 | (237.0, 180.9) |
| [1343528470821931](https://www.mapillary.com/app/?pKey=1343528470821931) | mhpob | 2025-09-16 | (237.0, 189.2) |
| [1362255625471898](https://www.mapillary.com/app/?pKey=1362255625471898) | mhpob | 2025-09-16 | (211.6, 206.1) |
| [1457710892134332](https://www.mapillary.com/app/?pKey=1457710892134332) | mhpob | 2025-09-16 | (220.4, 205.7) |
| [1512692809900677](https://www.mapillary.com/app/?pKey=1512692809900677) | mhpob | 2025-09-01 | (226.7, 204.9) |
| [1658368935031294](https://www.mapillary.com/app/?pKey=1658368935031294) | RichmondVA | 2024-09-10 | (237.3, 275.2) |
| [1668726237129156](https://www.mapillary.com/app/?pKey=1668726237129156) | mhpob | 2025-09-01 | (235.7, 190.9) |
| [1740559163273203](https://www.mapillary.com/app/?pKey=1740559163273203) | mhpob | 2025-09-01 | (234.9, 196.5) |
| [1801896510433724](https://www.mapillary.com/app/?pKey=1801896510433724) | mhpob | 2025-09-16 | (237.3, 196.6) |
| [31558743500408313](https://www.mapillary.com/app/?pKey=31558743500408313) | mhpob | 2025-09-16 | (347.6, 210.2) |
| [545983791127340](https://www.mapillary.com/app/?pKey=545983791127340) | HKocen | 2024-09-10 | (359.0, 214.3) |
| [717605977978603](https://www.mapillary.com/app/?pKey=717605977978603) | mhpob | 2025-09-16 | (348.4, 202.7) |
| [881956353894543](https://www.mapillary.com/app/?pKey=881956353894543) | HKocen | 2024-09-10 | (237.0, 222.0) |
