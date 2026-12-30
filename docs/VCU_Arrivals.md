# VCU Health campus arrivals

This pass uses the existing 87-building Free Drive campus. The script vcu_health_campus.gd reads the local data/vcu_health_campus_buildings.json relative to the project. The new vcu_arrivals.gd adds the Marshall and Clay entrances, West Hospital elevations, two Main Hospital signs and a neighboring historic building. The 8-camera comparison uses data/route_compare_vcu_arrivals.json. No photographs are embedded in the game.

## Reference and registration

The entrance frames use original clockwise footprint edges from the local survey. Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). Widths are in local metres. The stored campus heights are generated values. Projection depths, floor divisions, sign sizes and hidden returns are estimates. These are visual fits without an independent LiDAR survey.

| Reference | Render | Review |
|---|---|---|
| Mapillary 1229171035183490, 20 August 2024, [VCU Gateway history](https://www.news.vcu.edu/article/VCU_breaks_ground_for_Gateway_Building_at_MCV_Hospitals) | Gateway, Valet, Marshall | 52.37 m Marshall front, 46.89 m sill datum. The canopy spans about 31 m and projects 6 m at 5.7 m. Two sliding door groups, curtain wall, glass lift projection and metal stays. The overhead bridge and street geometry were retained. |
| Mapillary 2885756014942420 and 1489894515688780, 18 August 2025 | Critical, Approach | 54.74 m frontage at 47.18 m. Brick base to 13.7 m, buff middle and 10.5 m glass crown. Recessed entry between projecting brick piers. A 13.4 m by 6 m canopy with red fascia makes the emergency entrance visible in play. The neighboring pale building uses an estimated three-tier sash pattern. |
| Mapillary 1232537741853826, 11 November 2024, [VCU Magazine, Winter 2026, West Hospital photographs](https://magazine.vcu.edu/2026-winter/architecturally-speaking/) | Broad, West, Core | Four brick wings with roughly 15 m end faces, vertical piers, individual sash openings, limestone entrance surround and stepped central tower. The roofline starts 64 m above the survey datum with a further 16.4 m modeled crown. Copper seams and the bronze grille are simplified. |
| Existing Main Hospital footprint and campus palette | Core | Replaced solid gold panels with two legible high-level signs. Placement and lettering are estimated. |

## Checks and limits

Run res://tools/verify_vcu_arrivals.gd headlessly at 60 fixed fps. It samples ground every 18 cm or less, from two Gateway door groups to East Marshall and from Critical Care to East Clay. These paths use the survey and metro road collision layers. The pavement extends over a gap in the existing terrain, and the new surfaces have collision. Doors, canopy fixtures and landscaping are visual. No interior, full vehicle route, packaged export or campus-wide walkability claim. Unfinished ground beyond the entrances, older banded facades and distant skyline gaps remain visible.
