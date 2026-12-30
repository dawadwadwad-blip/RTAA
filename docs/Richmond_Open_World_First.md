# RVA development priority — open world first

**Active phase, 5 December 2026.** Build a Richmond free-roam experience worth exploring on foot and by car before expanding The Pilot’s mechanics. The existing Church Hill and Shockoe playable boundaries define this phase. Use the offline Godot 4.7.2 project and the existing GIS, LiDAR, Blender and façade pipeline at $0 additional cost.

## Next work in order

| Priority | Owner | Work and evidence |
| --- | --- | --- |
| 1. Connected streets | Codex | Check the Shockoe approach through North 21st into Church Hill against the existing route. Fix the most disruptive road, sidewalk, grade, walk clearance or streaming problem. Exercise the changed segment with normal drive or walk inputs. |
| 2. Recognizable blocks | Freebuff | Complete the standalone North 21st placement preview in `RVA-Freebuff-Autumn-Placement` using its `MISSION.md`. Deliver editable Godot placement, transforms, two pedestrian views and an asset, grade and clearance report. The façade thread can prepare independent building and roof candidates within its existing preview namespace. |
| 3. Landmarks and coherent style | Codex | Check St. John’s Church and its immediate rowhouse approaches against the existing playable footprint. Refine in-bounds silhouettes, roofs, porches, storefronts, vegetation and surfaces in route order. Use the established illustrated direction and existing façade tooling. Promote a reviewed Freebuff asset after geographic fit and collision checks. |
| 4. Repeatable route | Codex and owner | Run grouped offline driving and walking checks after related changes. Capture fixed street and elevated views and measure cold and warm traversal at the same settings. The owner plays the route and reviews landmark identity, street readability and visual character. |

Cloud work can support this phase with compact asset, layout, geo-fixture or traversal tests that directly serve an active world card. Local Freebuff owns its previews and their evidence. Codex owns integration into the production scene. Keep the current campaign and saves available. Existing movement, cameras, traffic and pedestrians get fixes needed for free roam. Defer new missions, dialogue, progression, civic systems and other mechanic features. Preserve in-flight edits and their last verified checkpoint before parking a gameplay assignment.

## Gate for the next phase

- A player can drive the agreed existing Shockoe–Church Hill route, park, walk the key frontage approaches and return to the vehicle using ordinary inputs. Road support, grades, collisions and tile continuity pass the affected checks.
- Matched screenshots cover the route’s representative landmarks and blocks. Record which building details are source-supported or inferred. The owner signs off on recognizability and the illustrated style during a playthrough.
- A Windows offline build loads and runs the route. Store its measurements and regression results with the evidence under the existing gate thresholds.

After the owner accepts the world milestone, reopen the existing [Pilot backlog](RVA_PILOT_STORY.md) for staged mechanic development. Any change to the playable boundary remains a separate owner decision.

## East Franklin block study

Use the existing block from North 20th to North 21st as the next streetscape milestone. Keep a fixed view from each approach and review both sidewalks in the playable scene. Track whether a frontage has a confirmed source match, a reviewed model, and a visible placement. Count recognition across both sides of the block at street level before repeating the process elsewhere.

The cook integrates the reviewed 2020 East Franklin roof and elevations and wraps the corner with brick paving. The paved apron adds 202.80 m² to the existing sidewalk coverage. The polygon limits are fitted estimates. The exposed terrain beside the building was dressed with the existing ground finish. This follow-up adds the uphill walk, a grass finish to the bank, tree placement and two photo-informed neighboring façade treatments. The tree canopy and several farther frontages are still visibly sparse or generic in the fixed views, so this is a local improvement rather than a finished streetscape sign-off.

Review evidence is in `outputs/realism-review/streetscape-audit-1333b63c/`. The saved baseline and the `integrated` renders share the corner camera. The local corner check compares the cooked collision triangles and transform with the baseline and records pavement ray hits on the front, corner and return. Use the retained views for the grouped drive and walk review once both sides of the block are ready.

The Godot 4.7.2 drive, walk and Night Shift suites passed in `outputs/development/20261212-125532-playtest-r79_yld6/` after this follow-up. The optional façade mode and the focused free-drive network tests passed. The bank stair currently uses a terrain-following walk surface with collision following the existing road/terrain; it is not a modeled set of physically stepped risers. See [the East Franklin dressing review](East_Franklin_Block_Dressing.md) for fixed views, data sources, exact checks and remaining visual limits.

[World pipeline](Richmond_World_Pipeline.md) · [Façade workflow](Richmond_Facade_Workflow.md) · [Visual roadmap](Richmond_Realism_Roadmap.md) · [Art direction](RVA_Art_Direction_Stylized.md) · [Gauntlet](Richmond_Gauntlet.md)

## Free-drive movement sound | 2026-12-29

F4 toggles movement effects for the current scene. The offline synthesizer in
`movement_audio.gd` generates five mono 16 kHz PCM clips at scene startup.
Engine pitch, simulated shifts, stride lengths and impact levels are artistic
estimates. No campaign or save format changes.

From godot/station_trial run Godot 4.7.2 with
`--headless --max-fps 60 -s tools/verify_movement_audio.gd -- --laptop`.
13 checks passed in the cooked scene. The acceleration sample reached
11.37 m/s and peaked at 0.159 linear across 81,920 captured mix frames.
Mute produced silence. Skid, airborne and impact events were injected into
the sound controller. Driving, exiting and walking used game inputs.
Speaker balance and perceived realism remain unreviewed.
