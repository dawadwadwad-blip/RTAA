# East Broad Street toward North 27th

Free Drive edge 204588078/5, continuing east from 2607. The [Virginia district inventory, section 7, sheet 10](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0192_St._John%27s_Church_HD_1991_Final_Nomination_Amendment.pdf#page=14) places the 1899 row at 2609–11, the 1901 row at 2617–21 and the 1908 shop and residence at 2623–25. I matched the intersection, house order, roof forms and porch positions against the GIS edges and panoramas.

## Riverbend Roastery

The cooked building already occupies the corner. The previous visual overlay covered only the western 5.91 m of the Broad face. On OSM way 751156431 the new shop spans edges 6 and 7 together (4.77 + 5.91 m), with continuous glazing around a central door, four upper windows and a stepped cornice. The buff wall turns along edge 5 for 18.87 m to the setback on North 27th. The last drive-by frame shows both elevations. The shell roof stays at local Y 58.49. The tenant's interior extent and the openings behind the tree remain unverified.

## Rowhouses

2609 (751156423) continues the canted bay profile. 2617 (751156396) introduces the rounded bay treatment and 2619 (751156371) reuses it at a different width. The model uses shell widths of approximately 6.48, 5.25 and 5.70 m respectively. Porch heights of about 1 m, bay depths of 0.86 and 1.18 m, opening spacing and roof profiles are visual estimates fitted to the cooked shells. Vegetation hides key details at 2611, 2613, 2615 and 2621, so those buildings retain their existing appearance.

## Checks

The comparison uses the local build at 3f03550 before this pass, then the same cameras and lighting from data/route_compare_broad_east.json. Windows, Godot 4.7.2, Intel Arc 140V, OpenGL Compatibility, 1280 × 720. Each fixed view used 24 warmup frames and 60 samples. Shader caching was unavailable on both runs.

| View | Median ms before → after | p95 ms before → after | Draw calls before → after |
| --- | --- | --- | --- |
| 2609 | 33.30 → 33.00 | 34.69 → 34.52 | 561 → 555 |
| Rounded bays | 32.59 → 32.36 | 33.95 → 34.00 | 294 → 370 |
| Riverbend | 32.70 → 32.81 | 33.98 → 34.59 | 439 → 502 |

The largest median change was 0.30 ms. The added bays and shop increased draw calls. These short samples do not establish a sustained performance change. The fixed-rate video is separate from timing. The player controller covered 52.88 m east and 51.40 m west on the sidewalk with zero airborne ticks. The streamed row unloaded and returned once without duplicates.

## Mapillary reference log

Visual inspection only. The game uses kit geometry and original materials. Capture dates are UTC.

| Image | Contributor | Date | Use |
| --- | --- | --- | --- |
| [787782113730265](https://www.mapillary.com/app/?pKey=787782113730265) | mhpob | 2025-09-01 | West approach |
| [1111145510476758](https://www.mapillary.com/app/?pKey=1111145510476758) | mhpob | 2025-09-01 | 2609 canted bay and diamond |
| [2736525686551802](https://www.mapillary.com/app/?pKey=2736525686551802) | mhpob | 2025-09-01 | 2609 portico and shared boundary |
| [1898444697392538](https://www.mapillary.com/app/?pKey=1898444697392538) | mhpob | 2025-09-01 | House order check |
| [780853907681613](https://www.mapillary.com/app/?pKey=780853907681613) | mhpob | 2025-09-01 | Screening only |
| [1116210533944034](https://www.mapillary.com/app/?pKey=1116210533944034) | mhpob | 2025-09-01 | Screening only |
| [1410503913392335](https://www.mapillary.com/app/?pKey=1410503913392335) | mhpob | 2025-09-01 | Tree cover over middle entries |
| [3997067747271368](https://www.mapillary.com/app/?pKey=3997067747271368) | mhpob | 2025-09-01 | Screening only |
| [1265660218150413](https://www.mapillary.com/app/?pKey=1265660218150413) | mhpob | 2025-09-01 | Rounded bay pair |
| [1278113847126882](https://www.mapillary.com/app/?pKey=1278113847126882) | mhpob | 2025-09-01 | 2617 red doors and finials |
| [626225073616166](https://www.mapillary.com/app/?pKey=626225073616166) | mhpob | 2025-09-01 | Screening only |
| [3645278932443600](https://www.mapillary.com/app/?pKey=3645278932443600) | mhpob | 2025-09-01 | 2619 porch and bays |
| [1356104309551734](https://www.mapillary.com/app/?pKey=1356104309551734) | mhpob | 2025-09-01 | 2621 tree cover |
| [704948025912251](https://www.mapillary.com/app/?pKey=704948025912251) | mhpob | 2025-09-01 | Screening only |
| [1279801577174054](https://www.mapillary.com/app/?pKey=1279801577174054) | mhpob | 2025-09-01 | Shopfront glazing and fascia |
| [2154993594984799](https://www.mapillary.com/app/?pKey=2154993594984799) | mhpob | 2025-09-01 | Four upper windows and door |
| [1204720128341532](https://www.mapillary.com/app/?pKey=1204720128341532) | mhpob | 2025-09-01 | North 27th return and parapet |
