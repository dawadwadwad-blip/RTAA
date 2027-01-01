# Neighborhood return-access test fix handoff

Branch: `fix/neighborhood-return-access-regression` (worktree `Neighborhood-Return-Access`).
Base: `4237300`, the verified playable checkpoint from `fix/world-startup-presentation`.
This branch does not change the startup-fix branch, Astra's worktree, cooked assets or the playable build.

## Finding

The failure in `tests/test_richmond_free_drive.py::test_neighborhood_expansion_respects_ground_and_return_access` was a stale test, not a map mismatch or a new graph defect.

Commit `7e0f92f` changed `extend_network` from a directed round-trip filter
(`reachable(forward) & reachable(reverse)`) to an undirected component filter
(`undirected_reachable`). It also renamed the skip reason from
`no_round_trip_from_spawn` to `not_connected_to_spawn`. The test still expected
the old filter and the old reason string. The code comment and
`docs/Street_Network_Completion.md` (EX-04) document the current rule: road
membership uses the undirected component, and one-way direction stays on each
edge for routing and traffic.

The test now checks the current rule without weakening direction checks:

- The original base edges stay at the front of the edge list.
- The two physically connected new edges are added (`osm/way/10/0` and `osm/way/11/0`).
- The bridge way and the terrain-edge way stay out.
- The skipped list has only the terrain-edge way with reason `terrain_edge`.
- The one-way edge keeps `forward=True, backward=False`.
- Forward reachability from node `5` reaches node `8`, and reverse reachability does not, so the graph still has no permitted return from that one-way dead end.

## Expected network, cooked map and GPS graph

Compared on the shared local assets, read-only:

| Input | Nodes | Edges | Result |
| --- | ---: | ---: | --- |
| Expected network built from `outputs/rva_gis_circle` with current `extend_network` | 17,631 | 19,324 | 24 skipped `not_connected_to_spawn` |
| Cooked package `RTAA-StreetCompletion/outputs/neighborhoods_circle/streets.json` | 17,631 | 19,324 | 0 edge id or direction diffs against expected |
| Playable scene `free_drive_f79f3ddfd1a21456` (manifest `825cc3b0...`) | 17,631 | 19,324 | 0 edge id or direction diffs against expected |
| GPS graph `rva_gps_graph.json` | 17,630 | 19,324 | pins scene generation `free_drive_f79f3ddfd1a21456`; audit 0 defects |

`reports/gps_connectivity_report.json` matches `integration.json` pins
(`free_drive_f79f3ddfd1a21456`, graph hash `3362718a6ab7ffe8`) and the scene
sha256 `bc336324...`. The real-map GPS invariants pass. The node count difference
(17,631 in the scene network, 17,630 in the GPS graph) is the documented
scene-to-graph count in `docs/GPS_Routing_Hardening_Handoff.md`.

## Disconnected and unreachable routes

The committed GPS audit has 0 defects and 107 warning components outside the main
strongly connected car network:

- 51 one-way exit traps (319 nodes): a driver can enter but cannot return.
- 56 one-way entry stubs (347 nodes): a route can leave but cannot enter.
- 1 isolated node. Total: 666 disconnected car nodes outside the core.

All 666 disconnected nodes and all 107 warning components are in the wider
Richmond circle outside the three original neighbourhood polygons (Church Hill,
Church Hill North, Shockoe Bottom). The three original neighbourhood polygons
contain no disconnected car nodes.

Main affected streets in the wider circle include North 3rd, North 4th, North 5th,
North 7th and North 14th Streets; Chamberlayne Avenue; North Arthur Ashe Boulevard
and Boulevard West; Leigh Street Viaduct; Brook Road; West Commerce Road and
Manchester Bridge; Williamsburg Avenue; Mechanicsville Turnpike and Magnolia
Street near Church Hill North; Bank Street and Shockoe Slip; US 60; East and West
Broad Street; West Main Street; North Belvidere Street; and several unnamed public
street segments. The full list of 107 components, with coordinates, terminal
nodes and `open_ways`, is in `reports/gps_connectivity_report.json`.

The cook also skips 24 intended ground edges with reason
`not_connected_to_spawn` (they are not in the cooked network): 2 on Chamberlayne
Avenue; 3 on Montezuma Avenue; 3 on 20th Street; 2 on Hechler Street; 1 on Perry
Street; 3 on Williamsburg Avenue; 2 on West 21st Street; 3 on Front Street; 4 on
Porter Street; and 1 on West 22nd Street.

## Road geometry items for Astra

No routing graph or cooked geometry was changed on this branch. To make the
one-way traps and entry stubs re-enterable or enterable, road reconstruction must
extend the cooked metro selection along the OSM continuation named in each
component's `terminals[].open_ways` (road geometry change, outside the routing
graph). Named continuations include Robert E. Lee Memorial Bridge, Manchester
Bridge, US 60, Chamberlayne Avenue, North 5th Street, North 7th Street, East
Broad Street, Leigh Street Viaduct, Mechanicsville Turnpike, Williamsburg Avenue,
North Arthur Ashe Boulevard, West Main Street, West Broad Street, West Meredith
Street, Mactavish Avenue, Craigie Avenue and Roseneath Road. The 24 skipped edges
listed above are separate disconnected candidate pieces that need selection or
geometry review if those roads should join the network.

## Checks

Run with the GIS Python (`../.tools/rva-gis-python/Scripts/python.exe`) and Godot 4.7.2:

- `tests.test_richmond_free_drive`: 9 passed.
- `tests.test_gps_graph_connectivity`: 29 passed (real-map invariants ran against local copies of the pinned playable scene, graph and raw roads).
- `tests.test_pilot_street_graph`: 3 passed.
- `tests.test_road_network_validate`: 8 passed.
- `tests.test_road_network_regressions`: 3 passed.
- `tests.test_freeway_crossing_diagnostics`: passed.
- `godot --headless --fixed-fps 60 --path godot/station_trial --script res://tools/test_gps_router.gd`: `passed=139 failed=0`.

The full geometry validator `validate_gps_graph.gd` was not rerun because no map
or collision asset changed.
