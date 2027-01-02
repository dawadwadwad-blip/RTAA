# Kayak free-shore landing

Branch `feat/kayak-free-shore-landing`, based on the verified playable checkpoint `integration/river-playable-checkpoint` at `9a66a37`.

## Gameplay

- `james_open_world.gd` finds a natural landing with collision probes against the existing terrain and pavement collision, within the existing river channel, shoreline, water level and obstruction data.
- Each candidate point must be dry above the local water level, have a walkable slope, be no more than 1.8 m above the water, have a clear walkable patch around it, be clear of the existing rock, islet and pier obstacle circles, have an empty standing capsule, and have an unobstructed line from the kayak.
- Landing candidates are probed both along the modeled bank band and boat-relative from the boat every 0.75 m up to 16 m inland, using terrain-only collision. Boat-relative probes reach shelves whose collision shoreline lies far from the modeled bank line (for example the north shelf near x -2025), and they prevent dock solids from being mistaken for natural shore.
- A subtle HUD prompt reads `K  Land on shore` only when the current shore can be landed on. On a blocked shore it reads `No landing · <reason>`.
- Landing leaves the kayak visible at the water edge. Wilson steps out onto the probed dry ground and can explore on foot. Returning to the landing shows `K  Reboard kayak` and returns Wilson to the same beached kayak in paddling pose.
- Walking more than 3.2 m away from the beached kayak shows `◆ KAYAK BEACHED · <n> m`. `K` there does nothing, so a second kayak cannot be unpacked. The kayak stays in place and Wilson can walk back and reboard it.
- Pressing `K` at a steep cliff, high bank, pier, rock or unloaded shore gives clear feedback (`Cannot land here · ...`) and keeps Wilson afloat.
- Dock landing, dock launch, existing shore launch, `R` return and controls are unchanged. River art, terrain geometry, current flow physics, campaign saves and shared cooked assets are not modified.

## Collision-led approach limit

- The old fixed guard clamped the kayak 10 m channel-side of the modeled bank line. The kayak now uses `shore_limits_at(x)`, which scans from open water toward each bank with terrain-only downward rays (`TERRAIN_MASK`, hull draft 0.10 m), bisects the shoreline hit, then offsets by the hull radius (1.02 m) and slides channel-side while the hull cylinder (`LAND_MASK`) is blocked.
- The limit follows the actual shoreline and solid obstacles: shallow beaches and accessible rocky banks allow a closer approach, and terrain, bridge piers, rocks and other solid geometry push the hull out.
- The kayak moves with `advance()` against these limits. If the far probe has no loaded terrain (streamed out, or west of the city), the limit returns `NAN` and the caller keeps the old 10 m guard.
- Limits are cached per 0.5 m of x. The cache expires after 90 physics steps when collision is loaded and after 8 steps on the guard fallback.

## Shoreline gap findings

The reported gaps were re-probed on the cooked city:

- x -1200 north and south, and x -700 south: the shoreline data and collision are present. The gaps were streaming delays: when the city stream is focused far away, the shore reports `No walkable ground at shore`. With the reach loaded, landing works on both banks at -1200 and on the south bank at -700. Regression checks now cover these three reaches and the `paddle_to_shore_check` runs at -1200 north and -700 south.
- x -1200 north has a shoal bump about 8 m channel-side of the modeled bank. The hull stops on it and landing works on the shoal. The shelf is narrow, so the regression keeps Wilson standing and dry instead of walking far.
- x -2025 north has a dry shelf whose real water edge is about 73 m channel-side of the modeled bank. Boat-relative probes make it landable.
- x -1850 south now correctly blocks on a wide wet bar at water level (`No dry ground at water's edge`). The old south beach regression uses x -1800.

## Regression checks

Run from the worktree with Godot 4.7.2:

- `--headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_river_access.gd`
  - Result: `RIVER ACCESS PASS` with 254 `ok` checks.
  - Covers the existing walk-to-launch and dock round trips, natural beaches north/south, rocky banks north/south, steep and cliff blocked shores, runtime rock/pier obstruction, three repeated embark/disembark cycles, and a streaming load/unload transition.
  - New checks: collision-led approach limits north and south compared with the old 10 m guard, hull clear of terrain and stopped by shore collision, paddling to the shore at -1200 north / -700 south / -1100 south, blocking a temporary solid box at the approach limit, full round trips at gap banks -1200 N/S and -700 S, Belle Isle -2500 N/S, Mayo south -1500, beached-kayak walk-away and return recovery, blocked-shore retries and feedback text.
- `--headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_belle_paddle.gd`
  - Result: `BELLE PADDLE PASS` with 30 `ok` checks.
  - Covers the existing paddle route, island natural beach probes, two extra island shoreline points, the approach guard when terrain is absent, rock/pier rejection, unavailable dry ground, repeated shoreline transitions and terrain availability.

### Independent cooked-city copy

The full test scripts were copied with the walker scripts to a separate folder outside the repository, together with a real copy of the cooked city assets (not the shared junctions), and run there:

- `verify_river_access.gd`: `RIVER ACCESS PASS` with 254 `ok` checks, exit 0.
- `verify_belle_paddle.gd`: `BELLE PADDLE PASS` with 30 `ok` checks, exit 0.

The shared assets and cooked city were not changed.

## Cooked city shoreline accessibility map

`tools/map_shore_access.gd` probes both banks every 25 m from x = -3000 to x = -550 with the collision-led approach limit and the landing assessment. The full table and the blocked reasons are in `docs/Shore_Accessibility_Map.md`.

- Sampled points: 198 (North 99, South 99)
- North bank: 71 landable, 28 blocked
- South bank: 77 landable, 22 blocked
- Blocked north bank reasons: steep bank 3, no dry ground at reachable edge 13, rocks/low ledge/shore blocked 12
- Blocked south bank reasons: no dry ground at reachable edge 11, rocks/low ledge/shore blocked 11

The most common block is a wide wet bar or a shelf whose dry ground is farther than the 16 m landing reach, followed by steep banks and rocks or low ledges.

## Captured gameplay clips

Graphical runs on the cooked city captured continuous frames with `tools/capture_shore_clip.gd` at 960x540 and encoded them at 30 fps. Local outputs (not committed):

- `outputs/kayak-shore/beach_north_2300.mp4` — natural beach north at x -2300: paddle in, land, walk, reboard, paddle away.
- `outputs/kayak-shore/beach_south_1800.mp4` — natural beach south at x -1800.
- `outputs/kayak-shore/rocky_bank_south_1300.mp4` — rocky bank south at x -1300. The approach starts 18 m off the bank, because the rapids current stalls a straight paddle from 30 m out there.
- `outputs/kayak-shore/belle_island_north_2500.mp4` — Belle Isle north shore at x -2500.
- `outputs/kayak-shore/mayo_bank_south_1500.mp4` — Mayo Island south bank at x -1500.
- `outputs/kayak-shore/blocked_steep_1100.mp4` — steep bank at x -1100: `No landing · Bank too steep` and `Cannot land here · Bank too steep`, kayak stays afloat.

The capture script prints one line per clip with `landed=`, `reboarded=`, `afloat=` and `beached=` so a clip that fails to land is visible in the capture log.

## Shoreline limitations

- The approach limit uses the hull cylinder and terrain-only rays. It follows the collision shoreline, not the visible surface, so places where the modeled bank line and collision shoreline differ rely on the boat-relative probes (16 m reach). Dry ground farther than 16 m from the hull limit is not offered.
- Banks higher than 1.8 m above water, slopes steeper than the 42° walker limit, disconnected ledges and sharp rocky patches are rejected. Around Mayo, the tall natural bank near x -1000 is only accessible through the existing docks or a low local ledge.
- Wide wet bars at water level (for example x -1850 south) have no dry ground within reach and stay blocked.
- Very narrow shelves (for example x -1200 north) allow landing, standing and reboarding, but walking away is limited by the shelf width.
- City bank collision is streamed. Landing needs the reach loaded. At the moment a reach unloads, the shore reports `No walkable ground at shore`; the guard fallback keeps the 10 m limit until the collision returns.
- Belle Isle's heightmap collision stays resident, so some western shores near x -2300 remain landable even when the city stream is focused far away.
- Obstacle circles approximate rocks, islets and piers. Decorative grass and foliage have no collision and do not block landing.
- In the rapids the current pushes the kayak away from shore. A straight paddle into the south bank at x -1300 stalls about 23 m out; approach closer or from an angle. Landing needs a `K` press while still in reach; the capture script holds the paddle stroke during the press.
