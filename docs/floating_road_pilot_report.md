# Floating-Road Pilot Report (`a534460` / `free_drive_f79f3ddfd1a21456`)

- **Branch / Worktree:** `fix/floating-road-pilot` (`C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\Floating-road-pilot`)
- **Base Checkpoint:** `a5344601a54a18e3a57ef143a0979fa43d8600b1`
- **Cooked Generation:** `free_drive_f79f3ddfd1a21456` (read-only; no full city rebake, no shared cooked assets or `Day-One-Alpha` modified)

## 1. Root Cause of All 30 Flagged Points

All 30 `gap_m > 1.25 m` probes (`1.282–4.698 m`) in `logs/road-live/points.json` collapse to **three real-world grade-separated freeway crossings** whose OpenStreetMap ways omit `bridge=yes`:

| Crossing | OSM Edge(s) | Probes | Gap Range (m) | Lower Corridor in Cooked Scene | Real-World Evidence |
| --- | --- | ---: | ---: | --- | --- |
| South 9th Street (US-60) | `osm/way/374729954/1`, `osm/way/38231001/1` | 18 | 1.355–4.698 | `I95ShockoeViaduct` (Downtown Expressway VA-195) at `Y = 20.72–22.43 m` | Cut-and-cover overpass trench over SR 195; OSM tags expressway `tunnel=yes, layer=-1` |
| South 10th Street | `osm/way/6038562/4` | 11 | 1.367–3.836 | `I95ShockoeViaduct` (Downtown Expressway VA-195) at `Y = 19.21–21.73 m` | Cut-and-cover overpass trench over SR 195; OSM tags expressway `tunnel=yes, layer=-1` |
| South Sheppard Street | `osm/way/266493115/2` | 1 | 1.282 | `I95ShockoeViaduct` (I-195 Beltline) at `Y = 60.27–61.76 m` (`I95DeckCollision` at `60.302 m` 10.8 m north) | Immediate south approach (3.7 m) to `osm/way/38173942` (`bridge=yes, layer=1`) |

## 2. Deterministic Integration & Fixes

1. **`godot/station_trial/tools/assemble_free_drive.gd`** — Wired `"OverpassStructurePilot": "overpass_structure_pilot"` into the `corridors` map alongside `I95ShockoeViaduct`, `BroadStUS250Bridge`, and `TargetAreaRoads`, guarded by `if world.has_node(label): continue`.
2. **`godot/station_trial/tools/overpass_structure_pilot.gd`** — Made rebuilds strictly idempotent (`remove_child` + immediate `free()`, stats reset, per-edge `edge_parapets` counter, `_ready()` deferred auto-build restoring prior stream focus). Preserves road grades, terrain heights, and GPS coordinates; places **zero** blocking colliders and keeps all abutments outside a `3.2 m` `METRO_MASK` (`16`) buffer.
   - Build output: `edges_built=4`, `deck_segments=29`, `parapet_segments=42`, `abutment_walls=38`, `abutments_blocked_by_metro=8`, `min_freeway_clearance_m=5.343 m`.
   - Per-edge counts: `374729954/1` (`deck=8, parapets=14`), `38231001/1` (`deck=7, parapets=12`), `6038562/4` (`deck=11, parapets=12`), `266493115/2` (`deck=3, parapets=4`).
3. **`godot/station_trial/tools/verify_street_completion.gd`** — Tightened the four-edge exception so it invokes `OverpassStructurePilot.has_structure_for_probe(world, edge.id, q)`. An exception applies **only** if `OverpassStructurePilot/<edge>/DeckSoffitAndAbutments` exists, has a non-empty mesh, and its world-space `AABB` (with `1.5 m` tolerance) covers the probe. Missing structures, out-of-span probes, and unverified edges remain flagged.

## 3. Verification Results (`verify_floating_pilot_full.gd`)

- **Repeatability / zero duplicate geometry (`ok=true`):**
  - Pass 1: `nodes=13, meshes=8, verts=2364, colliders=0`
  - Pass 2: `nodes=13, meshes=8, verts=2364, colliders=0` (identical stats & counts).
- **Elevation preservation (`ok=true`):** `max_road_delta_m=0.0`, `max_terr_delta_m=0.0`.
- **Validator exception gate (`ok=true`):** `pos=true`, `out_of_span=true`, `unverified=true`, `missing=true`.
- **Expressway clearance directly beneath all three crossings (`ok=true`):**
  - `VA195_under_S9th`: `metro_samples=185`, `under_deck_samples=42`, `min_road_over_metro_m=6.114 m`, `min_soffit_clearance_m=5.324 m`
  - `VA195_under_S10th`: `metro_samples=187`, `under_deck_samples=21`, `min_road_over_metro_m=6.053 m`, `min_soffit_clearance_m=5.263 m`
  - `I195_under_SSheppard`: `metro_samples=82`, `under_deck_samples=0` (approach structure stops cleanly before the I-195 carriageway; `min_road_over_metro_m=1.013 m` reflects the pre-existing `osm/way/38173942` bridge edge north of the approach span).
- **Deck-edge & centerline traversal (`7/7` passed):**
  - `s9th_nb_center`: `on_floor_ratio=0.989`, `max_y_step_m=0.020 m`
  - `s9th_nb_edge_left` (`-3.0 m` lateral): `on_floor_ratio=1.000`, `max_y_step_m=0.094 m`
  - `s9th_sb_center`: `on_floor_ratio=1.000`, `max_y_step_m=0.055 m`
  - `s10th_fwd_center`: `on_floor_ratio=1.000`, `max_y_step_m=0.078 m`
  - `s10th_rev_edge_right` (`+3.0 m` lateral): `on_floor_ratio=1.000`, `max_y_step_m=0.063 m`
  - `ssheppard_fwd_center`: `on_floor_ratio=1.000`, `max_y_step_m=0.078 m`
  - `ssheppard_rev_center`: `on_floor_ratio=1.000`, `max_y_step_m=0.187 m`
- **I-95-under-Broad crossing (`logs/road-live/i95.gd`, prior verified pass):** both routes passed (`stopped=false`, `vertical step=0.107 m` and `0.022 m`).
- **Matched 1280×720 before/after screenshot diffs (`after_v2`):** identical to the pilot run (`s9th_under_side.jpg` `1.38%`, `s10th_under_side.jpg` `1.12%`, `ssheppard_driver.jpg` `0.88%`, `ssheppard_under_side.jpg` `0.85%`, `s9th_trench_overview.jpg` `0.55%`, `s9th_driver.jpg` `0.37%`, `s10th_trench_overview.jpg` `0.35%`, `ssheppard_overview.jpg` `0.19%`, `s10th_driver.jpg` `0.13%`).
