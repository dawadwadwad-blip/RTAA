# Station to Church Hill drive

The repeatable drive starts under the station viaduct on East Main, turns uphill on North 21st and continues east on Broad. Run Godot 4.7.2 with --headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_station_hill.gd. RVA_FREE_DRIVE_REPORT selects the JSON destination. Both traversals use the truck controller, reset at the start, and check support every tick. The route checks the existing offline layers and leaves campaign data alone.

## Mapillary evidence

The photographs guided placement and shape. They are not game textures. The existing cooked terrain supplied the tree grades and walk surfaces. Tree positions, vegetation species, planting density, trim sizes, bridge dimensions and distant masses are estimates.

| Location | Mapillary views | Visible evidence and limits |
| --- | --- | --- |
| Station looking east | [RichmondVA, September 2024](https://www.mapillary.com/app/?pKey=568450722395715) | Crossed braces between the upper deck steel ties. Limited to the west approach, fitted to the existing girder spacing. Rail overpass and concrete piers retain the prior model. |
| North 21st | [HKocen](https://www.mapillary.com/app/?pKey=1228718938341786), [RichmondVA](https://www.mapillary.com/app/?pKey=1194893784941455), [second angle](https://www.mapillary.com/app/?pKey=474242511651195), September 2024 | Wooded slope east of the roadway and reddish pavement by the west frontage. Driveway cut and obscured bank floor unresolved. The blue and white single-storey front at 214 appears much lower than the 6.9 m cooked shell. Its GIS edge measures 9.73 m. Hold the frontage pending a corrected height, matched wall review and approved Shockoe batch. Way 371544516 is absent from the current projected evidence index. |
| 2700 East Grace | [mhpob](https://www.mapillary.com/app/?pKey=1129902732341270), [adjacent view](https://www.mapillary.com/app/?pKey=1288663488864019), September 2025 | Grey shingled cone, chimney to the right, shrubs, iron fence with a break at the entry, brick walk and street trees. The fence return length is estimated. See North_27_Grace.md for the registered dimensions and existing elevation review. |
| East Franklin toward Libby Hill | [27th](https://www.mapillary.com/app/?pKey=786954593697857), [midblock](https://www.mapillary.com/app/?pKey=24733758166262945), [park approach](https://www.mapillary.com/app/?pKey=2878939992298931), [28th](https://www.mapillary.com/app/?pKey=1657964428217152), mhpob, September 2025 | Street canopy and red walk surfaces. Existing fixed surfaces determine the edges. No additional openings behind the trees. |
| Mayo Bridge | [North span](https://www.mapillary.com/app/?pKey=2993061970849957), [south span](https://www.mapillary.com/app/?pKey=2067913133625072), RichmondVA, September 2024 | Concrete lattice, uprights, stepped lamp bases, leafy edge, paired high elevator structures, connecting gallery and shorter bins. The industrial group is a distant visual approximation on the far bank. Bin count, location and height are unmeasured. No added boat obstacles. |
| Libby Hill | [upper walk](https://www.mapillary.com/app/?pKey=1849133132303353), [bend](https://www.mapillary.com/app/?pKey=709403302120535) | Glare and trees obscure the far skyline. Existing Tobacco Row and downtown geometry retained. |

## Verification

Use data/route_compare_station_hill.json with capture_route_compare.gd. Compare the shared camera names to data/route_compare_richmond.json at 1280 × 720, OpenGL Compatibility. Local evidence is under outputs/continuous. The five-frame medians characterize these views only. The shader cache was unavailable. The bridge and bank meshes are grouped by 128 m cell and primitive type. The animated water, boat, marker and physics bodies remain independent.

| Shared view | Draws before | Draws after | Median ms before | Median ms after |
| --- | ---: | ---: | ---: | ---: |
| Old City Hall | 3584 | 811 | 55.23 | 36.89 |
| East Broad | 3550 | 782 | 52.89 | 39.03 |
| Libby vista | 1493 | 267 | 45.22 | 36.59 |
| Main Street Station | 936 | 937 | 37.22 | 38.67 |

The final controller runs each covered 1,127.70 m with 12,528 wheel checks and a minimum sampled side clearance of 2.89 m. See final-drive.json. The separate terrain and street check removed a tree over the roadway at (331,191). None of the remaining 26 proposed roots hit the road mask. The closest sampled road point on the quarter-metre grid was 2.83 m away. The temporary standalone clearance script emitted cleanup warnings after sampling. The broader drive suite passed 4,423 terrain probes earlier in the pass. The Old City Hall approach test found no misses or jumps in 2,005 samples. No packaged Windows build was replaced.

The final images and timings are in checked/ and checked.log. Review the 23 viewpoints through review.html and the linked PNGs. Earlier trial captures were superseded. Mayo Bridge uses the metro road controls for its visible parapet and walk strips. The added surfaces are visual only. Bridge and boat collision are unchanged. River access passed after alignment. The far industrial group is faint in the daylight haze. The new canopy partly obscures the Grace chimney and the bank remains sparser than in the photos. The North 21st pavement is difficult to distinguish in the corner view. The route is drive-tested, with visual work remaining.

## North 21st follow-up

214 North 21st is now in Free Drive. [RichmondVA 1194893784941455](https://www.mapillary.com/app/?pKey=1194893784941455) and [474242511651195](https://www.mapillary.com/app/?pKey=474242511651195) from September 11, 2024 show both boundaries, the parking apron, the alley, cyan lower blockwork and the single inset entry. See the [Shockoe survey reference](https://www.dhr.virginia.gov/wp-content/uploads/2023/03/127-8182_ShockoeValley_HD_Boundary_Increase_2025_NRHP_nomination_FINAL.pdf#page=11) for district context. No historic detail was inferred from that survey.

The 9.73 m frontage originally used the district default of 34.246 m roof elevation. The existing NOAA survey pipeline found one consistent band at 31.864 m after local ground registration. The rendered cap is 4.53–4.64 m above grade. Its single opening is 2.78 m across, 2.25 m high above two estimated 0.15 m risers, with a simplified 0.4 m reveal. The cap represents the visible roofline. The hidden roof slopes, side walls, graffiti, utilities and interiors are unmodeled. The steps and doorway are visual only. The original physics shell retains its former height.

Batch f69283e0fa6e exported only osm/way/371544516/ring/0/edge/2. The confirmed wall and measurements are in outputs/whole-neighborhood-facades/block-review/corridor-followup/worker-batches/f69283e0fa6e. For North 21st authoring set RVA_NORTH21_REVIEW=1 and add outputs/n21/deps to PYTHONPATH for the isolated OpenCV install. Run tools.survey_shockoe_facade_roofs before preparing the two wall IDs from outputs/n21/index.json with --fit-roof osm/way/371544516. The default Shockoe inventory and survey are separate. Recheck the identity cards and export the approved subset after any edit. The game loads the resulting packed scene offline and verifies the shell footprint before applying the visual roof edit.

The local assets gate passed in run-ayg3546z. The two Station to Church Hill runs in outputs/n21/drive.json each covered 1,127.7 m with 12,528 wheel checks and 2.89 m sampled minimum side clearance. Both pedestrian stops passed in outputs/n21/walk.json. The fixed front, uphill and downhill views in data/route_compare_n21.json measured 654, 446 and 911 draws. Oblique views show the depth of the entry and the unfinished adjacent shells.

The apartment at way 252837453 remains held. [The Broad Street angle](https://www.mapillary.com/app/?pKey=2306959343018147) and the alley view show three brick levels and a recessed metal storey. The roof survey reports multiple levels. Do not apply a single flat roof fit. East Main packet 00d53ff10393 remains held because the short wall projects across the Old Stone House instead of isolating the intended frontage.
