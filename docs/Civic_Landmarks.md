# Richmond civic landmarks

Free Drive builds these exteriors from the three named records in data/vcu_health_campus_buildings.json. The campus loader counts them once and skips the generic shells. All geometry is procedural and offline. Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).

## Registration and evidence

The local X axis follows Broad southeast. Placement uses the bounding center and average height of each mapped footprint. Heights below are approximate absolute elevations from [NOAA tile 20250214_7792_11NE](https://noaa-nos-coastal-lidar-pds.s3.amazonaws.com/laz/geoid18/14835/20250214_7792_11NE.copc.laz), sampled in the project frame with east origin 286036.806 m and north origin 4156591.391 m. Allow for grade and datum differences. Wall openings, ornament, obscured elevations and stairs were estimated from photographs and repetitive bays.

| Landmark and reference | Camera | Review |
|---|---|---|
| [Virginia State Capitol](https://www.dhr.virginia.gov/historic-registers/127-0002/) | Portico, Capitol, Square | Six columns on the front, recessed porch and paired wings. Ridge near 73 m and wing roofs near 64 m. Steps have a smooth collision ramp. Flags are simplified. |
| [Old City Hall](https://architecturerichmond.com/inventory/old-city-hall/) and supplied 3709.jpg at N 10th | Granite, Clock | Northwest tower near 104 m. The photo guides the gabled dials, triple openings, projecting balcony, banded corner shafts and slate spire. The clock is static. Masonry courses and tracery are simplified. |
| [Richmond City Hall](https://architecturerichmond.com/inventory/richmond-city-hall/) | Broad, Tower, Skyline | The tower occupies about 34 by 57 m above the broader podium. The observation roof is near 134 m, mechanical enclosure near 142 m. Podium treatment and lettering are estimates. |

## Integration checks

Run tools/verify_civic_landmarks.gd in Godot headless from godot/station_trial. It checks the three solid cores and tests the portico landing before and after unloading the original Shockoe tile. The current tile has 223 triangles from a second Capitol extrusion. Only the loaded instance is filtered, including its collision shape. Recheck the tile name, mesh path and extent after GIS regeneration. Hospital regression coverage is in tools/verify_vcu_arrivals.gd.

Use tools/capture_route_compare.gd with data/route_compare_civic_landmarks.json for eight repeatable views. These are exterior models with simplified collision. Surrounding terrain, street furniture and placeholder blocks remain separate work.

## Old City Hall scale revision

The February 2025 returns at 80–87 m elevation place the tower center near local (−24.13, −18.29). The shaft measures about 7.5 m across, with wider projecting ledges. The prior 8.7 m width made the upper tower look squat. The new 7.55 m shaft retains the tip at about 104 m elevation. Local ledges follow clusters near 55.8, 62.6, 68.4, 76.8, 82.8 and 88.3 m. The bracketed balcony moves from 24.72 to 27.95 m above the model datum. The supplied 3709.jpg guided the window groupings, trim and dormers. The stone joints and static dials are stylized.

Use data/route_compare_old_city_hall.json at 1920×1080. The optional shift is expressed as a fraction of the near plane size in capture_route_compare.gd. For the portrait comparisons crop to 864×1080 at x=472 for Tenth and x=528 otherwise. Camera shift is confined to the comparison tool. The first view approximates the supplied photo and the remaining views show the side, clock and approach. The in-game camera is unchanged.

## Downtown finish study

Use data/route_compare_downtown_finishes.json with capture_route_compare.gd at 1600×900 in GL Compatibility. The 14 views share the same cameras, sun and lens settings between builds. The first three comparison images use identical 720×900 portrait crops from each render. Source and scale notes above and in [VCU arrivals](VCU_Arrivals.md) still apply. No changes to footprint, main roof heights or story spacing.

The shared downtown materials use the offline Concrete025 and Bricks097 textures already in shockoe_materials. Godot projects surface grain and relief in metres. Mortar lines fade at long range. Flat wall normals keep the panel grid straight on short segments. Window reflections use the viewing angle and sky direction. They do not reproduce nearby buildings. Custom material overrides are scoped to the civic and campus assemblies. The existing Church Hill assets and global lighting stay unchanged.

| Source | Render | Detail review |
|---|---|---|
| Supplied photo 3709.jpg and Old City Hall reference above | 00–03 | Course joints on gray granite, lighter cut stone, shadowed window sides, layered pointed arches, ringed clocks and roof seams. Estimated 0.79 × 0.305 m stone module. The face of each window sits behind the outer trim. Decorative carving, clock numerals and copper ornament remain simplified. |
| Virginia DHR Capitol view above | 04–05 | Sills, cornice layers, volutes and column bases read separately. The recessed panels beneath the portico use estimated spacing. Broad sunny views still wash out some light trim. |
| Architecture Richmond modern tower above | 06–07 | Recessed glazing, floor lips and stepped vertical strips. Podium and hidden returns are estimates. |
| Gateway and Critical Care Mapillary views in VCU arrivals | 08–09, 13 | Darker divided blue glazing, door stiles, deeper transoms, warm brick and stone sills. Distant campus ribbons use estimated 1.72 m pane spacing. |
| West Hospital references in VCU arrivals | 10–12 | Brick texture, lower window shadows, sill projections and copper cap. The campus silhouettes outside those primary frontages retain simplified massing. |

Street trees on the immediate Broad Street approach use the existing detailed maple at the original tree pits. The trees are artistic context, with no change to road or pedestrian collision. The neighboring blocks, unfinished terrain and distant road gaps are outside the building finish study.

## Old City Hall replacement exterior

The dedicated old_city_hall.gd replaces the prior civic builder for this building only. The new shell inherits the same footprint frame and the raw local datum of 48.85 m. The photos are supplied street views 3709.jpg and 3711.jpg, dates unknown. Fit the tower and turret against both corners using data/route_compare_old_hall_remake.json. Photographs are reference only. No external images are loaded at runtime.

The 54.96 × 41.10 m core steps forward by up to 0.66 m at the end bays, compared with the approximately 56 × 44 m mapped envelope. The three main levels end at 7, 13.8 and 19.55 m above datum. The slate roof rises from 19.41 to 26.1 m. Major gables rise to 30–31 m and the central skylight to 33 m. The northwest tower remains 7.56 m square with a roughly 55 m tip above datum. The northeast, southeast and southwest corners use the same estimated 3.3 m diameter turret and 34 m cap. The west balcony view and tower setbacks follow the two photos and the previously cited point cloud. Sash depths, carving sizes, dormer returns, tree locations and hidden sections are estimates.

| Reference | View | Feature review |
|---|---|---|
| 3711.jpg | CapitolCorner and CapitolNear | The west wall runs from the clock tower past two smaller dormers and the central gable to a round projecting turret. The wide gables have recessed paired windows above the three-light group. Roof returns meet the long slope. Trees frame the lower entrance. The photo lens, seasonal foliage and adjacent blocks differ. |
| 3709.jpg | 00_Tenth, 01_Broad and 02_Detail | Separate tapered corner piers, bracketed stone balcony about 6 m across by 1.5 m deep, three pointed windows, deep belfry arch and four dial gables. The upper shaft and spire read against the sky. Clock markings are simplified and static. |
| Survey and oblique context | 03_Granite and Roof | The south and east sides repeat the photographed vocabulary where detail is obscured. The inner roof and opposite corners are inferred. Adjacent terrain beyond the block is incomplete. |

The sidewalk and road infill on 10th follow sampled surfaces at Broad and Capitol. The pavement is visual geometry plus a layer 17 concave collider. verify_old_hall_approaches.gd probes five lines at 401 points each. It flags misses and steps above 0.17 m. These probes check ground continuity, not full traffic behavior or interiors. Run verify_civic_landmarks.gd separately for core and Capitol tile checks.

## Tower and roof profile revision

This revision supersedes the shaft and corner dimensions in the previous study. Use data/route_compare_old_hall_profile.json with capture_route_compare.gd at 1600 × 900. Each previous and revised pair uses the same position, field of view, shift and lighting. The Tenth view is wider than the earlier seven-view study to keep the tip in frame.

| Evidence | View | Result |
|---|---|---|
| User photo 3711.jpg | CapitolCorner, CapitolNear | Estimated visible tower height to width is about 5:1 in the photo. Narrowed the nominal shaft from 7.56 to 6.80 m, retained the footprint center and added stone returns where it meets the wings. The corner gable now rises 5.91 m over a half span of 3.20 m, approximately 62 degrees versus 50 previously. |
| User photo 3709.jpg | 00_Tenth, 01_Broad, 02_Detail | Main upper windows stay aligned with the eaves. Raised the belfry arch and clock stage by 1.45 m. The main slate spire rises 18.12 m from its eaves, with two levels of vents. The finial reaches about 59.7 m above the model datum. This is a silhouette adjustment, about 4.6 m above the highest point return relative to the same datum. |
| [Architecture Richmond inventory](https://architecturerichmond.com/inventory/old-city-hall/) and [aerial photograph](https://architecturerichmond.com/wp-content/uploads/2012/04/img_36811.jpg) | Aerial, ClockAerial, Roof | Changed the 11th and Broad corner from the repeated conical form to a square slate pyramid with vents. Tip about 39.9 m above datum, close to the northeast survey maximum of 88.56 m elevation. The two round turret caps have different heights. Copper decoration and roof penetrations are approximate. |

The main mansard now rises 6.69 m over a 3.54 m run (62 degrees). The smaller dormers rise 3.99 m over 1.57 m (69 degrees). The lower building and grades remain fixed. The tower collider uses the revised width independently of the render transform. The surface details and spire are exterior scenery. The portrait photo comparisons use approximate camera matches. The surrounding buildings and vegetation differ from the supplied photos.

## Bank Street visitor entrance and Capitol grounds

The [Capitol Police visitor page](https://dcp.virginia.gov/visiting-the-capitol.asp) and [General Assembly guide](https://publications.virginiageneralassembly.gov/download_publication/108) inform the street location. The supplied April 2026 street views 3712 and 3713 guide the limestone pavilion, column spacing, dark bollards, sign and splayed retaining walls. Aerial 3714 guides the curved brick promenade, circular junction and walk to the stairs. The site uses the project road intersection (-1169.7, -774.2), existing terrain collision and a grade cross-check against [NOAA lidar tile 7792 11NE](https://noaa-nos-coastal-lidar-pds.s3.amazonaws.com/laz/geoid18/14835/20250214_7792_11NE.copc.laz). The 35.65 m sill uses the game datum. The Capitol center is about 120 m from the sill in plan. The hill remains part of the streamed terrain.

Walk through the visitor entrance on foot. The threshold shifts the player and fall recovery point vertically into a separate, enclosed level 75 m below the exterior coordinates. This implementation offset keeps terrain collisions intact. The route climbs 15.86 m and reaches a hall under the Capitol footprint. Return through the Bank Street threshold. The upper ceremonial doors are scenery. The hall, blast doors, lighting and ramp are fictional, with no surveyed interior plan.

Use data/route_compare_capitol_passage.json with capture_route_compare.gd for the exterior, aerial and interior views. Run tools/verify_capitol_passage.gd at 60 fixed fps for the centerline walk in both directions and tools/verify_civic_landmarks.gd for collision and reload checks.

Photo review of the six captures confirmed a low pavilion and visible grass slope in the oblique view, with the long setback clearer from overhead. The path bends, planting density and stone courses are approximate. The surrounding aerial imagery still looks bright at the landscape boundary. Both walking directions and the landmark reload check passed.

### Imperial hall and galleries

The existing game facade defines this fictional plan. The central envelope is 27 by 35 m, centered 2 m behind the site axis, with a double-height central aisle and a walkable second floor 6.82 m above the portico. The 18 by 24.6 m single-story wings sit 28.6 m to either side. Both builders use capitol_plan.gd for the exposed main and wing sashes. Window centers are 6.42 and 13.24 m above grade in the core and 7.30 m in the wings. The links each have one front sash at 6 m. Removed former sashes inside the connections. Daylight panes are opaque. The underground offset remains in use, and the tunnel ends at the inner portico door axis. The ceremonial rear doors are decorative.

Reviewed Hall, Gallery, Canopy, Steps, Marble, Wing and Vault in Godot. The revised material pass retains detail in the capitals, laurel busts and compass inlay. This is a model alignment check, with no claim to replicate historic room uses or real statues. Full Free Drive and isolated verify_capitol_passage runs passed the entrance round trip, both wing crossings and both stair ascents and descents. verify_civic_landmarks passed the core and portico reload checks.

## Richmond City Hall street frontage study

Use data/route_compare_city_front.json for Entry, Broad and Tower. This is an estimated treatment of the existing 61.5 × 76 m podium, pending current street photography. The tower, building collider and 51.82 m model datum are unchanged. Glazing divisions, three door pairs, pulls, stone jambs and the 15.65 m canopy are design estimates. Doors are scenery.

Free Drive downward rays at seven offsets from −28 to +28 m across the frontage originally missed at local depths 38 through 50 m. At 53 m they measured 51.7 to 50.9 m. The new plaza falls 1.4 percent across the frontage. Repeat probes hit at every sampled location from 38 through 53 m in 3 m steps. The separate gap at 65 m beyond the road and the existing freestanding pier visible in Broad remain unresolved. Civic reload checks passed. Photo resemblance and player traversal remain unverified.

## East Broad, Ninth to Twelfth • facade studies

Use data/route_compare_broad_civic.json. The five Free Drive cameras cover the four buildings and the long eastbound view. Footprints, grade and heights below come from data/vcu_health_campus_buildings.json. Dimensions in metres are approximate frontage × existing shell height above mean grade. The new panels are visual only.

| View | Size | Evidence and remaining work |
|---|---|---|
| Assembly | 82 × 52.6 | [Gilbane](https://www.gilbaneco.com/projects/general-assembly-building-of-virginia/) describes the civic base and stepped massing. Estimated piers, cornices and window divisions. The tower still lacks setbacks and the historic return. |
| Children | 72 × 44.8 | [HKS](https://hks-staging.netlify.app/our-news/articles/a-life-changing-outpatient-childrens-pavilion-at-childrens-hospital-of-richmond-at-vcu/) describes reflective curtain walls. Alternating blue panes and metal framing are approximate. Retained the 11-level GIS shell despite the published 15 stories. |
| Henry | 67 × 17.3 | [Virginia DHR nomination](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0188_VirginiaStateLibrary_2005_final_nomination.pdf), section 7 p. 3. Limestone piers, dark steel divisions, metal spandrels and abbreviated north inscription. Roof setbacks omitted. |
| Clinic | 28 × 49 | Sanger Hall. Estimated laboratory window modules and projecting sills on the existing footprint. |

Reviewed all five renders. The podium bays, blue glass corner, colonnade and laboratory grid read separately. Canopies at 751167421 and 751167422 replace generic 14 m forms based on their shallow footprints alone. Entrances, signs, shelters and bay counts require current photo checks. No resemblance approval. A ground gap at the near edge of Assembly remains visible in both captures.

## Sanger Hall correction and Egyptian Building

Sanger Hall supersedes the Clinic study above. Check Front, West and East in data/route_compare_sanger.json against Mapillary 586554527821132 and 679776488268296 (11 November 2024). The 28.2 m end wall above the first 5.18 m is now solid across all three bays. Four raised ribs, three dark screen banks, left-bay lettering and a masonry base replace the unsupported canopy and continuous laboratory windows. Approximate 49 m shell plus 1.17 m parapet. The long sides retain estimated windows.

Egyptian Building uses footprint 224530980 and mean elevation 38.55 m. The 31.1 × 18.96 m rectangle approximates the surveyed jog. The 20.3 m roof height follows campus data. [DHR 127-0087](https://www.dhr.virginia.gov/historic-registers/127-0087/) 2012 and 2022 photos and 1968 oblique guide paired fluted columns, palm capitals, winged disks, tapering surrounds, diamond glazing and curved cornice. Compare Portico, Court, Side and Rear in data/route_compare_egyptian.json. Estimated 3.55 m deep porticos, six side bays, mirrored ends and simplified relief. The front grade obscures some steps. Roof equipment, fence and courtyard are unverified. Four column bodies and landing samples checked in isolation. Neither study has survey-level resemblance approval.

## Patrick Henry Building • corrected massing and facades

Supersedes the Henry study. Survey 113029212 spans 67.1 by approximately 38.6 m. The previous height field of 17.3 m omitted the upper mass. February 2025 NOAA tiles 7792 11NE and 14NW show roof planes near 68.3, 73.9, 79.5 and 82.1 m. Using an estimated 0.8 m local datum offset, the model reaches 69.1, 74.7, 80.3 and 82.9 m. Upper footprints approximate 60.3 × 31.8 and 50.9 × 22.4 m. Rooftop vents and the mechanical enclosure are simplified. No ridge.

[Virginia DHR 127-0188](https://www.dhr.virginia.gov/historic-registers/127-0188/) 2002 front view and nomination section 7 guide the paired upper and lower window rhythms, black steel divisions and limestone. Mapillary 679776488268296, November 2024, shows the Broad entrance, 1111 numerals and deep piers. Estimated entrance depth, abbreviated frieze, south lettering and side window counts. The access ramp and landscaping remain unmodeled.

Use data/route_compare_henry.json. Reviewed Broad, East, Capitol, Roof and Door. The old em002_np001 extrusion protruded through the revised recesses. Filtered 123 triangles inside the survey polygon on load. verify_civic_landmarks checks both tiles, all four roof elevations and Capitol portico after streaming reload.
