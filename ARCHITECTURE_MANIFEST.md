# RVA — The Pilot

[The Pilot story guide](docs/RVA_PILOT_STORY.md) governs all story, dialogue and gameplay design. Wilson White runs Bichmond’s Utopia Pilot Program with one year, one dollar and SUAV (Sport Utility Administrative Vehicle), a secondhand kei truck. He needs neighborhood signatures on a Compromise Map while keeping his public pledge to protect homes, parking spots and porches.

The playable project is Godot 4.7.2 in [godot/station_trial](godot/station_trial), starting at `pilot_start.tscn`. Follow the [open-world priorities](docs/Richmond_Open_World_First.md) for Church Hill and Shockoe Bottom. Keep archived materials, standalone regression fixtures and older engine prototypes out of narrative decisions.

## Runtime

The session menu creates or restores a profile. The campaign record stores progress, promises and neighborhood decisions. The opening introduces Wilma Hitchens and the Day One Pledge. The local Listening Tour links physical work, resident reviews and signatures to the Compromise Map.

- [Local decisions](data/pilot_work_orders.json) supply the authored choices compiled by tools/compile_pilot_work_orders.py.
- [World pipeline](docs/Richmond_World_Pipeline.md) covers the offline city.
- [Quality gates](docs/Quality_Gates.md) describe verification.
