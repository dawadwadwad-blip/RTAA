# Libby Hill  /  Tobacco Row sightlines

The owner’s supplied 3692.jpg guides the west view from the upper walk. The tall tapered chimney sits left of the tank, with factory roofs below and Main Street receding to the right. 3691.jpg guides the fork, the pale concrete bend opposite warm setts, the low lamp and the tree opening. These are approximate eye-height matches. The photos were used only for reference. The crane and full distant skyline remain absent and exposed terrain and background shells are still visible.

## Registration and geometry

The [Richmond NOAA elevation tile](https://noaa-nos-coastal-lidar-pds.s3.amazonaws.com/laz/geoid18/14835/20250214_7791_31NW.copc.laz) places the top of the stack near 82.66 m and the tank roof near 61 m NAVD88. Local model XZ centers around (130.45,469.06) and (128.59,453.22) include the local offset from EPSG 3748 to 26918. [USDA NAIP 2023](https://imagery.geoplatform.gov/iipp/rest/services/NAIP/NAIP2023_CONUS/ImageServer) checked the site. [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) supplied the warehouse outlines through the local GIS cache.

The existing 2600 E Cary shell retains its 41.45 m top. The missing 2701 E Main volume uses way 266956496, with a roof near 38.7 m based on laser returns on the western end. The eastern end is extrapolated. Window rhythm, taper, tank supports, lettering and planting are visual estimates for the park viewing distance. The model uses simplified collision. No additional terrain, road links or photographic textures.

## Validation

The park walker followed the upper route from Franklin to the overlook and back with zero airborne ticks in 1,668 and 1,692 steps respectively. The roof and stack collision missed all 591 road hits on a one-metre grid in the local test area. This does not verify full vehicle handling, tank leg contact or individual building access. The 317-frame continuous sunset clip uses the last part of that walk, looking west at eye height.

Windows Intel Arc 140V, Godot 4.7.2 OpenGL Compatibility, 1280 × 720. Daylight uses data/route_compare_libby_vista.json with 24 warmup and 60 measured frames per camera. Sunset is a separate capture preset in tools/capture_libby_sunset.gd using the same configuration and RVA_COMPARE_OUT. It adjusts the west aim for headroom and leaves the gameplay sky alone. The timing table covers daylight only.

| View | Median ms | p95 ms | Draws |
|---|---|---|---|
| West overlook | 32.47 → 32.11 | 34.28 → 34.86 | 191.00 → 194.00 |
| Downhill fork | 32.16 → 32.19 | 35.23 → 35.30 | 220.00 → 223.00 |
| Cobbled walk | 32.56 → 32.32 | 34.19 → 34.35 | 311.00 → 314.00 |
