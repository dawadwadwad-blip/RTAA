# Jefferson Park to E Marshall & Cedar

Run `Play-Jefferson-Park.cmd` in RTAA-EastMain. Use WASD or the arrow keys and hold the right mouse button while turning. The launcher uses the local cooked Free Drive scene, its existing JeffersonParkStairs node and the local on-foot controller. Those dependencies are specific to this working copy.

## Traversal

The original terrain returned ground hits at intervals of 25 cm or less across both tiles. The park crest, landing and street terrain measured 42.59, 31.09 and 20.67 m in local coordinates. The apron meets the existing sidewalk at 20.94 m. No NOAA fallback, terrain rebuild or map expansion was needed.

The final automated walk used the game's character capsule and chase camera at 60 physics ticks per second. Downhill took 38.73 s and uphill took 42.07 s. Neither run stalled, lost floor contact or shortened the 3.45 m camera arm. The continuous clip uses 1,162 consecutive frames at 30 fps. Forward keyboard input was smoke-tested at spawn. Free steering off the tested line, all rail approaches and exported Windows packages remain unverified.

## Windows frame time in milliseconds

Godot 4.7.2, OpenGL Compatibility, Intel Arc 140V, 1280 Ã— 720. Each cell shows median / 95th percentile over 30 frames after 24 warm-up frames. The comparison uses the earlier walkable blockout on this machine. The archived before images supply the visual reference only.

| View | Blockout | Finished |
| --- | ---: | ---: |
| Overlook | 33.32 / 34.88 | 33.66 / 34.99 |
| Landing | 31.88 / 33.70 | 32.25 / 34.31 |
| Street | 32.33 / 33.54 | 32.23 / 33.76 |
| Landing detail | â€” | 31.75 / 33.45 |

The largest median increase was 0.37 ms at the landing after reducing distant branches, limiting slope shading and batching repeated parts. These short fixed-camera samples do not measure live traversal speed. Godot reported that its shader cache was unavailable during both passes.

## Reference limits

Photos 3614â€“3618 and 3647 informed the shapes and framing. Dimensions are design choices. The three comparison cameras retain the archived poses, including the street view facing uphill. Raised walking surfaces alter effective eye height at the landing. The extra close-up uses the finished landing at eye height. The skyline, vegetation and adjoining blocks remain simplified. Bright ground beyond the park and the transition to the existing street materials remain visible.
