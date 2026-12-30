# Jefferson Avenue from Marshall to North 25th

Free Drive loads tools/jefferson_avenue.gd through the existing Broad Terrace stream hook. The 31 clockwise outlines in SITES are from outputs/rva_gis_neighborhoods/rva_buildings.geojson, © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). The grade is the mean of two street-edge 3DEP samples. The fifth field selects the front edge. Sites 19 and 21 have multiple angled fronts. The script uses the existing street detail kit and original geometry. No street imagery is shipped.

## Registration and estimates

The first 27 lots use the Church Hill cell. Most top heights follow the cooked shell vertices. These are proxy elevations, without independent roof LiDAR verification. The runtime mesh and collision copies cap oversized shells at 2107, the two patio buildings at the circle, 2306 and 2314. Four additional footprints beyond the cooked edge use new roof meshes and collision polygons. The 25th Street bakery and the buildings around the roundabout retain their previous models.

| Site | Approximate front width | Grade to cornice | Treatment |
|---|---:|---:|---|
| 2113 | 6.0 m | 8.0 m | Two floors, porch 1.74 m deep |
| 2201 | 7.5 m | 9.8 m | Two-story angled bay and partial porch |
| 2218 | 6.4 m | 6.9 m | Three bay faces over 3.7 m, 1.08 m projection |
| 2220–2222 | 12.4 m | 7.0 m | Two entries, six bays, porch 1.74 m deep |
| 2306 | 14.0 m | 5.0 m | Single floor, 1.21 m awnings |
| 2314 | 7.8 m | 4.95 m | Two broad glazed openings |
| 2416 | 47.9 m | 8.35 m | Estimated shops with upper windows and railing |

Residential floors divide the height above the deck and below trim equally. Most roofs use flat caps at the listed height. Chimneys, pediments and parapets are estimates. Exposed side openings, paint colors, trees, path alignment and hidden roof planes are uncertain. Ground finishes use the streamed terrain. Some bright gaps and plain neighboring shells remain. Porches and seating are decorative.

## Reference review

| Reference | Capture | Observations |
|---|---|---|
| Mapillary, 11 September 2024, 1252387399292041, 1746423919439527, 1446037956074946 and 2964934550313515 | Marshall, First | Low storefront, setback frame house and dark blue fronts with contrasting trim. Trees obscure the first properties. |
| Same date, 1233438987858345, 1061277781949572, 2808239112677667 and 1205427074047635 | Circle, Shops | Pale and blue porch row and low commercial corner. Patio seating approximates the umbrellas and tables. Fences, carts and planting differ. |
| [Union Hill inventory, page 44](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0815_Union_Hill_HD_2002_Final_Nomination.pdf#page=44) | Row, Double | Projecting bays at 2218 and 2224 and six-bay porch rhythm at 2220–2222. Current ornament and paint are unconfirmed. |
| [Union Market entrance, January 2014](https://richmondbizsense.com/wp-content/uploads/2014/01/Union-Market-exterior1.jpg) and [address](https://unionmarketrva.com/hours) | TwentyThird | Brick, green doorway and storefront. |
| Local review images Union.jpg and Pizza.jpg in JA-work | Union Market and Pizza Bones | The original middle portion of this reference table was incompletely retrieved before a write error. Verify the Pizza Bones attribution and any missing references before further work on these storefronts. |
| Mapillary, 1 September 2025, 1459642711952383, 1136528298368402 and 2118596575283998 | TwentyFourth, South, End, Roundabout | Long two-story commercial strip and existing intersection context. 2402, 2405, the small outbuilding and 2416 are contextual fits. No claim of exact tenant or opening matches. |

## Local checks

Use data/route_compare_jefferson_avenue.json with capture_route_compare.gd for the 13 fixed views. The headless check loaded six positions including a return to the first block, found a single avenue group each time, hit all four new buildings and found no new shell overlap in 1,008 downward road samples. This tests streaming and collision placement only. A driven route, full game suite and packaged export remain untested.

## 2202 Jefferson Avenue, Park View court

This pass supersedes the earlier generic patio at sites 9 and 11. The [Union Hill inventory, PDF page 13](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0815_Union_Hill_HD_2002_Final_Nomination.pdf#page=13) identifies Park View Service Station and supports the stucco, roof tile and pediment. The exterior models the Alamo BBQ appearance in the two Mapillary panoramas of 11 September 2024. No photos are distributed.

The existing OSM edges measure 6.25 and 7.08 m with grades of 38.41 and 38.56 m. The previous 4.45 m flat proxies overstated the low wings. The single story now has an estimated 3.4 m low roof, with a 4.72 m tower eave and 5.20 m ridge above the first grade. The raised section is 2.08 m wide and 2.89 m deep. The canopy is 4.48 by 3.84 m and crests at 3.32 m. Heights, projection depths and furniture positions are estimates from the photos and terrain samples. Rear slopes, hidden walls and exact survey heights remain unverified. The roof collision uses the lowered proxy. Patio furniture and roof detail are visual only.

### secondary_qa.detail_connections.features

| Source | Render | Result |
| --- | --- | --- |
| [Near view](https://www.mapillary.com/app/?pKey=2808239112677667) | Arrival, Corner | Arched lights, raised tile gable, counter and scalloped tent visible. The canopy hides part of the hatch. The smaller return window is estimated. |
| Same view, entrance | Arrival | Board, barrel, two galvanized tubs, planting and bench flank the opening. The lettering and foliage are simplified. |
| [Across the street](https://www.mapillary.com/app/?pKey=1205427074047635) | East | Low second gable, dark braced frame, umbrellas and four rails follow the reference. The tower appears larger relative to the tent. Neighbor shells and bright exposed pavement still stand out. |

Use data/route_compare_park_view_court.json for the five cameras. The 1280 × 720 Laptop captures gave 179 → 168 draws at Corner, 223 → 213 at East, 151 → 143 at West and 228 → 216 at Walk. Timings varied, so these counts do not establish an FPS gain. The new Arrival view had 177 draws. The cached world loaded one single-surface court at each of six positions, with zero errors in 1,008 road probes. These checks exclude a manual drive and exported packages.

## 2201–2207 Jefferson Avenue

The 11 September 2024 Mapillary views below supersede the generic fronts on sites 4–7. The Union Hill inventory at PDF pages 43–45 did not yield measured elevations for these odd-numbered addresses. The street photos support the visible forms. Dimensions other than the mapped footprints and existing shell values are estimates.

| Site | Front edge | Grade to crown | Modeled proportions |
| --- | --- | --- | --- |
| 2201 | 7.45 m | 9.81 m | Bay spans 4.09 m and projects 1.16 m. Sills at 1.12 and 5.37 m, belt at 4.11 m. Porch deck 3.28 × 1.93 m with eaves at 3.97 m. |
| 2203 and 2205 | 4.51 and 5.31 m | 10.04 and 10.03 m | Two floors with a division near 5 m. Paired porch decks project 1.76 m. |
| 2207 | 6.93 m | 6.87 m | Two floors divided near 3.4 m. The existing shell appears low in the return view. |

The model retains the cooked shell heights and original building collisions. The 2201 crown follows the angled walls. Hidden ridge heights, exact setbacks and rear details remain unverified. The fence, porch and bay projections are decorative. Bright paint still clips in direct sun. The tree position is an approximation inside the fence to keep its trunk off the roadway.

### secondary_qa.detail_connections.features

| Mapillary | Camera | Review |
| --- | --- | --- |
| [2101261567001626](https://www.mapillary.com/app/?pKey=2101261567001626) | Corner, Bay | Two tiers of three sash windows on separate faces, projecting belt and partial porch. The siding clears the upper panes. Angular depth is estimated. |
| [1061277781949572](https://www.mapillary.com/app/?pKey=1061277781949572) | Approach, Double | Blue pair has six upper windows, red and cream porch brackets and diamond trim. Gates and pickets follow the frontage. Planting and spacing are approximate. |
| [2808239112677667](https://www.mapillary.com/app/?pKey=2808239112677667) | Return | Gray house with three windows above the porch. Tree cover limits the side view. |

The six views in data/route_compare_jefferson_porches.json recorded draw counts of 263 → 255, 306 → 297, 444 → 439, 633 → 624, 492 → 476 and 763 → 749 in Laptop mode. Frame times varied in both directions. The headless check found one porch mesh and one court mesh at each of six load positions, with no errors in 1,008 road samples. No manual driving or on-foot collision test was performed.

