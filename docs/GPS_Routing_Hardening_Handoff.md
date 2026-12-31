# GPS Routing Hardening — Handoff

Branch: `feat/gps-routing-hardening` (worktree `Game/GPS-routing-hardening`).
Base: Pilot-RC `91e0fa2`. `main` is not touched. Road geometry, HUD and Pilot-RC files are not changed.

## Commits

- `6c0a8e5` Audit and harden the GPS routing graph and router
- `f5253e0` Validate GPS graphs, bind verification to scene generation, disable navigation without a safe fallback
- `9f271fe` Merge Pilot RC base `91e0fa2` into GPS routing hardening
- Tip commit: align the expanded-scene builder and audit with the corrected RC circle map and add the scene-generation protocol (this document)

## Inputs (corrected RC expanded map, 30 Dec 11:19–11:21)

- Scene: `godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn`, sha256 `5241ff8f3bd0a642e1de8090d61d1c63c513bd165ccfd685ace60e2df79c242f`.
  - `metadata/free_drive_generation` = `free_drive_43432375149e9e72`
  - `metadata/neighborhood_extension` present, so the graph is built with `source_mode = "expanded_scene"` and the legacy `data/metro_drive.json` is not merged.
  - Base network: 17,631 nodes, 19,324 edges, 675 named streets; manifest `825cc3b0…`; 13 clip nodes (`clip/<way>/<n>`); 306 edges whose `way` property differs from the `osm/way/<id>/<n>` edge id (handled by `_edge_way_id`).
- Raw OSM roads: `outputs/rva_gis_metro_expansion/rva_roads.geojson` (circle), sha256 `ee8b55be…`.
- Legacy `data/metro_drive.json` (sha256 `e1a5cdb0…`) is skipped for expanded scenes.

## Graph and report

- `python tools/build_gps_graph.py` →
  - 17,630 nodes, 19,324 edges, 675 streets; `source_mode = expanded_scene`
  - `scene_generation = free_drive_43432375149e9e72`, generation hash `8eea8412a9ce8523dd6c89b27208e725faa22f4d020b11c31df5f404d0d70067`
  - file `godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json`, sha256 `705d3fc2b9eb3687992fbe7ad3499afa9440c4e186a611cb3c7ddbab18ddab7e`, 2,435,563 bytes
  - Byte-identical to Pilot-RC's graph regenerated at 11:20.
- `python tools/audit_gps_connectivity.py --out reports/gps_connectivity_report.json` → 0 defects, deterministic (`rva-gps-connectivity-audit/1`).

## Code changes

### `godot/station_trial/gps_router.gd`

- Compact graph carries `scene_generation`.
- Strict validation on load: required boolean flags, no dangling nodes, valid indices and flags, no freeway+foot edge. A rejected graph clears router state and returns `false`.
- `load_from_dictionary` resets node/edge/street counts.
- `verify_generation(manifest, token)` accepts the scene generation token `free_drive_<16hex>` and rejects missing or mismatched tokens.

### `godot/station_trial/gps_navigator.gd`

- `setup(driver, hud, graph_path := "")` requires:
  1. non-empty scene `free_drive_generation` and a verified compact graph built for that generation, or
  2. a legacy scene network that passes validation.
- If neither is true, navigation is disabled: `navigation_available = false`, `fallback_active = true`, HUD shows the disabled message. `set_destination` refuses with the message, and `_request_current_route` is guarded.
- Stale, missing, or malformed graph data can never enable wrong-way or wrong-access routing.

### `tools/build_gps_graph.py`

- `expanded_scene` mode when the scene has `metadata/neighborhood_extension`; no legacy metro overlay; hash includes `source_mode` and `scene_generation`.
- Scene must have a manifest and a generation token.
- `_edge_way_id(edge)` prefers the OSM way id in the edge id over the `way` property. This fixes wrong-way tagging from the cook `way` bug (for example Roseneath Road 297843648 and Robert E. Lee Memorial Bridge 265141470 vs Spring Street 265141472).
- Explicit boolean base flags only; `_load_raw_ways` skips non-integer `osm_id`.
- CLI: `--scene --metro --raw-roads --out`.

### `tools/audit_gps_connectivity.py`

- Expanded-scene graphs skip legacy metro checks (`metro_drive_status = "skipped: expanded scene network is authoritative"`), and use the expanded-scene intersection and missing-way rules.
- Direction and access checks compare base edges strictly (wrong-way and missing directions), verify clip-node edges by raw geometry, and report `base_network_unverified_edges` if any clip edge cannot be resolved.
- `stale_graph_generation` defect when the graph generation does not match the scene file.
- `duplicate_node_pairs` counts same-way pairs only; distinct parallel ways are reported as `parallel_distinct_way_pairs` info.
- Closure analysis and closure-critical edge finding retained.

### Tests

- `godot/station_trial/tools/test_gps_router.gd`: 139 assertions. Adds malformed compact/legacy fixtures, generation checks, navigator gate/fallback/disabled fixtures, and routing regressions.
- `godot/station_trial/tools/verify_gps_navigation.gd`: +2 live assertions (navigation available with no fallback, graph generation equals scene generation).
- `tests/test_gps_graph_connectivity.py`: 29 tests. Adds scene-generation, clip-edge, parallel-edge, stale-report, malformed compact/legacy and expanded-scene fixtures.

## Corrected-map audit result compared with the old baseline

| Metric | Old map baseline (19,044 nodes) | Circle expanded scene (17,630 nodes) |
| --- | ---: | ---: |
| Defects | 0 | 0 |
| Core (strongly connected car) nodes | 16,847 | 16,964 |
| Disconnected car nodes | 2,194 (+3 foot-only) | 666 (0 foot-only) |
| Weak components | 79 | 107 |
| Isolated nodes | 77 | 1 |
| Named streets | 377 | 675 |

Circle graph detail:

- Node classes: core 16,964; entry_only 346; exit_only 319; isolated 1.
- Components: 56 one-way entry stubs (347 nodes), 51 one-way exit traps (319 nodes). Terminal reasons: `osm_dead_end` 34, `selection_boundary` 72.
- Direction and access: base network permission mismatches 0; clip edges checked 13; unverified 0; metro mismatches 0 (skipped).
- Integrity: malformed 0, flag-zero 0, foot-only edges 0, freeway with foot 0, duplicate node pairs 0, parallel distinct-way pairs 0.
- Intersections: 3,298 shared OSM nodes; 3,262 represented; 36 outside the built network; 0 unrepresented.
- Closure resilience: 8 of 8 closure scenarios keep a route.
- Snap: 10 car anchors snap to core; `broad_i95` snaps to an exit-only sink node (48.0 m) that has a usable incoming car arc; `belle_isle_quarry` is not car accessible (foot only).
- Findings: `GPS-CONN-F001` warning `one_way_entry_stub`, `GPS-CONN-F002` warning `one_way_exit_trap`, `GPS-CONN-F003` info `closure_critical_edges`.

## Test evidence (run 30 Dec on the corrected inputs)

| Check | Command | Result |
| --- | --- | --- |
| Python audit tests | `python -m unittest tests.test_gps_graph_connectivity` | 29 tests OK |
| Router fixtures | `Godot --headless --fixed-fps 60 --path godot/station_trial --script res://tools/test_gps_router.gd` | `GPS_ROUTER_FIXTURE_SUMMARY passed=139 failed=0`, exit 0 |
| Live navigation | `Godot --headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_gps_navigation.gd` | `GPS_VERIFY_SUMMARY passed=49 failed=0`, exit 0, 0 script errors |
| Geometry validation | `Godot --headless --fixed-fps 60 --path godot/station_trial --script res://tools/validate_gps_graph.gd` | `nodes=17630 edges=19324 supported=19324 unsupported=0 bad_access=0 disconnected_car_nodes=666`, exit 0 |

Live navigation detail (`verify_gps_navigation.gd`, 49 passed):

- Compact graph loads in 171.7 ms, 18.1 MB. Route mean 9.2 ms, max 30.2 ms.
- All 8 test routes succeed through the live scene (Shockoe Bottom, Church Hill, Downtown, Broad St / I-95, Jefferson Park, Libby Hill).
- Scene generation is verified, `navigation_available` is true, `fallback_active` is false, and graph `scene_generation` equals scene metadata.
- HUD route, arrival, panel, detour, closure, pedestrian and PilotMap GPS tab assertions pass.

Notes:

- The worktree needs the RC asset links (junctions to `RTAA-EastMain/godot/station_trial/assets/*`), `east_scenery.scn`, and the copied `.godot/imported` cache to run the live scene tests. These are untracked/ignored and not part of the branch.
- `validate_gps_graph.gd` loads every GIS cell in radius 10 km and raycasts all 19,324 edges; it takes about 4.5 minutes on the circle map. Its report is `reports/gps_graph_validation.json` (scene manifest `825cc3b0…`). The only log error is the pre-existing `Missing Belle Isle 3DEP strip` world asset warning.

## Integration into Pilot-RC

Pilot-RC already has the same graph file (`705d3fc2…`) and an audit report with the same counts (0 defects). To take the hardened code:

```bash
git -C Pilot-RC checkout feat/gps-routing-hardening -- \
  godot/station_trial/gps_router.gd \
  godot/station_trial/gps_navigator.gd \
  godot/station_trial/tools/test_gps_router.gd \
  godot/station_trial/tools/verify_gps_navigation.gd \
  tools/build_gps_graph.py \
  tools/audit_gps_connectivity.py \
  tests/test_gps_graph_connectivity.py \
  reports/gps_connectivity_report.json \
  reports/gps_graph_validation.json \
  docs/GPS_Routing_Hardening_Handoff.md
python -m unittest tests.test_gps_graph_connectivity
python tools/build_gps_graph.py
python tools/audit_gps_connectivity.py --out reports/gps_connectivity_report.json
```

- Do not stage or commit `godot/station_trial/assets/rva_gis/` or `outputs/` (ignored inputs).
- If the scene is recooked, the generation token changes: rebuild the graph and the report, and rerun the router, live navigation and Python checks.
- Do not merge this branch into `main`.
