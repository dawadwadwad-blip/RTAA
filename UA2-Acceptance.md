# UA2 acceptance | 1 January 2027

Decision: integration only. Windows runtime f80fcc0, Godot 4.7.2 GL Compatibility, separate PCK. See ua2-build.json for exact SHA-256 values and ua2-inventory.json for scope. Files live in sibling Pilot-UA2. Main, the original executable and personal profiles were untouched. The worktree is Pilot-Unity. The previous UA1 experiment lacked the VCU JSON, so its EXE was withdrawn.

## Results

| Status | Scope | Evidence and limits |
|---|---|---|
| PASS | Deployed startup | Normal EXE main scene for 30 frames on Intel Arc 140V. Clean log. 7,462 packaged paths. All pinned inputs, scripts, project settings and shaders checked inside the PCK. |
| PASS | Day One and SUAV | EXE scripted input through Wilma, jump-start, pledge, delivery, entry, throttle to 9.95 m/s, brake, exit, walking, reentry and pause. Travel 11.95 m. Rendered source run also passed with focus resume. |
| PASS | Save and recovery | Separate executable process continued the disposable delivered profile with pledge intact. Prior unchanged save tests 53/53, real-scene recovery 52/52 and cooked three-phase tests 26/26, 17/17, 14/14. No writes to a personal save. |
| PASS | Wilson | Rig run, walk and jump tests recorded zero failures. Both interior walks used production walk physics. |
| PASS | Campus after readiness | UA2 retry 67/67 including 87-building campus with five links, three single modern modules and matching collision bodies, neighbors, two streamers, culling off, entry and exit, pause, night lights and unload cycles. Warm Monumental attach 4.83 ms versus 495.69 ms cold. |
| FAIL | Repeatability | First UA2 test passed 60/65. Broad probe missed and the verifier used -999 as height. Subsequent four failures were downstream. A readiness guard preceded the successful retry, which already reported ready. This does not establish the original cause. Check sidewalk before scripted placement and repeat from a natural approach. |
| PASS | Freeways | Three rendered source drives with production physics, initial positioning, throttle and assisted yaw. Both VA-195 directions and I-95 under Broad reached end with zero wall contacts and at least 99% floor contact. Both cap surface tests passed. Prior 5.577 km headless loop retained as road evidence only. |
| PASS | Traffic | EXE 14/14 reservations. Earlier multi-seed tests of e121ee9 found no oriented pedestrian overlaps. The original 17 proximity flags did not establish collisions. Stalls remain. |
| PASS | River and lighting | Reused unchanged access, Belle paddle, water lighting 7/7 and rendered day/dusk/night evidence from docs/James_River_Validation_68bfb92.md and docs/River_Playable_Checkpoint.md. No new shore landing behavior. |
| PASS | Tooling | 34 acceptance and preflight unit tests, including negative fixtures. This does not satisfy the full release gate. |
| BLOCKED | Stable promotion | Outstanding timing and repeatability review, legacy preflight assumptions for retired launchers, collision exporter path and local GPS. Stripped export template absent. |
| UNTESTED | Human experience | No human playthrough, subjective steering, perceived foot sliding, listening review, HUD comprehension, engagement, pop-in during normal camera movement or migration of an actual player's profile. The Broad capture shows washed-out ground and a generic Richmond street label. |

## Rendered traces

ua2-timing.json groups process-frame intervals in milliseconds as median, p95, p99 and worst. Counts use strict thresholds. Memory is Godot static allocation in MiB, excluding total process and GPU usage. Primitives and calls are engine monitors. Timings are diagnostic. Workloads overlapped on the laptop, including packaging during some freeway samples and another window taking focus in the opening. No clean sustained 60 or 30 FPS claim is justified.

- road uses the source production scene at 1920x1080 before the JSON relocation. Identical campus data loaded. Samples include initial forced cell loads and end at the end of each drive. The largest eastbound interval was frame two. The opposite direction peaked at 87.58 ms. Recheck cold placement and warm traversal separately.
- frames uses the rendered 1080p Day One opening. True is on foot, False is in the SUAV including transitions. The failed first run paused before driving. The second resumed once. Do not extrapolate its 79 vehicle frames to normal driving.
- walk records production walks through each landmark in the Windows package at 1280x720. Benchmarks of stationary cameras are excluded.
- sweeps uses the packaged scene at 1080p. Each continuous camera leg advances 0.4 m per frame on a path, with separate preloads, streamed focus and scripted traffic ticks on land. Water legs are views along the paddle route. These are rendering stress tests only, without driving physics, player steering or proof of navigability. Traffic samples are microseconds per simulated update.

## Local evidence

Under Pilot-Unity/logs use ua1/road.json and roads.txt for the source highway checks, render2/frames.json for the opening, packed-20270101-125753 for the failed sidewalk check, packed-20270101-125943 for the successful walks, packed-20270101-130020 for the EXE suites and packed-20270101-125902 for the district traces. The landmark script prints its historical branch name in the report. The EXE hash and test launcher identify the actual target. See UA2.md for promotion and ranked assignments.
## Additional executable checks and performance finding

PASS for graphics 48/48, audio controls and reload 55/55, recovery fixtures 97/97, GPS fixture 139/139 and actual navigation suite 60/60 including eight routes and 184 directed one-way checks. Two JSON errors were expected in the malformed router fixtures. They were absent from normal startup. Landmark night captures test local lighting only. The Wickham exterior capture faced across Clay Street, so it provides no evidence of facade quality at night.

FAIL for consistent frame pacing in the measured runs. Of 39 intervals over 100 ms on the three road sweeps, 29 coincided with more than 50 ms of cell attachment work. On Main Street the three worst intervals were 177, 149 and 147 ms, including 164, 136 and 131 ms attaching cells. The largest three gaps on the longer mixed route had no recorded attach in the same interval. Investigate those separately at 362, 2601 and 1358 m with no competing workloads. The mixed-route traffic update p95 was 1.27 ms. Reducing traffic globally is poorly supported.

The timer inside gis_pilot_stream.gd measures scene instantiation, add_child and synchronous cell_ready listeners together. Separate these three costs before changing streaming. Preserve critical road support and measure the same trace after any fix. No speculative culling, content reduction or runtime performance changes were made.

## Frame intervals in ms

| Trace | Frames | Median | p95 | p99 | Worst | >50 | >100 | Peak static MiB | Median calls | Median primitives |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Day One on foot | 944 | 15.02 | 51.95 | 84.26 | 1419.18 | 55 | 6 | 944.0 | 840 | 4361096 |
| SUAV and transitions | 79 | 21.93 | 680.69 | 9390.73 | 9390.73 | 19 | 8 | 905.3 | 1189 | 5895061 |
| VA-195 EB (beneath caps) | 1321 | 6.98 | 29.74 | 42.61 | 3899.09 | 11 | 5 | 760.4 | 733 | 4194748 |
| VA-195 WB (beneath caps) | 1566 | 6.02 | 25.42 | 38.01 | 87.58 | 8 | 0 | 759.1 | 683 | 4004900 |
| I-95 SB under Broad St (US-250) | 890 | 8.46 | 32.06 | 49.07 | 1102.2 | 8 | 2 | 790.7 | 587 | 2237450 |
| Monumental | 553 | 15.12 | 65.61 | 170.07 | 1536.05 | 62 | 11 | 1037.8 | 1070 | 4635377 |
| Wickham | 460 | 11.68 | 49.25 | 72.63 | 913.42 | 23 | 1 | 939.0 | 853 | 2131767 |
| Church Hill to Shockoe and VCU | 6683 | 10.54 | 40.11 | 67.69 | 9672.95 | 152 | 28 | 955.8 | 1001 | 4688989 |
| Shockoe Main | 981 | 14.32 | 42.97 | 66.91 | 177.37 | 28 | 3 | 913.4 | 1669 | 6862001 |
| Downtown Broad | 1455 | 10.02 | 39.99 | 75.86 | 200.54 | 38 | 8 | 898.6 | 1061 | 5511757 |
| James | 526 | 15.94 | 53.52 | 81.8 | 1451.13 | 47 | 4 | 839.2 | 941 | 5592019 |
| Belle | 848 | 8.33 | 33.57 | 48.48 | 191.02 | 6 | 1 | 756.9 | 438 | 5288487 |
