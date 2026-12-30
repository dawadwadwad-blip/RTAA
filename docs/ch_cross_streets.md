# Church Hill cross streets

24 additions across 15 address blocks. The 270 earlier sites retained their review states. Free Drive now has 282 photo-reviewed exteriors and 12 plain shells. The source for this pass is data/ch_reconstruction/cross_streets.json with matching entries in data/ch_exterior_review.json.

| Street | Individual addresses |
| --- | --- |
| North 22nd | 309, 310, 311, 413 |
| North 23rd | 205, 313, 317, 406 |
| North 24th | 412 |
| North 25th | 125, 415, 506 |
| North 27th | 102, 106, 207, 208, 211 |
| North 28th | 111 |
| East Clay | 2404 |
| East Marshall | 2111, 2304, 2306, 2312, 2320 |

## Review

Open outputs/ch-reconstruction/cross-streets/index.html alongside the local JPGs. Each triptych shows the dated reference, procedural baseline and isolated revision. Cross_streets.jpg summarizes the front elevations. The adjacent review.json records source digests, camera matches, estimated dimensions, feature checks and obscured areas. The [district inventory](https://www.dhr.virginia.gov/wp-content/uploads/2018/04/127-0192_St._Johns_Church_HD_1990_Final_Nomination_Amendment.pdf) on PDF pages 27–30 informed address and roof checks where listed. No matched independent LiDAR roof returns or supplemental Mapillary detail views were confirmed. Camera alignment, party lines within repetitive groups, hidden roof planes, colors and ornament remain estimates. Prioritize clearer views of 413 North 22nd, 205 North 23rd and 111 North 28th. Four candidates outside the active mesh and 19 other uncertain or insufficiently photographed candidates were excluded.

## Validation

The exterior gate passed at three detail levels. All 24 additions occur once in the 89 rebuilt chunks. Both North 25th and Franklin headless Free Drive tests loaded 89 chunks and passed 611 roof ray checks apiece. This checks building collision and scene loading. Decorative steps, walking routes and GPU frame rates remain untested.

## Address clarification and corrections

When an address, attached-house boundary, entrance position or major feature is unclear, ask the owner for clarification before modeling the uncertain part or marking it verified. Keep a plain footprint where there is no reliable exterior match. A camera projection alone cannot establish which half of a pair belongs to an address.

The owner identified 111 North 28th as the painted red left house with the flag in image(1).webp. Use the left portico and three upper windows. At 208 North 27th, image(2).webp shows the green roof, two-window left wing, recessed brick arch and right cross gable. The paired revisions supersede the initial cross-street previews. The prior elevations are archived under outputs/ch-reconstruction/confirmed-pair/original. The current data/ch_reconstruction/cross_streets.json is authoritative. The initial staging scripts predate the corrections. Roof returns and dimensions remain estimates.
