# Egyptian Building Detail Pass (`GIS ID 224530980`)

Branch: `art/egyptian-building-detail` (isolated worktree from `68bfb92`)  
Landmark: **Egyptian Building**, 1223 E Marshall St, Richmond, VA (Thomas S. Stewart, 1845)  
Historic Designations: VLR `11/05/1968` · NRHP `04/16/1969` (`69000321`) · NHL `11/11/1971` (Virginia DHR `127-0087`)

## Primary References Used

- Virginia Department of Historic Resources (`127-0087`): https://www.dhr.virginia.gov/historic-registers/127-0087/
- 1969 NRHP Final Nomination: https://www.dhr.virginia.gov/wp-content/uploads/2018/04/127-0087_Egyptian_Building_1969_Final_Nomination_NRHP.pdf
- 1971 NHL Final Nomination: https://www.dhr.virginia.gov/wp-content/uploads/2018/04/127-0087_Egyptian_Building_1971_Final_Nomination_NHL.pdf
- Architectural overview: https://en.wikipedia.org/wiki/Egyptian_Building
- Daylight exterior reference photos: front/portico elevations (`architecturerichmond.com`, `magazine.vcu.edu`), entrance closeup (`bluffton.edu`), palm capital closeup (`bluffton.edu`), side/oblique views (`dhr.virginia.gov`, Wikimedia Commons), aerial roof view (`atlasobscura.com`), and cast-iron herm/mummy-post fence details (`dhr.virginia.gov` 1971/2022).

## Scope & Fidelity Constraints

- **Preserved**: Exact GIS transform, `31.1 × 18.96 m` footprint, `20.3 m` roofline height, `StaticBody3D` collision bounds (`20` shapes unchanged), granite entrance steps, `visibility_range_end = 450.0`, and neighboring Monumental Church (`224530979`).
- **No invented interiors**: Original interiors do not survive (1939 exterior renovation by Baskervill and Son); only documented exterior architecture is modeled.
- **Batched geometry**: All new detail uses the existing `boxes`, `triangles`, and `flat_triangles` batchers in `civic_landmarks.gd`. Zero shadowed omni lights added.

## Architectural Refinements

| Feature | Baseline (`68bfb92`) | Refined (`art/egyptian-building-detail`) |
| --- | --- | --- |
| **Wall & Pylon Geometry** | Vertical rectangular core & corner pylons | True inward-sloping battered core walls and corner pylons (`_batter_box`, `BATTER_SIDE = 0.36 m`, `BATTER_END = 0.34 m`) |
| **Material Palette** | Dark brown ochre (`#997353`), plain green caps | Lighter warm buff-sandstone stucco (`#c2a787`), sunlit buff trim (`#d6c1a2`), cream-ivory accents (`#e2dac9`), warm gray granite (`#9c968d`), patinated verdigris copper caps (`#466c61`), dark cast iron (`#26292d`) |
| **Columns (`_palm`)** | Plain shaft base, 1-tone fronds, bronze cap | Incised chevron/lotus petal base drum, 3 lower + 3 upper astragal rings with shadow grooves, 16 tapered reed flutes, contrasting ivory/buff flared palm-frond ribs, verdigris conical abacus cap |
| **Portico Entrance** | Flat bronze strip with 3 simple lattices | Molded stone surround, double bronze/wood doors with ornate cast-iron lattice grilles, transom grille, two flanking side doorways, two stacked diamond-paned windows above, hanging black iron lantern on rod, granite threshold + 5 preserved steps |
| **Winged Sun Motifs (`_sun`)** | Simple disk with dark stick wings | Layered solar disk (buff core + ivory halo), paired flanking cobra uraei curves, 3-tiered swept feathered wings on portico architraves and every pylon/window mini-cornice |
| **Cornice & Roofline** | 9-segment cove + flat box top | Continuous horizontal torus roll molding with shadow reveal, vertical torus roll moldings framing pylon corners, 10-segment concave cavetto cornice, verdigris coping drip edge, documented very shallow hipped roof (`#7d7b76`) with low central skylight monitor |
| **Side Window Stacks** | 6 stacks per long side, plain plinth | 6 battered pylon window surrounds per long side (3-tier diamond-paned sashes + recessed spandrels + verdigris mini-cornice caps) plus 4 basement-level diamond-grilled well windows in the granite plinth |
| **Ornamental Ironwork** | None | Tightly scoped east front court & north Marshall St margin cast-iron diamond-lattice fence on granite curb with stylized mummy/herm posts and paired granite obelisk gate piers (central east entry walkway kept wide open) |

## Verification Metrics (`1280×720`, OpenGL 3.3 Compatibility, Intel Arc 140V)

| Metric | Before (`68bfb92`) | After (`art/egyptian-building-detail`) | Delta |
| --- | ---: | ---: | ---: |
| Cold build time | `309.39 ms` | `384.44 ms` | `+75.05 ms` |
| Draw meshes | `15` | `23` | `+8` |
| Unique materials | `9` | `11` | `+2` |
| Triangles | `37,296` | `46,906` | `+9,610` (`+25.8%`) |
| Vertices | `111,888` | `140,718` | `+28,830` (`+25.8%`) |
| Collision shapes | `20` | `20` | `0` |
| Shadowed omni lights | `0` | `0` | `0` |
| Static memory | `46.7 MB` | `46.9 MB` | `+0.2 MB` |
| Verification checks | `11 pass / 0 fail` | `11 pass / 0 fail` | — |

### Per-View Frame Time & Draw Calls

| Camera View | Before (`ms` / `dc` / `fps`) | After (`ms` / `dc` / `fps`) |
| --- | --- | --- |
| `Portico_East` | `16.99` / `66.0` / `58.9` | `16.84` / `97.0` / `59.4` |
| `Court_Oblique` | `16.41` / `63.0` / `60.9` | `16.71` / `91.0` / `59.8` |
| `Side_North` | `17.15` / `65.0` / `58.3` | `16.45` / `94.0` / `60.8` |
| `Portico_West` | `17.05` / `72.0` / `58.7` | `16.60` / `102.0` / `60.2` |
| `Side_South` | `16.66` / `62.0` / `60.0` | `16.85` / `89.0` / `59.4` |
| `Entrance_Closeup` | `16.61` / `65.0` / `60.2` | `16.38` / `93.0` / `61.1` |
| `Capital_Cornice` | `16.31` / `52.0` / `61.3` | `16.89` / `72.0` / `59.2` |
| `Aerial_Roof` | `17.14` / `52.0` / `58.4` | `16.85` / `75.0` / `59.3` |

## Collision & Clearance Checks (`after`)

- `site_record_loaded`: PASS (`id=224530980`)
- `egyptian_building_present`: PASS
- `collision_north_core_wall`: PASS (`(-672.15, 47.55, -875.235)`)
- `collision_east_pylon_ne`: PASS (`(-661.4825, 46.55, -863.6523)`)
- `collision_east_palm_column`: PASS (`(-667.2039, 46.55, -857.1484)`)
- `collision_west_palm_column`: PASS (`(-688.8455, 46.55, -878.4409)`)
- `portico_entry_recess_clear_between_columns`: PASS (`hit_dist=99.00m`)
- `ground_east_court`, `ground_west_plaza`, `ground_north_side`, `ground_south_side`: all PASS (`y=38.55`)

## Verification Mode & Limitation Disclosure

All screenshots, walkthrough frames, performance samples, and collision probes were run in **standalone studio stage mode** (`--standalone`, `live_city=false`) at the exact GIS transform and mean elevation (`38.55 m`). The full 3.75 GB cooked city asset pack (`assets/rva_gis/pilot/richmond_free_drive.tscn`) was not copied into this isolated worktree to avoid duplicating multi-GB binaries, so live-city checks against neighboring `MonumentalChurchStreamer_224530979` and Marshall St sidewalks should be run after integrating into the main city checkout.

## Generated Media (Gitignored `godot/station_trial/outputs/egyptian_building_detail/`)

- `before/01_portico_east.png` – `08_aerial_roof.png` + `report.json`
- `after/01_portico_east.png` – `08_aerial_roof.png` + `report.json`
- `comparison/compare_01_portico_east.png` – `compare_08_aerial_roof.png` (side-by-side `2560×720`)
- `comparison/hero_after_sheet.png` (`2560×1440` 2×2 contact sheet)
- `egyptian_building_walkthrough.mp4` (`1280×720`, 24 fps, 160 frames, H.264, `6.67 s`)
