# The Pilot

[The Pilot story guide](docs/RVA_PILOT_STORY.md) governs all story, dialogue and gameplay design. Wilson White runs Richmond's Utopia Pilot Program with one year, one dollar and SUAV (Sport Utility Administrative Vehicle), a secondhand kei truck. He needs neighborhood signatures on a Compromise Map while keeping his public pledge to protect homes, parking spots and porches.

The playable project is Godot 4.7.2 in [godot/station_trial](godot/station_trial), starting at `pilot_start.tscn`. Follow the [open-world priorities](docs/Richmond_Open_World_First.md) for Church Hill and Shockoe Bottom. Keep archived materials, standalone regression fixtures and older engine prototypes out of narrative decisions.

[Free-roam games and mission tone](docs/Pilot_Office_Hours.md) · Stop SUAV and press G for Hill Roll or B for Coffee Run.

## Integration inventory (2026-12-31)

See [docs/Integration_Inventory_20261231.md](docs/Integration_Inventory_20261231.md) for the updated branch-by-branch audit, already-published SHAs (`0a78116`, `8a3eb86`, `09f742d`, `4f324c7`), pending publication queue, and Astra integration priorities.

## Development status

- Active playable scope: Church Hill, Shockoe Bottom, and Downtown Free Drive in Godot 4.7.2.
- Latest integration candidate: `integration/day-one-alpha` (`ddaf3d6`), which already integrates `rc/the-pilot-20261230` (`32902a3`), `feat/unified-pause-session-lifecycle` (`ecfc783`), `feat/gps-routing-hardening` (`ec42ec1`), `feat/graphics-settings` (`7ed52eb`), `feat/input-bindings` (`fb3f13f`), `feat/world-interaction` (`fbce276`), `feat/player-vehicle-recovery` (`7905a30`), `feat/audio-settings` (`65a04d3`), and `feat/environmental-ambience` (`d8c97eb`).
- Staging & landmarks: `integration/deferred-landmark-staging` (`9690aee`), `integration/monumental-church-pilot` (`fad8860`), `perf/interior-visibility` (`ed5b57b`), and `integration/wickham-house-pilot` (`3f2d70e`).
- Already published on `origin`: `perf/expanded-streaming-integration` (`0a78116`), `codex/street-network-completion` / `tools/freeway-crossing-diagnostics` (`8a3eb86`), `feat/save-integrity` (`09f742d`), `fix/development-tool-references` (`4f324c7`), and `codex/build-integrity-preflight` (`dedc598`).

## Historical GIS setup

## Run the first-drive audit

Use Python 3.11+ from the project root. Place the existing `Richmond_Unreal_First_Drive.zip` and optional `Richmond_Driving_Test.html` in `inputs/`. Keep the original download notices with both files.

```shell
python tools/run_task.py S0-01 -- python -m unittest discover -s tests -v
python tools/run_task.py S0-01 -- python tools/baseline_inventory.py --bundle inputs/Richmond_Unreal_First_Drive.zip --html inputs/Richmond_Driving_Test.html
```

`reports/baseline.json` gives the exact bundle hash, member list, route length and data counts. Repeating the audit gives the same inventory for the same input bytes. Attempts and their logs accumulate in `reports/runs/` and the runner refreshes `DEV_STATE.md` automatically.

The [pilot data contract](docs/Pilot_Data_Contract.md) records east-side coverage, source licenses, projection grids and three street controls. **S1-01** begins with two adjacent terrain tiles. **S0-03** is the separate Unreal smoke test on the target PC.
