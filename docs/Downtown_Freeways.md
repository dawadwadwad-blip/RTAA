# Downtown freeways in Free Drive

The local metro scene uses 117 freeway and ramp ways. These include I-95 through Shockoe and across the James, VA-195 through downtown, and the short I-195 connections at the western edge. The 14 added OSM ways close the northern I-95 mainline gaps. The new mainline and ramp meshes replace the three station preview road surfaces only in Free Drive. Bellwood rail remains in the streamed station layer.

## Rebuild

Use Godot 4.7.2 with the project at `godot/station_trial`. Run `res://tools/export_metro_profiles.gd` headlessly, then run `tools/build_metro_drive.py` from the repository with the local GIS Python environment. Keep the original route files and offline GIS cache. The generated `data/metro_drive.json` is shared by the detailed corridors and surface streets. The assembly script includes the freeway nodes when this file is present.

## Checks

Run the following Godot scripts using `--headless --fixed-fps 30 --script`. Check the exit status of each run.

- `res://tools/verify_freeways.gd` drives I-95 in both directions and all four direct movements between I-95 and VA-195. Each route uses continuous gas and steering input.
- `res://tools/verify_metro_drive.gd` checks tire contact along the expanded roads, the original surveyed elevations, and short input drives.
- `res://tools/verify_metro_crossings.gd` checks Broad over I-95 and the Mayo crossing to Hull Street.

## Limits

The 72 modeled crossings use centerline elevations and OSM layers. The river deck, the parallel decks near Virginia Street, and the northbound merge have estimated profiles. Elevation differences between road surfaces exclude the thickness of the structure above. Signs and lamp positions are illustrative. The checks do not drive every local exit or verify every lane. Review the fixed cameras in `outputs/freeway-views.json` with `capture_route_compare.gd` for the station approach and the downtown stack.
