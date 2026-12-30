# RVA — The Pilot

[The Pilot story guide](docs/RVA_PILOT_STORY.md) governs all story, dialogue and gameplay design. Wilson White runs Bichmond’s Utopia Pilot Program with one year, one dollar and SUAV (Sport Utility Administrative Vehicle), a secondhand kei truck. He needs neighborhood signatures on a Compromise Map while keeping his public pledge to protect homes, parking spots and porches.

The playable project is Godot 4.7.2 in [godot/station_trial](godot/station_trial), starting at `pilot_start.tscn`. Follow the [open-world priorities](docs/Richmond_Open_World_First.md) for Church Hill and Shockoe Bottom. Keep archived materials, standalone regression fixtures and older engine prototypes out of narrative decisions.

[Free-roam games and mission tone](docs/Pilot_Office_Hours.md) · Stop SUAV and press G for Hill Roll or B for Coffee Run.

## Historical GIS setup

## Run the first-drive audit

Use Python 3.11+ from the project root. Place the existing `Richmond_Unreal_First_Drive.zip` and optional `Richmond_Driving_Test.html` in `inputs/`. Keep the original download notices with both files.

```shell
python tools/run_task.py S0-01 -- python -m unittest discover -s tests -v
python tools/run_task.py S0-01 -- python tools/baseline_inventory.py --bundle inputs/Richmond_Unreal_First_Drive.zip --html inputs/Richmond_Driving_Test.html
```

`reports/baseline.json` gives the exact bundle hash, member list, route length and data counts. Repeating the audit gives the same inventory for the same input bytes. Attempts and their logs accumulate in `reports/runs/` and the runner refreshes `DEV_STATE.md` automatically.

The [pilot data contract](docs/Pilot_Data_Contract.md) records east-side coverage, source licenses, projection grids and three street controls. **S1-01** begins with two adjacent terrain tiles. **S0-03** is the separate Unreal smoke test on the target PC.
