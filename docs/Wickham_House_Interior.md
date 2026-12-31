# Wickham House Interior (`feat/wickham-house-interior`)

Standalone, playable, architecturally grounded interior and immediate streetscape for **Wickham House** (1015 East Clay Street, Richmond, VA 23219), built for **The Pilot** in Godot 4.7.2 (`gl_compatibility`, optimized for **Intel Arc 140V**).

- **Branch**: `feat/wickham-house-interior` (branched from `53f8c54`)
- **Scene**: `res://interiors/wickham_house/wickham_house.tscn`
- **Builder**: `res://interiors/wickham_house/wickham_house_builder.gd`
- **Controller**: `res://interiors/wickham_house/wickham_house.gd`
- **Verification**: `res://tools/verify_wickham_house.gd`
- **Local Renders**: `godot/station_trial/outputs/wickham_house/` (gitignored; 7 PNGs at `1280×720`)
- **Scope Exclusions**: No story content, no paid assets, no citywide rebakes, no merge into `main`.

---

## 1. Primary Historical References

- **Library of Congress HABS**: *Wickham-Valentine House, 1015 East Clay Street, Richmond, Richmond (Independent City), VA*
  - Catalog record: `https://www.loc.gov/pictures/item/va0586/`
  - Requested gallery URL: `https://www.loc.gov/resource/hhh.va0586.sheet/?st=gallery` (direct fetch restricted; catalog metadata, measured-drawing listing, and historic reference photographs were used alongside Architecture Richmond / NHL nomination details)
  - Call Number: `HABS VA,44-RICH,5-` | Survey Number: `HABS VA-310`
  - NRIS: `69000329` | DHR: `127-0020`
  - HABS Holdings: 11 photographs, 18 measured drawings, 4 data pages
  - Initial construction: **1812** (Alexander Parris, with advice from Benjamin Henry Latrobe; also associated with Robert Mills); **1853–1858** interior redecoration (Ballard)
  - LOC coordinates: `37.541408, -77.430798`

---

## 2. GIS Footprint Alignment & Future City Placement

The cooked city (`richmond_free_drive.tscn`) is **not** present in this isolated worktree, so `wickham_house.tscn` runs standalone without inventing coordinates. Exact placement constants are derived directly from `data/vcu_health_campus_buildings.json`:

| Field | Value |
| --- | --- |
| Wickham House GIS ID | `224601769` (`type=house`, `levels=2`, `area=372.9 m²`, `h=9.4 m`) |
| Ground Elevation (`y_min` / `y_avg` / `y_max`) | `50.72 m` / `51.98 m` / `52.99 m` |
| Clay St Front Edge (`0 -> 1`) | `(-781.09, -1121.86)` → `(-797.62, -1134.61)` |
| Front Width | `20.88 m` (`68.5 ft`) |
| Front Edge Bearing | `-142.36°` |
| **World Origin (Clay St front midpoint)** | **`(-789.36, 51.98, -1128.23)`** |
| **Godot Yaw (`rotation_degrees.y`)** | **`-37.64°`** |
| Local Orientation | `-Z` faces East Clay St sidewalk · `+Z` faces south garden · `-X` faces N 11th St · `+X` adjoins The Valentine |
| Depth (GIS footprint) | Main block `14.86–15.48 m` (modeled `15.00 m`); south loggia `17.55–17.82 m` (`2.60 m`); bow-front projection `19.21–19.31 m` (`r=3.85 m` to `z=18.85 m`) |

### Neighboring Campus Buildings Preserved as Context
- **The Valentine** (`id=224601768`): `area=1059.0`, `h=13.0 m`, `levels=3`, `y=[51.80, 52.36, 52.93]`, center `(-826.9, -1127.6)` — represented only as a muted adjoining massing envelope so Wickham House is never substituted by the adjacent museum building.
- **Bransford-Cecil House** (`id=822816386`): `area=209.0`, `h=9.4 m`, `levels=2`, center `(-826.4, -1147.7)`.
- **Decatur O. Davis House** (`id=224601770`): `area=262.0`, `h=13.0 m`, `levels=3`, center `(-842.8, -1152.3)`.

### Future Cooked-City Integration
When integrating `wickham_house.tscn` into `richmond_free_drive.tscn` (outside this branch, after visual approval):
1. Suppress or hide the procedural city massing box for GIS ID `224601769` only (keep `224601768` and neighboring campus buildings intact).
2. Instance `res://interiors/wickham_house/wickham_house.tscn` as a child of the city root at:
   - `position = Vector3(-789.36, 51.98, -1128.23)`
   - `rotation_degrees = Vector3(0.0, -37.64, 0.0)`
3. Disable the standalone streetscape sidewalk/road strips, player spawn, and sun/environment node if delegating to the cooked city's global lighting and player controller.
4. Confirm the 6 north portico stone steps (`0.225 m` rise each, `<= 0.29 m` `STEP_HEIGHT`) meet the cooked East Clay Street sidewalk cleanly with zero gap or curb trap.

---

## 3. Architecture & Room Walkthrough

### Controls
- `WASD` / Arrow keys: Walk · `Shift`: Run · `Space`: Jump
- `Q` / `E` or mouse drag: Orbit camera
- `R`: Reset Wilson to East Clay St sidewalk spawn
- `V`: Cycle `RvaArtStyle` variant (`A` / `B` / `C`, `jackson_ward_sincere` restraint)
- `1`–`6`: Quick-teleport presets (Exterior Portico, Entrance Hall / Curved Stair, Oval Saloon, East Drawing Room, West Dining Room, Upper Gallery)

### Route Through the Building
1. **East Clay Street Sidewalk & North Portico (`y = 0.00 m` → `1.35 m`)**: Wilson spawns on the East Clay Street sidewalk beside the Virginia historic marker, aligned directly with the paired-Doric central portico and 6 stone entrance steps (`0.225 m` rise).
2. **Entrance Hall & Freestanding Curved Staircase (`y = 1.35 m`)**: Passing through the clear central doorway opens onto the central stair hall featuring the curved "palate" staircase (24 visual treads + smooth 12-segment ramp collision proxy) ascending continuously from `1.35 m` to `5.90 m`.
3. **Oval Saloon (`y = 1.39 m`)**: Directly south of the hall sits the bow-front Oval Saloon projecting into the formal south garden and colonnaded Doric loggia.
4. **East Drawing Room (`y = 1.39 m`)**: Flanks the hall on the east side with fireplace, overmantel mirror, chandelier, drapery, and parlor organ silhouette.
5. **West Dining Room (`y = 1.39 m`)**: Flanks the hall on the west side with pale sage trim, Federal dining table, fireplace, and garden-facing openings.
6. **Second-Floor Gallery & Balustrade (`y = 5.90 m`)**: Reached via the curved staircase ramp, overlooking the stair hall and opening to the upper-level floor plane.

---

## 4. Verification & Performance Summary

Tested with Godot `4.7.2` on **Intel(R) Arc(TM) 140V GPU (16GB)** using **OpenGL 3.3.0 Compatibility** (`gl_compatibility`, `1280×720`):

- **Headless audit**: `22 passed, 0 failed`
- **GPU render audit** (`--capture`): `29 passed, 0 failed`
- **Lighting & geometry budget**:
  - `1` orthogonal shadow-casting `DirectionalLight3D` (`directional_shadow/size=2048`)
  - `7` `OmniLight3D`s — **`0` shadowed**
  - `555` meshes
- **Collision & traversal checks**:
  - Sidewalk spawn confirmed at `(z = -4.76, y = 0.00)`
  - All 10 room floor raycasts matched expected elevations (`0.00 m`, `1.35 m`, `1.39 m`, `5.90 m`)
  - Continuous curved stair ramp verified from `1.35 m` → `5.90 m`
  - Entrance step rise `0.225 m <= 0.29 m` (`on_foot.gd` `STEP_HEIGHT`)
  - Central doorway verified clear
  - Camera spring-arm clearance verified (`3.15 m`)
- **Rendered captures verified** (all `1280×720`, 8-bit RGBA, non-blank):
  - `01_north_exterior.png` (366 KB)
  - `02_south_bow_exterior.png` (354 KB)
  - `03_curved_staircase.png` (428 KB)
  - `04_oval_saloon.png` (315 KB)
  - `05_drawing_room.png` (277 KB)
  - `06_dining_room.png` (293 KB)
  - `07_upper_gallery.png` (618 KB)

---

## 5. Verified vs. Uncertain / Simplified Details

### Verified Against GIS & Primary References
- Building footprint width (`20.88 m`), bearing (`-142.36°`), yaw (`-37.64°`), elevation (`y_avg = 51.98 m`), and GIS ID (`224601769`).
- Overall 2-story stucco-over-brick ashlar-scored exterior massing, shallow hipped roof, low roof balustrade, paired-Doric north portico, triple first-floor windows with narrow sidelights/elliptical arches, south bow-front projection, and one-story colonnaded Doric loggia.
- Adjoining relationship to The Valentine (`id=224601768`) on the east side and N 11th St on the west side.

### Uncertain or Intentionally Simplified (Pending User Visual Approval)
- **Measured Drawing Sheets 1–18**: Individual HABS TIFF sheets could not be downloaded/CAD-traced in this session (the `hhh.va0586.sheet` gallery URL returned a fetch restriction). Exact interior partition wall thicknesses, secondary doorway offsets, and molding profiles are inferred from historic photographs, the HABS catalog description, and the GIS outer shell rather than sheet-by-sheet CAD measurement.
- **Ornament & Period Furnishings**: The curved staircase's dogwood-leaf/swag ornamentation, cornice profiles, chandeliers, drapery, parlor organ, and dining room furniture are stylized procedural proxies matched to The Pilot's art direction and Intel Arc 140V frame-time budget rather than sculpted museum replicas.
- **Historical Layering**: The house reflects both its 1812 Parris layout and 1853–1858 Ballard interior redecorations in existing historic photographs; this build prioritizes the recognizable Federal public-room sequence without claiming a single-year curatorial restoration.
- **Adjoining Museum Envelope**: The Valentine (`id=224601768`) is rendered as a muted massing block for streetscape framing only.
- **Wilson White Character Mesh**: When gitignored `res://assets/ren/ren.glb` is absent (as in a fresh worktree), `wickham_house.gd` spawns an exact-scale standalone Wilson fallback capsule/silhouette while preserving `on_foot.gd` physics and camera clearance.
