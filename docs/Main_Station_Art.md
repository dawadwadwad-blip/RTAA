# Main Street Station exterior review

Free Drive loads the visual pass with the cooked station. The original headhouse, forecourt, stair collision and city terrain are unchanged. The station owns the added meshes, so unloading it also removes them. The soffit follows downward faces on the local I-95 slab when the optional viaduct is present. The paving follows the existing terrain and nearby East Main walks. Architectural trim and planting are visual approximations.

## Photo references

Mapillary panoramas viewed as approximate perspective crops for shape and framing. No panorama data is included in the materials or repository.

| View | Contributor | Captured | Mapillary |
| --- | --- | --- | --- |
| Tower and dormers | HKocen | 2024-09-11 | [4016664508584352](https://www.mapillary.com/app/?pKey=4016664508584352) |
| Entrance and stair | HKocen | 2024-11-11 | [1216843423513685](https://www.mapillary.com/app/?pKey=1216843423513685) |
| Front elevation | RichmondVA | 2024-09-11 | [1278949606612385](https://www.mapillary.com/app/?pKey=1278949606612385) |
| West approach | RichmondVA | 2024-09-11 | [568450722395715](https://www.mapillary.com/app/?pKey=568450722395715) |

## Verification

Use `data/route_compare_main_station.json` with `capture_route_compare.gd` at 1440 × 900. Cameras sit 1.68 m above the road. The control and candidate use identical poses, fields of view and sun settings in this Windows checkout with local map edits present. Each view has 24 warmup frames and 60 samples in Godot 4.7.2 OpenGL Compatibility on Intel Arc 140V. Shader caching was unavailable in both runs. Timing is a single paired observation and does not establish a speedup.

| Camera | Before p50 / p95 (ms) | After p50 / p95 (ms) | Median draws before / after |
| --- | --- | --- | --- |
| Tower | 39.14 / 46.10 | 37.88 / 41.86 | 640 / 649 |
| Entrance | 39.92 / 47.22 | 37.41 / 42.79 | 754 / 763 |
| Front elevation | 39.21 / 46.25 | 36.89 / 41.06 | 754 / 763 |
| West approach | 41.70 / 48.48 | 38.96 / 43.94 | 939 / 971 |

## Art direction

Pass for street-level gameplay. The warm brick, quieter foundation and timber openings make the five arches easier to distinguish. The triple lamp anchors the entrance, and the underside of I-95 now reads as a continuous deck above the girders. Hold showcase approval for the west approach. The pale ground, simplified supports and surrounding block façades still stand out. The crown foliage is stylized, and thin curb edges still clip to white under this sun.

This review covers exterior appearance only. The clip uses a moving camera along Main Street. Player collision, streaming hitches, night lighting, other renderers and precise architectural dimensions were not tested.

## Station approach and guardrails

Mapillary 568450722395715 shows the open roadway under the interstate. The cooked East Main approach was missing from the viaduct pier exclusion check. Three generated support locations conflicted with the approach and are now omitted. The underside finish also follows the separate deck meshes after spatial subdivision. The gap between independent bridges remains open. The pale rising sidewalk on the station side still needs a grade review.

The I-95 and Broad Street barriers retain their individual bodies, damage counters and visibility controls. Nearby sections share drawing by material in 192 m squares. Run `res://tools/verify_guardrail_batches.gd` with the rendering driver to check that hiding and restoring one section changes the expected pieces. The test exercises the visual response directly, without simulating a vehicle impact.

At 1280 × 720 in Laptop mode the seven fixed views gave these draw counts.

| View | Before | After |
| --- | ---: | ---: |
| Tower | 3,728 | 505 |
| Steps | 3,849 | 481 |
| Facade | 4,178 | 526 |
| West approach | 803 | 706 |
| East | 2,387 | 590 |
| Main | 1,047 | 551 |
| Return | 8,399 | 733 |

The separate 720 m Laptop benchmark runs along East Main, North 18th and East Grace (Intel Arc 140V, 1920 × 1080, 60 fps cap). One cold run per configuration, so short differences may be noise.

| Configuration | Median draws | 95th percentile frame ms | 99th percentile ms | Frames >50 ms | Frames >100 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before | 2,600 | 24.43 | 27.78 | 12 | 3 |
| Rail and approach pass | 749 | 19.48 | 29.59 | 16 | 6 |
| Also stagger terrain requests | 749 | 19.43 | 29.05 | 18 | 2 |

Terrain requests now run one at a time alongside smaller assets. The remaining long frames were on East Main near (-326, 3) and East Grace near (-286, -278). Investigate the latter first as 140 ms of its 145 ms fell outside rendering. The separate headless Station to Church Hill check via North 21st passed twice over 1.13 km. That test uses synchronous loading and does not measure the asynchronous queue.
