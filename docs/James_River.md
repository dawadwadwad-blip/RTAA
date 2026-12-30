# James River in Richmond Free Drive

In the development world, step out of the truck and press K to toggle a marker for the north landing east of South 14th Street at Mayo Bridge. Turn toward the river to see it. Walk down the ramp to the orange flag and press K to inflate. W and S paddle forward and backward, A and D steer. Press K within six metres of either dock tip to pack and walk. R returns to the last launch while afloat. Play-James-River.cmd starts this same free-drive scene on foot near the ramp, outside the profile menu.

The north channel runs from x -1370 to -540. The upstream end has faster current, animated foam and rock obstacles. The second landing is on Mayo Island. The south channel is scenery. The earlier downstream prototype remains a separate test scene. No changes to save format or existing packaged games.

## Authoring evidence and limits

The open-world script uses simplified 50 m sections from the 2 m 3DEP raster in outputs/rva_gis_neighborhoods_cache (7bfdd prefix), supplemented by the 4 m raster (7118c prefix). Reference axes are east, up and south, with the origin near E 286037, N 4156591 in EPSG 26918. The north span follows the Mayo Bridge centerline in outputs/rva_gis_neighborhoods/rva_roads.geojson, rounded to metres. The south span is approximate. I-95 comes from the existing city scene.

The three owner photos (3715 to 3717) guide the wooded bars, autumn colors, whitewater and distant building silhouettes. Dock locations, ramp geometry, skyline, vegetation, individual rock positions, bridge details and currents are artistic estimates. Pier and bar avoidance is approximate. Water does not model hydraulic flow. The route does not extend to Belle Isle. Some transitions at the terrain streaming boundary, vegetation and lighting still need visual work.

Run Godot with --headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_river_access.gd for the walk, launch, crossing, island climb, relaunch and return. The test starts at (-1000,9,-35). It checks both ramp exits. Use tools/capture_james.gd with a graphics device for the four fixed views.

## Original downstream prototype

Open james_river.tscn directly to use the independent three-dock prototype.
## Geometry and limits

The bank arrays in james_river.gd approximate the longest contiguous run below 2 m in each sampled row of outputs/rva_gis_neighborhoods_cache/7bfdd*.tif (EPSG 26918, nominal 2 m cells). Samples run from local z 800 to 1900 in 50 m steps, using the pilot origin near E 286037, N 4156591 with positive z south. Linear interpolation smooths shoreline details. The playable limits are z 900 and 1800. Scenery extends beyond them for the camera.

Water level, current (0.85 m/s), speed, collision margins, trees and three dock sites are gameplay estimates. The preview omits real structures, islands, hazards, streets and walking access. It uses a visual pack state local to this scene. Before free-roam integration, verify shore access and bridge clearances against the city terrain and transfer control to and from the existing walker at verified landings.

## Regression check

Run Godot 4.7.2 with `--path godot/station_trial --headless --script res://tools/verify_james_river.gd`. The check steers from dock 2 to 3, 2, 1 and 2, packing and relaunching each time. With a graphics device and the outputs folder present it also writes river.png and landing.png.

