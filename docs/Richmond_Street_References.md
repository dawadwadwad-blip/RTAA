# Shockoe Bottom street references

Free Drive uses original façade geometry for the Campbell Building at
1816 East Franklin, Shockoe Center and its annex, Masons’ Hall, and Craig
House. The Virginia Department of Historic Resources street photos informed
the masonry, windows, signs, porch details and roof shapes. The granite
setts use a stone paving material based on the paving visible outside 1816,
applied within the 18th–19th Street block. The endpoints, dimensions and
colours are artistic estimates fitted to the saved GIS.

- [Shockoe Valley and Tobacco Row Historic District](https://www.dhr.virginia.gov/historic-registers/127-0344/).
  1816 and 1900 East Franklin Street, Craig House and Tobacco Row photos by
  Calder Loth, 2020 and 2024.
- [Masons’ Hall](https://www.dhr.virginia.gov/historic-registers/127-0019/).
  Calder Loth's 2025 exterior photo shows the cupola, pediment, shutters and
  entry stair.
- [KartaView public photo API](https://kartaview.org/doc/photos).
  Coverage queries returned nearby sequences, with sparse coverage around the
  interior streets. The models use the historic register photos as references.

## North 18th and East Franklin

Two southbound captures by **echostorm** on **November 11, 2024** guided the
red crossing with pale borders, double yellow centerline, brick-colored walks,
paired dark lanterns, green street blades, overhead utility lines and three storefront treatments.
The red-painted frontage and the cream-painted shop with a dark projecting
awning are visible across the crossing. The game fits these observations to
the saved road junction and building footprints. Pole positions, façade
dimensions, paver bond and finishes are estimates. The source frames remain
on Mapillary. [Crossing view](https://www.mapillary.com/app/?pKey=714232301387829)
and [view down 18th](https://www.mapillary.com/app/?pKey=1364187411546582).

The awning-side brick apron wraps the corner to cover an exposed strip of
aerial-textured ground. The street-facing storefront uses a 30 cm window
recess and a doorway threshold fitted to the cooked walk. On the Main
Street side, the double yellow lines begin 3 m past the crossing's pale
border. The setback and window proportions are estimates from the two views.

The two black lanterns share a stepped head built from the silhouette in the
crossing frame. The five trees share the existing maple with varied width and
height. The parked sedan reuses the original RVA East Main street dressing
and represents one of the curbside cars in the second frame. The car model
and placement are representative. The 19th Street return of Shockoe Center
uses the door surround, lintels and window grilles visible in Calder Loth's
1900 East Franklin photo. The opening sizes are estimates fitted to the
saved shell. [Virginia DHR photo collection](https://www.dhr.virginia.gov/historic-registers/127-0344/).

## North 19th and East Franklin

Calder Loth's 1900 East Franklin view also shows a brick walk wrapping Shockoe
Center, a slim projected cornice, downspouts, faded red-painted masonry, painted
crossing lines, and a wood utility pole with a cross-arm and streetlight. The
walk now reaches the curb on both elevations. The two-line crossing and two
curb ramps are fitted to the north leg; their position, widths, grades and
marking condition are estimates. The brick walk at the Campbell Building follows
the pavement in Loth's 1816 East Franklin photo.
[Virginia DHR photo collection](https://www.dhr.virginia.gov/historic-registers/127-0344/).

The 2025 Virginia DHR survey records the former Cellomark factory at
1822 East Franklin as a single-story brick building with a concrete-capped
parapet and aluminum glazing in the old openings on both streets. It records a
wood storefront assembly and a decorative horizontal brick panel at the former
Robelen shop at 14 North 19th. The game fits these details to the saved building
shells. What appears in each bay, the opening proportions, and the concrete
apron geometry are modeled estimates. [Virginia DHR nomination, Section 7, page 10](https://www.dhr.virginia.gov/wp-content/uploads/2023/03/127-8182_ShockoeValley_HD_Boundary_Increase_2025_NRHP_nomination_FINAL.pdf).

## North 20th and East Franklin

The Virginia DHR survey describes the former Metzger storage building at
2000 East Franklin as a brick building erected in 1940 and remodeled in
1957. The North 20th wall retains arched openings and has the main entrance
from the later remodel. The Franklin elevation has a flat cornice panel
and aluminum glazing. Free Drive models these details with local brick
and concrete materials. The bay count, opening dimensions, and pavement
layout are estimates fitted to the saved shell and road.
[Virginia DHR nomination, Section 7, page 11](https://www.dhr.virginia.gov/wp-content/uploads/2023/03/127-8182_ShockoeValley_HD_Boundary_Increase_2025_NRHP_nomination_FINAL.pdf).

## Materials shipped with Free Drive

These five materials are by ambientCG and released under CC0 1.0. The game
includes the 1K JPG color, OpenGL normal and roughness maps. Each texture is
shared between streamed cells and ships inside the local game pack.
[ambientCG license](https://docs.ambientcg.com/license/).

| Material | Use in Richmond | Source |
| --- | --- | --- |
| Asphalt 033 | Granular asphalt on East Main and the connecting streets | [ambientCG](https://ambientcg.com/view?id=Asphalt033) |
| Bricks 097 | Weathered industrial masonry on the Campbell Building and Shockoe warehouses | [ambientCG](https://ambientcg.com/view?id=Bricks097) |
| Concrete 025 | Aggregate on concrete sidewalks, curbs, and the ramps at 19th | [ambientCG](https://ambientcg.com/view?id=Concrete025) |
| Paving Stones 005 | Granite-sett appearance on East Franklin between 18th and 19th | [ambientCG](https://ambientcg.com/view?id=PavingStones005) |
| Paving Stones 052 | Herringbone paving tinted red for the crossing and walks on 18th | [ambientCG](https://ambientcg.com/view?id=PavingStones052) |

The 1K **Kloofendal 48d Partly Cloudy (Pure Sky)** panorama supplies daylight
and reflections throughout Free Drive. Greg Zaal photographed the sky and
Jarod Guest prepared the sky-only version. This is a CC0 lighting asset.
[Poly Haven](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky).

Ground-floor display windows on 18th use Philip Modin's CC0 **Phone Shop**
panorama for a view that changes with the angle of the glass. This gives the
windows depth without modeling a full interior. Shop contents are illustrative.
[Poly Haven](https://polyhaven.com/a/phone_shop).

Innerscene's CC0 **Maple street tree, detailed leaves** supplies the sidewalk
trees on 18th. The local model batches the original 625 meshes into four
material surfaces, thins and tints the foliage for November, and shares one
mesh across the block. The captures show deciduous street trees. Their
species, heights and individual positions are estimates.
[Innerscene](https://www.innerscene.com/tools/library/3d-parts/maple-street-tree-detailed-leaves-006cddf4).

To rebuild, install `pyproj` alongside the existing GIS cook dependencies.
Import the local textures with `godot --headless --path godot/station_trial --import`.
Run `tools/prepare_richmond_free_drive.py`, then
`res://tools/assemble_free_drive.gd` using the build steps in
[Offline Richmond Free Drive](Richmond_Offline_Free_Drive.md). The list of
reviewed walls and the granite block are in
`data/richmond_free_drive.json`. The cook matches them to the pinned
building and road snapshots. Rebuilding uses local GIS inputs.

## Shockoe Bottom aerial comparison references

Five user-supplied oblique screenshots show the same district at different
scales and bearings. The visible map credits include TomTom, OpenStreetMap
and Vexcel Imaging. Use these views for qualitative comparison with the
existing Godot scene. Keep the source screenshots in their original locations.

| Screenshot | What to compare in Godot |
| --- | --- |
| `shockoe 4.png` | Station tower and train shed, the curve of the elevated rail, the red-roofed corner near the market, and roof breaks around Masons' Hall. |
| `shockoe3.png` | Opposite view of the station and market blocks. Compare narrow storefront bays, rear additions, and open lots behind the street frontage. |
| `shockoe 1.png` and `shockoe2.png` | District overview. Compare the station, viaduct, Poe Museum and Virginia Holocaust Museum as orientation anchors. Check where tight street walls give way to parking and the rail corridor. |
| `shokoe 3.png` | Main Street close view near the Poe Museum and Station 2. Compare the museum tree canopy, individual roof breaks and the gap between taller warehouse blocks and lower frontage. |

Use the angles to check relative massing, parapets, roof setbacks and gaps
between buildings. Take dimensions from project GIS or independently
registered sources. Street-level images still supply evidence for window
spacing, doors and storefront trim.

## 2101 E Broad Street and North 21st Street

The user supplied two July 2023 corner views labeled 2101 E Broad St
and one August 2021 return view labeled 214 N 21st St. They show the
same brick-and-metal block mapped as `osm/way/252837453` in the pilot
and named 2001 East Apartments in its cached OSM tags. The images
show the dark standing-seam upper story turning both corners, a
small glazed corner entrance and vertical breaks along Broad Street.

The Godot treatment uses all-new geometry, local brick and glass
materials, the mapped shell and existing terrain. The five fitted
upper openings remain tied to the cached Mapillary pair. The visual
references informed the two adjoining wall treatments. Module heights,
positions and spans are inferred. The user-supplied Google screenshots
remain local visual references and contribute no texture pixels to the
project or build.
