# Offline Richmond Free Drive

The current campaign is [The Pilot](RVA_PILOT_STORY.md). Play as Ren Marlowe
in the Utopia Pilot Program's Franklin dispute. Bichmond is the fictional city
name. The streets and geography come from Richmond.

The playable core connects six blocks between East Main and East Grace,
from North 18th to North 21st Street. East Franklin, North 19th and North 20th
are connected cross streets. The perimeter is approximately 1.09 km. The existing
station approach remains available west along Main Street.

The Church Hill opening extends the prepared roads via North 21st to Broad,
then North 23rd to East Grace between 22nd and 23rd. The return uses North 22nd
and Broad. The source graph has no drivable Grace link between 21st and 22nd.

## Offline requirement

The installed game must launch and play without an account, internet connection,
map API, Python environment or companion world server. Geographic data is acquired
and cooked during development. Gameplay reads completed resources from local
storage. Source snapshots and generated feature identities stay versioned; future
mission and save state must live outside disposable streamed scene nodes.

The portable Windows package includes the Godot executable, a cooked resource
PCK, required engine notices, credits, and the saved OSM road and building inputs.
Extract it and run `Play Richmond.cmd`. It needs no separately installed Godot.

## Play

Run Project (F5) in Godot, or use `../Play-Richmond-Free-Drive.cmd` from the
Game folder. Both source and portable launches open New Game / Continue.
New Game creates a separate local profile at Birdie's Church Hill porch.
Continue selects the latest compatible save. Saved games lists earlier profiles
and the existing Richmond game. F10 opens the pause menu. R restores the active
mission checkpoint, including a carried parcel or work kit. Complete the first delivery,
hear both neighbors, then return to Birdie for the Franklin-office debrief.

The direct development scene is
`res://assets/rva_gis/pilot/richmond_free_drive.tscn`. Automated road verifiers
use that scene directly.

- WASD or arrows steer, accelerate and brake. Holding S after stopping reverses.
- Stop and press E to exit. On foot, WASD or arrows move Ren and right-drag
  turns the camera. Press E beside a clear truck door to get back in.
- Find the permit desk by the cooperage at 20th and Franklin. Walk up to the
  desk and press E to review the pilot request. Re-enter the truck for supplies,
  then pull up to the signed loading bay just north of the desk. On foot at
  the bay, press 1 to keep it or 2 to close it. The curb marking, sign and
  receipt reflect your choice on later launches.
- On foot, Q talks to named neighbors and staff on the Franklin pavement. Record
  Inez's and Owen's concerns, mark the bay, then use Q at the desk for the hearing.
  Dialogue uses 1–3 or mouse buttons. Q or Esc closes it. Driving and walking
  pause while a dialogue or journal is open.
- J opens the program journal. Birdie introduces Gladys. June endorses office
  access, Marcus explains the curb work, and Dee can clarify the press record.
  The desk offers temporary delivery-window Waivers and month advancement.
  A reporter appears at Scandal 10. Find the Committee notice for one Point of
  Order. The [Pilot batch plan](RVA_PILOT_TASKS.md) records values and limits.
- For Day One, press J and choose the Church Hill route. Drive the prepared
  Broad/23rd approach and park by the Birdie sign. On foot use Q at her porch,
  inspect Gladys's bonnet, borrow cables from the crate and return to the bonnet
  to jump-start the truck. Ask Birdie which porch to visit first, collect the
  program parcel and deliver it to Mae or Ellis. The parcel, Trust, receipt and
  intermediate stages save locally. The truck stalls only at this local fixture.
- R recovers at the active mission checkpoint. F2 switches Low graphics.
- M opens the Compromise Map. Use 1–3 for its pages and Tab / Enter or the mouse
  to choose actions. Church Hill promises unlock after Birdie's debrief. Shockoe
  promises unlock after the bay hearing. Record one promise per neighborhood.
  Collect the Church Hill kit at Birdie's crate and the Shockoe kit at the
  Franklin neighborhood register. Complete each at its signed work point.
- Request Mae's and Ellis's reviews in Church Hill and Inez's and Owen's reviews
  on Franklin. Publish protections on the map's Local covenant page. Signatures
  require 60 Trust, Scandal below 10, both reviews and the earlier milestone.
  Ask Birdie for Church Hill's signature and use the register for Shockoe's.
  Bring both eligible signatures to the register to ratify the local covenant.
  M and J show progress. The covenant page opens the local ledger.
- Work grants 6 Trust once. The existing reporter and Dee help clarify Scandal.
  Permanent work records survive seasonal Waiver expiry. These two signatures
  complete a local chapter. The broader Charter Day campaign remains future work.
- Follow Main west, 18th north, Grace east and 21st south to complete the loop.
- The HUD identifies the nearest street and counts the four perimeter corners.
- At the ends of prepared roads the truck stops; reverse or reset to continue.

Free Drive uses swept CharacterBody collision with rounded axle volumes. It has
free steering in world coordinates, without the Night Shift route/lateral clamp.
The asphalt-only support check prevents the truck from driving into missing
streamed road collision or attaching to a higher viaduct. Building shells block
the truck. This remains an arcade controller, without simulated suspension.

## Run development checks on Windows

Double-click [Run Richmond Development.cmd](../Run%20Richmond%20Development.cmd)
in the repository. The launcher uses the installed portable Godot and local
GIS Python environment from the adjacent `.tools` directory.

| Key | Action |
| --- | --- |
| **C** | Check road-data tests, import local resources and parse gameplay scripts in headless Godot. |
| **G** | Run the checks above and one grouped headless playtest of the source project. |
| **B** | Check the project, cook or reuse saved geographic inputs, assemble, export and verify a fresh extraction. Publish after packed driving, walking, permit, opening, session and all four local-tour combinations plus source Night Shift pass. |

For PowerShell or unattended runs, invoke the same modes from the repository root.

```powershell
& '.\Run Richmond Development.cmd' check
& '.\Run Richmond Development.cmd' check --gameplay
& '.\Run Richmond Development.cmd' build
```

The launcher prints the path to a new folder under `outputs/development`.
Open its `summary.json` for pass/fail, elapsed time, log names and any verified
ZIP. Permit checks use fresh saves and relaunch with the same save for each
choice. Build isolates the extracted run from development inputs. The cook
and assembly skip when the relevant input and output hashes match. After
several edits, use G for a gameplay check or B for a new portable build.
Both modes run locally without AI or a live GIS service.

## Rebuild using the saved snapshot

Use Python with NumPy, Shapely 2.1+ and pyproj for the build only. The current Windows
workspace has an isolated environment at `../.tools/rva-gis-python` and portable
Godot 4.7.2 at `../.tools/godot-4.7.2`.

From the repository root, with those tools on PATH:

```powershell
python tools/prepare_richmond_free_drive.py
godot --headless --path godot/station_trial --import
godot --headless --path godot/station_trial --script res://tools/assemble_free_drive.gd
godot --headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_free_drive.gd
python -m unittest discover -s tests -p test_richmond_free_drive.py -v
godot --headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_streamed_shift.gd
```

The cook reads `data/richmond_free_drive.json`, `outputs/rva_gis`, and the existing
`outputs/rva_gis_east_main/east_main.json`. It makes no network requests. Source
file hashes, terrain frame, and the existing street snapshot must agree.
Intersections use shared OSM node IDs; clipped endpoints get distinct identities.
The planner respects mapped motor access and one-way directions and excludes
bridges, tunnels and nonzero-layer roads. It does not yet import turn restrictions.

The cook unions road ribbons before adding sidewalks and curbs, and preserves the
existing authored East Main geometry at the join. New surfaces share the terrain's
NW-SE triangles. Free Drive adds eleven road cells, eight façade layers and
the Franklin lanterns, and uses resurfaced copies of the existing East Main
road cells. The asset sources and the two Mapillary views are recorded in
[Shockoe Bottom street references](Richmond_Street_References.md).

## Rendered frame timing

Run Godot 4.7.2 with a regular window and use
`res://tools/profile_free_drive.gd` as the entry script. Set
`RVA_FREE_DRIVE_PROFILE` to an existing output folder. Set
`RVA_FREE_DRIVE_PROFILE_SCENE` to a saved Free Drive scene to rerun the exact
visual baseline. The script asks for a 1920 × 1080 window and records the
actual resolution, renderer, render scale, VSync, and frame cap. It drives
the same perimeter route as the collision verifier twice in the same
process and writes `cold.csv`, `warm.csv` and `profile.json`. Set
`RVA_FREE_DRIVE_PROFILE_INCLUDE_LOW=1` to add a warm Low-mode lap and its
`warm-low.csv` trace. The first
lap starts after the scene's initial setup frame. Scene startup is timed
separately. Each lap takes about three minutes in real time.

For the East Main streaming interval, set `RVA_FREE_DRIVE_PROFILE_MAIN_METERS=220`
for a single cold drive. The summary includes attach cost, cell identity and
process frame for each attachment. The CSV records the matching process frame.
Set `RVA_FREE_DRIVE_PROFILE_ATTACH_LIMIT=3` to compare the previous budget in
the same build. The Free Drive scene loads at most one preloaded cell per frame
during a drive. Startup and reset load the needed cells immediately.
The Main Street Station landmark enters the load radius sooner in Free Drive.
Set `RVA_FREE_DRIVE_PROFILE_LANDMARK_MARGIN=0` for a control run with the
previous radius. The profile records whether the station was resident before
the first drive input, and the CSV includes draw calls and primitive counts.
Set `RVA_FREE_DRIVE_PROFILE_IDLE_SECONDS=8` for a stationary run at spawn
with the same renderer settings. Both traces record elapsed time inside
and outside the renderer's pre-draw and post-draw signals. The viewport
CPU and GPU columns report the engine's latest available measurements.

## Portable Windows build

```powershell
python tools/package_richmond_free_drive.py --godot PATH/TO/Godot_console.exe --godot-notices PATH/TO/licenses --output outputs/richmond_free_drive/RVA-Richmond-Free-Drive-Windows.zip
```

The notices folder needs the matching `Godot-LICENSE.txt` and
`Godot-COPYRIGHT.txt`. The packager stages only the indexed city layers and their
scripts and building models, imports them locally, exports a PCK without export
templates, and bundles the existing Windows Godot binary. Previous ZIPs are not
overwritten. Import/export logs and the unpacked portable build remain beside
the ZIP in its `free-drive-export-*` work directory.

`verify_free_drive.gd` can also run against the cooked PCK using Godot's
`--main-pack` and an absolute `--script` path. Set `RVA_FREE_DRIVE_REPORT` to
choose its report path. The check covers 407 independent pavement raycasts, a
physical obstacle and reverse, an input-driven loop through all four corners,
stream retirement, Low graphics and reset. It checks that indexed layers are local
and present. This check is not a Windows firewall or disconnected-network test.

Run `verify_vehicle_interaction.gd` the same way for the truck-to-walking check.
It stages the truck on North 20th, drives and stops near Franklin using game
inputs, and exercises both blocked doors, the alternate exit, a walk past the
corner, re-entry and reset. Set `RVA_WALK_REPORT` to an absolute JSON path.
For a rendered run, omit `--headless` and set `RVA_WALK_CAPTURE` to an existing
absolute folder for the four HUD-on frames. The packed build includes the
Quaternius worker and its credit in `Licenses/Character Notices.txt`.

Run `verify_franklin_permit.gd` to check the curb, desk, supply pickup,
loading bay, outcome and reset with regular player inputs. Set
`RVA_PERMIT_CHOICE` to `keep` or `close`. Use a separate fresh user-data
directory per choice. Run again in the same directory with
`RVA_PERMIT_RELOAD=1` to verify the saved receipt and markings after restart.
A rendered run can write four HUD-on frames to `RVA_PERMIT_CAPTURE`.

## Current limits

Road widths and sidewalks are estimates. Surrounding buildings are mostly simple
volumes. The new Free Drive sidewalk geometry has pedestrian collision. Legacy
East Main sidewalk art still includes visual overlays above terrain collision.
The worker is temporary art for Ren and the cast. The permit and two-neighborhood
local tour retain one saved result per profile. Moving traffic, ambient pedestrians,
citywide LODs and the wider campaign are later steps. Local promises currently
change signs, a completion mark, dialogue and the ledger. They do not simulate
construction, household displacement or loading traffic.
The elevated spans are scenery; the new driving network enables no bridge access.
The 2 m DEM preserves local relief but has not been replaced with an engineered
road-grading model. Rendered driving performance still needs target-device profiling.

The build and engine evidence are under `outputs/richmond_free_drive`.
Current narrative-batch evidence is linked from [development state](../DEV_STATE.md)
and the [P4 task plan](RVA_PILOT_P4_TASKS.md).
