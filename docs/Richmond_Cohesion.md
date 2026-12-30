# Richmond free-roam review · 21 December 2026

The biggest visual gap is at the ends of finished blocks. East Broad has detailed projecting bays, steps and rooflines. On North 21st, a single blank wall fills most of the walking view. At 27th and Grace, the corner reads well until the eye follows the street behind it. At Main Street Station the viaduct and retaining wall occupy much of the approach, so work on the ground and underpass will be visible for longer than more ornament on the tower.

## What changed

- Free Drive installs Main Street Station, Libby Hill, Jefferson Park, Jefferson Avenue and Broad Terrace directly on the GIS stream. Existing load order, local anchors and unload behavior remain in place. Grace and Franklin still share the Broad building cell.
- A single sky shader uses the existing offline HDR panorama. It softens the darkest blue and brightest clouds. Environment reflections are disabled in Free Drive, which can make glass and metal look flatter. Check these surfaces from the moving camera.
- A 160 m transition between 260 m and 100 m from the line between docks adjusts exposure, ambient light and fog. Both landings and the kayak use the same near-water settings. At the previous 185 m boundary there is no longer a camera environment switch.
- The survey ground shader keeps aerial variation, reduces color extremes and adds fine grain in world coordinates. The existing school and Franklin masks still apply. This is an inferred visual treatment. It does not establish the position of a curb, path or property line.
- The standalone James River scene, road graph, building geometry, collision, saves and packaged builds are unchanged.

## Recommended work in order

1. **Follow a player from Shockoe to Church Hill.** Start at the station, drive toward North 21st, park on Grace, walk to the porch and return. Record both directions. Check the North 21st camera against pedestrian eye height and identify the active shell and any dormant facade layer before adding geometry. Verify the westbound route around the cab.
2. **Finish the transitions on that route.** Resolve the retaining wall, sidewalk and street edge below the station, then use the established photo and GIS workflow for the most visible unfinished frontage and its return. Check each corner from the next block as well as head-on. Keep the sky and ground comparison fixed.
3. **Connect the east end to Libby Hill.** Carry sidewalk and yard boundaries through Grace and Franklin, preserving the park sightline to the stack and water tower. Use the existing tree kit where references support it. Test ground contact and pedestrian clearance.
4. **Measure the busiest views before expanding.** Old City Hall and East Broad both exceed 3,500 median draw calls in these captures. Profile a cold and warm drive at identical settings. Inspect repeated trim and windows for batching opportunities. Check the far riverbank and Broad bridge shoulders for remaining overbright areas.

## Repeatable evidence

Use the existing capture_route_compare.gd runner with data/route_compare_richmond.json in the offline free-drive project. The 12 fixed poses span downtown, VCU, Shockoe, Church Hill and Libby Hill. The HTML review in the parent workspace embeds both sets of images and three river views. Local reports are in outputs/cohesion. The camera comparison uses fixed sunlight and five sampled frames per view. These are visual checks, not a performance benchmark or an end-to-end playthrough.

Median draw calls stayed identical at all twelve poses. At 27th and Grace, the lower quarter of the frame went from 16.54% to 1.84% near-white pixels with all RGB channels at least 245. At East Franklin the same measure barely changed. Bright paving still needs local review.

The Church Hill mobility test passed both approaches. The westbound direct walk hit the truck, then the two-leg walk around the cab reached the porch. The river test passed launches, landings and walks up both banks. The free-drive survey matched 4,423 road probes. Visual sign-off and packaged Windows testing remain open.

The input-driven free-drive suite completed a 1,069.92 m lap, four interior drives and the Jefferson Avenue approach. It checked 119 street facades, 146 wall probes and retirement of 16 layers. At 20th and Main, three exact rays missed while the broader support test passed. Inspect this seam at low speed on the next run. The full lap started before the final river exposure adjustment. The mobility and river checks were repeated afterward.
