# Richmond Free Drive realism roadmap for GPT‑6.2 Sol

The [open-world milestone](Richmond_Open_World_First.md) governs task selection. Use the cards below for the world and visual pipeline. [The Pilot](RVA_PILOT_STORY.md) remains the story authority for the later mechanics phase.

**First milestone:** Make the southbound drive through North 18th and East Franklin recognizable from the two November 2024 Mapillary captures. A player should recognize the crossing, curb line, corner shops and street silhouette from the cab of the truck. Finish this view, measure its cost on Windows, then apply the same process to one adjoining block.

## Start here

Open `C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain` on `codex/rva-gis-east-main-dressing`. Check the branch and working tree first. Existing local changes contain the latest playable work. The Godot 4.7.2 project is `godot/station_trial`. Launch the scene explicitly as `res://assets/rva_gis/pilot/richmond_free_drive.tscn`.

The Franklin Windows ZIP is the baseline. Its extracted game completed a 1,069.74 m drive with 407 pavement checks, 19 façade checks, two lanterns and five sidewalk trees. These are prior measurements. Use a fresh evidence directory for every comparison. [Packaged drive report](../outputs/realism/packed-verification.json) · [Franklin render](../outputs/realism/Franklin-Crossing.png) · [Build and play instructions](Richmond_Offline_Free_Drive.md)

**Copy into Sol for the first session**

> In the RTAA-EastMain workspace, read `docs/Richmond_Realism_Roadmap.md` and execute **S2-20 only**. Preserve existing edits. Use Godot MCP if its tools are available. Otherwise use the installed Windows Godot 4.7.2 executable. Open the Free Drive scene explicitly, reproduce the two Franklin views, and identify which surface owns the bright foreground patch. Return the two image paths, your finding and the next card ID. Stop before changing the art.

For each later session, use the same opening sentence with the next card ID. The card's **Evidence** column defines completion. At handoff, append the card ID, outcome, evidence paths and next ID to `DEV_STATE.md`. Use `tools/run_task.py` for command-based card checks. A passing command is one piece of evidence. For a visual change, inspect the images as well. Keep each art session to one location and one visible improvement.

Group playtests after several changes. During individual edits, use the cook,
geometry probes or fixed-camera captures for quick feedback. Run the
input-driven maneuvers and perimeter regression together at the end of
the batch. Reuse that result for every card it covers.

## Development integrations

This Windows workspace registers `rva-godot` and `rva-blender` in local
Codex settings. Restart Codex after adding the servers. Open
[Richmond Blender](../../.tools/rva-mcp/Open-Richmond-Blender.cmd) for asset
work. The launcher uses a separate Blender profile with the MCP add-on
listening on localhost. Both MCPs are development tools. The shipped game
reads its maps, models, and materials from local storage.

| Integration | First useful operation | When it is unavailable |
| --- | --- | --- |
| **Coding-Solo Godot MCP** | Use `run_project` with the absolute path to `godot/station_trial` and the explicit Free Drive scene path. Read `get_debug_output` and finish with `stop_project`. Use the existing capture and grouped driving scripts for reproducible evidence. [Godot MCP](https://github.com/Coding-Solo/godot-mcp) | Use the Godot console executable and the same scene from PowerShell. |
| **MCP for Blender** | Start Richmond Blender, import the GLB into a scratch scene, and use `get_scene_info` to check dimensions, mesh counts, and materials. Use `look` to inspect the silhouette and texture placement before exporting. [MCP for Blender](https://github.com/ahujasid/mcp-for-blender) | Inspect the GLB in Godot or in Blender's viewport. |
| **Mapillary and CC assets** | Use the public viewer to record image ID, contributor, date, direction and the physical detail it supports. The current pair shows the same block from nearby positions. For a new asset, record its creator, source, license and local asset path alongside the existing credits. Prefer the seven assets already shipped whenever they fit. [Crossing](https://www.mapillary.com/app/?pKey=714232301387829) · [Down 18th](https://www.mapillary.com/app/?pKey=1364187411546582) · [Project credits](Richmond_Street_References.md) | Reuse the saved observations and Virginia historic-register references. Label inferred dimensions or placements. All acquisition happens during development. |

## Milestone 1 · A believable crossing

| Card | One session's work | Evidence |
| --- | --- | --- |
| **S2-20 · Reproduce the view** | Run Franklin-Crossing and 18th-Street with the existing camera script. Compare the views with Mapillary. Identify the mesh and material under one bright foreground patch by inspecting or temporarily isolating it. | Two fresh PNGs at the original camera settings, the owning node/material or a documented unresolved cause, and one marked location to inspect in S2-21. |
| **S2-21 · Fix one ground patch** | At the location from S2-20, determine whether the cause is an uncovered strip, terrain imagery, material response or exposure. Apply the smallest correction at its source. Start with the curb-to-door strip on the awning side if both sides are affected. | Same-camera before/after pair and a low oblique view show a continuous edge into the adjacent surface. The crossing and lane markings remain legible. Run the pavement checks if geometry changed. |
| **S2-22 · Measure the drive** | Reuse the existing input-driven perimeter route to measure a Windows **rendered** lap on the Intel Arc 140V. Record a cold traversal separately and repeat the warm lap with identical settings. | Record resolution, render scale, graphics mode, VSync or cap, sample count, median and p95 frame time, and the locations of frames over 100 ms. Use elapsed wall time between rendered frames. Preserve this trace for S2-31. |
| **S2-23 · Give one storefront depth** | Match the awning shop's entrance, window recess and awning projection using the two captures. Work on its street-facing wall only. Start in the existing storefront baker and reuse the shipped glass and materials. | One front view and one oblique view show the window reveal, entry and awning silhouette. The façade still aligns to its shell and the entrance meets the walk. |
| **S2-24 · Give the crossing the right scale** | Compare paver size, pale border width and the setback of the double yellow lines with the crossing photo. Correct the largest mismatch. Use the existing 26 m² crossing and local material as the starting point. | A matched approach view and a close pavement crop show the correction. The truck crosses in both directions with continuous wheel support. |

## Milestone 2 · Make the block read from a moving vehicle

| Card | One session's work | Evidence |
| --- | --- | --- |
| **S2-25 · Refine one lantern** | Use Blender MCP to examine the existing lantern shape or a local mesh copy in meters. Refine the head, which is visible against the storefront in the reference. Export one reusable head or reproduce the measured profile in the existing baker. | A Blender viewport or Godot mesh inspection, an in-game crop, final dimensions and triangle count. Both existing posts use the result and pass their sidewalk checks. |
| **S2-26 · Break up the repeated tree silhouette** | Inspect the existing CC0 maple and the five trees on 18th. Adjust one aspect visible from the truck, such as crown width or autumn canopy density. Reuse the shared model and the recorded planting spots. | Before/after down 18th, unchanged count of five roots clear of the lane, and mesh/material counts before and after. |
| **S2-27 · Park one vehicle** | Use a spot visible in the second Mapillary frame. Reuse one parked-car mesh or builder from East Main. If a better licensed model is available, inspect its scale and materials in Blender first. Treat the vehicle as representative street dressing. | Street-level and overhead views show curb alignment. Measure clearance from the drivable path and drive past the parked vehicle. Credit any newly imported model. |
| **S2-28 · Tune daylight once** | Compare sunlit masonry, shaded glass and the pale paving border across the two fixed views. Adjust one Free Drive lighting control at a time. Use a Campbell Building view as a control outside the corner. | Paired frames using identical cameras and graphics settings. Texture stays visible on the brightest walk areas and the shaded shop entrance remains readable. Record the selected value. |

## Milestone 3 · Prove the improvement travels

| Card | One session's work | Evidence |
| --- | --- | --- |
| **S2-29 · Drive the interior turn** | Add one input-driven maneuver from the existing network through Franklin and 19th, using a permitted direction. Reuse the current verifier's steering and road-support checks. | The truck completes the turn, stays supported and returns to the prepared route. Record the maneuver and closest curb or building clearance. A failure supplies the location for a separate geometry fix. |
| **S2-30 · Carry the method to one frontage** | Pick the first approach to 19th and Franklin with a usable reference. Apply one proven treatment to one façade or sidewalk. If imagery is sparse, use a documented historic photo or choose a frontage with better coverage. | A source-linked observation, one annotated estimate and a same-camera comparison while entering the block. The new detail appears and retires with its streamed cell. |
| **S2-31 · Check the cost** | Repeat S2-22 at the same settings in Normal mode and record a Low-mode comparison. If the warm lap regresses beyond repeat-run variation, isolate the slowest block and schedule one focused optimization. | Side-by-side baseline/current frame-time results, hitch locations and the likely cost of the changed art. The project's initial 1080p goal is p95 ≤33.3 ms. Report the achieved result and resolution. [Performance target](Richmond_Open_World_Architecture.md) |
| **S2-32 · Ship the offline slice** | Build a newly named Windows ZIP and extract it into a fresh directory. With networking unavailable, run the bundled game and the Free Drive verifier against its PCK. Run the Night Shift regression in the source project. | A playable ZIP, the two Franklin renders from the extracted pack, credits for every new asset, free-drive and Night Shift logs, Low/reset results and any remaining visible defects. |
| **S2-33 · Close the sidewalk seam** | Extend the awning-side apron over the remaining wedge of exposed terrain identified in the matched S2-24 render. Use the existing curb clip and paving material. | Matched crossing and low-angle views show brick across the marked seam. The road and crossing checks still pass. |
| **S2-34 · Drive the other connector** | Follow a permitted right turn from East Grace onto southbound 20th, cross Franklin, and turn onto East Main. | A successful input-driven route report records the streets reached, wheel support checks and sampled edge clearance. |

The two follow-up changes ship in the same ZIP as S2-32. Pick subsequent cards from the path, render and timing evidence.

## Milestone 4 · Tie Shockoe Center into the street

The 1900 and 1816 East Franklin photos guide the frontage work. Preserve the
three previous camera views for comparison. Group the gameplay checks into
one end-of-batch validation session.
[Virginia DHR photo collection](https://www.dhr.virginia.gov/historic-registers/127-0344/).

| Card | Work | Evidence |
| --- | --- | --- |
| **S2-35 · Pin the 19th reference** | Review both Franklin photos against the saved views. | Photo observations and three baseline PNGs. |
| **S2-36 · Give concrete surface detail** | Apply a sourced concrete scan to the walks, curbs and ramps. | Local CC0 color, normal and roughness maps, import settings and a close view of the curb. |
| **S2-37 · Pave the Franklin frontage** | Connect Shockoe Center's Franklin wall to the curb with brick. | Matched approach and measured area. |
| **S2-38 · Wrap the 19th return** | Extend the brick apron around the corner and along the 19th wall. | Matched frontage and joined corner, clipped at the road. |
| **S2-39 · Form the curb ramps** | Cut two sloped approaches through the curb and walk. | Ramp count and grade, terrain contact and a fixed crossing view. |
| **S2-40 · Paint the crossing** | Fit two transverse white lines to the north leg of 19th. | Cooked area and both lines visible from the junction. |
| **S2-41 · Project the cornice** | Add the stepped trim profile to the reviewed warehouse walls. | Approach rendered against the sky. |
| **S2-42 · Fit the downspouts** | Add gutters' drops, elbows and fasteners to the reviewed walls. | The frontage and approach show downspouts following the walls. |
| **S2-43 · Paint the warehouse brick** | Tint the existing scanned brick for the faded red exterior. | Matched views retain masonry texture and read as painted brick. |
| **S2-44 · Place the utility pole** | Recreate the wood pole, cross-arm and lamp on the corner sidewalk. | Approach view and a cook-time pavement placement check. |
| **S2-45 · Connect the Campbell Building** | Fill the strip between this frontage and the Franklin sidewalk. | Matched view and measured brick area. |
| **S2-46 · Trace the East Main stalls** | Record individual cell attachment times and correlate them with frame times over the affected section. | Matched Windows cold prefixes with engine settings, frame data and cell paths. |
| **S2-47 · Spread streamed cells across frames** | Limit Free Drive to one async attachment per process frame while maintaining dependencies and immediate reset loads. | Per-frame attachment counts and retained driving support. |
| **S2-48 · Verify the batch** | Run the packaged Free Drive and the source Night Shift regressions after all changes. | Independent road probes, perimeter, internal turns, graphics mode and reset, and a successful Night Shift run. |
| **S2-49 · Deliver the Windows build** | Package the local assets, extract it fresh and render the finished streetscape. | Portable ZIP, matching manifest hashes and three matched views plus a crossing view from the shipped pack. |

## Milestone 5 · Treat the opposite corner and the first seconds of the drive

| Card | Work | Evidence |
| --- | --- | --- |
| **S2-50 · Isolate the early East Main frames** | Match the stall frames to cell attachments and inspect the authored station with Blender MCP. Add render counts to the short profile. | Frame and attachment trace, station mesh and texture counts, and a stated limit on attribution. |
| **S2-51 · Load the station before the drive** | Give the Free Drive landmark enough extra load distance to be resident at spawn with its supporting terrain. | Fresh startup and matched cold-prefix measurements with and without the extra distance. |
| **S2-52 · Pave the west corner aprons** | Connect 1822 East Franklin and 14 North 19th to their sidewalks and close the strip around the 1822 corner. | Cooked areas and matched street views. |
| **S2-53 · Dress the Cellomark Franklin wall** | Fit brick jambs, sills and aluminum window infill to the surveyed factory frontage. | Wall probes and a matched oblique view. |
| **S2-54 · Dress the Cellomark 19th return** | Add the return's glazed bays, transoms and entrance threshold. | A view of the return and a wall alignment probe. |
| **S2-55 · Cap the Cellomark roof edge** | Continue a modest brick parapet and concrete coping around the corner. | Both roof edges appear in the same view. |
| **S2-56 · Detail the Robelen frontage** | Fit the wood storefront and the decorative brick panel recorded at 14 North 19th. | Matched detail view and shell checks. |
| **S2-57 · Score the new concrete aprons** | Add slab joints with the existing concrete scan and clip them around the curb ramps. | Cooked joint area and visible slab spacing. |
| **S2-58 · Run the grouped regressions** | Compare the cold prefixes and verify the packaged Free Drive route and source Night Shift. | Timings, pavement and façade probes, both turns, full perimeter, and reset. |
| **S2-59 · Deliver the west-frontages build** | Build a new portable Windows ZIP and capture the changed corner from its local pack. | Fresh extraction with matching hashes, packaged drive results, and rendered comparisons. |

## Milestone 6 · Add the cooperage at 20th and Franklin

| Card | Work | Evidence |
| --- | --- | --- |
| **S2-60 · Dress the Franklin elevation** | Fit the former Metzger cooperage's flat cornice panel and aluminum window infill to the saved shell. | Survey reference and matched corner view. |
| **S2-61 · Restore the 20th Street rhythm** | Model the arched openings and the later main entrance on the 20th Street return. | Street-level detail and a collision alignment probe for each treated wall. |
| **S2-62 · Connect the corner to the curb** | Extend the concrete sidewalk to the two walls and close the gap between the aprons. | Measured area, connected walkway, and a matched corner view. |
| **S2-63 · Separate render and frame intervals** | Add timings around the draw signals and compare the cold East Main drive with a stationary run at spawn. | The share of the long frame inside the draw signals and the result of the stationary control. |
| **S2-64 · Verify and deliver** | Run a single batch of Windows regressions, extract the offline ZIP and render the two new views. | Verified archive hashes, packaged route results, Night Shift regression, and final screenshots. |

## Milestones 7–11 · Fit street-view details to the Church Hill shells

Keep the ten-building batch fixed. The current terrain uses LiDAR elevations. Treat building outlines and roof heights as mapped shell estimates until independently verified. Use cached imagery and preserve procedural fallback wherever the evidence is weak.

| Card | Deliverable |
| --- | --- |
| S2-65 | Add repeatable alternate-wall selection scoped to the frozen batch. |
| S2-66 | Project the two candidate returns of the grouped-window brick building. |
| S2-67 | Test the porch crop against its alternate mapped edge. |
| S2-68 | Project the two short edges beside the blue wall. |
| S2-69 | Record the alternate-wall decisions with links to the evidence. |
| S2-70 | Compare the blue wall's apparent left edge across the two original source crops. |
| S2-71 | Measure the blue wall's visible pixel span and flag the occluded endpoint. |
| S2-72 | Check projection sensitivity to camera altitude. |
| S2-73 | Check projection sensitivity to heading. |
| S2-74 | Compare raw and recovered camera geometry where registered poses exist. |
| S2-75 | Confirm crop orientation and left/right ordering against a reviewed corner. |
| S2-76 | Find stable vertical anchors for the metal upper story. |
| S2-77 | Estimate uncertainty on its visible window centers. |
| S2-78 | Map visible window centers to metric wall coordinates. |
| S2-79 | Score source support for each fitted opening independently. |
| S2-80 | Keep obstructed bays procedural in the profile. |
| S2-81 | Move the approved per-wall parameters out of the mesh-building script. |
| S2-82 | Validate wall IDs and metric opening bounds before baking. |
| S2-83 | Carry source IDs and inferred dimensions through the manifest. |
| S2-84 | Replace hand-positioned metal-band openings with supported fits. |
| S2-85 | Fit the visible stacks on the blue wall from both cameras. |
| S2-86 | Check whether the blue projection has a reliable position and footprint. |
| S2-87 | Show where source geometry ends and inferred wall treatment begins. |
| S2-88 | Compare the commercial corner patch with independent source imagery. |
| S2-89 | Identify a reusable profile for the porch or record the evidence gap. |
| S2-90 | Identify a reusable profile for the light storefront or retain fallback. |
| S2-91 | Record all ten wall outcomes and source coverage. |
| S2-92 | Bake the approved profiles into local visual chunks. |
| S2-93 | Capture matching street-level views for all ten buildings. |
| S2-94 | Capture the reviewed house and relevant return walls from oblique views. |
| S2-95 | Compare source, procedural baseline and hybrid in one sheet. |
| S2-96 | Inspect the renders for mirrored openings, overlaps and incorrect neighbors. |
| S2-97 | Check render and wall geometry against existing collision probes. |
| S2-98 | Verify offline loading and the four comparison modes. |
| S2-99 | Measure changed chunk sizes and rendering counts. |
| S2-100 | Revisit the stationary East Main render hitch with a matched timing control. |
| S2-101 | Run the grouped packaged driving, walking and Night Shift regressions. |
| S2-102 | Build an updated offline Windows comparison package and verify its payload. |
| S2-103 | Update the handoff with results, uncertainty and reproduction commands. |
| S2-104 | Decide from the ten-building evidence whether the fitting method is ready for further pilot use. |

Keep evidence and current status in the [Church Hill alignment handoff](Church_Hill_Alignment_Pass.md).

Continue after S2-104 with the [50-card Sol execution checklist, S2-105 through S2-154](Richmond_Realism_Sol_Backlog.md).

The [Old Bellevue handoff](Church_Hill_Old_Bellevue_Roof.md) closes S2-603. The [next 100 Sol tasks, S2-604 through S2-703](Church_Hill_Sol_Next_100.md), bring two street-visible frontages and one Church Hill work-order choice together on a playable route.

## Reproduce the first capture on Windows

Run from the repository root. Each invocation creates a new destination for the images and log. The saved capture script renders all six cameras and exits automatically. S2-20 uses the two Franklin views.

```powershell
$godot = (Resolve-Path '..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe').Path
$project = (Resolve-Path 'godot\station_trial').Path
$capture = (Resolve-Path 'outputs\realism\capture.gd').Path
$run = Join-Path (Resolve-Path 'outputs').Path ('realism-review\S2-20-' + (Get-Date -Format 'yyyyMMdd-HHmmssfff'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
$env:RVA_DETAIL_CAPTURE = $run
& $godot --version
& $godot --path $project --log-file (Join-Path $run 'capture.log') --script $capture
Get-Item (Join-Path $run 'Franklin-Crossing.png'), (Join-Path $run '18th-Street.png')
```

For geometry changes, edit the [area configuration](../data/richmond_free_drive.json), [road cook](../tools/prepare_richmond_free_drive.py) or [street-detail baker](../godot/station_trial/tools/richmond_street_details.gd), then regenerate the scene. For changes to imported art, use the project's assets and ensure the [packager](../tools/package_richmond_free_drive.py) stages them. Route verification and release commands are in the [Free Drive build notes](Richmond_Offline_Free_Drive.md).
