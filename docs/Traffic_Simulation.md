# Traffic and pedestrian simulation

**Status:** implemented and verified headlessly in `godot/gameplay_core` on branch `freebuff/rva-traffic-pedestrians`. The simulation is engine-independent GDScript with a synthetic four-neighborhood test grid, a pilot-export adapter and a `traffic` quality gate. A `traffic_debug.tscn` scene now draws that grid and its agents for inspection on a machine with a display, and a headless placement suite verifies its transforms. The simulation is **not** wired into the playable Richmond scene, no rendered frame exists here, and its performance has only been measured in the cloud sandbox. Owner-machine runtime and visual validation remain pending.

## Scope

Ten foundational systems, all implemented and covered by deterministic tests:

| System | Implementation |
| --- | --- |
| Road and intersection graph | `RVATrafficGraph` builds directed arcs with lanes, speed, heading, district and junction control from JSON |
| Lane-aware routing | Lane plan per route leg (curb lane for straight/right, left lane for left turns), deterministic Dijkstra with turn penalties |
| Traffic signals and stop signs | `RVATrafficSignal` two-axis fixed-time cycle with green/amber/all-red; FIFO stop-all junctions with a dwell |
| Vehicle spawning and despawning | Seeded lane seeding with clearance, arrival removal, LOD culling and district/time-of-day demand |
| Basic collision avoidance | Car-following with a car-length buffer, stop-line braking and downstream-lane clearance at junctions |
| Pedestrian navigation and crosswalks | Sidewalk offsets, corner turns, signal-or-gap crossing, interpolated crossing move |
| Neighborhood traffic density | Per-district vehicle and pedestrian weights (Downtown, Shockoe Bottom, Church Hill, Carytown) |
| Time-of-day population | Piecewise demand curve, morning/evening peaks, quiet small hours |
| Distance-based detail | Near/mid/far tiers by focus distance; mid agents update every other tick, far agents freeze, distant agents cull |
| Deterministic tests and benchmarks | 132 checks, a seeded replay hash, routing stability and a measured 240-tick benchmark |

It is deliberately GTA-III-era traffic: lane-following cars on a fixed network, signal cycles, simple queueing and sidewalk pedestrians. It is not a rigid-body vehicle simulator and does not model player collisions, turning-traffic/pedestrian conflicts or visibility-based spawning.

## Files

| File | Purpose |
| --- | --- |
| [`traffic/rva_traffic_graph.gd`](../godot/gameplay_core/traffic/rva_traffic_graph.gd) | Graph, validation, arcs, lanes, turns, routing, closures, road-state adapter, pilot-export adapter |
| [`traffic/rva_traffic_signal.gd`](../godot/gameplay_core/traffic/rva_traffic_signal.gd) | Two-axis fixed-time controller and pedestrian walk phase |
| [`traffic/rva_vehicle_agent.gd`](../godot/gameplay_core/traffic/rva_vehicle_agent.gd) | Lane-following car: speed control, car-following, stop line, turn speed, route hand-off |
| [`traffic/rva_pedestrian_agent.gd`](../godot/gameplay_core/traffic/rva_pedestrian_agent.gd) | Sidewalk walker with waiting, crossing and stretch counting |
| [`traffic/rva_traffic_sim.gd`](../godot/gameplay_core/traffic/rva_traffic_sim.gd) | Deterministic tick loop, spawning, density, time of day, LOD, junction permission, statistics |
| [`traffic/synthetic_city.json`](../godot/gameplay_core/traffic/synthetic_city.json) | Explicit synthetic 12-node, 17-edge grid with four neighborhoods, two signals, two stop-all junctions, one blocked turn and two one-way edges. Not Richmond geometry |
| [`traffic/traffic_debug_scene.gd`](../godot/gameplay_core/traffic/traffic_debug_scene.gd) | Rendered debug view: road slabs, sidewalks, junction markers, cars and pedestrians drawn from simulation state at a fixed 30 Hz |
| [`traffic/traffic_debug.tscn`](../godot/gameplay_core/traffic/traffic_debug.tscn) | The debug scene root (`Space` pause, `R` reseed) |
| [`tests/run_traffic.gd`](../godot/gameplay_core/tests/run_traffic.gd) | Headless suite and compact report at `outputs/traffic_sim/report.json` |
| [`tests/run_traffic_scene.gd`](../godot/gameplay_core/tests/run_traffic_scene.gd) | Headless placement suite for the debug scene and report at `outputs/traffic_sim/scene_report.json` |
| [`tests/fixtures/pilot_graph_synthetic.json`](../godot/gameplay_core/tests/fixtures/pilot_graph_synthetic.json) | Synthetic fixture in the documented pilot export shape, used only to test the adapter |
| [`tests/fixtures/pilot_graph_synthetic_ragged.json`](../godot/gameplay_core/tests/fixtures/pilot_graph_synthetic_ragged.json) | Second synthetic fixture: one-way ways, absent signal table, mixed lane counts, dangling edge and turn references |
| [`tests/fixtures/pilot_graph_synthetic_signals.json`](../godot/gameplay_core/tests/fixtures/pilot_graph_synthetic_signals.json) | Third synthetic fixture: a signal table with one usable plan, one plan without green and one undefined node reference |

## Graph schema

```json
{"schema": "rva-traffic-graph/1",
 "nodes": [{"id": "n0", "x": 0, "z": 0, "signal": "sg0", "stop": "all", "district": "church_hill"}],
 "edges": [{"id": "e0", "a": "n0", "b": "n1", "lanes": 2, "speed": 11,
            "oneway": "both", "sidewalk": true, "district": "church_hill"}],
 "signals": [{"id": "sg0", "green": 8, "amber": 2.5, "all_red": 1.5, "offset": 0}],
 "blocked_turns": [{"via": "n1", "from": "e0", "to": "e1"}]}
```

- Coordinates are meters in the x/z plane; +x is east and +z south. Right-hand traffic.
- `lanes` is lanes **per direction**. An edge becomes one arc (`/ab` or `/ba`) or two, according to `oneway`.
- Lane 0 is the curb lane; lane `lanes - 1` is the left-turn lane. Left turns use the left lane, straight and right turns the curb lane.
- A turn is a right when the heading change is positive (toward +z), a left when negative, and a U-turn when it reverses more than 135°. U-turns are excluded from routing.
- Turn penalties are 2.5 s left, 0.6 s right, 60 s U-turn. Equal-cost routes resolve by arc id, so a route is stable between runs.
- `blocked_turns` removes one directed turn at a via node, matching the documented OSM turn restrictions.
- Closures: `set_edge_closed(edge, true)` removes both directions. `apply_road_state(RVARoadState)` applies the authored `closed` states whose segment ids match edge ids. `reversed` and `bike_lane` states are **not** interpreted here; wiring those needs direction and mode handling the port does not yet have.
- Signals are referenced by node. Nodes without a signal or stop-all are uncontrolled.

### Pilot export adapter

`RVATrafficGraph.from_pilot_export(data)` converts the documented `nodes` / `edges` / `forward` / `backward` / `blocked_car_turns` export shape into this schema. It is deliberately tolerant of the gaps a real export has:

- nodes may arrive as an array or an id-keyed object, using `x`/`z`, `x`/`y` or a two-entry `position`;
- a present but empty `forward`/`backward` mode list means *no access* in that direction, a missing key means *unspecified* (cars allowed), and an explicit `oneway` flag is honoured when the mode lists are absent;
- lane counts come from `lanes`, or the larger of `forward_lanes`/`backward_lanes`; non-numeric or non-positive values fall back to the default;
- speed comes from `speed` and is read as metres per second with no unit conversion;
- a signal table is passed through when present, and node signal references the table does not define are cleared rather than failing the load;
- edges with unknown endpoints or no car access, and blocked turns whose node or edges did not survive, are dropped instead of rejecting the whole graph, and the adapter reports the counts as `dropped_edges` and `dropped_blocked_turns`.

The adapter is tested against three synthetic fixtures (clean shape, ragged export and signal table), but **it has not been run against `outputs/pilot_street_graph.json`**, which is not committed and requires the locked OSM capture on the owner machine.

## Behaviour

**Signals.** Each controller serves east-west and north-south approaches for `green` seconds, then `amber`, then `all_red`, then the cross axis. `state_for(heading, time)` is green only during the matching green phase; amber is treated as red for entry. Pedestrians walk parallel to the green axis (`walk_for`), and the suite verifies that conflicting axes are never green together.

**Stop-all junctions.** A car requests permission when approaching. Requests queue by arrival time, then vehicle id. The head of the queue crosses after `STOP_DWELL` (1.2 s) and only when the junction is unoccupied and the downstream lane has room.

**Vehicles.** A car accelerates toward the lower of its edge speed and the safe gap speed, brakes for a red light or stop line, slows for turns within 20 m, and holds the line rather than entering a full downstream lane. Following keeps a 4.4 m car length plus 1.5 m buffer. Entry permission is rechecked on every tick, so a green light does not authorise blocking the box.

**Pedestrians.** Walkers follow sidewalk offsets outside the roadway. At a corner they choose a next edge, then cross only when the signalised walk phase is green, or — unsignalised — when no moving vehicle is within 18 m. Crossing takes 2.6 s and interpolates across the corner. After four stretches the walker despawns.

**Spawning, density, time of day.** District weights are Downtown 1.0/1.0, Shockoe Bottom 0.7/0.75, Church Hill 0.55/0.6 and Carytown 0.4/0.45 for vehicles/pedestrians. Global caps are configuration. `target_*` distributes the global cap by weight and the time-of-day curve (`0:00` 0.15, `08:00` 1.0, `11:00` 0.75, `16:00` 1.0, `19:00` 0.7, `22:00` 0.35, `24:00` 0.15). Spawning seeds a free lane position with clearance (14 m vehicles, 1.5 m pedestrians), then the simulation spawns or despawns one agent per district per half-second toward the target. Cars achieve their route; culling and arrival count as despawns.

**Level of detail.** `detail_radius` (default 110 m) and `far_radius` (220 m) are measured from the focus point supplied to `step()`. Near agents step at the fixed dt. Mid agents step every other tick with 2× dt. Far agents freeze. Agents beyond `cull_radius` (320 m) are removed. This is deterministic because it depends on tick parity, not frame time.

## Determinism

- One fixed timestep, one seeded `RandomNumberGenerator`; no engine physics, frame delta or dictionary-order behaviour.
- Routes are deterministic; spawn candidates and goals are chosen from ordered arrays.
- `state_hash()` hashes every vehicle and pedestrian position/state. The suite runs two simulations with the same seed for 600 ticks and compares hashes and counts, then checks that a different seed diverges.

## Verify

```sh
godot --headless --path godot/gameplay_core --script res://tests/run_traffic.gd
python tools/quality_gate.py --gate traffic
```

Actual results on `freebuff/rva-traffic-pedestrians`:

| Check | Result |
| --- | --- |
| `run_traffic.gd` | exit 0 — **132 checks, 0 failures** (including 31 adapter checks across three fixtures), 8/8 groups completed; report at `outputs/traffic_sim/report.json` |
| Replay | 600 ticks, same seed: identical hash and counts (49 vehicles, 60 pedestrians); different seed diverges |
| Benchmark | 105 vehicles + 245 pedestrians seeded, 240 ticks: **3,334 ms**, 13.89 ms/tick, 39.7 µs per agent update on the cloud CPU; 15 s budget |
| `quality_gate.py --gate traffic` | exit 0 — `traffic: passed` (unchanged; the placement suite is separate) |
| `run_traffic_scene.gd` | exit 0 — **31 checks, 0 failures**; report at `outputs/traffic_sim/scene_report.json` |
| Debug scene smoke | `godot --headless ... res://traffic/traffic_debug.tscn --quit-after 120` exit 0, no script errors |

The suite groups are `graph_and_routing` (including the pilot adapter and road-state closure), `signals`, `vehicles`, `pedestrians`, `density_and_time`, `level_of_detail`, `determinism` and `benchmark`. A group-completion check prevents a suite that aborts mid-group from being reported as a pass.

## Rendered debug scene

`traffic/traffic_debug.tscn` is a small inspection view, not a game. It builds the synthetic grid, populates it with seeded traffic and walks the simulation at a fixed 30 Hz accumulator. Each vehicle and pedestrian is drawn from the agent's own `position(graph)` and heading; nothing is written back to the simulation.

```sh
godot --path godot/gameplay_core res://traffic/traffic_debug.tscn
```

- Road slabs are coloured by district, with a centre line on two-way edges, sidewalk slabs at the graph's own sidewalk offsets, and junction markers coloured by control (blue signal, orange stop-all, grey uncontrolled).
- A fixed isometric camera frames the whole 180 x 120 m grid and a HUD reports seed, hour, tick, elapsed time and live agent counts.
- `Space` pauses or resumes; `R` reseeds and repopulates. Movement is tick-driven, so a paused frame is a still.
- Nothing here changes the simulation: the suite's `traffic` gate and replay hash are untouched, and the placement suite checks that drawing the same seed produces the same 60-tick state hash as a plain `RVATrafficSimulation` run.

Headless placement check (no display or GPU required):

```sh
godot --headless --path godot/gameplay_core --script res://tests/run_traffic_scene.gd
```

It instantiates the real scene outside the tree — Node3D tree, meshes, camera, light, HUD — and verifies that every edge has a road slab at its midpoint with the graph's width and length and the edge's heading, every two-way edge has a centre line, every edge has both sidewalk slabs at `sidewalk_position`, every node has a junction marker carrying its control type, the camera aims at the grid centre and its frame covers the corners, every agent node matches `position(graph)`, vehicles stay inside their roadway corridor while pedestrians stay outside it, and agent nodes track spawns and despawns over 60 ticks. It writes `outputs/traffic_sim/scene_report.json`.

## Owner-machine integration

1. Open `godot/gameplay_core/traffic/traffic_debug.tscn` on the owner machine first: it is the quickest way to see the current agent behaviour, district colours and junction controls before any real map exists.
2. Export the pilot graph locally (`python tools/run_task.py S1-03 -- python tools/pilot_street_graph.py`), then convert it with `RVATrafficGraph.from_pilot_export`. Author lanes, speeds, oneway overrides, sidewalks, signals and stop controls; the GIS export does not carry them.
3. Add signal plans and stop-all nodes for the playable junctions, and confirm closures map to authored segment ids before calling `apply_road_state`.
4. In a rendered scene, instantiate the simulation once and advance it from a fixed-step accumulator (30 Hz): `sim.step(1.0/30.0, Vector2(player.x, player.z), clock.hour)`. Render vehicles and pedestrians as instanced meshes driven from agent state; `traffic_debug_scene.gd` is the small reference for that bridge. Do not add physics bodies for ambient agents until player collision behaviour is designed.
5. Tune the focus point to the player or camera, and choose radii that keep spawns and LOD transitions out of view. The current radii are prototype values, not tuned for the Richmond scene.
6. Measure frame cost on the target machine, check for LOD popping and spawn visibility, exercise pedestrian crossings at signalised corners, and record the results. Visual and gameplay acceptance remain owner-machine decisions.

## Known limitations

- The test world is a synthetic 60 m grid; it is not Richmond and makes no geographic claim.
- The pilot-export adapter is tested on three synthetic fixtures only. Real lane, speed and signal data must still be authored, and km/h limits are not converted to metres per second.
- Vehicles never change lanes; the lane plan is fixed per route leg.
- Pedestrian crossings use the parallel green phase and do not model turning conflicts, curb ramps or crossing crowds.
- No player vehicle, rigid-body collision, damage or navigation mesh is simulated.
- The benchmark is one cloud CPU sample. Compare only on matched hardware; the 15 s budget is a regression guard, not a target.
- The debug scene is a synthetic-grid inspection aid. It has been placement-checked headlessly but **never rendered here**: lighting, materials, LOD popping and frame cost are unverified, and there is no screenshot, animation or audio.
