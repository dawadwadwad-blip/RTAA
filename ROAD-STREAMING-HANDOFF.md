# The Pilot | Road and streaming checkpoint

Run Play-The-Pilot-Alpha.cmd from Day-One-Alpha on integration/day-one-alpha. It opens pilot_start.tscn with local Godot 4.7.2 GL Compatibility, 720p and a 60 FPS cap. The sibling Windows package is older. Keep the ignored cooked assets with this checkout.

- The 4eddc3e street cook is free_drive_f79f3ddfd1a21456. The scene and graph hashes in integration.json stayed unchanged. Rebuilt terrain and hill caches and refreshed the photo manifest.
- Port 90ed86d applies the 5c576df..0a78116 streaming changes and retains alpha cell removal and facade lookup. No atlas or batching pilot.
- Rerun from this folder in PowerShell with `& ../.tools/rva-gis-python/Scripts/python.exe alpha_test.py verify_streaming_priority verify_alpha_stream`. Tests use isolated profiles.

## Limits

Earlier full alpha sweep found 0 missing and 0 buried among 701,790 probes, with 174 floating and 16 steps. After terrain changes the narrower 125,640-probe corridor run still found 30 floating and 7 steps. These scopes differ. Recheck the full road gate before promotion. Earlier 61-point visual approval belongs to the streaming branch. Continuous driving, benchmarks, repackaging and other features are deferred.

## Verified on December 31

Input checks covered 3,321 scene paths. All 30 streaming priority checks passed. On Arc 140V, scripted Church Hill → Shockoe Bottom → Downtown → Church Hill teleports had zero failed cell loads, eight settled frames each and unchanged road heights before and after settling (24.754, 6.686, 51.745, 24.754 m). Peak observed queue was 26 visual jobs. The normal project entry ran for 15 frames and exited cleanly. Evidence in logs/20261231-125621. This is a local playtest checkpoint, pending full road validation.
