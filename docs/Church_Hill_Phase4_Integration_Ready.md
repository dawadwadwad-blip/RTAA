# Church Hill Modular Facade Pilot — Phase 4 Integration-Ready Package

**Branch:** `facade-kit/church-hill-pilot-20261219` (Phases 1–3 preserved; all pre-existing local edits preserved)
**Isolation:** `richmond_free_drive.tscn`, terrain, road network, and gameplay systems were **not** modified.

## Summary of Pre-Baked Package

- **Asset directory:** `godot/station_trial/assets/church_hill_pilot_chunks/`
  - **33** `64 m` spatial chunks × 3 LODs (**99** `.scn` files)
  - **`collision_footprints.scn`:** **152** decoupled `StaticBody3D` box-footprint collision shapes (keeps vehicle/pedestrian physics off high-poly porch rails & window muntins)
  - **`manifest.json`:** chunk keys, world origins, `building_ids`, `osm_ids`, per-LOD triangle counts, and file sizes
- **Total baked triangle counts:** `LOD0` **372,442**, `LOD1` **143,194** (**-61.6%**), `LOD2` **21,620** (**-94.2%**)
- **Bake time:** `1,805 ms` offline (`bake_church_hill_chunks.gd`)
- **Total on-disk size:** `49.91 MB` (uncompressed binary `.scn`; can be compressed further if needed)

## Verified Cold-Load & Uncapped Rendering (`verify_church_hill_chunks.gd`)

Measured on `Intel(R) Arc(TM) 140V GPU (16GB)`, `gl_compatibility` (OpenGL 3.3), `1280×720`, VSync OFF (`vsync_mode=0`):

- **Cold load (`ChurchHillChunkLoader.load_chunks()`):** **`184.2 ms`** (**4.0× faster** than `743.4 ms` runtime chunk consolidation)
- **Loaded objects:** `33` chunks, `640` `MeshInstance3D` nodes (`VisibilityRange` `LOD0: 0–95 m`, `LOD1: 95–190 m`, `LOD2: 190–550 m`), `152` collision footprints
- **Selective building lookup:** `get_chunk_for_osm(751156572)` → `ch_chunk_4_4`
- **Frame times & draw calls:** `draws = 184` (**-81.8%** vs. `1,013` unbatched), `prims = 37,514`, **`p50 = 2.36 ms`**, **`p95 = 8.03 ms`**, **`p99 = 8.69 ms`**
- **Verification render:** `outputs/church_hill_pilot_v4/renders/v4_prebaked_chunks_verify.png`
- **Metrics JSON:** `outputs/church_hill_pilot_v4/chunk_bake_report.json`

## Drop-In Integration (When Authorized)

Attach to `richmond_free_drive.tscn` (or instantiate from a parent script) without touching terrain or roads:

```gdscript
const ChunkLoader := preload("res://tools/church_hill_chunk_loader.gd")
var ch := ChunkLoader.new()
ch.name = "ChurchHillPilotChunks"
add_child(ch)
ch.load_chunks()
```

To roll back, remove the `ChurchHillPilotChunks` node.
