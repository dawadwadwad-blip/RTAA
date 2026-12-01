# RVA development state

## Engine and source

Godot 4.7.2 is authoritative. The playable project is `godot/station_trial/project.godot`. It starts at `pilot_start.tscn` and loads the offline Richmond Free Drive scene from a prepared GIS build. The current art target is late PS2 to early PS3, with geographically recognizable individual façades and rooflines. See [The Pilot](docs/RVA_PILOT_STORY.md) and the [screen-printed Richmond experiment](docs/Richmond_Screen_Print_Experiment.md).

## Verified owner-machine checkpoint

Local checkpoint `15841d96efade20ea8e90eb5fe2daf375fb2041a` records the latest verified Windows package. The extracted archive passed 43 checks and 24 payload hashes, including the North 21st Street walk and truck re-entry. Archive SHA-256 is `1cc40b0b41a8b13054b350ae8f419aca5d3a612701e8904b8c1505a24fabba62`. This integration includes source changes made after that checkpoint. Integration fixtures and owner-machine package validation have separate evidence.

Church Hill currently supports driving, walking, saved route choices, authored contacts and work orders. Moving traffic and ambient pedestrian populations in the playable scene remain open. The in-bounds 40-building façade study used a frozen 30/10 split and had zero usable held-out photographic reconstructions. Geographic expansion remains gated by owner review.

## Remote development

Freebuff tip `d0e95c24730e9fd4dc121f0e1844bfbb6de1fe64` is in the integration ancestry. Its Godot gameplay core, mission data, fixture tests and road-state modules remain available as a separate fixture project. Their presence does not imply that the playable station trial calls them.

Branch `freebuff/pilot-autumn-gauntlet` at `971b812` adds a portable five-mission Autumn campaign to the fixture project: data-driven missions A1–A5, an interactive synthetic trial scene, a seeded public-comment hearing, a deterministic playtester (250 checks) and scene test (93 checks, including all three hearing rounds answered through the panel, the Point of Order included), and a `campaign` quality gate. Remote gates assets, fixtures, campaign and geo pass. It does not modify `pilot_campaign.gd`, the production save or the Richmond scene; Carytown, Hanover/The Fan and the Festival Grounds are explicitly synthetic. Production integration and any visual review remain owner-machine work — see [Autumn_Campaign.md](docs/Autumn_Campaign.md).

Branch `freebuff/rva-traffic-pedestrians` adds a portable traffic and pedestrian simulation to the same fixture project: a lane-aware road/intersection graph with a pilot-export adapter, fixed-time signals and stop-all junctions, spawning/despawning against neighborhood and time-of-day demand, car-following and downstream clearance, sidewalk pedestrians with signal/gap crossings, distance LOD, a deterministic headless suite (122 checks, including 14 adapter checks against a ragged second fixture with one-way ways, an absent signal table and mixed lane counts) and a `traffic` gate. The same branch adds `traffic/traffic_debug.tscn`, a rendered debug view of the synthetic grid (`Space` pause, `R` reseed), plus a headless placement suite (`run_traffic_scene.gd`, 31 checks) that verifies every road, sidewalk, junction, camera and agent transform against simulation state and confirms the 60-tick replay hash is unchanged. The test city is synthetic; no GIS data or playable integration was exercised, and no frame was actually rendered here. See [Traffic_Simulation.md](docs/Traffic_Simulation.md); visual and real-map validation is owner-machine work (R-TR-02).

Choose a card from the [remote task queue](docs/Remote_Development_Queue.md). The [local development history](docs/Local_Godot_Development_History.md) refers to owner-machine evidence directories. [Freebuff history](docs/Freebuff_Development_History.md) and the [Freebuff handoff](ai_coordination/FREEBUFF_HANDOFF.md) preserve the remote record.
