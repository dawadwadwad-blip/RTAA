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
