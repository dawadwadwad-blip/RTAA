# Richmond Open World · RVA: The Pilot

An offline open-world comedy set in real Richmond, Virginia. You have one year, a kei truck and a one-dollar budget to build a utopia, and every neighborhood defines utopia differently. **The project targets Godot 4 with GDScript.** The Unreal Engine material in this repository is historical reference from an earlier phase and is not developed further; no Unreal C++, Blueprints or Unreal assets are added here. The graphical target is late PS2 to early PS3, with authentic Richmond geography and individual building façades.

## Start here

**Direction (November 25, 2026):** the story is *The Pilot*. It replaces the earlier Mara Bell plot; the map, GIS, Godot pipeline and both set pieces carry over.

- **[Story contract](docs/RVA_V2_STORY.md)** — Ren Marlowe, the neighborhoods, the Bichmond joke, the set pieces and the endings.
- **[Campaign plan](docs/RVA_Campaign.md)** and **[mission beats](docs/RVA_Mission_Beats.md)** — the 19-mission slate, five systems and the first Church Hill slice. The [gameplay contract](docs/RVA_V2_GAMEPLAY.md) states the intended systems.
- **[Godot work-order core](docs/Godot_Work_Order_Core.md)** — the engine-free errand and movement layer retained from the previous direction, with a headless test suite. Its mission data is a prototype pending the Pilot catalog.
- **[Architecture manifest](ARCHITECTURE_MANIFEST.md)** — the map, engine contract and historical Unreal record.
- **[Pilot data contract](docs/Pilot_Data_Contract.md)** — east-side coverage, source licences, projection grids and three street controls. GIS, terrain and façade content applies to either engine.
- **[Remote Gauntlet modules](docs/Remote_Gauntlet_Modules.md)** — interfaces, configuration and limits for the slice director, the stripe, Cold Patch pothole, Hill Climb delivery and Survey Stakes swap drivers, authored road states, the project checker and the façade generator.
- **[Freebuff handoff](ai_coordination/FREEBUFF_HANDOFF.md)** — what was built remotely, what needs local verification, and the next action.
- **[DEV_STATE.md](DEV_STATE.md)** — work completed and the evidence for each run.

## Check the gameplay core

Use Python 3.11+. The mission-data audit and its tests always run; the engine cases run when a Godot 4 binary is configured and skip otherwise.

```shell
python tools/mission_contract.py
python -m unittest tests.test_mission_contract -v
GODOT=/path/to/godot python -m unittest tests.test_godot_work_order -v
```

The engine runner reads its expectations from mission data, so a new case needs no GDScript:

```shell
godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd
```

Mission definitions live beside the Godot project in `godot/gameplay_core/missions/`; the contract is described in [the core document](docs/Godot_Work_Order_Core.md).

## Run the first-drive audit

The original Unreal prototype audit remains as a historical record. Place `Richmond_Unreal_First_Drive.zip` and optional `Richmond_Driving_Test.html` in `inputs/`, keeping the original download notices with both files.

```shell
python tools/run_task.py S0-01 -- python -m unittest discover -s tests -v
python tools/run_task.py S0-01 -- python tools/baseline_inventory.py --bundle inputs/Richmond_Unreal_First_Drive.zip --html inputs/Richmond_Driving_Test.html
```

`reports/baseline.json` gives the exact bundle hash, member list, route length and data counts. Attempts and their logs accumulate in `reports/runs/` and the runner refreshes `DEV_STATE.md` automatically.

## Historical Unreal material

[Richmond Open World Architecture](docs/Richmond_Open_World_Architecture.md), [the Sol execution manifest schema](docs/Sol_Execution_Manifest.schema.json), the [S0-01 prompt](docs/Sprint_0_Task_1_Sol_Prompt.md), the `RVACivic` plugin and the `S1-1x` Unreal cards record how the project was prototyped. Keep their engine-independent geography, campaign and gameplay content; do not build on their engine code.
