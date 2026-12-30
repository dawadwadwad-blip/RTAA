# Church Hill photographic facade pilot â€” handoff

26 November 2026. **Executed research pilot; the neighborhood realism target is NOT met. No expansion beyond the existing playable Church Hill area.** Existing local work, world shells, terrain, roads, physics and story were preserved. Generated art remains an optional local layer. The normal game starts in the original baseline; F6 cycles A/B/C/D. In the Windows ZIP, `Compare Church Hill Facades.cmd` starts a separate profile beside the reviewed house, in hybrid mode. Use E to walk, right-drag to look, and F6 to compare. Its supported road start is (18.401377, -57.777889) in world X/Z. Source-photo camera positions are approximate and are not necessarily navigable road points.

## 27 November house fitting revision

Mode C now fits a reusable three-bay portico house to the reviewed building 746447813. The source-bound review selects the architectural family. Detected window rows determine the floor elevations, and adjoining collinear footprint edges determine the full street frontage. The bake repeats a photographed sash crop, models the two-column porch, steps, iron rails, side and basement windows, sills and cornice, and batches the components by material. The model infers porch depth, stair rise, spacing and trim profiles. The steps are visual scenery. The local comparison and the revised playable ZIP are under `outputs/facades/church_hill/portico/`. Earlier counts and screenshots below describe the 26 November experiment. Neighborhood photographic coverage remains four partially covered buildings.

The roofline revision adds two capped brick chimneys along the visible side return and an inferred smaller stack across the roof. Narrow stepped parapets follow the side walls above a level roof deck. Heights and setbacks are visual estimates from the cached street panoramas. See `outputs/facades/church_hill/roofline/` for source views, identical before/after cameras and the revised playable package.

## Side-wall fitting update

For the reviewed three-bay house, `tools/facade_side_profile.py` rectifies cached panoramas onto the left side plane recovered from the existing footprint. Persistent vertical edges anchor the wall span. Connected masonry against sky supplies a five-run outline, and three aligned pale openings anchor the windows. Two camera positions over a metre apart agreed on the break locations within 2.7% of side length. The three windows center at 54% of that length. The visible center section rises roughly 0.6 m above the front section and 1.4 m above the rear. These are estimates of the silhouette. The deck and unseen return remain inferred. Quality builds cache the result and diagnostic overlays under `outputs/facades/church_hill/side-profile/`. Run the ordinary quality and integrate stages to refresh the bake. The fit took 1.6 s after acquisition on this machine.

This replaces hand-positioned side windows and near-wall chimney coordinates for this one house. A reviewed template still supplies the expected pattern, and thresholds assume shadowed brick, pale openings and a clear skyline. Unsupported views or conflicting fits retain the template fallback. To generalize, compare candidate roof patterns on additional labeled buildings, hold out a source view for reprojection validation and review the uncertain cases. The current evidence supports the workflow on one house.

## Result and decision

The working pipeline acquired real Richmond panoramas, ran both frameworks' compatible components on the same fixed 16 buildings, processed the 78 existing Church Hill targets, baked real photographic regions onto four building walls, generated reusable fallback treatments, and rendered comparisons in the actual Godot world. All four accepted walls are **partial**. This is useful evidence, not a finished recognizable neighborhood.

Use **Orthofacade projection + independent geometry/pixel gates + local masks + procedural fallback** as the limited research foundation. Retain OpenFACADES' isovist/view-selection utilities and test its GroundingDINO family through the working CPU adapter. The full OpenFACADES InternVL/ZenSVI stack was not run, so this experiment cannot establish its superiority or infer reliable full architectural descriptions. Do not build a second production pipeline or expand the city yet.

Coverage:

| Measurement | Orthofacade / local adapter | OpenFACADES experiment |
|---|---:|---:|
| Same fixed sample | 16 | 16 |
| Footprints parsed in sample | 16/16 | Existing same footprints reused |
| Sample buildings with raw texture / geometric source candidate | 8/16 raw textures | 12/16 source candidates |
| Sample buildings with accepted photo regions | 2/16 | Direct photo texturing not attempted; perspective crops are unsuitable |
| CPU appearance hints | Masking and reviewed features | 5/16 inferred color hints |
| Ground-truth building identification accuracy | Not measured across all 16 | Not measured across all 16 |

Across the larger locked targets: 76/78 have upstream wall records, 25/391 walls have textures, four buildings have accepted regions (5.13%), and 4/167 eligible street-facing walls have accepted regions (2.40%). **All 167 still require full or partial fallback.** Upstream A/B confidence does not mean deployment quality. IDs 746447661 and 746447669 have no upstream wall records and remain fallback.

## Review artifacts

The local output root is `outputs/facades/church_hill/`:

- `index.html`: offline gallery, identical sample IDs and real source / rectified / A / B / C / D renders.
- `comparison-contact.jpg`: four source-matched building comparisons.
- `evaluation.json`, `coverage.csv`, `quality-report.json`: machine-readable measurements, per-wall rejection reasons and source IDs.
- `baseline/`, `baseline-contact.jpg`: 16 street positions plus elevated view, captured before integration.
- `matched/{procedural,photographic,hybrid,openfacades}/`: four source-matched views per mode and short stationary timings.
- `{procedural,photographic,hybrid,openfacades}/`: same 16 building cameras plus elevated overview per mode.
- `openfacades/`: source crops and annotated CPU detector candidates; `openfacades-attributes.json` records model/time/uncertainty.
- `resolution-report.json`, `resolution/`: direct original-panorama sampling at 8/32/64/128 PPM.
- `runtime-verification.json`: F6, local chunks, zero added physics/HTTP clients and probes against original collision shells.
- `dependency-licenses.json`, `hardware.json`: build dependency metadata and available hardware information.

Failed early renders remain in `photographic-initial/` and `matched-initial/`. Tree-shaped cutouts over generic brick were rejected as visual evidence; the current version retains large unobstructed rectangles and fills gaps with explicitly inferred repeated wall-material swatches. An ORB/RANSAC registration correction experiment (`fusion-report.json`) accepted zero of four problematic walls; it was not adopted.

## What actually improved, and what did not

B puts the correct observed windows, brick/siding and commercial facade pixels on the matching existing wall, at physical scale. It clips conflicting photo heights rather than stretching windows. A reviewed house in C adds an estimated upper story, roof cap and five shallow window frames inferred from valid detector boxes. Collision remains the original shell. The adapter uses the rounded physical raster height, rather than the fractional upstream height estimate, to preserve window scale. Frame depth (0.08 m) is a reusable template dimension, not a measured architectural detail. D compares crop-informed color with the same fallback templates; its false detections are not turned into geometry.

The detector identified eight window candidates and a door on the reviewed rectified house; only five fully supported window boxes became geometry. Raw OpenFACADES-style perspective crops include neighbors and false door candidates (the same house crop reported six windows and three doors). **These counts are not validated architectural surveys.**

Remaining visual faults include facade-edge cropping, unresolved tangential/camera errors, default shell heights conflicting with photos, missing porches/steps/cornices in 3D, flat photographic protrusions and baked lighting. Median fusion cannot remove a static streetlamp; a separate detector mask removed it. Large unknown areas remain approximate material, without invented photographically verified windows. Side-wall material repetition is visibly synthetic. The source photo and C remain substantially different. This falls below the BeamNG.earth-like target.

Registration was accepted for only 9/60 cameras (7 local, 2 global). Unaccepted poses dominate. Some upstream A-tier results have severe alignment errors; independent gates rejected a roughly 34.5 m / 90-degree failure. Crops geometrically associated with buildings can show trees or retaining walls. Confidence tiers, candidate percentages and exact GIS edge matching must not be presented as matching accuracy.

## Locked geography and mesh contract

The area comes from the existing Broadâ€“23rdâ€“Graceâ€“22nd loop plus the existing 21st/Broad approach/return in `data/richmond_free_drive.json` and `outputs/development/cache/streets.json`. A 30 m frontage envelope selects existing nearby shells, constrained to 35 m from existing roads; no new playable territory is generated. The additional 45 m imagery margin is acquisition-only. `area.json` stores the exact polygon, bounding box, sample IDs and original scene/config hashes.

EPSG:26918, origin EN `[286036.805939,4156591.390745]`, vertical origin 0 m; Godot X east/Y up/Z south. Terrain follows existing 2 m 3DEP pixel centers and NWâ€“SE triangle interpolation. Existing roof datum is highest terrain under/along footprint plus OSM height/levels or a district default. These are **not LiDAR building heights**.

The adapter reuses the saved OSM snapshot; it does not replace footprints with a fresh download. Negative node IDs represent deduplicated snapshot coordinates. `lab/cache/osm-identities.json` preserves real way/relation identities, including an explicit mapping for hole-bearing way adapters. Shared walls are excluded. Source-edge matching, winding-aware UV direction, terrain bottoms and fitted-plane coordinates prevent neighboring-wall assignment and mirroring. No non-Polygon source features intersect this pilot; MultiPolygon support is not yet implemented. Default heights supplied as reference tags can bias upstream estimates and need a separate uncertainty experiment before scaling.

## Upstreams, models and modifications

Pins are in `data/facade_pilot.json`:

- Orthofacade `a24e4ca349a1ceecec5c64517e62b6828f4aebac`, Apache-2.0.
- OpenFACADES `d382d821f5ba128c0cfbf0fb9115fe36e35f8460`, MIT.
- `openmmlab/upernet-convnext-tiny` `876ffc56b819a829448f7e81e9f8606deef6fb65`, MIT-labelled model card.
- `IDEA-Research/grounding-dino-tiny` `a2bb814dd30d776dcf7e30523b00659f4f141c71`, Apache-2.0-labelled model card.

Both repository checkouts are unmodified under ignored `outputs/facades/vendor/`. Actual README, DESIGN, CRITIQUE and implementation were inspected. OpenFACADES' working tree excludes proprietary GSV/Baidu example images; none were processed or used. No new models were trained. No paid API, asset or software was used.

Orthofacade already implements OSM parsing/acquisition, panorama/SfM acquisition, corrected camera axes, registration, wall-plane fitting, height estimation, direct high-resolution panorama sampling, exposure matching, fusion, vegetation/depth/footprint masks, coarse window/door labels, confidence and inspection sheets. Our ranked/resumable acquisition and locked GIS adapter supply its cache. Its existing stages are reused rather than reimplemented.

Local changes are wrappers: wider view gates (85 m / 3 degrees), no wall splitting/approximate merging, lower preview blur threshold (8 versus 40 on downsampled crops), cached registration reuse, CPU UperNet obstruction masks, CPU GroundingDINO candidates, independent geometry/obstruction/source-resolution gates, reviewed single-view exceptions, metric UV baking and repeated material-only gap fill. Windows OneDrive atomic replacements use bounded retries. Wrapper/model hashes are recorded; reviewed source exceptions are bound to texture hashes and expire if pixels change.

OpenFACADES' actual isovist, panorama-to-perspective and blur routines executed on the same cached images. Imports avoid its eager CUDA dependencies. GroundingDINO uses Transformers' CPU implementation of the same detector family, not its original compiled CUDA extension. UperNet is a separately labelled CPU substitute, not ZenSVI or InternVL. The original InternVL implementation unconditionally calls CUDA/flash attention; it remains untested on this Intel Arc/CPU machine.

## Reproduce

PowerShell from the repository root:

```powershell
# One-time setup, using the existing GIS Python to create an isolated facade venv.
& '..\.tools\rva-gis-python\Scripts\python.exe' tools/build_facades.py --setup

# Complete cached pilot rebuild; gameplay remains offline.
& 'outputs/facades/venv/Scripts/python.exe' tools/build_facades.py --area church_hill --mode photographic --screenshots

# Independent stages reuse the same locked data/cache.
& 'outputs/facades/venv/Scripts/python.exe' tools/build_facades.py --stage acquire --allow-demo-token --max-download-gb 1.5
& 'outputs/facades/venv/Scripts/python.exe' tools/build_facades.py --stage orthofacade --workers 2 --texture-ppm 32
& 'outputs/facades/venv/Scripts/python.exe' tools/build_facades.py --stage openfacades
& 'outputs/facades/venv/Scripts/python.exe' tools/build_facades.py --stage quality
& 'outputs/facades/venv/Scripts/python.exe' tools/build_facades.py --stage integrate
& 'outputs/facades/venv/Scripts/python.exe' tools/build_facades.py --stage render --mode hybrid --view-file outputs/facades/church_hill/source_views.json
& 'outputs/facades/venv/Scripts/python.exe' tools/build_facades.py --stage report

# Original full package/gameplay regression command.
& '.\Run Richmond Development.cmd' build
```

The master command reuses a fully verified raw cache without a token; a metadata refresh or missing expired download needs `MAPILLARY_TOKEN`; use `--allow-demo-token` explicitly to opt into upstream published demo access. Use `--sample-only` for the same locked 16, `--building osm/way/746447813` to regenerate a cached individual target, `--texture-ppm 8|32|64|128`, `--max-panos`, `--max-download-gb`, `--workers`, `--no-cache` (discovery refresh), `--quality-thresholds path.json` (named JSON overrides), `--benchmark`, `--screenshots`, and `--godot-export`. `--extent W,S,E,N` is only a restriction inside the locked acquisition bbox and requires an existing `--building`; it does not authorize another area or city expansion. Baseline and raw caches are retained. Do not delete upstream registration/model/raw caches to regenerate a texture.

The raw cache has 60 selected 11000Ã—5500 panoramas and eight SfM clusters (315,241,916 bytes) from 348 discovered panoramas. Checksums, deduplication, bounded geographic subdivision, retries, range-resume and signed-URL refresh are implemented. The 1.5 GB cap covers raw acquisition; build-only models use about 931 MB separately. The current bake uses 32 PPM. Direct source resampling of one face produced 56Ã—104 / 224Ã—416 / 448Ã—832 / 896Ã—1664 at 8/32/64/128 PPM. The approximate source limit is 88 PPM there; 128 interpolates beyond available detail. Increasing output size does not repair alignment. Diagnostic higher-resolution images were not silently substituted into the deployed 32 PPM experiment.

Full geometry/registration took about 204 s; the expanded adapted mask/texture/sheet run took about 675 s including redundant registration before caching was fixed. The subsequent one-house 8 PPM cached-registration rebuild took 27 s. OpenFACADES geometry/crops took 19.5 s, CPU attributes/detectors about 45.5 s including initialization/cache effects. These are single-machine stage observations, not controlled throughput benchmarks. No peak-RAM measurement was captured.

Runtime uses shared existing templates, StandardMaterial3D, mipmaps, physical UVs, 126 m asset chunks and the existing streamer (220 m range). The optional current asset graph is about 6.33 MB before Godot cooking. Photo surfaces stop at 240 m; shallow frames at 65 m. Essential processing is offline; no raw panorama, token, model, Python or external API is shipped. Local source-view timings are roughly 60 FPS with display/vsync limiting; they do not measure uncapped capacity or citywide driving performance. See per-view draw calls/primitives/VRAM in `evaluation.json`. Atlasing, GLB conversion and new LOD infrastructure were not justified for four photo walls.

## Token setup if demo access stops working

1. Sign in at [Mapillary developer resources](https://www.mapillary.com/developer).
2. Register an application and copy its Client Token for image-read access; no upload scope is needed.
3. Store the Client Token as `MAPILLARY_TOKEN` in private environment configuration. Read-only access is sufficient for metadata and image reads; no upload scope or Client Secret is needed. Never paste the token into chat or commit it.

This Windows setup has a read-only user token configured. The area metadata refresh succeeded for 18,968 panoramas, and ranked 2048px image downloads succeeded. If a future process cannot read the user variable, open a new shell or set `$env:MAPILLARY_TOKEN` for that shell. If the API fails, distinguish authentication/network failures from zero imagery coverage.

## Licensing and publication boundary

[Mapillary imagery licensing](https://help.mapillary.com/hc/en-us/articles/115001770409-CC-BY-SA-license-for-open-data) requires attribution and share-alike treatment for adapted imagery. Preserve creators (HKocen / RichmondVA), image IDs, direct source links, license links and projection/masking/fusion/fill modifications. Photo-derived assets and provenance are separate from original assets/code. [OSM copyright](https://www.openstreetmap.org/copyright) supplies ODbL attribution and applicable adapted-database obligations. Upstream source and model-card licenses are pinned above; dependency license metadata is in `dependency-licenses.json`. Model-card labels are not a complete review of training-data rights.

The current [Mapillary terms](https://www.mapillary.com/terms) and developer documentation returned a login gate during review. **Full current API terms and public redistribution clearance remain unresolved.** The package is a local research demonstration, not a publicly cleared asset release. This does not change original code to the imagery license. No Google Street View/Earth, Baidu samples or proprietary extracted assets were used.

## Validation and next steps

109 upstream tests passed, 29 requiring unrelated caches skipped. Nine independent pipeline tests pass. Actual Godot verification checks F6, no added collisions/HTTP clients, local chunk paths and four probes against existing collision shells (maximum error about 0.000023 m). Original geographic scene/config hashes remain unchanged. The grouped package build report records driving, walking, both permit/opening outcomes, all four local tours, fresh-process saves/Continue and source Night Shift. Saved-game tests use isolated APPDATA.

Next work should stay within these same buildings: establish manually labelled source/edge/camera ground truth, fix tangential/extent and height biases, improve verified-camera registration, test 64 PPM only where source resolution supports it, and reconstruct a measured porch/door subset before judging expansion. More download volume or larger PNGs alone will not solve the demonstrated failures. Full InternVL inference, exhaustive identity accuracy and convincing whole-neighborhood recognition remain incomplete. Preserve this handoff and failed experiments; do not restart discovery or claim the realism objective achieved.

To capture matched façade modes from the current bake in one offline Godot session, run `python tools/build_facades.py --stage render --compare-modes procedural hybrid`. Add `--view-file` to select a saved camera set. Images and the capture report are written to `outputs/facades/church_hill/mode-comparison`. The command uses the current bake and the Windows project's configured renderer.

## St. John's and the residential frontages

Richmond Free Drive attaches two offline Godot detail scenes to their existing building stream cells. The scenes contain St. John's at 2401 East Broad (OSM way 400327565) and 24 nearby attached or terraced residential frontages. Each scene records its OSM IDs. The bake excludes the existing façade pilot inventory to avoid overlapping its photographic variants.

Run `python tools/bake_church_hill_architecture.py` using the existing GIS Python environment and saved GIS and façade inventories. The ground and roof datum follow the existing shell baker. The church uses the mapped footprint, a north tower and intersecting gables. Architectural proportions, residential window bays, chimneys, doors and finishes are artistic estimates. Original mesh details reuse the project's Bricks097 material source. Footprints and roads are © OpenStreetMap contributors. [Historic American Buildings Survey](https://www.loc.gov/item/va0578/) · [OpenStreetMap attribution](https://www.openstreetmap.org/copyright)

Godot 4.7.2 loaded the cooked Free Drive scene and rendered three fixed views under `outputs/church_hill_architecture`. The asset and geographic gates passed in `outputs/quality-gates/run-l8cg32ve/summary.json`. These views exercise streaming and appearance. A player drive to the landmark and a Windows export are unverified.
