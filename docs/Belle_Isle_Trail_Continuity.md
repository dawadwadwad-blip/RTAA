# Belle Isle trail continuity verification

Branch `fix/belle-isle-trail-continuity`, candidate `954a6b2`, based on the kayak shoreline work at `c77241f`. The geometry repairs in `954a6b2` were kept unchanged. This pass adds live verification evidence only.

## Scope of the candidate geometry

- Lee Bridge pedestrian connection: end beams flush to the island trail and island ramp.
- Quarry boardwalk: tapered entry aprons at the west and east entries close the old deck gap and lips, and pilings support the east deck.
- Quarry granite shading: lit strata material instead of unshaded granite.
- South truss bridge: flush approach aprons at the island trail join and the south bank.

## Independent cooked-city staging

Live verification could not use the sandbox worktree directly because its asset links failed. The method from `docs/Kayak_Free_Shore_Landing.md` was used again:

1. Copy the branch project `godot/station_trial` to a temp folder outside the repository.
2. Copy the full cooked city assets and `.godot` cache into that temp copy as real files. Source is the active unified cooked build in `Pilot-River` (`integration/river-playable-checkpoint`, `richmond_free_drive.tscn` dated 2026-12-31 20:42), not shared junctions.
3. Run all Godot checks and captures from the temp copy.

The shared assets, the active unified build and the prior kayak shoreline branch were not edited. `c77241f` is already an ancestor of `954a6b2`.

## Automated checks

All checks ran headless with Godot 4.7.2:

| Command | Result |
|---|---|
| `verify_belle_isle.gd -- --trail` | `BELLE ISLE TRAIL PASS`, exit 0 |
| `verify_belle_isle.gd -- --ridge` | `BELLE ISLE WALK PASS`, exit 0 |
| `verify_belle_isle.gd -- --boardwalk` | `BELLE ISLE WALK PASS`, exit 0 |
| `verify_belle_isle.gd -- --rocks` | `BELLE ISLE WALK PASS`, exit 0 |
| `verify_belle_isle.gd -- --south` | `BELLE ISLE WALK PASS`, exit 0 |
| `verify_river_access.gd` | `RIVER ACCESS PASS`, 254 `ok`, 0 `FAIL`, exit 0 |
| `verify_belle_paddle.gd` | `BELLE PADDLE PASS`, 30 `ok`, 0 `FAIL`, exit 0 |

The previous 254 river-access and 30 paddle checks remain green.

## Production-controller walkthrough

`tools/capture_belle_audit.gd` was extended. It drives the production on-foot controller with input actions and camera yaw only. It does not teleport or call `step_out` between legs.

Route in one continuous run:

1. Lee Bridge pedestrian bridge, north bank head to island ramp join.
2. Island north loop trail from the bridge join to the quarry west entry.
3. Quarry boardwalk west entry, west apron, deck, overlook, deck, east apron, east entry.
4. Island loop back to the south trail join, then south trails to the south truss bridge.
5. South truss bridge north end, north apron, deck, south apron, south bank end, and back.
6. Return south trails and island loop to the north shore kayak landing on Belle Isle.
7. `K` opens the kayak from the shore, Wilson paddles out, turns in, lands with `K`, walks away 15.2 m, sees `KAYAK BEACHED`, presses `K` away from the kayak with no effect, returns, reboards the same kayak with `K`, and paddles away 1.9 m.

Headless check (`--check`) result: `WALKTHROUGH_RESULT PASS`.

- 160 waypoints, 804.7 game seconds, 48,063 sampled frames.
- Falls / fall-through recoveries: 0.
- Walker capsule overlaps with boardwalk or pavement solids: 0.
- Maximum single-frame walker height change: 0.069 m.
- Camera minimum distance to the walker: 3.45 m (full production follow distance, no pull-in). Camera-close frames: 0. Camera snags: 0.
- Air frames: 9 total, from the initial `step_out` settle at the bridge head only. All apron zones had 0 air frames.
- Apron and join zones:

| Zone | Frames | Falls | Max Y step | Max air | Min camera | Camera snags | Overlaps |
|---|---:|---:|---:|---:|---:|---:|---:|
| Bridge north head | 51 | 0 | 0.022 m | 7 (spawn settle) | 3.45 m | 0 | 0 |
| Bridge island join | 182 | 0 | 0.012 m | 0 | 3.45 m | 0 | 0 |
| Quarry west apron | 92 | 0 | 0.003 m | 0 | 3.45 m | 0 | 0 |
| Quarry east apron | 165 | 0 | 0.013 m | 0 | 3.45 m | 0 | 0 |
| South bridge island apron | 197 | 0 | 0.032 m | 0 | 3.45 m | 0 | 0 |
| South bridge bank apron | 105 | 0 | 0.016 m | 0 | 3.45 m | 0 | 0 |

No reproducible collision or transition defect was found. No collision code was changed in this pass.

## Visual evidence

Local outputs under `outputs/belle-audit/` (ignored by git):

- Matched before/after PNGs at 1280x720 in GL Compatibility, same seven cameras:
  - `before/01_aerial_overview.png` and `after/01_aerial_overview.png`
  - `before/02_lee_bridge_deck.png` and `after/02_lee_bridge_deck.png`
  - `before/03_bridge_island_join.png` and `after/03_bridge_island_join.png`
  - `before/04_quarry_boardwalk_west.png` and `after/04_quarry_boardwalk_west.png`
  - `before/05_quarry_overlook.png` and `after/05_quarry_overlook.png`
  - `before/06_south_bridge_dry_rocks.png` and `after/06_south_bridge_dry_rocks.png`
  - `before/07_quarry_boardwalk_east.png` and `after/07_quarry_boardwalk_east.png`
- Uninterrupted walkthrough clip at 800x450, 15 fps, GL Compatibility: `after/belle_isle_walkthrough.mp4` (12,068 frames, 804.5 s, 364 MB). It records the full route and kayak landing, walk away, return and reboard without cuts. The recording run exited 0 with `WALKTHROUGH_RESULT PASS`, 0 falls, 0 overlaps, 0 camera snags, minimum camera distance 3.45 m and maximum single-frame height change 0.089 m.

The after screenshots show the new flush bridge ramp, the boardwalk entry aprons and east pilings, and the south bridge apron. No clipping or unsupported step was visible at these cameras. Major artistic issues were not changed; they remain Gemini's scope.

## Legitimate steep and disconnected trails

`tools/audit_belle_geom.gd` reports OSM trail limits. These are not fixed and no shortcut was added:

- 26 dead-end OSM tips, mostly short rocky spurs or access points that end more than 3.0 m from another OSM trail vertex.
- Isolated components: way `304107392`; ways `1304362705` to `1304362710`; way `1304362712`; ways `1304362723` and `1304362724`; way `1304362731`.
- 17 trail segments steeper than 25 degrees. The steepest is way `1304362704` segment 3 to 4 at 53.1 degrees. Three segments of way `1304362704` (segments 2 to 3 at 49.0 degrees, 3 to 4 at 53.1 degrees, and 4 to 5 at 47.3 degrees) exceed the walker's 42 degree floor limit and stay on the rocky ridge, not on the main trail loop. Way `1304198798` segment 15 to 16 is 41.8 degrees and stays just inside the limit.

The verified walkthrough stays on the connected main loop, the boardwalk, the two bridges and the south trail ways `294875025` and `76227377`. It does not route over the steep or isolated spurs.
