# East Franklin Street   /   N 28th toward N 29th

The verified route continues east from N 28th toward N 29th in Free Drive. All five façades reuse the street kit. The [Virginia DHR inventory, section 7, sheet 21](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0192_St._John%27s_Church_HD_1991_Final_Nomination_Amendment.pdf#page=25) groups 2804 and 2806 with the preceding row and identifies the paired 2814–16 house. The match uses projected camera positions, street order, entrances and the change in setback east of 2816.

## Reference and model comparison

- **2804 and 2806** · Views 1728693741127580, 1524818682222930 and 647550507967452 show repeated projecting left entries, light lintels, narrow hipped hoods and a continuous cornice. The end of the group is marked by the taller wall at 2808. GIS widths are 6.19 and 5.75 m. Estimated deck rise 0.91 m, projection 1.47 m and hood width about 2 m. Upper lights start at 4.30 m. Cornices follow the generated roof heights of 7.48 and 7.31 m above local grade. The door panels and steps at 2804 are partly screened and simplified.
- **2808** · Views 1524818682222930 and 647550507967452 show the large bracketed cornice, three tall sash windows, right double doors and a full porch with a spindle screen. The modeled frontage spans 7.73 m. The 7.58 m porch projects 2.08 m with a 1.16 m deck and 4.49 m eave. Upper sills sit at 5.36 m and the shell roof at 9.72 m. The oblique view shows the alley return. No hidden side openings were inferred.
- **2814 and 2816** · Views 1474261180257696, 1135468011811236 and 3971462436479194 show matching outer canted bays, a single central porch, twin doors and a continuous slate slope. The model spans the combined 10.76 m frontage. Each upper bay is roughly 3.31 m wide and projects 0.96 m with sills at 5.25 m. The porch spans 5.60 m, projects 2.01 m and rises 1.01 m. The visible roof rises from about 7.94 m to 9.77 m. The cooked roof collision at local Y 55.64 and 58.07 disagrees with the photo pair. The visible correction over the front of 2814 brings the two sides together. Underlying collision and rear roof geometry remain unchanged.

Widths come from projected OSM edges. The other dimensions are visual estimates or generated shell heights, without independent survey verification. Matching the major forms leaves differences in color, fine moldings and hidden elevations. No source photos were used as materials.

## Limits and traversal

Trees hide the key openings at 2810 and 2812. Photos and GIS profiles exist for 2818–2822 but neither the rendered shells nor building collision were present at those footprints. The road continues past the last modeled front. No expansion, terrain edits or park changes.

The on-foot controller covered about 57.2 m eastbound and 55.8 m westbound on each of two sidewalk lines without airborne ticks. A terrain-edge test stopped after 37.3 m westbound near local XZ (357.8, 387.8) with the new fronts both enabled and disabled. The test did not exercise individual stoops. The video uses an eye-height road camera with a road hit per frame. Original ground color artifacts and blank neighbors remain visible.

The comparison uses data/route_compare_franklin_east.json with only this pass disabled for the before views. Shader caching was unavailable in both runs. The largest median increase was 1.13 ms at 2808. The 14-second clip decoded all 420 frames.

## Frame times

Same Windows PC and Intel Arc 140V, Godot 4.7.2 OpenGL Compatibility, 1280 × 720. Each camera warmed up for 24 frames before 60 timed samples. Compare within each pair only. Video uses fixed time steps.

| Camera | Median ms | p95 ms | Draw calls |
|---|---|---|---|
| 2804 and 2806   ·   Hipped entry hoods | 32.03 → 31.79 | 34.08 → 33.50 | 152.00 → 227.00 |
| 2808   ·   Spindle porch and cornice | 32.19 → 33.32 | 34.17 → 35.79 | 186.00 → 272.00 |
| 2814 and 2816   ·   Paired bays and shared porch | 31.89 → 32.01 | 33.04 → 34.58 | 98.00 → 162.00 |
| View back toward N 28th   ·   East return | 32.95 → 33.18 | 34.51 → 34.79 | 227.00 → 294.00 |

## Mapillary references

Includes screening and rejected views. No photographic textures or source files in the commit. Stations are approximate local metres south along 27th and east along Broad from Riverbend, computed in EPSG 26918.

| Image | Contributor | UTC date | Station |
|---|---|---|---|
| [1106027468408160](https://www.mapillary.com/app/?pKey=1106027468408160) | mhpob | 2025-09-16 | (236.4, 153.2) |
| [1135468011811236](https://www.mapillary.com/app/?pKey=1135468011811236) | mhpob | 2025-09-01 | (234.9, 166.4) |
| [1145276260784541](https://www.mapillary.com/app/?pKey=1145276260784541) | mhpob | 2025-09-16 | (236.8, 176.4) |
| [1163326892385693](https://www.mapillary.com/app/?pKey=1163326892385693) | mhpob | 2025-09-16 | (236.5, 143.8) |
| [1226396935957088](https://www.mapillary.com/app/?pKey=1226396935957088) | mhpob | 2025-09-16 | (237.1, 185.1) |
| [1302150868167298](https://www.mapillary.com/app/?pKey=1302150868167298) | mhpob | 2025-09-01 | (232.9, 200.9) |
| [1303210841591544](https://www.mapillary.com/app/?pKey=1303210841591544) | mhpob | 2025-09-16 | (237.1, 206.2) |
| [1305772254599771](https://www.mapillary.com/app/?pKey=1305772254599771) | mhpob | 2025-09-16 | (235.8, 210.9) |
| [1329084462225472](https://www.mapillary.com/app/?pKey=1329084462225472) | mhpob | 2025-09-16 | (237.0, 180.9) |
| [1474261180257696](https://www.mapillary.com/app/?pKey=1474261180257696) | mhpob | 2025-09-01 | (235.2, 170.9) |
| [1475619057081771](https://www.mapillary.com/app/?pKey=1475619057081771) | mhpob | 2025-09-16 | (236.3, 139.0) |
| [1504858427316979](https://www.mapillary.com/app/?pKey=1504858427316979) | mhpob | 2025-09-16 | (236.5, 148.6) |
| [1524818682222930](https://www.mapillary.com/app/?pKey=1524818682222930) | mhpob | 2025-09-01 | (234.3, 143.2) |
| [1609815757042632](https://www.mapillary.com/app/?pKey=1609815757042632) | mhpob | 2025-09-16 | (235.9, 129.9) |
| [1728693741127580](https://www.mapillary.com/app/?pKey=1728693741127580) | mhpob | 2025-09-01 | (234.1, 130.6) |
| [1884119192504123](https://www.mapillary.com/app/?pKey=1884119192504123) | mhpob | 2025-09-01 | (234.2, 136.8) |
| [1986585732106433](https://www.mapillary.com/app/?pKey=1986585732106433) | mhpob | 2025-09-01 | (235.9, 182.7) |
| [24462765246715480](https://www.mapillary.com/app/?pKey=24462765246715480) | mhpob | 2025-09-16 | (236.1, 134.3) |
| [2662556830750359](https://www.mapillary.com/app/?pKey=2662556830750359) | mhpob | 2025-09-01 | (235.4, 194.1) |
| [3971462436479194](https://www.mapillary.com/app/?pKey=3971462436479194) | mhpob | 2025-09-01 | (235.7, 178.4) |
| [647550507967452](https://www.mapillary.com/app/?pKey=647550507967452) | mhpob | 2025-09-01 | (234.3, 148.0) |
| [774665728757769](https://www.mapillary.com/app/?pKey=774665728757769) | mhpob | 2025-09-01 | (235.9, 189.1) |
| [790155376722445](https://www.mapillary.com/app/?pKey=790155376722445) | mhpob | 2025-09-01 | (234.6, 160.6) |
| [805184175280086](https://www.mapillary.com/app/?pKey=805184175280086) | mhpob | 2025-09-16 | (236.6, 171.9) |
