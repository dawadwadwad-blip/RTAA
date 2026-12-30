# Church Hill | Grace, Franklin and Broad

This pass adds 43 registered building models across ten address blocks in Free Drive. Counts describe individual replacements. Coverage is sparse at the edges.

| East street | 2400 | 2500 | 2600 | 2700 | 2800 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Grace | 4 | 2 | 13 | 1 | 1 |
| Franklin | — | 2 | 4 | 8 | — |
| Broad | — | — | 7 | 1 | — |

## Sources and limitations

The local Church Hill panorama collection supplies the facade references. Each record in `data/ch_exterior_review.json` stores its primary source, digest, edge and match notes. Registration depends on the mapped footprint and the arrangement of adjacent houses. House numbers are often illegible. The [district inventory](https://www.dhr.virginia.gov/wp-content/uploads/2018/04/127-0192_St._Johns_Church_HD_1990_Final_Nomination_Amendment.pdf) provides secondary roof type context. Heights, step rises, projections, colors and trim are visual estimates. No independent LiDAR roof measurement was applied. Unseen rear roofs are simplified. Turrets use faceted bays. Trees obscure upper openings at 2421, 2423, 2614, 2603 and 2707 Grace. Review party lines at 2705 Broad and the Franklin porch pair at 2706–08 if closer photographs arrive. The 17 outlying footprints missing from the active building mesh need registration before any replacement.

## Local review and maintenance

Open outputs/ch-reconstruction/ten-blocks/index.html with the adjacent images in place. The comparison uses the procedural generator as baseline and isolates the revised building. Camera drift and edge cropping are visible in some views. review.json in that directory records the source dates, dimensions and exceptions. Keep panorama imagery out of the game.

Edit data/ch_reconstruction/ten_blocks.json for individual models. The opt-in detailing lives in ch_reconstruct.gd and ch_detail.gd. Rebake using Bake-Church-Hill-Photo.cmd with both the city bake and pilot footprint sources present. All 227 pre-existing sites retained their review states. The result contains 258 photo-reviewed sites and 12 plain shells. The exterior gate passed all three detail levels. Headless Franklin and 26th Street checks passed with 563 and 366 roof rays respectively. The 26th track reported no gaps. These tests do not measure GPU performance or walkability of decorative porch stairs.
