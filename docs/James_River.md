# James River in Richmond Free Drive

Both main development launchers load the same river in Free Drive. Press M, then 4 for the James River page. Select the north launch beacon to find the starting ramp. The island inset shows the main loop in gold and side paths in pale lines.

In the development world, step out of the truck and press K to toggle a marker for the north landing east of South 14th Street at Mayo Bridge. Turn toward the river to see it. Walk down the ramp to the orange flag and press K to inflate. W and S paddle forward and backward, A and D steer. Press K within six metres of either dock tip to pack and walk. R returns to the last launch while afloat. Play-James-River.cmd starts this same free-drive scene on foot near the ramp, outside the profile menu.

The navigable north channel runs from x -3030 to -540. Paddle west from Mayo under the rail span, through the upstream rapids and past Manchester to the sheltered water at Belle Isle. The second marked landing is on Mayo Island. The south channel is scenery. The earlier downstream prototype remains a separate test scene. No changes to save format or existing packaged games.

## Island shortcuts

- `Play-Belle-Isle.cmd` starts at the north switchback. Walk beneath the Lee Bridge and follow the tan trail west from the island ramp.
- `Play-Quarry-Spring.cmd` starts above the quarry. The pond has a shallow wading floor and a separate visual bowl to give the impression of depth. Swimming and diving controls are outside this pass.
- `Play-Mayo-Park.cmd` starts at the first turn of Stone Run. Touch the numbered pads in order. Leaving the course by 55 m resets the attempt. Your best time lasts for the session.

## Belle Isle data and testing

`tools/bake_belle_isle.py` reads the local 4 m USGS 3DEP grid and OpenStreetMap trail geometry from the local metro roads export, including the approach and loop ways 76230894, 654765932 and 76131180. It writes `data/belle_heights.bin`, `data/belle_paths.png` and `godot/station_trial/belle_profile.gd`. Keep these together with the existing metro drive data. The 5 m ground grid has a graded connection between the bridge and north loop. Water stations, quarry rim, bridge heights, abutments, hanger and pier spacing are approximations. The vehicle deck rises above the walking route between the existing approaches. The two rail spans at Mayo are scenery aligned to the local 2 m aerial, with kayak obstacles at the piers.

Run Godot with `--headless --fixed-fps 60 --path godot/station_trial --script` and the following scripts individually.

- `res://tools/verify_belle_isle.gd` walks both directions. Append `-- --trail` for the island landing and walk to the spring.
- Append `-- --ridge` to the walking test to follow four connected ways over the ridge. The trail mask covers 102 mapped segments plus a graded ramp link. The full set has been sampled for floor height. Only selected routes have been walked.
- Run `res://tools/verify_river_atlas.gd` with a graphical display at 1280×720 to exercise the field map and beacon.
- `res://tools/verify_belle_paddle.gd` steers the kayak from the north dock to the island landing zone using the river physics.
- `res://tools/verify_mayo_park.gd` walks from the island approach through all 13 pads.

## Spring coves in Free Drive

Look east from the north landing for the nearest otters and egrets. Paddle past the grasses to see schools scatter. The bright sand, stone shelves, rippling light, reflected foliage and animal paths are artistic additions. The channel has a continuous sand and gravel bed with animated light patterns, procedural cobbles and closer detail in nine coves. The depths are artistic estimates. The simulated surface reflects more sky at low angles, and foam masks parts of the riverbed in rapids. The water shader approximates the sky and foliage colors without rendering a second camera. Wildlife and marsh grasses are decorative and have no collision.

The kayak samples the wave field at four points. A damped spring controls vertical motion, and the wave slopes influence pitch and roll. Wake strength depends on speed relative to the current. Bank drag uses the distance to the channel edges as a proxy for depth.

Run Godot from the project root with `--path godot/station_trial` and one of these options.

- `--headless --script res://tools/verify_river_garden.gd` checks drift, wake, buoyancy, steering and otter response at three time steps.
- `--headless --fixed-fps 60 --script res://tools/verify_river_access.gd` runs the walking and kayaking round trip.
- `--resolution 1200x750 --script res://tools/river_garden_views.gd -- spring` saves views under `outputs/river-garden` with a fixed wave phase.

## Authoring evidence and limits

The open-world script uses simplified 50 m sections from the 2 m 3DEP raster in outputs/rva_gis_neighborhoods_cache (7bfdd prefix), supplemented by the 4 m raster (7118c prefix). Reference axes are east, up and south, with the origin near E 286037, N 4156591 in EPSG 26918. The north span follows the Mayo Bridge centerline in outputs/rva_gis_neighborhoods/rva_roads.geojson, rounded to metres. The south span is approximate. I-95 comes from the existing city scene.

The owner photos guide the wooded bars, foliage, whitewater, bridges and distant building silhouettes. Dock locations, ramp geometry, skyline, vegetation, individual rock positions, bridge details and currents are artistic estimates. Pier and bar avoidance is approximate. The current is a gameplay model. Some transitions at the terrain streaming boundary, vegetation and lighting still need visual work.

Run Godot with --headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_river_access.gd for the walk, launch, crossing, island climb, relaunch and return. The test starts at (-1000,9,-35). It checks both ramp exits. Use tools/capture_james.gd with a graphics device for the four fixed views.

## Original downstream prototype

Open james_river.tscn directly to use the independent three-dock prototype.
## Geometry and limits

The bank arrays in james_river.gd approximate the longest contiguous run below 2 m in each sampled row of outputs/rva_gis_neighborhoods_cache/7bfdd*.tif (EPSG 26918, nominal 2 m cells). Samples run from local z 800 to 1900 in 50 m steps, using the pilot origin near E 286037, N 4156591 with positive z south. Linear interpolation smooths shoreline details. The playable limits are z 900 and 1800. Scenery extends beyond them for the camera.

Water level, current (0.85 m/s), speed, collision margins, trees and three dock sites are gameplay estimates. The preview omits real structures, islands, hazards, streets and walking access. It uses a visual pack state local to this scene. Before free-roam integration, verify shore access and bridge clearances against the city terrain and transfer control to and from the existing walker at verified landings.

## Regression check

Run Godot 4.7.2 with `--path godot/station_trial --headless --script res://tools/verify_james_river.gd`. The check steers from dock 2 to 3, 2, 1 and 2, packing and relaunching each time. With a graphics device and the outputs folder present it also writes river.png and landing.png.

