# East End aerial references and Broad Street crossing

The owner supplied four oblique views on December 28, 2026. Use them as visual checks on layout and silhouette. Keep verified street photos as the source for facade details. Perspective, terrain exaggeration and reconstruction artifacts make these views unsuitable for extracting heights.

| Source in chat | What to check in the model |
| --- | --- |
| image(20261228-234041).webp | Jefferson Park's open slope and curved paths at the diagonal street, tree cover around St. John's, the smaller Patrick Henry Park across the street, and narrow attached roof groups along the grid. |
| image(20261228-234143).webp | The change from the canal and long warehouse roofs to smaller residential blocks uphill. Keep the tree-lined bluff and open rail corridor visible between them. |
| image(20261228-234205).webp | Check the opposite skyline against the white cylindrical tank, the diagonal approach to Jefferson Park, and the distinct open slopes of Libby Hill and Chimborazo. |
| image(20261228-234307).webp | Broad crosses above I-95 at the bottom of the frame. The two rail approaches go over Broad farther toward Shockoe. Keep the long dark station shed, parking lots, and curved interstate as separate features. |

## Broad Street over I-95

The main free-drive scene builds both corridors at load time. In metro_network.gd the modeled deck runs from 26.000 m to 33.512 m over roughly 164 m toward downtown. The endpoints come from data/metro_drive.json. The constant slope between them is a gameplay choice. The steeper climb from the Shockoe low point is separate. The old westbound profile ended way 653848524 at 30.94 m while the next way started at 33.512 m. The eastbound approach also had a short reverse slope.

Run Godot headless from godot/station_trial with --fixed-fps 60 --script res://tools/verify_broad_grade.gd to sample the loaded road collision against the plane. Run res://tools/verify_metro_crossings.gd for vehicle traversal including ramp splits and the freeway below. The ray test measures pavement height. The driving test measures body motion per physics tick, including normal travel on slopes.

Godot 4.7.2 headless verification on December 28 passed 1,995 collision samples at approximately 0.5 m intervals with lateral offsets of 0 and +/-0.85 m. Maximum residual was below 0.001 m. All ten vehicle routes finished with zero failures, including both directions on Broad, the exit merge and I-95 beneath. Both tests returned 0. The test environment reported a log directory error and the ray test reported an ObjectDB warning on shutdown. No visual ride review or new survey was performed.

## Roof screen

Use the graphical renderer for tools/east_roof_check.gd. Headless mode misses instanced roofs. Then run tools/audit_east_roofs.py using the GIS environment. The outputs folder contains East_End_roof_audit.csv and east_*.jpg. Fog and exposure were adjusted for inspection. No gameplay assets changed.

Sampling was centered within 180 m of (160, 0) in local XZ. The audit takes the highest included mesh intersection on a 1.5 m grid inset 0.7 m from each outer footprint with at least 40 square meters remaining and 85% coverage. It samples loaded geometry at one camera distance, including instanced pieces. It cannot distinguish a simplified distant model from missing source geometry or detect all narrow features. Terrain, trees, other meshes and registration offsets can affect samples. Roof tags are local OSM leads. Confirm pitch, orientation and ridge heights against registered imagery and elevation data before editing. The 102 qualifying footprints include 29 priority silhouette checks and 35 single-slope checks.

The station shed has a shallow gable and ridge strip. The prominent missing element in the aerial view is the pair of elevated rail approaches across Broad. The church has intersecting gables and a steeple. The grounds and neighboring park lack the aerial's mature canopy in the review views.

## First roof batch

The 15 reviewed sites are in data/east_roof_profiles.json. Run tools/author_east_roofs.py from the repository root in the GIS environment to regenerate, then bake_ch_photo.gd and verify_east_roofs.gd. Capture with east_roof_check.gd -- --profiles using OpenGL, then run tools/audit_east_roofs.py. Preserve the initial East_End_roof_before.csv for comparison.

Thirteen profiles use class 6 NOAA cross sections from 20250214_7791_32SW and 20250301_7791_32NW. The knots in the authoring script are hand fits to median elevations by depth. Detailed houses retain their modeled front cornice elevations. 2401 and 2421 East Grace have lower rear volumes. The hip and cupola at 2600 East Grace and the stepped end at 2518 use estimated proportions from street photos. The latter still needs ridge evidence. The eastern 32NE and 32SE tiles were unavailable. Eight new shells retain plain walls.

The 294 previous sites retained their review state. The bake has 302 sites, 93 chunks, no omissions. Checked 106 primary roof faces against three visual levels and convex hulls at 0.1 mm vertex tolerance. Decorative caps, cupola, parapets and chimneys are visual only. The same 102 sampled sites fell from 91 to 77 mostly level tops. No on-foot traversal test. See outputs/East_End_roof_progress.csv for individual sources and remaining candidates.

## East End finishes, canopy and station approaches

Run tools/sample_east_finishes.py with the GIS Python from the repository root. Run bake_ch_photo.gd headless and bake_east_scenery.gd with the OpenGL compatibility renderer from the station_trial project. The latter needs a graphical device to serialize the MultiMesh buffers. FreeDrive loads assets/east_scenery.scn outside base-map-only mode.

Of 77 verified sites with usable inset aerial samples, 73 received tint inputs. Four explicit or street-photo colors take precedence. These are relative colors, with no claim about roofing material or age. Plain unreviewed shells remain plain. The 15 custom profiles passed verify_east_roofs.gd across 106 faces.

75 Church Hill crown locations come from NOAA high vegetation peaks and 22 Jefferson Park locations from the local orthophoto. Crown proportions are approximate. The trees are visual and use no collision. The slope grass shader now accounts for compatibility renderer color space. The terrain test checks all 97 trunk positions against streamed terrain.

Both northern rail approaches follow estimated curves between the existing Main Street Station shed and the north embankment. Heights and 32 support positions are modeled estimates. The tracks are static and stop at the station end. verify_east_rails.gd found 6.25 m minimum modeled girder clearance among 114 hits over Broad and no pier center on a sampled road. verify_metro_crossings.gd passed 10 driving routes. These checks cover the local game geometry only.

Use capture_east_finishes.gd in OpenGL for diagnostic views with fixed exposure and fog disabled. Optional shot names after -- select individual views such as park, john, yard, tracks and bridge.
