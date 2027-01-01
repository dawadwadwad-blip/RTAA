# Kayak free-shore landing

Branch `feat/kayak-free-shore-landing`, based on the verified playable checkpoint `integration/river-playable-checkpoint` at `9a66a37`.

## Gameplay

- `james_open_world.gd` now finds a natural landing with collision probes against the existing terrain and pavement collision, within the existing river channel, shoreline, water level and obstruction data.
- Each candidate point must be dry above the local water level, have a walkable slope, be no more than 1.8 m above the water, have a clear walkable patch around it, be clear of the existing rock, islet and pier obstacle circles, have an empty standing capsule, and have an unobstructed line from the kayak.
- A subtle HUD prompt reads `K  Land on shore` only when the current shore can be landed on. On a blocked shore it reads `No landing · <reason>`.
- Landing leaves the kayak visible at the water edge. Wilson steps out onto the probed dry ground and can explore on foot. Returning to the landing shows `K  Reboard kayak` and returns Wilson to the same beached kayak in paddling pose.
- Pressing `K` at a steep cliff, high bank, pier, rock or unloaded shore gives clear feedback (`Cannot land here · ...`) and keeps Wilson afloat.
- Dock landing, dock launch, existing shore launch, `R` return and controls are unchanged. River art, terrain geometry, current flow physics, campaign saves and shared cooked assets are not modified.

## Regression checks

Run from the worktree with Godot 4.7.2:

- `--headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_river_access.gd`
  - Result: `RIVER ACCESS PASS` with 103 checks.
  - Covers existing dock round trip, natural beaches north/south, rocky banks north/south, steep and cliff blocked shores, runtime rock/pier obstruction, three repeated embark/disembark cycles, and a streaming load/unload transition.
- `--headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_belle_paddle.gd`
  - Result: `BELLE PADDLE PASS` with 23 checks.
  - Covers the existing paddle route, island natural beach probes, adjacent island shoreline points, rock/pier rejection, unavailable dry ground, repeated shoreline transitions and terrain availability.

## Cooked city shoreline probe results

Probed with a kayak at the channel limit (10 m from the modeled bank line) after loading the city at each reach.

| x (m) | North bank | South bank |
|---:|---|---|
| -2900 | landable | landable |
| -2700 | landable | landable |
| -2500 | landable | landable |
| -2300 | landable (natural beach) | landable |
| -2100 | landable | landable |
| -1850 | landable | landable (natural beach) |
| -1650 | landable | landable |
| -1500 | landable | landable |
| -1400 | blocked (shore blocked / cliff) | landable |
| -1300 | landable | landable (rocky bank) |
| -1200 | blocked (no walkable ground) | blocked (no walkable ground) |
| -1100 | blocked (shore blocked) | blocked (bank too steep) |
| -1000 | landable | landable |
| -900 | blocked (shore blocked) | blocked (shore blocked) |
| -800 | landable (rocky bank) | blocked (shore blocked) |
| -700 | landable | blocked (no walkable ground) |

## Captured gameplay clips

Graphical runs on the cooked city captured continuous frames with `tools/capture_shore_clip.gd` at 960x540 and encoded them at 30 fps. Local outputs (not committed):

- `outputs/kayak-shore/beach_north_2300.mp4`
- `outputs/kayak-shore/beach_south_1850.mp4`
- `outputs/kayak-shore/rocky_bank_south_1300.mp4`
- `outputs/kayak-shore/blocked_steep_1100.mp4`

## Shoreline limitations

- Existing boat movement clamps the kayak about 10 m from the modeled bank line. The landing probe reaches up to 16 m from the boat center and searches 3.6 m along the bank, in a band from 8 m channel-side to 12 m inland of the modeled bank. Dry walkable ground outside that band is not offered.
- Banks higher than 1.8 m above water, slopes steeper than the 42° walker limit, disconnected ledges and sharp rocky patches are rejected. Around Mayo, the tall natural bank near x -1000 is only accessible through the existing docks or a low local ledge.
- City bank collision is streamed. At the probed reach near x -1200 both banks had no loaded walkable collision, and the south bank near x -700 was missing; these report `No walkable ground at shore` until collision is present.
- Belle Isle's heightmap collision stays resident, so some western shores near x -2300 remain landable even when the city stream is focused far away. Streamed shore checks near x -1300 do change from blocked to landable after loading.
- Obstacle circles approximate rocks, islets and piers. Decorative grass and foliage have no collision and do not block landing.
- The blocked clip shows the steep bank beside the Mayo bridge pier area; the code also rejects runtime rock or pier obstacles at otherwise valid beaches.
