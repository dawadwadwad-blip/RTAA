# The Pilot | Integration UA2

Double-click The-Pilot-UA2.exe and choose New Game for a fresh Wilson White profile. Continue loads the latest local game. Leave The-Pilot-UA2.pck beside the EXE. No editor installation, network, checkout or terminal is needed. The two files together are the Windows development package, built with the repository's Godot 4.7.2 standalone pack workflow. The executable is the stock editor-capable engine binary, not a stripped release template. No release templates were installed locally.

The older Pilot-Alpha-Windows folder is the fallback. These builds use the same Godot user-data namespace. For comparison use a fresh profile. Never point automated tests at a player's APPDATA. UA1 failed the packaged campus check and is withdrawn.

## Promotion

- Experimental work stays in its worktree. A passing standalone scene does not qualify for the integration build.
- Integration requires a new build ID and unused output directory, pinned scene, graph, campus and cache inputs, identical packaged scripts, an artifact digest and a clean-profile executable launch. Keep EXE, PCK, inventory and evidence together. The contents file lists paths, not file hashes.
- Stable promotion requires passing deployed Day One and reload, real GPS, invalid-position recovery, both landmark walks, current route evidence and an uninterrupted laptop playtest with a review of hitches, pop-in, controls, sound and save migration. Record the accepted revision and hashes in a new versioned folder. Keep the prior stable pair available. UA2 has not been promoted.

## Reproduction

Run from Pilot-Unity with the workspace Python 3.12. The independent cook lives under godot/station_trial/assets and is intentionally ignored by Git. For a clean checkout copy assets and .godot/imported plus .godot/global_script_class_cache.cfg from the pinned Pilot-River worktree, then run alpha_inputs.py. Do not reuse the previous output folder. For new releases change the build identifier in the manifest, title, packager and tests together. Run package_alpha.py then audit_ua2.py with the corresponding revision. test_ua2.py runs the EXE, including a normal main-scene menu smoke followed by disposable scripted profiles. Pass landmarks or profile to run the rendered variants. For comparable timings run one workload at a time on AC with the game focused. Record the actual window resolution. Preserve failures and repeat only the affected checks after a fix.

## Ranked work after integration

Priority reflects the risk of losing a player. Items requiring player judgment remain hypotheses.

1. **Astra | Startup and world readiness.** Measure time from New Game to controllable Wilson. Log city, road, collision and shader readiness separately. Never reveal an underground camera or unlock movement before local collision is ready. Coordinate with the existing startup worktree.
2. **Astra | Long frames.** Repeat VA-195 EB and I-95 with no competing jobs. Separate initial positioning and forced loads from driving. Match >100 ms intervals to cell attaches, shaders, traffic and render work. Change only the measured cause and verify before and after.
3. **Freebuff | Sidewalk and recovery.** Verify Broad at Monumental and Madison/Foushee on foot and driving from adjacent cells. Test early arrival and re-entry. Require supported steps and a safe return from invalid positions. Never feed a missing ray's sentinel to the walker.
4. **Gemini | Wilson's stride.** Capture side and rear views of starts, stops, turns, slopes and walk-to-run transitions. Measure planted-foot displacement against street markings. Review posture and bounce alongside rig tests.
5. **Astra | SUAV feel.** Run a player-steered slalom, curb approach, low-speed turn and braking trial. Log steering response, stopping distance and camera lag before tuning.
6. **Gemini | Orientation and Day One.** Observe a fresh player from Wilma through the first delivery. Record wrong doors, missed prompts, GPS confusion and the point at which the next objective becomes unclear. Revise existing cues only.
7. **Freebuff | Street life.** Measure pedestrian and moving-vehicle visibility, dwell time and repeated despawns at three existing crossings. Preserve reservation and oriented-box tests. Investigate stalls before increasing density.
8. **Gemini | Neighborhood continuity.** Compare moving street-height views of Church Hill, Shockoe and VCU. Flag disappearing facades, unsupported roofs and style seams. Leave unverified addresses as plain shells.
9. **Freebuff | Audio continuity.** Listen across a walk, engine start, bridge, water and interior. Identify silence, clipping and abrupt loop changes. Retest bus persistence and reload counts.
10. **Gemini | Exploration and engagement.** Follow the first completed delivery with ten minutes of unguided play. Record voluntary detours, dead ends and reasons to return. Recommend changes to existing wayfinding and pacing only.
