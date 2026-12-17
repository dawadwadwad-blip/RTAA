# RVA: Aggressive Altruism

An offline civic open-world game set on real Richmond streets. **Godot 4.7.2 and GDScript are authoritative.** The art target is late PS2 to early PS3, with simplified but recognizable streets, building proportions, rooflines and façade details at walking and driving distance.

**[The Pilot](docs/RVA_PILOT_STORY.md) is the active campaign.** It follows Ren Marlowe, a kei truck and a one-dollar budget through neighborhood work orders in Bichmond. Current playable scope is Church Hill and Shockoe. Geographic expansion requires owner review.

| Path | Purpose |
| --- | --- |
| [godot/station_trial](godot/station_trial/project.godot) | Current game source, scenes, work orders, driving, walking, saves and offline streaming |
| [godot/gameplay_core](godot/gameplay_core/project.godot) | Godot fixture project for the portable Work Order, Freebuff, Autumn campaign and traffic/pedestrian systems. Integration into the playable game is pending |
| [DEV_STATE.md](DEV_STATE.md) | Verified local checkpoint, remote status and known gaps |
| [Remote task queue](docs/Remote_Development_Queue.md) | Source-only tasks, owner-machine tasks and acceptance commands |
| [Architecture](ARCHITECTURE_MANIFEST.md) | Runtime and offline content pipeline boundaries |
| [Remote modules](docs/Remote_Gauntlet_Modules.md) | Freebuff systems and fixture interfaces |
| [Windows game setup](docs/Richmond_Offline_Free_Drive.md) | Instructions for a machine with the offline GIS bundle and authoring cache |

Start with [AGENTS.md](AGENTS.md) when developing from a fresh clone. The repository default branch, `main`, is the integration base.

| Development reference | Purpose |
| --- | --- |
| [Portable Autumn campaign](docs/Autumn_Campaign.md) | Five-mission fixture, public-comment minigame, playtester and integration instructions |
| [Traffic and pedestrians](docs/Traffic_Simulation.md) | Portable graph, lane routing, signals, spawn/density, LOD, deterministic tests and benchmark |
| [Church Hill backlog](docs/Church_Hill_Sol_Next_100.md) | Playable slice and owner-machine verification work |
| [Quality gates](docs/Quality_Gates.md) | Remote and local checks and the Ralph/Gauntlet execution contract |
| [Richmond Gauntlet](docs/Richmond_Gauntlet.md) | Local controller and milestone tracking |
| [Screen-printed Richmond](docs/Richmond_Screen_Print_Experiment.md) | Experimental art direction and review criteria |

## Verify a fresh checkout

Use Python 3.11+, the existing GIS dependencies in `requirements-gis.txt`, and Godot 4.7.2. Run from the repository root.

```sh
python tools/quality_gate.py
python -m unittest discover -s tests -p 'test_quality_gate.py' -v
python -m unittest discover -s tests -p 'test_mission_contract.py' -v
python -m unittest discover -s tests -p 'test_facade_layout.py' -v
```

Before opening the playable project, run `python tools/compile_pilot_work_orders.py` to generate the catalog from the checked-in Pilot data.

The source checkout includes lightweight art and source fixtures. The full Richmond scene requires the separately prepared offline GIS bundle and generated bake. These are excluded from GitHub along with photos, caches and packaged builds. Report any test requiring these dependencies as local-only.

The UE5 plugin under `Plugins/RVACivic` and the Unreal audit and integration references are legacy. Mara Bell’s earlier campaign and v2 mission records are legacy design and fixture references. See the [legacy index](docs/Legacy_Unreal.md) for both.

## Resume in a fresh AI conversation

Read [AGENTS.md](AGENTS.md), the quick resume in [DEV_STATE.md](DEV_STATE.md), and the [remote queue](docs/Remote_Development_Queue.md). Check recent commits, active branches and agent ownership; select the highest-priority unblocked task. Read only relevant architecture/story/source files, implement a bounded change, run applicable quality gates, checkpoint and update the existing state/queue. Continue independently within the zero-additional-cost budget; ask the owner only for consequential decisions, genuine blockers or visual/gameplay acceptance. Do not restart the project or infer local validation from remote fixtures.

