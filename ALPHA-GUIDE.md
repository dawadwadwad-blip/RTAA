# Day One Alpha integration guide

The active candidate lives in Day-One-Alpha on integration/day-one-alpha. Start Play-The-Pilot-Alpha.cmd from this checkout. The launcher uses the local Godot runtime and this source tree. The sibling Pilot-Alpha-Windows package predates staged streaming. See ROAD-STREAMING-HANDOFF.md. Opening godot/station_trial/project.godot and pressing F5 runs the source copy. Always start res://pilot_start.tscn for campaign testing. Opening richmond_free_drive.tscn directly bypasses profile selection.

Keep the canonical campaign and existing save namespace. Wilson White drives the SUAV for the Utopia Pilot Program. Read docs/RVA_PILOT_STORY.md before touching story content. Geography is frozen. Use a separate branch for further work. Leave the release candidate and active artist worktrees alone.

## Reproduction

Use PowerShell in this checkout. The local GIS virtual environment and the official x64 Godot binary are one directory above it. No network services are required.

```powershell
$python = '..\.tools\rva-gis-python\Scripts\python.exe'
& $python alpha_inputs.py
& $python alpha_test.py
& $python package_alpha.py
& $python alpha_test.py --packed
```

The test runner also accepts specific tool stems, for example `alpha_test.py verify_alpha verify_alpha:RVA_ALPHA_RELOAD=1`. Use fresh isolated data for tests. The runner gives each test a unique APPDATA directory under logs and reuses it for its corresponding reload. Inspect run.log, reload.log and the return code. Negative tests intentionally log errors. Rendering tests require an interactive display with focus. Run performance tests with no competing validators for sign-off. The geometry sweep can take tens of minutes. The full suite is expected to return nonzero until the road exceptions are resolved.

## Generated inputs

This checkout includes local ignored assets. Git alone cannot reproduce it. Preserve the local assets and the Windows pack. Copy the verified assets directory and .godot/imported from this checkout into an isolated worktree and run alpha_inputs.py. Preserve line endings of pinned data files and cache dependencies. The integration manifest records the exact scene, GPS, traffic and facade inputs. Keep the pinned street_completion_inputs.json alongside the source scene for engineering tests.

The original circle scene came from RTAA-StreetCompletion. Its 19,324 OSM way IDs were normalized to integers using edge IDs. The root now explicitly pins free_drive_generation. Never overlay an older free_drive_* directory. The GPS builder uses outputs/rva_gis_metro_expansion/rva_roads.geojson. Generate GPS before running tools/build_expanded_traffic_config.gd. Regenerate hill cells with tools/bake_hill_cells.gd in GL Compatibility, then tools/bake_ch_photo.gd with the local outputs/church-hill-all/bake.json and exterior review data. Review omissions and confirm runtime swaps before updating any fingerprint. Keep unverified exteriors as shells.

## Packaging

package_alpha.py produces a development runtime consisting of the stock editor-capable x64 Godot binary and an adjacent resource pack. The PCK contains the project, source scripts, imported resources, JSON, audio and streamed GIS scenes. It excludes test outputs and the large validator-only input. No editor installation is needed to play. This package includes editable resources and is for local development only. Do not distribute it. The Windows export preset now includes GIS and uses a separate pack. A conventional debug export still requires the matching Windows template.

Test the package independently after each rebuild. Do not approve based on a menu launch. Repeat the opening and reload, Franklin, six freeway crossings, saved probes, full street validation and rendered frame-time checks before promoting the candidate. Never overwrite a prior approved package or merge to main automatically.
