# Earl's Mustard Innovation Campus — Visual Review Packet

- **Branch**: `art/mustard-island-innovation-campus`
- **Base Checkpoint**: `8b554da` (`origin/integration/vcu-complete-campus`, verified playable checkpoint containing `9a66a37` `Pilot-River` ancestry)
- **Footprint**: Mayo Island terrace (`X: [-1069, -1011]`, `Z: [195, 251]`, top `Y = 9.015`), preserving the takeout ramp, warehouse approach, south kayak dock (`DOCKS[1]`), north/south Mayo Bridge spans, and riverbanks.
- **Launcher**: `Play-Mustard-Campus.cmd` (isolated standalone preview — requires zero gitignored GIS assets and does not touch `Pilot-River`, shared assets, or `main`).

## What Changed
1. **Contemporary Glass Research Buildings**
   - `Lab 01 — Rheology & Emulsion` (SW wing, 19×12×9.6 m, 2-story glass curtain wall, cantilevered mustard-gold overhang, recessed glowing core, sun fins, skylight monitor).
   - `Viscosity Foundry & Test Kitchen` (SE wing, 16×10.5×7.6 m, double-height glass facade, rooftop stainless clarification tanks).
   - `Dright Control` (NW compact glass telemetry office north of the runway, clear of the approach corridor).
2. **Yellow Solar Canopies**
   - Angled mustard-yellow photovoltaic wing rows over the arrival promenade, west innovation arcade, and south courtyard edge on V-angled steel columns (`MultiMeshInstance3D`).
3. **Landscaped Courtyard & Tasting Pavilion**
   - Limestone/slate central plaza, recessed reflecting pool with brass fountain jet, terraced planter beds with golden pollinator tufts, timber-and-steel benches, and low bollard lights.
   - Octagonal open-air glass, timber, and brushed-brass **Earl's Tasting Pavilion** with wraparound counter, 6 bar stools, triple-tap dispensers, and verbatim Earl's Mustard slogans from `First-in-Dright/data/pr_assets.json`.
4. **Mustard-Themed Public Art**
   - Hero sculpture **"The Golden Squeeze"** (tilted monumental squeeze bottle with floating mustard-drip arc on a travertine plinth).
   - Secondary kinetic piece **"Seed Helix"** (double helix of mustard-gold and brushed steel spheres).
   - Entrance monument sign with *First in Dright* / Earl's Mustard branding.
5. **Yellow *First in Dright* Runway**
   - Unobstructed 55 m × 8.5 m mustard-yellow strip centered at `(-1040, 9.045, 205.5)` with dark slate shoulders, threshold piano keys, dashed centerline, aiming bars, `09` / `27` / `FIRST IN DRIGHT` stencils, and amber/green edge lights (`MultiMeshInstance3D`). Zero flight mechanics or mission scripting added.
6. **Efficiency, LODs & Compatibility**
   - Shared `StandardMaterial3D` palette and reusable primitive meshes.
   - 33 `MultiMeshInstance3D` groups batching 402 repeated instances.
   - 58 detail nodes culled past `120 m` paired with 6 opaque distant LOD proxy shells visible from `112 m`.
   - `mayo_play_park.gd` preserves the `build(r)`, `pads`, `labels`, `next`, `best`, and `tick` API as flush brass courtyard/runway plaques for `verify_mayo_park.gd` compatibility.

## Automated Collision & Performance Checks
- **Collision & Clearance**: **13 / 13 PASS** (`--verify`, layer 8)
  - Walkable: runway east/center/west (`y=9.02`), courtyard (`y=9.02`), takeout ramp (`y=8.70`), warehouse approach (`y=8.55`), kayak dock clear (`y=1.25`), runway overhead clear (`y=9.02`).
  - Solid blockers: Lab 01 (`y=18.62`), Lab 02 (`y=16.61`), Dright Control (`y=13.41`), Hero Sculpture plinth (`y=10.22`), Tasting Bar counter (`y=10.44`).
- **Budget**: `167` total nodes, `100` `MeshInstance3D` nodes, `33` `MultiMeshInstance3D` groups (`402` instances), `14` `Label3D` nodes, `9` `StaticBody3D` colliders, `~14,660` estimated triangles.

## Captured Screenshots (1280×720, GL Compatibility, Intel Arc 140V)
- `docs/reviews/mustard-island/01_aerial_overview.png` — High 3/4 aerial over campus, yellow runway, bridges, river, and kayak dock.
- `docs/reviews/mustard-island/02_runway_approach.png` — East approach aligned down the yellow *First in Dright* runway.
- `docs/reviews/mustard-island/03_street_courtyard.png` — Street-level courtyard view with solar canopies, reflecting pool, and glass labs.
- `docs/reviews/mustard-island/04_tasting_pavilion.png` — Octagonal tasting pavilion and Earl's Mustard signage.
- `docs/reviews/mustard-island/05_public_art_hero.png` — *The Golden Squeeze* hero sculpture with Lab 01 behind.
- `docs/reviews/mustard-island/06_distant_lod.png` — Distant riverbank LOD shell readability and bridge context.

## Controls (Isolated Preview)
Run `Play-Mustard-Campus.cmd`:
- `1`–`6`: Camera presets (aerial, runway approach, courtyard, tasting pavilion, hero art, distant LOD)
- `WASD` (+ `Shift` sprint, `Q`/`E` elevation in fly mode)
- Right-drag mouse: look
- `Tab`: toggle fly / street-level walk mode
- `R`: reset to aerial overview
