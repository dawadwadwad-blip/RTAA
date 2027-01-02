# Powhite and Grove Avenue

This is a local review build in Pilot-West on fix/powhite-compact. It extends Riverside ce27a38 and uses an independent copy of the UA2 cooked scene and imports. A clean Git checkout alone lacks those files. Play-West.cmd sets APPDATA to Pilot-West/profiles and uses the sibling Godot 4.7.2 installation. Main, the approved binary and the Pilot-Roads review build remain separate.

## Try it

Double-click Play-West.cmd. You start heading south. Bear right for Grove Avenue, slow down for the left under the freeway and follow Grove east. Stay on the mainline past the first exit for the VA-195 East ramp toward Downtown.

| PowerShell in Pilot-West | Starting point |
|---|---|
| `.\Play-West.cmd --northbound` | Powhite north before the downtown split. Stay on Powhite for Grove. |
| `.\Play-West.cmd --grove` | Westbound Grove. Take the first right for northbound or cross under the freeway and turn left for southbound. |
| `.\Play-West.cmd --downtown` | Westbound Downtown Expressway. The left branch goes north, the right branch goes south. |
| `.\Play-Riverside.cmd` | Earlier West 30th Street approach on the south bank. |

WASD drives. Right-drag or use the right stick to orbit. The wheel zooms and C restores chase view. The orbit recenters automatically when driving. H shows controls.

Open reports/west/West.html for the side-by-side map and local recordings. MP4s stay on this machine and are excluded by Git. The map compares the original ce27a38 layout and this revision at equal scale. The matched gameplay pairs compare failed first-pass geometry with its repair on the same route. They do not depict the original long ramps.

## Design

The supplied street map is schematic. Grove Avenue is an additional fictional local connection north of the river. The southwest red circle still corresponds to Riverside. The four Grove ramps meet a 61 m extension of the game’s Grove Avenue at two junctions. The original road continues into ways 502782285, 374649608 and 708342773. The extension runs beneath the existing carriageways. The game-space endpoints, local road centerlines and heights are taken from the OSM-derived network, existing ring and local elevation raster. Neither the interchange nor its flyovers claim to reproduce an actual Richmond interchange. No new photography was used.

| Movement | Prior ramp length | Revised ramp length |
|---|---:|---:|
| Downtown to northbound | 500 m | 303 m |
| Northbound to Downtown | 748 m | 532 m |
| Downtown to southbound | 2144 m | 1087 m |
| Southbound to Downtown | 2674 m | 1071 m |

These are ramp centerline lengths. Merge points moved, so the difference is not the distance saved on a fixed trip. The two outer ramps still need room west of the mainline for the right-side merges. Maximum lateral extent measured at matching northing from the southbound centerline falls from 164 m to 44 m. No river alignment, base terrain file or other agent’s worktree was edited. The Grove terrain adjustment operates at runtime within the corridor. The road and barrier meshes and collision use the same generated points. The updated overlay pins the original scene and hashes the changed network and scripts.

## Reproduce

Run from Pilot-West with the local GIS environment, road inputs and original elevation raster available. Re-running the generator produced byte-identical road JSON. The source DEM SHA-256 is A8A351CEA10D84BCCBB9E4807032CEE12D0464CC029AB3E6D1C6B565EB9FB939.

```powershell
$env:APPDATA = "$PWD\profiles"
$py = (Resolve-Path ..\.tools\rva-gis-python\Scripts\python.exe).Path
$godot = (Resolve-Path ..\.tools\godot-4.7.2\*console.exe).Path
& $py tools/powhite.py ../Pilot-Roads/reports/runs/RiversideScratch/dem.tif
& $py tools/road_overlay.py
& $py tools/pin_riverside.py
& $godot --headless --path godot/station_trial --script res://tools/verify_riverside_routes.gd
& $godot --path godot/station_trial --resolution 800x450 --disable-vsync --fixed-fps 15 --script res://tools/road_trial.gd -- '123061030:28,90276702,600023669,-64125,-64036:32' '123061030:28:45,-64129,-64082:29' '-64078:7:19,-65102,-65104:::r,502782285:::r' '-64079:36,-64080:0:5,-64134,253547090:39' '-64036:36:47,-65100,502782285:::r' '502782285,-65101,-64038:26:38' '502782285,-65104,-65103,-64079:45,-64080:0:10' '-64034:31:43,-64127,90276740,253547090:0:12' '-64078:7,-64079,-64080,-64081,-64082' '-64034:12,-64035,-64036,-64037,-64038:0:40'
```

Set DRIVE_DIR to an empty absolute directory before the last command to record fresh JPGs. For real-time timing, omit DRIVE_DIR and replace --fixed-fps 15 with --max-fps 60. No thresholds in road_trial.gd or safety and recovery behavior were changed.

## Evidence and outstanding work

The road checkpoint is 7854807. The prior reports/roads directory records Riverside history only. If rebuilding that south-bank design from scratch, run tools/powhite.py after tools/southside.py and before generating GPS. The private cooked assets and original extraction are required for a full rebuild.

The ten captured drives cover 10.88 km in total with the production controller steered by gas, brake and steering actions. Each drive has its own start. The two continuous mainline samples measure 2.10 km south and 1.97 km north. All ten finished with zero airborne ticks and zero barrier contacts. The largest vertical tick was 0.1164 m on the westbound to northbound route, close to the existing 0.12 m gate. This deserves a manual check at varied speeds. The highest tracking deviation was about 2.53 m at a tight turn. The drive trace is in candidate.txt. The GPS rerun also covers the Riverside movements. All eight western directions and four Riverside routes used the intended ramps, and no interior GPS junction exists on a new western link.

| Priority | Location | Result |
|---|---|---|
| P0 repaired | Westbound VA-195 near x −5356, z −2359 | A parapet displaced the truck onto the wrong branch with 25 contacts. Separated the branches horizontally and matched the common surface through the split. Both routes finished. |
| P0 repaired | Southbound Grove exit near x −5595, z −3455 | The truck dropped off the mainline edge onto the lower deck for five ticks. Moved the exit outward before descent. |
| P0 repaired in design | Flyover above x −5657, z −2372 | A point snapped to the layer below. Refit the flyover and added a check against unintended interior GPS junctions. |
| P1 open | Western corridor | Streaming stalls remain. Check terrain tile build and street attachment separately. Human playtesting, alternate speeds, traffic and approaches beyond the tested segments remain outstanding. |
| P1 open | Other districts | Previous Riverside findings still apply, including the North 21st curb gap, residual elevated south-bank sections, underpass surroundings and untested city connections. No new citywide acceptance is implied. |
| P2 open | Grove and Powhite | Thin scenery, bright terrain, unmarked terminal turns and incorrect district HUD text in some views. Check an alternate route label near the downtown fork. |

Hashes are in data/riverside_manifest.json. The original scene generation is free_drive_f79f3ddfd1a21456. The revised overlay has 41,264 nodes and 44,038 edges.

## Live performance

One uncaptured pass per route on Intel Arc 140V, Godot 4.7.2 OpenGL Compatibility, 800 × 450, VSync off, 60 fps cap. These two samples have different cache conditions. Both finished with no contacts or airborne ticks. Frame time includes work beyond tile attachment.

| Movement | Median | 95th percentile | Worst frame | Longest attachment |
|---|---:|---:|---:|---:|
| Downtown to northbound | 16.7 ms | 38.3 ms | 281.1 ms | 271.0 ms, terrain 153 |
| Southbound to Grove | 16.7 ms | 36.5 ms | 139.1 ms | 103.6 ms, terrain 172 |

Start with neighborhood_terrain_153.scn in a private cache. Profile creation of terrain meshes and collision separately from file I/O, then replay the same routes cold and warm. Recheck deck clearance before shipping any cached terrain. Neither the frame-time data nor the assisted steering runs establish that the western district is finished.
