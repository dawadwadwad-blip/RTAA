# Floating-Road Pilot Report (`a534460` / `free_drive_f79f3ddfd1a21456`)

- **Branch / Worktree:** `fix/floating-road-pilot` (`C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Floating-road-pilot`)
- **Base Checkpoint:** `a5344601a54a18e3a57ef143a0979fa43d8600b1`
- **Cooked Generation:** `free_drive_f79f3ddfd1a21456` (read-only; no full city rebake, no shared cooked assets or `Day-One-Alpha` modified)
- **Status:** **READY FOR INTEGRATION** (no obstruction reproduced on I-195 beneath South Sheppard Street; all traversal, repeatability, preservation, and validator-gate checks passed)

## 1. Root Cause of All 30 Flagged Points

All 30 `gap_m > 1.25 m` probes (`1.282–4.698 m`) in `logs/road-live/points.json` collapse to **three real-world grade-separated freeway crossings** whose OpenStreetMap ways omit `bridge=yes`:

| Crossing | OSM Edge(s) | Probes | Gap Range (m) | Lower Corridor in Cooked Scene | Real-World Evidence |
| --- | --- | ---: | ---: | --- | --- |
| South 9th Street (US-60) | `osm/way/374729954/1`, `osm/way/38231001/1` | 18 | 1.355–4.698 | `I95ShockoeViaduct` (Downtown Expressway VA-195) at `Y = 20.72–22.43 m` | Cut-and-cover overpass trench over SR 195; OSM tags expressway `tunnel=yes, layer=-1` |
| South 10th Street | `osm/way/6038562/4` | 11 | 1.367–3.836 | `I95ShockoeViaduct` (Downtown Expressway VA-195) at `Y = 19.21–21.73 m` | Cut-and-cover overpass trench over SR 195; OSM tags expressway `tunnel=yes, layer=-1` |
| South Sheppard Street | `osm/way/266493115/2` | 1 | 1.282 | `I95ShockoeViaduct` (I-195 Beltline) at `Y = 60.27–61.76 m` | Immediate south approach (3.7 m) to `osm/way/38173942` (`bridge=yes, layer=1`) |

## 2. Deterministic Integration & Fixes

1. **`godot/station_trial/tools/assemble_free_drive.gd`** — Wired `"OverpassStructurePilot": "overpass_structure_pilot"` into the `corridors` map alongside `I95ShockoeViaduct`, `BroadStUS250Bridge`, and `TargetAreaRoads`, guarded by `if world.has_node(label): continue`.
2. **`godot/station_trial/tools/overpass_structure_pilot.gd`** — Idempotent rebuilds (`remove_child` + immediate `free()`, stats reset, per-edge `edge_parapets` counter, deferred `_ready()` auto-build restoring prior stream focus). Preserves road grades, terrain heights, and GPS coordinates; places zero blocking colliders and keeps all abutments outside a `3.2 m` `METRO_MASK` (`16`) buffer.
   - Build output: `edges_built=4`, `deck_segments=29`, `parapet_segments=42`, `abutment_walls=38`, `abutments_blocked_by_metro=8`, `min_freeway_clearance_m=5.343 m`.
   - Per-edge counts: `374729954/1` (`deck=8, parapets=14`), `38231001/1` (`deck=7, parapets=12`), `6038562/4` (`deck=11, parapets=12`), `266493115/2` (`deck=3, parapets=4`).
3. **`godot/station_trial/tools/verify_street_completion.gd`** — Tightened the four-edge exception to call `OverpassStructurePilot.has_structure_for_probe(world, edge.id, q)`. An exception applies **only** if `OverpassStructurePilot/<edge>/DeckSoffitAndAbutments` exists, has a non-empty mesh, and its world-space `AABB` (`1.5 m` tolerance) covers the probe.

## 3. Focused I-195 Under South Sheppard Street Verification (`verify_sheppard_i195_underpass.gd`)

- **Previous `1.013 m` figure was a sampling artifact:** The minimum `METRO_MASK`–to–`ROAD_MASK` separation (`0.941 m` at `(-5134.0, -2162.0)`) was between **`TargetAreaRoads/TargetAreaRoadsCollision`** (`Y = 62.559 m`, a nearby surface/ramp road 13 m north of the I-195 mainline) and `neighborhood_-41_17/EastMainRoad` (`Y = 63.500 m`).
- **Actual I-195 mainline (`I95DeckCollision`) beneath South Sheppard Street (`x = -5126.5`):**
  - `z = -2177.0`: `metro_y=60.310 m`, `road_y=62.780 m`, `terrain_y=59.871 m` (**`2.470 m` separation**)
  - `z = -2175.0`: `metro_y=60.302 m`, `road_y=62.867 m`, `terrain_y=59.871 m` (**`2.565 m` separation**)
  - `z = -2173.0`: `metro_y=60.294 m`, `road_y=62.954 m`, `terrain_y=59.871 m` (**`2.660 m` separation**)
  - `z = -2171.0`: `metro_y=60.285 m`, `road_y=63.042 m`, `terrain_y=59.871 m` (**`2.757 m` separation**)
  - Note: `OverpassStructurePilot` does **not** extend over this I-195 carriageway (`under_deck_samples=0`); the `2.470–2.757 m` separation is between the pre-existing cooked `EastMainRoad` bridge (`osm/way/38173942`) and `I95DeckCollision`. It is single-sided (`normal_y = +0.999`, backface culled from below), so upward rays returned `clear_up_m=-1.0`.
- **Bidirectional production Gladys traversal beneath South Sheppard Street — PASSED:**
  - `I195_under_SSheppard_fwd` (`(-5158.65, -2191.20)` → `(-5094.35, -2158.80)`): `rem_m=2.47`, `on_floor_ratio=0.987`, `max_y_step_m=0.027 m`, `blocking_hits=[]`, `ticks=379`, `frames_captured=95`.
  - `I195_under_SSheppard_rev` (`(-5094.35, -2158.80)` → `(-5158.65, -2191.20)`): `rem_m=2.45`, `on_floor_ratio=1.000`, `max_y_step_m=0.078 m`, `blocking_hits=[]`, `ticks=380`.
  - Note: The `0.364 m` overhead ray hit during `fwd` hit Gladys's own truck mesh (`FreeDrive/Truck`), not the bridge.
- **No fix applied to South Sheppard's bridge grade** because no obstruction was reproduced and road elevations must be preserved.
- **Gameplay clip captured:** `reports/sheppard_i195/i195_under_ssheppard_traversal.gif` (48 frames, 640×360, stitched from 95 captured 1280×720 frames).

## 4. Prior Suite Results (`verify_floating_pilot_full.gd`)

- **Repeatability / zero duplicate geometry (`ok=true`):** Pass 1 & Pass 2 identical (`nodes=13, meshes=8, verts=2364, colliders=0`).
- **Elevation preservation (`ok=true`):** `max_road_delta_m=0.0`, `max_terr_delta_m=0.0`.
- **Validator exception gate (`ok=true`):** `pos=true`, `out_of_span=true`, `unverified=true`, `missing=true`.
- **Downtown Expressway clearance:** `VA195_under_S9th` `min_soffit_clearance_m=5.324 m` (`42` samples), `VA195_under_S10th` `min_soffit_clearance_m=5.263 m` (`21` samples).
- **Overpass deck-edge & centerline traversal (`7/7` passed):** all `on_floor_ratio >= 0.989`, `max_y_step_m <= 0.187 m`.
- **I-95-under-Broad crossing (`logs/road-live/i95.gd`):** both routes passed (`stopped=false`, `vertical step=0.107 m` and `0.022 m`).
