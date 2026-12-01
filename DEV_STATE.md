# RVA development state

## Engine and source

Godot 4.7.2 is authoritative. The playable project is `godot/station_trial/project.godot`. It starts at `pilot_start.tscn` and loads the offline Richmond Free Drive scene from a prepared GIS build. The current art target is late PS2 to early PS3, with geographically recognizable individual façades and rooflines. See [The Pilot](docs/RVA_PILOT_STORY.md) and the [screen-printed Richmond experiment](docs/Richmond_Screen_Print_Experiment.md).

## Verified owner-machine checkpoint

Local checkpoint `15841d96efade20ea8e90eb5fe2daf375fb2041a` records the latest verified Windows package. The extracted archive passed 43 checks and 24 payload hashes, including the North 21st Street walk and truck re-entry. Archive SHA-256 is `1cc40b0b41a8b13054b350ae8f419aca5d3a612701e8904b8c1505a24fabba62`. This integration includes source changes made after that checkpoint. Integration fixtures and owner-machine package validation have separate evidence.

Church Hill currently supports driving, walking, saved route choices, authored contacts and work orders. Moving traffic and ambient pedestrian populations in the playable scene remain open. The in-bounds 40-building façade study used a frozen 30/10 split and had zero usable held-out photographic reconstructions. Geographic expansion remains gated by owner review.

## Remote development

Freebuff tip `d0e95c24730e9fd4dc121f0e1844bfbb6de1fe64` is in the integration ancestry. Its Godot gameplay core, mission data, fixture tests and road-state modules remain available as a separate fixture project. Their presence does not imply that the playable station trial calls them.

Branch `freebuff/art-asset-factory` adds a deterministic procedural art library to the fixture project: 90 assets across eight families (Gladys and 13 other vehicles, the eight-person cast, nine pedestrian presets, 24 street-furniture props, 22 civic props, four Standing Committee skeleton poses with swappable costumes, eight seasonal vegetation assets and a palette chart), 17 shared animation clips, nine fixed-camera showcase scenes and a catalogue exporter. It is covered by 77 headless checks behind a new `art-assets` gate. Everything is unshaded flat-colour primitives generated from GDScript data: no Blender, no third-party meshes, no new dependency, and outlines/halftone remain unimplemented reserved parameters. No frame was rendered, the assets are not yet wired into the playable scene, and the traffic/driving consumers are unchanged. See [Art_Asset_Factory.md](docs/Art_Asset_Factory.md).

Branch `freebuff/signature-setpieces` adds three portable set-piece prototypes to the same fixture project: The Donor Retreat (authored river route, raft handling, a pursuing flood, interactive rescues, floodgate consequence), Miss Birdie's House (evidence-gated decision, procedural lawsuit boss, house-relocation haul) and The Craving (vending network, curse meter, aroma hazards, seated failure). They share one objectives/difficulty/checkpoint/receipt core and a campaign ledger that pays each receipt once, and they are covered by a deterministic input-driven playtester (87 checks) behind a new `setpieces` gate. Every route is synthetic, the scenes have only been smoke-run headlessly, and no frame was rendered here, so rendering, feel and comedy stay owner-machine. See [Signature_SetPieces.md](docs/Signature_SetPieces.md).

Choose a card from the [remote task queue](docs/Remote_Development_Queue.md). The [local development history](docs/Local_Godot_Development_History.md) refers to owner-machine evidence directories. [Freebuff history](docs/Freebuff_Development_History.md) and the [Freebuff handoff](ai_coordination/FREEBUFF_HANDOFF.md) preserve the remote record.
