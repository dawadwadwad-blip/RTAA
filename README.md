# The Pilot

[The Pilot story guide](docs/RVA_PILOT_STORY.md) governs all story, dialogue and gameplay design. Wilson White runs Richmond's Utopia Pilot Program with one year, one dollar and SUAV (Sport Utility Administrative Vehicle), a secondhand kei truck. He needs neighborhood signatures on a Compromise Map while keeping his public pledge to protect homes, parking spots and porches.

The playable project is Godot 4.7.2 in [godot/station_trial](godot/station_trial), starting at `pilot_start.tscn`. Follow the [open-world priorities](docs/Richmond_Open_World_First.md) for Church Hill and Shockoe Bottom. Keep archived materials, standalone regression fixtures and older engine prototypes out of narrative decisions.

[Free-roam games and mission tone](docs/Pilot_Office_Hours.md) · Stop SUAV and press G for Hill Roll or B for Coffee Run.

## Integration inventory (2026-12-31)

See [docs/Integration_Inventory_20261231.md](docs/Integration_Inventory_20261231.md) for the full branch-by-branch audit, remote sync status, dependencies, remaining blockers, superseded/experimental branches, and prioritized integration queue for Astra.

## Development status

- Active playable scope: Church Hill, Shockoe Bottom, and Downtown Free Drive in Godot 4.7.2.
- Latest integration candidate: `integration/day-one-alpha` (`ddaf3d6`), combining `rc/the-pilot-20261230` (`32902a3`), GPS routing hardening, player/vehicle recovery, graphics settings, input bindings, world interaction, unified pause session lifecycle, and `feat/environmental-ambience` (`d8c97eb`).
- Active landmark/interior lines: `perf/interior-visibility` (`ed5b57b`, includes `integration/wickham-house-pilot` and `feat/wickham-house-interior`) and `feat/monumental-church` (`9529dc9`).
- Build & tooling: `codex/build-integrity-preflight` (`dedc598`, synced), `codex/street-network-completion` (`8a3eb86`), and `perf/expanded-streaming-integration` (`0a78116`).
- Remaining work: publish pending local branches from Windows PowerShell (outside sandbox), complete in-game visual/audio acceptance, reconcile `codex/street-network-completion` + `feat/monumental-church` + `perf/interior-visibility` into the integration candidate, and resolve `main` rename when approved.

## Historical GIS setup

## Run the first-drive audit

Use Python 3.11+ from the project root. Place the existing `Richmond_Unreal_First_Drive.zip` and optional `Richmond_Driving_Test.html` in `inputs/`. Keep the original download notices with both files.

```shell
python tools/run_task.py S0-01 -- python -m unittest discover -s tests -v
python tools/run_task.py S0-01 -- python tools/baseline_inventory.py --bundle inputs/Richmond_Unreal_First_Drive.zip --html inputs/Richmond_Driving_Test.html
```

`reports/baseline.json` gives the exact bundle hash, member list, route length and data counts. Repeating the audit gives the same inventory for the same input bytes. Attempts and their logs accumulate in `reports/runs/` and the runner refreshes `DEV_STATE.md` automatically.

The [pilot data contract](docs/Pilot_Data_Contract.md) records east-side coverage, source licenses, projection grids and three street controls. **S1-01** begins with two adjacent terrain tiles. **S0-03** is the separate Unreal smoke test on the target PC.
