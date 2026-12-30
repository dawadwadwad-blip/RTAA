RVA Aggressive Altruism | East Main offline GIS package

Open the dressed scene
----------------------
1. Extract the ZIP directly into your RTAA-EastMain source folder, the
   folder containing requirements-gis.txt, tools and godot. This package
   matches the codex/rva-gis-east-main-dressing branch at e20c2f1.
2. In Godot 4.7.2 Standard, import godot/station_trial/project.godot
   and let the editor import its assets.
3. In the Godot FileSystem panel, open
   res://assets/rva_gis/pilot/east_main_night_shift.tscn
   and press F6 to run that scene. Start near 21st Street, press E to
   arm the striper and drive west through the amber and green cones.
   WASD or arrows drive, R resets, C cycles views and F2 toggles Low.

The scenes are already assembled. The package includes the matching
GIS snapshot, building and station GLBs, elevated deck files, street
surfaces and storefront dressing. Python, Blender and live GIS
downloads are unnecessary for opening the supplied scenes.

Working with the GIS inputs
---------------------------
- outputs/rva_gis contains the terrain, aerial images, roads, buildings
  and their manifest for the Shockoe and Church Hill pilot.
- outputs/station-decks, outputs/rva_gis_east_main and
  outputs/rva_east_main_dressing hold the prepared inputs to reassemble
  the scene in Godot. Follow the matching branch's build notes under
  Streamed GIS survey in docs/Godot_Station_Trial.md.
- godot/station_trial/assets/rva_gis contains the matched building
  and station meshes and the assembled survey and Night Shift scenes.
  The separate richmond_gis_pilot.tscn is the survey view.
- The street photo collector is a separate visual reference tool.

Editor download
https://godotengine.org/download/archive/4.7.2-stable/

Data credits
Vectors: © OpenStreetMap contributors, ODbL 1.0.
https://www.openstreetmap.org/copyright
Elevation: USGS 3D Elevation Program (3DEP), The National Map.
Aerial imagery: USDA National Agriculture Imagery Program (NAIP),
via USGS The National Map.
The included manifests record source details, coordinates and hashes.
