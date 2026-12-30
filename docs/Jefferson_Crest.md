# Jefferson Park crest

The Free Drive layer in tools/jefferson_crest.gd adds 13 Princess Anne fronts and five on Mosby. It streams with three Church Hill building cells and leaves the cooked buildings, collision, park paths and saves intact. Porches and stairs are visual geometry. Use data/route_compare_crest.json with capture_route_compare.gd for the eight views.

## Registration and estimates

Except for the corner house, the LOTS table stores each street edge in local XZ metres, a rounded grade from 3DEP and the approximate upper Y sampled from the existing shell mesh. Endpoints include small allowances at irregular faces. Shell elevations are generated values. No independent LiDAR roof fit was available for this pass. Width is the distance between endpoints. The script divides the space from deck to cornice into two equal stories with a 0.30 m trim allowance.

| Front | Width | Grade to eave | Approximate peak | Projection |
|---|---:|---:|---:|---|
| 1926 | 8.02 m | 7.76 m | 9.11 m | 1.91 m porch, 3.4 m clear to fascia |
| 2002 | 8.23 m straight frontage plus corner | 9.42 m | 12.17 m | 4.81 m bow, 1.08 m forward, 2.66 m porch |
| 2008 | 6.55 m | 8.52 m | 11.17 m | 3.41 m bay, 1.47 m deep |
| 2010 | 5.80 m | 8.52 m | 11.17 m | 3.02 m bay, 1.31 m deep |
| 507 / 509 | 5.88 / 6.01 m | 6.87 / 6.95 m | 8.22 / 8.30 m | 1.91 m porch |
| 513 | 5.81 m | 10 m | 10 m | 2.85 m deck on piers |

## Street references and review

[Virginia DHR Union Hill nomination](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0815_Union_Hill_HD_2002_Final_Nomination.pdf#page=55), inventory entries 0286–0294, 0404–0405 and 0242–0243 support roof forms, bays, porches and address sequence. The inventory calls the corner 2000. The OpenStreetMap footprint 753714185 uses 2002. Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). Mapillary views below date to 11 September 2024. No imagery is distributed with the game.

| Mapillary ID | Godot view | Visible features and limits |
|---|---|---|
| 1059220655684807 | Watkins / Park | Two shed dormers, wide divided sash, red brick and pale porch. 1922 has paired pediments and a pale east return. The photograph gives limited evidence west of 1922. |
| 1761909344546856 and 440845038544429 | Corner | Paired porch posts, corner turn, front bow and side gable. The polygonal bow approximates the rounded face. See the dedicated corner review below for the subsequent revision. |
| 1523010315251173 and 1263973064947018 | Porches | Red bay with spindle frieze, then buff facade with two stone arches. Turret and dormer detail simplified. |
| 1260347368727220 | East | Three raised porches and the cone at 2012. Tree cover limits trim and bay estimates. |
| 453233450638531 and 1773554260053763 | Mosby / North | Two setback houses above the slope and a much taller stair at 513. Grade and pier spacing estimated. 517 and 519 are partly obscured. |

West is a contextual reconstruction. The individual 1910–1920 openings, some side windows, hidden roofs, colors and rear elevations have no precise photo match. No measured resemblance approval. Existing bright terrain, gaps beyond this row and distant plain shells remain visible.

The local jp_walk_check.gd round trip on the existing park stairs reported zero airborne ticks in both directions and minimum camera arm 3.447 m. This checks the park route only. The local assets gate reported the format string in assemble_free_drive.gd as a missing literal path. All three resolved corridor scripts exist. No checker changes or baseline updates.

## 2000 / 2002 Princess Anne corner

The three user-supplied April 2026 views show a single corner building. Use tools/princess_anne_corner.gd and data/route_compare_princess_anne.json. The 44.70 m reference grade and 54.60 m shell top are unchanged. The porch deck is 1.18 m above reference grade, the beam center 4.94 m and the upper sash sills 5.68�5.83 m. The 5.08 m porch radius, 1.23 m balcony depth and roof pitches are estimates. The first three comparison frames use the same camera locations with wider framing for the roof. The stairs frame retains the original camera.

| April reference | Render | Feature check |
|---|---|---|
| 3690.jpg | Anne and Steps | Entrance at right, broad brick steps with stepped cheeks, lattice under the deck, paired tapered columns on piers, three sash faces below the front gable and paired attic panes. The bay is faceted and the lattice pattern simplified. |
| 3689.jpg | Mosby | Projecting rear bay, chimney, side entry under a shallow balcony, two porch levels at the back and a side gable. The rear screen and openings behind shrubs are uncertain. |
| 3688.jpg | Bend | Curved porch fascia and rail continue around the corner. The front and side gables are separate projections. The arched opening has a radial fan and three glazed panels. |

The model retains the shell behind the new surfaces. The upper roof and hidden junctions are visual estimates without an independent survey. No tree, driveway, garage, street furniture, landscaping or collision changes in this revision.
