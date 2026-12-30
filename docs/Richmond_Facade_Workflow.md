# Richmond façade workflow

This offline workflow builds façade details for the existing Richmond Free Drive
world. The first dataset is the locked Church Hill façade inventory and its
playable street graph. It shares the production GIS snapshot and leaves the
terrain, road graph, collision, and saved production scene intact.

## Run locally

Run these commands in PowerShell from the repository root. The existing façade
Python environment supplies Shapely, NumPy, and Pillow. The default Blender and
Godot paths are the workspace installations. Use `--blender` and `--godot` for
other installations.

```powershell
$py = 'outputs/facades/venv/Scripts/python.exe'
& $py -m tools.build_richmond_facades --render
& $py -m tools.build_richmond_facades --play
& $py -m tools.build_richmond_facades --street 'North 21st Street' --plan-only
```

The first command bakes the tiles and captures fixed before-and-after views.
The second launches the existing Free Drive scene with a visual overlay driven
by the existing GIS streamer. It runs with a disposable save profile. The
third runs inventory and profiling for one street in a separate output folder.
Omit the flags to build without launching Godot. Add `--procedural` for a
comparison without photo observations.

## Inputs and outputs

### Freebuff East Broad batch

The December 5 batch uses the 28 primary East Broad Street frontages from the
Church Hill `profiles.json`. The frozen wall IDs and side order are in
`outputs/freebuff-facade-east-broad/selected-walls.json`. Work the 14 walls
between North 22nd and North 23rd first, then the 14 toward North 21st.
Check corner returns and address aliases against the wall endpoints before
matching cameras. The starting profiles for these walls are procedural.

Freebuff owns a standalone preview beneath `outputs/freebuff-facade-east-broad/`.
Use the [two-sided pilot](Church_Hill_Facade_Workflow.md) and the direct revision
at 200 North 21st as references. Reuse existing tools and cached panoramas.
Choose two well-supported walls to calibrate the first block. Save metric
rectifications, masks, source IDs and attribution. Fit the reusable Blender
geometry to the existing wall, then compare the source, elevation and Godot
front and oblique views. Freeze those cameras for the rest of the block.
Record each selected wall as matched, partial, procedural or held, with the
reason. Resolve one block before promoting the next. Codex owns integration.

**Requesting an illustrated elevation.** Freebuff handles geometric rectification.
Where a secure wall match needs artistic interpretation, create a local packet
directory containing a cropped primary view, an independent view when available,
the rectified elevation with its occlusion mask, and a short brief. Include
wall ID, metric dimensions, image attribution, left/right orientation, supported
openings and uncertain regions. Ask for an orthographic illustrated PNG at the
wall aspect ratio, with inferred areas identified in a companion note. Keep
image derivatives in the local review folder. Model from verified dimensions.
Hold ambiguous building IDs for a better view.

The local pipeline prepares one packet for the first securely matched wall:

```powershell
& $py -m tools.facade_pilot.east_broad packet
```

It writes `outputs/freebuff-facade-east-broad/packets/<wall-id>/` with the
brief, primary source crop, masked rectification, local fallback and
`codex-command.txt`. If `codex` is not on `PATH`, use the signed-in desktop
package's `resources/codex.exe` and record the exact executable in
`codex-request.json`; the request still consumes the configured ChatGPT
allowance. Do not substitute a paid image API.

For a direct request from local Freebuff, run the following in the packet
directory using the existing ChatGPT-authenticated Codex CLI. **Model pin:
GPT‑6.2 Sol is mandatory for every façade image request, not only the East
Broad batch.** The packet builder records the pin in both `codex-command.txt`
and `codex-request.json`; do not substitute another model. Sol receives the
brief and calls image generation. The brief should name the output
`design-elevation.png`. This invokes a separate Codex session and consumes the
configured ChatGPT allowance. Use it for one representative wall first and
reuse accepted results.

```powershell
Get-Content -Raw brief.md | codex exec --model gpt-6.2-sol --ephemeral --skip-git-repo-check --sandbox workspace-write -C . -i source-crop.png -i rectified-mask.png -o reply.md -
```

The packet also writes `codex-command.ps1` and the equivalent Git-Bash
`codex-command.txt`; both carry the same `exec --model gpt-6.2-sol` pin and the
same executable. Use either shell form without changing the model.

Verify that the PNG opens and check its roofline, opening order and scale
against the rectification. If Sol or its image-generation capability is
unavailable, do not switch models: retain the packet, set
`codex-request.json` to `"status": "blocked"` with a specific `"blocker"`
reason, and continue on independent walls using the local drawing and modeling
workflow. Record that state with the helper instead of hand-editing JSON:

```powershell
& $py -m tools.facade_pilot.east_broad codex-blocked --packet 'outputs/freebuff-facade-east-broad/packets/<wall-id>' --reason 'Sol image generation unavailable'
```

The helper only auto-selects the newest `not_run` packet when `--packet` is
omitted; it never auto-targets a completed request. Pass `--packet` explicitly
for any dispatched or preserved request. A completed request is refused unless
`--force` is supplied, so a valid illustration cannot be replaced by accident.
It retains the packet and local fallback, renames stale `design-elevation.png`
and `design-elevation-labelled.png` derivatives, and writes the blocker.
`verify` accepts a blocked packet only when the blocker is present, rejects a
stale illustration, and never treats it as an illustrated result.

- Street blocks and camera-facing wall candidates come from the saved Free
  Drive network and the façade inventory. Intersections set block endpoints
  and the direction from the first endpoint defines left and right. Corner
  returns share the building ID and its tile. Existing landmark assets are
  outside the automatic façade pass.
- `profiles.json` records assigned walls, the primary frontage, materials,
  openings, photo IDs, and the provenance of openings. Reused photo profiles
  must match the exact wall, pass the plane, coverage and resolution checks,
  and fit the placed shell. Unclear openings use locally generated geometry.
  Photos and private credentials stay outside the game assets.
- `manifest.json` indexes the offline visual tiles. Blender generates one
  GLB mesh and one vertex-colour material per tile. Fingerprints include
  the profiles, the generator sources, the tool version and the GIS
  snapshot. The builder verifies asset hashes before reusing cached tiles.
- `review-queue.json` lists walls with an evidence or placement issue that
  could merit a follow-up. A lack of registered imagery counts separately
  as routine fallback. If a photo plane is misaligned, confirm its wall
  endpoints before using any openings. For occlusion, look for a separate
  viewpoint. For an eave mismatch, resolve the visual shell with an
  oblique view or roof data before adding replacement roof geometry.
- `comparison.jpg` shows the same fixed cameras with the overlay off and on.
  `renders/report.json` records tile import checks and frame draw and
  primitive counts. `summary.json` reports elapsed time and coverage.

Existing photo acquisition and rectification remain separate. See
[Church Hill façade workflow](Church_Hill_Facade_Workflow.md). To add evidence,
run that workflow and rebuild the tiles. The city bake reads the pilot's
`profiles.json` when it exists. It does not initiate Mapillary downloads or
run vision models. The direct hand-modeled shingle trial at 200 North 21st
remains a separate candidate because it needs alignment to the visual shell.

## First benchmark

91 street-facing walls on 62 buildings qualified and occupied eight tiles.
71 other candidate walls in the locked inventory could not be assigned to a
facing playable block under this rule and five belonged to a landmark.
Six frontages had existing registered photo profiles. Two used five observed
openings after validation. Five walls entered the review queue.

Windows measured 0.44 seconds for inventory and profiles, 3.10 seconds for
a cold Blender bake, and 0.26 seconds for warm cache verification with all
eight tiles reused. Changing one frontage in an isolated run rebuilt its tile
and reused the other tile. The GLBs total 3.14 MB. Godot imported and checked all
eight and captured both sides of a North 23rd Street block in about 15 seconds,
with five tiles resident at both viewpoints.
These figures exclude source acquisition and manual review. The material
palette and template variety are a first stylized pass. The fixed views still
show plain shells outside the selected frontages and legacy terrain art.

The asset and geographic quality gates passed using the existing façade
environment with the pinned laspy test dependency. A complete drive, owner
visual approval, and runtime performance at city scale remain unmeasured.

## Shockoe Bottom trial

```powershell
$py = 'outputs/facades/venv/Scripts/python.exe'
& $py -m tools.build_richmond_facades --area shockoe_bottom --render
& $py -m tools.build_richmond_facades --area shockoe_bottom --play
```

The trial uses the existing East Main and East Franklin blocks and the
connecting North 18th through North 21st Street blocks. It derives outward
walls and elevations from the cooked GIS snapshot. Adjacent footprints
screen out party walls and obstructed views. Authored buildings and the
East Main dressing layers already in the demo are protected. The builder
uses the dressing manifest's building IDs, wall probes and outward normals
to skip the precise wall while allowing detail on an eligible corner return.

On Windows, 53 walls on 42 buildings baked into seven GLBs totaling 3.26 MB.
The inventory protected 11 authored buildings and 45 already dressed walls.
It held both candidate walls of 1718 East Franklin Street for roof and
shell review. The cold Blender bake took 1.41 seconds. Godot 4.7.2 imported
all seven tiles and captured four fixed camera pairs in 10.22 seconds.
Each camera had six tiles resident. The fixed views recorded 4–19 extra
draw calls with the overlay visible. The graphical startup smoke reached
Free Drive with five tiles resident at spawn. Driving frame rate remains
unmeasured.
The asset and geographic gates passed and the saved Free Drive scene's
SHA-256 matched before and after capture.

The local photo profiles contained zero matched Shockoe frontages. The
former Sunrise Fruit warehouse at 6 North 19th Street uses a historic
survey for its masonry, loading openings and roof coping. The exact
placement and colors are estimates. The other 52 frontages use procedural
profiles. [Virginia DHR building survey](https://www.dhr.virginia.gov/wp-content/uploads/2023/03/127-8182_ShockoeValley_HD_Boundary_Increase_2025_NRHP_nomination_FINAL.pdf#page=11)

The Shockoe output is in `outputs/richmond_facade_workflow/shockoe_bottom`.
Use `comparison.jpg` for visual review and `summary.json` for coverage and
timing. Register local street-level imagery against the same wall IDs
before assessing building-by-building resemblance.

## Illustrated façade preview

```powershell
$py = 'outputs/facades/venv/Scripts/python.exe'
& $py -m tools.build_richmond_facades --area shockoe_bottom --look illustrated --play
& $py -m tools.build_richmond_facades --area church_hill --look illustrated --play
```

Choose the area you want to preview. Replace `--play` with `--render`
to capture the fixed street cameras. The `illustrated` look stores its
results in its own subfolder beside the classic bake.

This pass applies the Sable-inspired treatment from the project's
[stylized art direction](RVA_Art_Direction_Stylized.md) to the modeled
frontages in actual Free Drive. Flat brick and stone colors, short masonry
strokes, deep ink-colored window surrounds, colored doors and shop canopies
provide the detail. The industrial frontage uses block joints and horizontal
loading-door slats. Blender fits those details to the same wall endpoints
and opening profiles. The Godot preview uses the existing banded surface
shader with vertex colors, adds a drawn sky, and uses 2× MSAA for line edges.
Roof shapes and opening layouts retain their prior evidence levels.

Shockoe Bottom covers 53 frontages and totals 12.41 MB in seven tiles.
Church Hill covers 91 frontages and totals 10.34 MB in eight tiles.
Both bakes use one material batch per tile. The surrounding ground and
undetailed building shells still read as legacy art. Keep this treatment
as a selectable preview while the palette and level of detail are reviewed.

## Sketch and masonry relief preview

```powershell
$py = 'outputs/facades/venv/Scripts/python.exe'
& $py -m tools.build_richmond_facades --area shockoe_bottom --look sketch --play
```

The sketch preview builds wall panels around the existing opening profiles so
glazing and door panels sit behind the outer wall face. Trim uses shaped
cross-sections for projecting sills, cornices and sloping shop hoods. Pencil
hatching and pigment variation are evaluated in material space. Brick and
concrete block use different course sizes and their mortar joints drive the
surface normals under scene lighting. The narrow storefront pier at 12 North
18th has individually modeled brick courses and beveled edges. The opening
layouts and added decorative details there are art estimates.

Select Church Hill with `--area church_hill`. Replace `--play` with `--render`
to capture the fixed cameras in the area's `sketch` output. The Shockoe
brick-study camera saves `brick-study-after.png` and
`brick-study-flat-normals.png` from the same camera and material. The second
image disables the bump contribution while keeping the visible joint drawing,
the geometry, and the lighting. The modeled storefront pier is visible in both.

## North 18th and Franklin ink-wash study

```powershell
$py = 'outputs/facades/venv/Scripts/python.exe'
& $py -m tools.build_richmond_facades --area shockoe_bottom --look ink_wash --play
```

The study combines the softer masonry palette with curved painted canvas
awnings and segmental trim above inferred openings. The same nearby sidewalks,
street surfaces and building shells receive a coordinated set of pigments.
Original physical street geometry supports the preview. The script swaps the
parked sedan's visual mesh and reuses the existing autumn tree kit with shaped,
batched leaf clusters. The North 18th lettering is art for the study.

The façade look bakes 53 frontages into seven tiles totaling 9.75 MB, with the
street presentation concentrated on the North 18th and Franklin corner. Use
`--render` in place of `--play` to write scene comparisons in the
`shockoe_bottom/ink_wash` output. The fixed Franklin camera recorded 488
draw calls before and 564 with the batched art. The playable startup smoke,
asset gate, geographic gate, and 23 art tests passed on Windows. These
fixed-camera numbers do not measure frame rate while driving.

## Clear-line rendering study

```powershell
$py = 'outputs/facades/venv/Scripts/python.exe'
& $py -m tools.build_richmond_facades --area shockoe_bottom --look clear_line --play
```

This look takes the quiet color fields and selective architectural ink from
*Sable*, and the hard cel shadows and concentrated graphic accents from
*Jet Set Radio*. It uses the existing North 18th window and shop geometry.
Brick marks appear in short groups while the larger wall planes use flat colors.
An optional depth pass draws thin contours at silhouette and recess breaks,
with distance falloff. The local street, car, and tree materials use stepped
colors so the façades share the same drawing language as the foreground.
[Sable visual design talk](https://www.gdcvault.com/play/1027721/The-Art-of-Sable-Imperfection) · [SEGA's Jet Set Radio reference](https://dc.sega.jp/game_jsr.html)

Use `--render` to capture the same corners as the ink-wash study. The output
includes a Franklin image with contours suppressed for comparison. The rest of
the city still contains unfinished masses, and frame rate in motion requires a
separate measurement.

## Weathered clear-line preview

```powershell
$py = 'outputs/facades/venv/Scripts/python.exe'
& $py -m tools.build_richmond_facades --area shockoe_bottom --look grungy --play
```

This version layers runoff, discoloration at the wall base, and chipped trim
onto the clear-line presentation. Godot reads height above local grade from the
façade tile so damp staining follows the slope of the sidewalk. Paving cracks
and patches use world coordinates, and the parked sedan picks up road dust
along its lower body. Two original wheatpaste designs use reviewed blank wall
intervals at North 18th Street. The posters are fictional art for the demo.

Use `--render` to write the same fixed views beside the clear-line preview.
The `grungy` output folder contains the new tiles and the locally generated
poster textures.

## Cartoon preview

```powershell
$py = 'outputs/facades/venv/Scripts/python.exe'
& $py -m tools.build_richmond_facades --area shockoe_bottom --look cartoon --play
```

The cartoon option uses the weathered façade geometry and street posters.
It increases the separation between light and shadow ink, darkens the
contours, and gives the trees warmer autumn colors.

The cartoon preview parks a stylized 2004 Toyota Prius at North 18th and
Franklin. The continuous body follows the liftback's arched roof, rounded
bumpers, and split rear window. The light and grille surfaces follow the
body curvature, and the tires have rounded shoulders with separate alloy
spokes. Body and axle positions follow Toyota's published dimensions, with
a matching parked collision footprint. Use `--render` for the street views
and dedicated Prius front, side, and rear views.
[Toyota identification guide](https://techinfo.toyota.com/techInfoPortal/staticcontent/en/techinfo/html/prelogin/docs/2ndprius.pdf#page=5) · [Toyota dimensions](https://media.toyota.ca/content/dam/media-toyota/general/specifications/Prius_2004_Specs_e.pdf) · [Side reference by Kowloonese](https://commons.wikimedia.org/wiki/File:Prius2004PSide.JPG) · [Rear reference by Kowloonese](https://commons.wikimedia.org/wiki/File:Prius2004DSideRQ.JPG)

## First playable block with two-sided Mapillary evidence

Choose the block by its place on the player's driving route. For the opening in Shockoe Bottom, start with the East Main perimeter between North 18th and North 21st. Use photo coverage to choose between eligible blocks. Check street graph and building IDs against the scene before placing any art. The existing Freebuff assignment owns East Broad.

| Order | Owner | Work and handoff |
| --- | --- | --- |
| 1 | GPT-6 Luna, GIS | Join wall profiles to verified local image candidates by building ID and wall ID. Emit one intersection-to-intersection block, both sides, named endpoints, and one row per target wall including gaps. |
| 2 | GPT-6 Luna, imagery | Use the block packet to generate labeled perspective crops from cached panoramas. Preserve image ID, contributor, viewing direction and alternate view where supported. The packet carries the GIS wall endpoints. Give the reviewer the compact sheets and index. |
| 3 | GPT-6.2 Sol, visual review | Review the batch once. Check the corners, neighboring façades, openings, occlusion and scale. Record wall IDs suitable for rectification and the specific missing evidence for holds. |
| 4 | Local scripts, with Luna for exceptions | Fetch higher resolution views only for selected walls that need them. Rectify to physical dimensions, mask obstructions and reuse the existing modular builder. Give separate workers separate wall IDs and preview output directories. |
| 5 | Integration owner | Compare photo, rectified elevation, and Godot sidewalk and driver views. Check placement against the playable GIS snapshot. Run the grouped drive/walk check once after placement, and present the block for visual review. |

On routine reruns Python handles selection, checksum verification and crops. Give each worker the referenced packet, up to three walls and the acceptance checks. Each returns artifact paths, counts and exceptions. Give the reviewer one contact sheet at a time. Use the procedure below for walls that need individual crops or a closer look.

### Reproduce the East Main pilot

The first assignment covers East Main between North 19th and North 20th. The production road graph identifies the two intersections as nodes 49615892 and 49615890. Keep the selected street and cross streets with each handoff. The citywide photo ranking can favor another area even when good cameras exist along this drive.

```powershell
$py = '.\outputs\facades\venv\Scripts\python.exe'
& $py tools/demo_block_evidence.py --prepare
```

The acquisition report under `outputs/whole-neighborhood-facades/demo-block/acquisition` records the first 22 targeted downloads. The block command uses the existing cache. If the selector finds missing views, use `block/download-plan.json` as the plan for `tools/download_ranked_neighborhood_mapillary.py`, then rerun the block command. The initial views are 2048-pixel panoramas. Use their crops for identification, then obtain originals for walls that merit modeling. The evidence index and contact sheets live under `demo-block/evidence`. See `demo-block/review.md` for the pilot decisions and worker assignments.

Check capture time and camera separation in the evidence index before counting two panorama IDs as separate alignment evidence. A second copy from the same camera position can still help with legibility. Require a different viewpoint or known registration to support metric opening placement.

### Batch work for Luna

1. **Prepare evidence once.** Run the block command once for the selected street segment. For up to three walls that need more detail, use the existing packet with `--wall-id` for each full wall ID. This writes a separate contact sheet, source index and larger perspective crops. The crops are reference views. Their output dimensions do not increase input detail or establish a measured wall plane.
2. **Triage camera evidence before visual work.** Run `python tools/triage_facade_evidence.py <focused-folder>/index.json`. It reports usable cached images and camera baselines, and flags same-position frames as one geometry viewpoint. This is metadata-only; it does not claim image-to-building identity. Skip duplicate-frame fitting and seek a separated camera before metric opening estimates or direct texturing.
3. **Decide how to build each wall before rendering.** Verify the stable wall ID and use the GIS footprint and local grade as scale anchors. Check the building's height, roof silhouette and major projections against the source before laying out openings. Record image IDs, wall corner confidence, visible opening count and order, materials and obstructions. Mark each observation as visible, inferred or unknown. Keep a wall on hold when the address or shared boundary is ambiguous. For clear identities with obstructed or uncalibrated imagery, use the visible features to guide modular details and mark building proportions that still need evidence. Consider direct photo texturing where the wall plane is registered and the coverage passes the existing checks.
4. **Use shared components.** Start with the profile and tile builder in `tools/build_richmond_facades.py` and `tools/blender_facade_tiles.py`. Existing registered rectifications go through the current acceptance checks. For approximate observations the builder cannot consume yet, record a separate observation and name the missing input or component in the handoff. Keep block-specific measurements in data and implement missing shared components once. Place experimental hero work in a named prototype with a specific question to answer.
5. **Review as a batch.** Render one fixed camera comparison per side after each group of related changes. When identity and geometry are sound, make one bounded repair for a specific visual problem. If an obstruction repair still leaves artifacts or the source cannot establish the wall, keep the clean modeled treatment or procedural fallback and inspect the next eligible wall. Escalate architectural ambiguity and hero art to Sol. Run the applicable gates after the batch and group drive or walk checks. Record artifact paths, wall counts by disposition, elapsed time and token usage when available. Count a wall as ready only after reviewing its placement and appearance against the reference.

A focused command using the existing East Main packet:

```powershell
$packet = 'outputs/whole-neighborhood-facades/demo-block/block/packet.json'
& .\outputs\facades\venv\Scripts\python.exe tools/demo_block_evidence.py --packet $packet --wall-id osm/way/207771807/part/0/ring/0/edge/1 --wall-id osm/way/365615571/part/0/ring/0/edge/2
```

Use the printed output folder under `demo-block/evidence/focused`. Its `index.json` lists the image ID, attribution, camera separation and local crop for each view. Give Luna that index and the relevant GIS rows. Ask for the wall ID, disposition, evidence, artifacts and one concrete blocker per held wall. Then move to the next batch.

The 1916 East Main experiment reached the point of a standalone Godot comparison. Both sources are 2048 px panoramas, only 0.31 m apart, and the lamp crosses both. The modeled width comes from GIS, but the roof and opening dimensions remain estimates and the raw wall plate still contains the lamp, foliage and perspective error. Use this as a reference for geometry and material work. Keep its photographic texture out of the production batch.

### Luna observation input

#### Prepare a block for one review

Use the existing façade environment and a street name to select up to ten editable walls on one playable block. The command picks the block with the most usable cached camera candidates, or you can give it the exact `--block` ID and optional `--side left` or `--side right`. It reuses a panorama when it covers multiple walls. The context image shows the approximate GIS outline with the A and B endpoints. Use the full-size card to check both corners, then compare the close view with the labeled procedural draft.

```powershell
$py = '.\outputs\facades\venv\Scripts\python.exe'
& $py -m tools.prepare_facade_review prepare --area church_hill --street 'North 23rd Street'
```

Give the reviewer the printed folder. It contains `contact-sheet.jpg`, individual cards, `packet.json`, and a writable `edits.json`. Start with the contact sheet and open an individual card to inspect a wall. In `edits.json`, use `status: "confirmed"` for walls with a recognizable match or `status: "hold"` with a short reason in `notes`. List matching draft labels under `keep` and corrected openings under `add`, using the normalized opening format below. Optional keys include `family`, `finish_hex`, `window_head`, and `cornice`. Set `complete_layout: true` only when replacing the entire draft is justified. Keep the rest pending. The packet records which eligible walls lack a usable cached match, so a short batch still describes the block's coverage.

```powershell
# Set $packetDir to the folder printed by prepare.
& $py -m tools.prepare_facade_review compile "$packetDir/packet.json" "$packetDir/edits.json"
& $py -m tools.build_richmond_facades --area church_hill --wall-id '<confirmed-wall-ID>' --observations "$packetDir/edits-observations.json" --look cartoon --render
```

Repeat `--wall-id` for the other confirmed walls in the same batch. The generated observation file and optional preview stay separate from the shared observation library and the playable world. Compare the render with the card before deciding whether to promote the result.

The first block run on North 23rd found cached candidates for 3 of 20 eligible walls. It produced three cards from two panoramas in 4.83 seconds. Review held two obscured views and compiled one correction for the side wall of 2300 East Grace, replacing the draft grid with the visible stack of three windows. The isolated Blender and Godot run took about 22 seconds after review. The cards and edits are under `outputs/whole-neighborhood-facades/block-review/698952bc4af7`. North 18th in Shockoe Bottom also produced two cards from a single cached panorama.

#### Prioritize corridors with Mapillary coverage

Start with North 18th Street between East Main and East Franklin. The coverage inventory found geometric candidates for 15 of 15 editable walls. North 21st near East Franklin had 5 of 5. The next tier in this inventory was East Franklin, with 3 candidates each on two blocks. In Church Hill, the North 23rd Street blocks returned 3 of 20 and 2 of 4 eligible walls. Candidate counts include images in the metadata cache and require a visual identity check.

The targeted acquisition saved 24 thumbnails for the first two corridors, about 4.8 MB. Cards were prepared for all 15 North 18th walls and all five North 21st walls. The first preview uses 2½, 4 and 10 North 18th Street. Hold the remaining walls for leaf cover, storefront seam checks or roof height review. In particular, 6 North 18th has three visible storeys against a roughly 7 m shell. Prioritize North 18th with the remaining imagery and keep North 21st as a secondary corridor because several of its candidates show substantial obstructions or ambiguous wall boundaries.

The coverage and download reports are under `outputs/whole-neighborhood-facades/block-review/`. The North 18th packets are `71f5b69013fe` and `ecace272a9e9`. The North 21st packet is `2d54692452f8`. The three reviewed profiles live in `71f5b69013fe/edits-observations.json`.

Godot 4.7.2 imported the isolated North 18th tile and rendered all three walls with 18 photo-guided openings. See `outputs/richmond_facade_workflow/shockoe_bottom/cartoon/walls-091d6d5e10ad/observations-f26d572b6def/comparison.jpg`. Door and display dimensions are estimates. The current look uses shared weathering, trim and generic glazing, and the render has no shop signs or mural artwork. The asset gate passed.

Luna can now return reviewed façade observations as data for the existing batch builder. Add entries keyed by the full stable GIS `wall_id` to `data/facade_visual_observations.json`. Each entry needs `status: "reviewed"`, `wall_identity: "confirmed"`, `family`, an optional sampled `finish_hex`, source `image_ids`, and `openings`. Each opening has a `kind` and normalized `bounds_fraction` with `left`, `bottom`, `width`, and `height` from 0 to 1 across the GIS wall and its estimated wall height. The builder converts those fractions using the existing GIS wall length and base/roof elevations, checks that openings fit, then combines them with its procedural fallback. The resulting dimensions stay labeled as inferred from image fractions.

Example entry:

```json
{
  "status": "reviewed",
  "wall_identity": "confirmed",
  "family": "storefront",
  "finish_hex": "#a7654f",
  "accent_hex": "#27645c",
  "image_ids": ["123456789"],
  "attribution": "© Mapillary · contributor · YYYY-MM-DD",
  "review_flags": [],
  "openings": [
    {"kind": "door", "bounds_fraction": {"left": 0.43, "bottom": 0.0, "width": 0.12, "height": 0.62}},
    {"kind": "display", "bounds_fraction": {"left": 0.08, "bottom": 0.10, "width": 0.27, "height": 0.48}}
  ]
}
```

Keep an uncertain address or shared boundary out of this file. A missing or unreviewed entry leaves the current procedural profile in effect. This input covers building family, finish and opening placement. Roof form and details remain with the current shell and roof workflow until a geometry profile is added.

Opening coordinates run from the GIS wall's endpoint A toward B, which can be the reverse of a source image. Use `replace_procedural_openings: true` when the visible layout supports replacing the entire pattern. Otherwise the builder retains nonoverlapping fallback openings. A layout with invalid bounds retains nonoverlapping fallback openings as well. The optional `window_head: "flat"` and `cornice: "plain"` use existing stylized trim treatments. `accent_hex` sets a visually verified storefront trim/canopy accent; the builder validates it and keeps it in the deterministic tile fingerprint. Reports count image-guided estimates separately from openings from accepted registered rectifications.

Give Luna a packet of eligible walls, the source crops, the GIS endpoints and one owned data file. Ask for at least one usable profile and the resulting planner counts. When a candidate is obscured, move to another in the packet. A batch with enough evidence for one wall can still go through the builder and render.

To build and capture the 2102 East Broad Street side wall with Godot 4.7.2, run the following from the repository root. Repeat with `--procedural` for a control using the same wall and camera. The commands print their output folders.

```powershell
& .\outputs\facades\venv\Scripts\python.exe -m tools.build_richmond_facades --area church_hill --wall-id osm/way/746447658/ring/0/edge/0 --look cartoon --render
```

The first Luna trial produced the blue clapboard wall at 2102 East Broad. It used two cached Mapillary views, with the shape and dimensions estimated against the existing GIS shell. The visual review removed an extra lower window and specified flat window heads and plain trim. Blender baked the eight openings, and Godot 4.7.2 captured the result with the same camera as the procedural control. See `outputs/richmond_facade_workflow/cartoon/walls-a6714cac7014/source-procedural-photo-guided.jpg` and the adjacent `summary.json`. The reference crop clips some of the lower wall, and the render still uses shared glass, trim and weathering treatments. The asset gate passed. The tree-covered 2101 East Broad side wall and the potentially misassigned garage at 214 North 21st were kept out of this preview.

On the second pass, Luna matched the numbered entrance at 2300 East Grace, on North 23rd. A wider perspective crop from the same panorama disclosed two upper rows and the raised basement. Use a view showing both wall ends and the roof, as well as the close crop, before replacing a complete opening layout. The garden wall match and the tree covered east wall at 2220 East Grace were held. The 2300 profile records 11 estimated openings. The review model lacks the entrance steps and portico. Godot 4.7.2 imported and captured the revised wall. See `outputs/richmond_facade_workflow/cartoon/walls-3b7ff607347e/source-and-model.jpg`. Run the command above with `--wall-id osm/way/746447813/ring/0/edge/3` to reproduce the Godot view.

### East Main evidence triage run · 2026-12-06

The focused workflow was applied to six walls from the existing offline packet. All six pairs collapsed to one independent camera position under the half-meter baseline check. The triage reports withhold metric confidence; none of these pairs is suitable evidence for multi-view fitting or direct photo projection. The images can still guide visible feature order and broad material choices after wall identity is confirmed.

| Wall | Observed from cached views | Disposition |
| --- | --- | --- |
| `osm/way/207771807/part/0/ring/0/edge/1` | Pale, three-level frontage; repeated upper window rhythm and cornice. Cars hide the base. | Keep as single-view architectural reference. Existing frontage is protected by the authored-wall inventory; do not replace it in a batch bake. |
| `osm/way/365615571/part/0/ring/0/edge/2` | Low stone frontage; centered entry, two street-level windows, two dormers and shingle roof. Lamp and foliage obstruct. | Existing 1916 prototype remains the isolated shape study; roof and opening metrics are inferred. No production change. |
| `osm/way/365615570/part/0/ring/0/edge/1` | Focus crop includes the seam between a dark neighboring façade and stone cottage; only a partial upper window and roof are visible. | Hold for visual identity review; do not model from this crop. |
| `osm/way/365615562/part/0/ring/0/edge/1` | Bright, clipped storefront and upper wall; pair is a duplicate camera position. | Material and bay count only; hold detailed fitting pending a different viewpoint. |
| `osm/way/365615563/part/0/ring/0/edge/1` | Bright storefront; pair is a duplicate camera position. | Hold metric fitting; first verify the façade boundary in wider context. |
| `osm/way/365615565/part/0/ring/0/edge/1` | Brick storefront sign reads “1906”; GIS hint says 1904. Pair is a duplicate camera position. | Hold identity/address assignment until footprint seams and sign are reconciled. |

Machine-readable preflight reports are beside each focused evidence index under `outputs/whole-neighborhood-facades/demo-block/evidence/focused/`: `ed3692820758/triage.json`, `bbbff919da3a/triage.json`, and `532732b522fb/triage.json`. These reports validate metadata only and do not certify visual matches. A targeted plan-only run of the existing builder found three East Main frontages across two buildings; it did not bake tiles or alter scene art. Its report is under `outputs/richmond_facade_workflow/shockoe_bottom/selection-b5bd46831015/plan/`.

Next efficient action: acquire or locate a genuinely separated camera pass for the three held storefront/house walls, then review them together. Keep protected authored walls and the ambiguous 1904/1906 storefront out of generated production output until their identity is resolved. Avoid spending time fitting more duplicate frames.

### Build the isolated 1916 East Main photo-fit

The initial model trial uses only `osm/way/365615571`, edge 2. It does not replace the production shell. Recreate the perspective crop, wall elevation, normal map, shingle texture, checksummed report, and Godot review assets with:

```powershell
& .\outputs\facades\venv\Scripts\python.exe tools/facade_pilot/east_main_photo_fit.py
```

Open `godot/station_trial/outputs/facade_preview/1916_east_main_preview.tscn` in Godot 4.7.2. Its runtime script saves a fixed-camera review image to `godot/station_trial/outputs/facade_preview/1916_east_main_review.png`. Compare that with `outputs/whole-neighborhood-facades/demo-block/prep/365615571-edge-2/model/east_main_1916_comparison.jpg`. The report includes the Mapillary image IDs, attribution, local hashes, the method and its limitations. The manual corner coordinates live in the Python prototype.

#### Corridor completion pass · 2026-12-06

The photo-review pass processed the Mapillary-covered North 18th and North 21st blocks without changing playable-scene data. North 18th has eight photo-guided façades across its two prepared sides, including the existing 2½, 4, and 10 North 18th previews. The additional profiles cover 2, 12, 103, 107, and 3 North 18th. Their openings are image-guided estimates on the existing GIS shells. The separate Godot preview reports 42 photo-guided openings across eight walls. North 21st had one usable short side elevation at 2101 East Franklin (four estimated sash windows); the other four candidates remain held.

The remaining North 18th candidates were held where foliage, glare, cars, alley fencing, uncertain wall boundaries, or shell-height discrepancies prevent a responsible fit. The candidate count (15/15 and 5/5) describes geometrically matched imagery candidates, not clear photographs. Accordingly, the pilot has 9 previewable walls out of 20 candidate walls; 11 stay procedural until better evidence or shell correction is available. No photo imagery was baked into the assets, and no production scene was edited.

Artifacts:

- Machine-readable dispositions: `outputs/whole-neighborhood-facades/block-review/corridor-completion-report.json`
- North 18th comparison: `outputs/richmond_facade_workflow/shockoe_bottom/cartoon/walls-463f01c54ea2/observations-ef741cf08615/comparison.jpg`
- North 21st / East Franklin comparison: `outputs/richmond_facade_workflow/shockoe_bottom/cartoon/walls-4be69f7c4409/observations-cf90619e2cc1/comparison.jpg`
- Review packets and per-wall holds: `outputs/whole-neighborhood-facades/block-review/71f5b69013fe`, `ecace272a9e9`, and `2d54692452f8`.
- Both isolated Godot preview captures completed. `python tools/quality_gate.py --gate assets` passed. No drive or walk test was needed because the playable scene was not changed.

The nine confirmed preview observations were merged into `data/facade_visual_observations.json` without replacing the two existing Church Hill entries. A normal targeted builder render read those observations from the project's default source and produced 46 photo-guided openings across nine walls. The isolated preview and source registry are ready for a later world bake; the active playable scene was left untouched.

Verification note: `tools/quality_gate.py --profile local --gate assets` passed. `unittest discover -s tests -p test_facade_pipeline.py -v` ran 9 tests: 8 passed and `test_geographic_assets_are_unchanged` failed because the pre-existing local `data/richmond_free_drive.json` hash differs from the fixture. This façade pass did not alter that file. The façade render completed successfully under Godot 4.7.2; no drive or walk playtest was run because the active scene was not changed.

#### Expanded corridor follow-up · 2026-12-06

The full local Mapillary metadata cache was searched for distinct alternatives to the previously held North 18th and North 21st wall candidates. Eighty-three additional 2048-pixel images were cached across the follow-up batches (about 15.8 MB total); the verified photo cache is 402 images / about 88.8 MB, under the configurable 1.5 GB pilot limit. Five reviewed observations were added to `data/facade_visual_observations.json`:

- North 18th broad red-brick storefront, `osm/way/207696494/ring/0/edge/2`, guided by Mapillary image `1046449587157622`. The upper brick and repeated window bands are visible; the storefront is partially hidden, so its two display bays and central door remain an artistic estimate.
- 105 North 18th Street, `osm/way/207693034/ring/0/edge/0`, guided by Mapillary images `2133528810393095`, `712526481538964` and `535096788986913`. The narrow 4.8 m shell reads as red brick with two upper sash-window bands and a green storefront band; trees obscure some openings, and signage was omitted.
- 6 North 18th Street, `osm/way/207706410/ring/0/edge/1`, guided by image `1137537074439992`. A clearer frontal crop resolves this wall segment as a blue two-level storefront with one upper sash-window band and a ground-floor commercial entry; its opening dimensions remain estimated.
- North 18th pale storefront, `osm/way/207696496/ring/0/edge/0`, guided by images `1137537074439992` and `1600097590592427`. The upper elevation appears blank above the commercial storefront; trees and parked cars obscure part of the lower frontage.
- 2101 East Franklin corner wall, `osm/way/822722116/ring/0/edge/0`, guided by image `1634894217434965`. The red-brick wall and two sash-window bands are visible; wall ends and lower details are partly cropped or obstructed.

All five received isolated Godot 4.7.2 before/after captures in the `sketch` look. These are photo-guided procedural previews: no raw Mapillary pixels were baked into the models, and their opening dimensions are estimated rather than photogrammetrically measured. The updated corridor ledger counts 14 photo-guided preview walls out of the 20 candidates (North 18th 12/15; North 21st 2/5); six candidate walls remain procedural. These 20 are a bounded test set, not a complete census of every building along both streets.

Artifacts: `outputs/whole-neighborhood-facades/block-review/corridor-followup/corridor-followup-report.json`; `outputs/whole-neighborhood-facades/block-review/corridor-followup/final-held-alternates.json`; `outputs/whole-neighborhood-facades/block-review/corridor-followup/final-held-download-report.json`; and the earlier alternate/download reports. The five newest comparisons are `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-0e9469d44ecb/comparison.jpg`, `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-7281d2fa87a0/observations-391c5a3e4f3c/comparison.jpg`, `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-cd712a55c280/comparison.jpg`, `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-81ab36c09693/comparison.jpg`, and `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-5a2cf2dc8db5/observations-391c5a3e4f3c/comparison.jpg`. No production scene or building geometry was changed.

Next: resolve the remaining six holds: the 1½ North 18th tree/vehicle obstruction; the fenced alley and garden-fence matches; the 2020 East Franklin tree cover; the 2005 East Franklin shell-height mismatch; and the 7 North 21st footprint-to-photo alignment. Then extend the corridor inventory to every building frontage on both route sides, including buildings currently absent from these 20 candidates.

#### Earlier active-scene corridor recheck · 2026-12-06

The corridor was re-derived from the GIS manifest referenced by the current Free Drive scene, rather than the separate neighborhood GIS snapshot. The active manifest hash is `825cc3b012e88920b5641ae3a9e26bb6b584b56b0d528b40d311fdd43b251a7d`. This yields 55 street-facing wall segments on 43 buildings across East Franklin (23), East Main (3), North 18th (15), North 19th (3), North 20th (6), and North 21st (5). The façade builder currently accepts 53 of those walls: 15 are photo-guided estimates, 37 use procedural details, one uses historic-survey reference data, and two remain held for roof/shell review.

The reusable active-snapshot inventory/evidence packet is produced by:

```powershell
& .\outputs\facades\venv\Scripts\python.exe tools\active_facade_corridor_inventory.py
& .\outputs\facades\venv\Scripts\python.exe tools\demo_block_evidence.py --packet outputs\whole-neighborhood-facades\block-review\corridor-followup\active-corridor-evidence-packet.json
```

It writes `active-corridor-coverage.json` and `active-corridor-evidence-packet.json` under `outputs/whole-neighborhood-facades/block-review/corridor-followup/`, plus eight contact sheets at `outputs/whole-neighborhood-facades/demo-block/evidence/contact-sheet-01.jpg` through `contact-sheet-08.jpg`. It reports 42 geometric photo candidates and 36 walls with SHA-256-verified cached candidate imagery. These are acquisition/review opportunities, not confirmed building identities. By street, cached candidate walls are East Franklin 13/23, East Main 2/3, North 18th 15/15, North 19th 0/3, North 20th 1/6, and North 21st 5/5. Photo-guided profiles cover North 18th (12/15), North 21st (2/5), and East Franklin (1/23). Several candidate views visibly include trees, awnings, glare, cars, or partial crops, so they have not been promoted automatically.

The earlier 44-wall North 18th and 50-wall North 21st inventories came from a different neighborhood GIS snapshot and cannot be used as active-scene coverage totals. Their contact sheets remain research material only. The latest active-scene check passed `tools/quality_gate.py --profile local --gate assets`; no generated façade tile was inserted into the playable scene.

A targeted preview of the earlier 14 photo-guided walls rendered 13 buildings, 86 openings, and four façade tiles (1,492,428 bytes) in about 32 seconds. Its comparison is `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-d7c16889028a/comparison.jpg`.

The active GIS wall geometry was searched against cached Mapillary metadata using `tools/find_active_corridor_mapillary_candidates.py`. The latest pass searched 40 unprofiled or held walls; 24 had new candidates (108 distinct image IDs, 56 already cached with valid SHA-256 sidecars). The expanded evidence run rendered 128 crops across 38 walls into eight contact sheets. Candidate rankings are not identity confirmations.

One new East Franklin observation was added for `osm/way/207693040/ring/0/edge/5` after reviewing three cached 2024 Mapillary views, including two captures from distinct sequences. It records a red-brick storefront, two upper sash windows, and approximate lower door/display bays; signage, logos, cars, and street fixtures are omitted. The source views are distant and partly tree-obscured, so dimensions remain estimates. The isolated Godot preview is `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-7d45afa40a86/comparison.jpg` (one wall, five photo-guided openings, 85,196 bytes of generated tile assets, about 19 seconds to render). Photo-guided coverage is now 15 of 55 walls. No assets were added to the active Free Drive scene.

#### Frontal evidence and façade batch · 2026-12-06

The active corridor now has 17 photo-guided wall profiles. The builder plans 35 procedural walls and one survey-based wall. Two additional walls are held for roof and shell review. The ranked download run cached 65 photos (12,953,551 bytes) and brought the verified cache to 470 JPEGs. The frontal evidence run produced 103 projected views for 25 of the 38 walls outside the photo-guided set. Thirteen had no usable projection from this search.

- **1716 East Franklin Street** (`osm/way/207711421/ring/0/edge/3`) uses recessed round arches on both levels and a patterned cornice. The canopy covers several ground floor openings. Their positions and trim colors are estimates.
- **1½ North 18th Street** (`osm/way/207706413/ring/0/edge/1`) uses the two upper windows visible in the Mapillary views. The existing procedural entry stands in for the ground floor obscured by the awning, cars, and tree.
- **East Main industrial frontage** (`osm/way/207771807/ring/0/edge/2`) uses a pale wall with one row of 12 modeled steel grid windows. The roof line in the photo sits below the top of the GIS shell and remains a fit issue.
- **1806 East Franklin Street** (`osm/way/207693040/ring/0/edge/5`) returned to review. The projection shows a partial storefront and the earlier preview overstated the width of the door and display bays.

The wall review at `outputs/whole-neighborhood-facades/block-review/corridor-followup/active-corridor-wall-review.json` records a status and an evidence link or follow-up for each wall. It flags the cropped upper story at 1717 East Franklin, the roof and cladding alignment at 2005 East Franklin, and the pediment and obscured side wall at 2020 East Franklin.

Regenerate evidence from the local cache after updating the corridor inventory and candidate search.

```powershell
$py = '.\outputs\facades\venv\Scripts\python.exe'
& $py -m tools.active_facade_corridor_inventory
& $py -m tools.find_active_corridor_mapillary_candidates
& $py -m tools.project_active_corridor_evidence --views 5
```

The frontal evidence uses the Mapillary camera position and compass with the active GIS wall plane. The green outline marks the modeled wall. The camera elevation uses the Mapillary estimate where it is consistent with the terrain and otherwise uses a nominal camera height. Compass, pose and shell errors can still shift the projection. Use several views and visible building seams before measuring openings.

Godot 4.7.2 rendered the three new profiles in `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-f8e38a32d158/comparison.jpg`. The combined review at `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-d9318bd470f5/comparison.jpg` covers 17 walls and 16 buildings, with 114 photo-guided openings. The five generated tiles total 2,128,120 bytes. Windows rendered the combined review in about 33 seconds using the saved playable scene as its backdrop. The local asset gate passed in `outputs/quality-gates/run-oli8_ys6/summary.json`.

#### LiDAR roof fit and three-story façades

The Shockoe roof survey audits 43 buildings within the active corridor. Of those, 32 have a consistent roof-height band and 11 need further review. The survey uses the three existing, checksum-verified NOAA Digital Coast tiles and the same classification, terrain registration, and roof-band gates used for Church Hill. The measured elevation is the median of registered roof returns. Cornices, projections, and parapets can differ from that elevation.

| Building | Former roof elevation | Fitted roof elevation | Photo-guided detail |
| --- | ---: | ---: | --- |
| 1717 East Franklin | 15.784 m | 21.937 m | Dark storefront, six sash windows on each upper story, round heads and shallow brick arches |
| 103 North 18th | 17.070 m | 19.907 m | Front balcony, stepped parapet, and two separate upper window rows around the corner |

The fit is bound to the checked GIS snapshot and each building footprint. Godot matches triangles to the complete cooked shell before changing the preview mesh. The preview uses the existing collision layer. Three of the 19 photo-guided walls depend on these two roof fits. Their positions and decoration sizes are inferred from Mapillary. The parapet steps at 103 North 18th are photo estimates.

```powershell
$py = '.\outputs\facades\venv\Scripts\python.exe'
& $py -m tools.survey_shockoe_facade_roofs
& $py -m tools.build_richmond_facades --area shockoe_bottom --look sketch --render `
    --wall-id osm/way/207710038/ring/0/edge/0 --fit-roof osm/way/207710038 `
    --wall-id osm/way/207693030/ring/0/edge/0 --fit-roof osm/way/207693030
```

The two-frontage comparison is in `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-f988598d8f94/lidar-roofs-6e06e4aedf90/comparison.jpg`. The combined comparison with the corner return is in `outputs/richmond_facade_workflow/shockoe_bottom/sketch/walls-618551c3443a/lidar-roofs-6e06e4aedf90/comparison.jpg`. The combined review has 19 walls on 17 buildings and 138 image-guided openings. The local asset gate passed in `outputs/quality-gates/run-f8f9lti1/summary.json`.

The wall review links the roof survey and records three priorities. At 2005 East Franklin, the dominant 33.228 m roof fits a taller shell, but the street elevation needs separate cladding and balcony planes. At 2020 East Franklin, the roof returns span several levels and require a separate pediment and dormer fit. The East Main industrial footprint includes a low front wall and a taller rear section. Its front band measures 18.777 m and needs a local fit of its own.

### Corridor façade identity and resemblance review

Run the commands below with the project Python environment. Start with one short block and both sides of its street. The Shockoe worker ranks cached projections by how directly the camera faces the wall and the apparent width of the frontage. It prefers separation between viewpoints for the second image. These scores estimate viewing geometry. A tree can still hide the entire frontage.

1. Run `python -m tools.shockoe_facade_batch prepare --street "East Franklin Street" --limit 3`. Give the printed ZIP to a worker. Use the small sheet to spot obstructions, then open the full identity cards for plausible candidates. Check the neighbors, street corner and the two GIS endpoint bearings. A crop spilling onto the next building or the side wall needs alignment work before anyone measures openings.
2. In `edits.json`, keep visible openings and record identifying features including entrance position, bay widths, material, roof silhouette and any occlusion. Use hold for an uncertain match. Run `python -m tools.shockoe_facade_batch run <batch-folder>` once after marking the block. This batches the bake and produces one photo/rectification/render comparison per confirmed wall. A held block needs no Blender or Godot run.
3. Inspect each comparison. In `visual-review.json` record `identity` and `resemblance` as `pass` or `fail`, with specific `identity_evidence` and `appearance_evidence`. In the appearance evidence, include the largest visible proportion difference or the landmarks used to confirm the match. Compare the finish, openings, entrance side, roof silhouette and any visible return after checking the shell. Use pending where more evidence is needed. Different camera angles and lighting require visual judgment.
4. Record the two secondary QA checks under `secondary_qa` in each wall's `visual-review.json` entry. Each check has a `status` of `pending`, `pass`, or `fail` and an `evidence` note. For `wide_frontage`, cite the wide source view and matched render, name the visible frontage boundaries and list recognizable features in street order. Under `detail_connections.features`, record the verdict for each distinctive element using the feature review below. Leave the check pending when a crop or obstruction prevents a reliable verdict on a material feature.
5. Run `python -m tools.shockoe_facade_batch review <batch-folder> --export`. The exported observations require identity, resemblance, both evidenced secondary passes and a passing feature list. Earlier reviews retain their decisions. Walls without a feature list need that evidence before the next export. The export checks the recorded verdicts and evidence fields. The reviewer compares the actual images. Empty exports return a nonzero status. Changes to a render, evidence card, observation or batch edits invalidate its prior verdict on review. A failed wall can reuse its cached imagery and stable wall ID for another modeling pass.

For 2020 East Franklin, batch c72b59dcab42 documents a recognizable corner building and a rejected render. Compare its raised front gable, arched attic lights and entrance in the rightmost bay before approving a replacement.

#### Fit the roof before transferring openings

For a building flagged with mixed roof levels, first check where the current shell height came from and compare it with the registered LiDAR roof cells. Keep the single-band override for roofs that pass its existing survey gate. For an elongated building with a photo-supported gable, run the following diagnostic from the project Python environment.

```powershell
python -m tools.fit_shockoe_gable osm/way/207771791
```

The diagnostic compares the current cap, a flat height fitted to LiDAR, and two opposing planes along the footprint's long axis. It reports errors on alternating held-out 2 m cells. The JSON goes next to the Shockoe survey and is tied to the surveyed footprint and GIS snapshot. Treat the result as a candidate for the main roof. Use a different roof model when the photographs or cells indicate a hip, multiple roof sections, or a ridge that does not follow the long axis.

At 2020 East Franklin the current OSM cap is at 37.003 m and the fitted ridge is at 36.085 m near the center. Across 120 registered cells the median absolute error falls from 2.738 m for the cap and 0.925 m for a LiDAR-derived flat roof to 0.133 m for the gable. The gable's 90th-percentile error is 1.375 m. Use the fitted planes to place the main roof and use the corner views to place the raised front gable face and side dormers. Check the front-to-return seam before rectifying the two elevations separately. Compare a street view and an oblique view in Godot before exporting the façade.

Run `python -m tools.preview_east_franklin_gable` to reproduce the 2020 East Franklin study. The preview renderer checks ownership of the complete old cap and every wall edge before hiding the original building triangles in the after views. The two main roof slopes come from LiDAR. The side photo guides the lower corner shoulder of the raised front gable, chimney placement, continuous cornice and tall dormers close to the eave. The dormer caps meet the fitted slope at their rear edges. The side wall is simplified and individual detail dimensions are photo estimates. The four camera pairs for art review are in `outputs/richmond_facade_workflow/shockoe_bottom/east-franklin-2020-roofline/comparison.jpg`.

### Façade development loop

Work through one small corridor batch at a time on the existing map. Reuse the original wall IDs and cached evidence after each repair. Use the project Python environment.

1. **Pick a batch.** Use `python -m tools.shockoe_facade_batch prepare --street "East Franklin Street" --limit 3`. Check for overlapping worker assignments before handing out the ZIP. Use readable views to verify building identity, wall endpoints and the roof silhouette.
2. **Fix geometry before drawing detail.** Hold walls whose edges cross a neighbor or a return. Use a focused alternate projection for alignment problems and the roof survey for a height or silhouette mismatch. A mixed roof with a photo-supported gable can use `tools.fit_shockoe_gable`. Route a distinctive roof or unsupported geometry to a targeted mesh study, as at 2020 East Franklin. Compare that study directly with its own references and renders.
3. **Advance the batch.** Run `python -m tools.shockoe_facade_batch advance <batch-folder>`. It builds confirmed walls and records the latest outcome in `progress.json`. You can pass several folders so a repair in one batch leaves the others moving. Held and pending walls receive follow-up actions. An unchanged preview is reused. Fix a build or renderer error and pass `--retry` if the worker edits stayed the same.
4. **Review and repeat.** Record identity, resemblance, and both `secondary_qa` checks in `visual-review.json`, then run `advance` again. Resolve an identity failure at the source. Resolve an appearance failure in the model using the review note. If the repair changes geometry, framing, or materials outside the worker edits, use `--retry` to capture new evidence. Compare render and photos before recording a new verdict.
5. **Integrate in groups.** For routine batches, promote only the freshly approved observations and run applicable checks together. Custom geometry studies require their own visual sign-off and integration step. Track progress by walls approved and issues resolved. Group road and gameplay checks after integrating related changes.

The 1800 block review used wider cached views to distinguish 1806 East Franklin from the red storefront in the foreground. The approved observation covers four upper bays and two sections of storefront glazing. `fill_unobserved_openings: false` kept the obscured entrance and far-left seam blank, and `wall_surface: "painted"` gave the render a quiet painted finish. The earlier unapproved entry is archived with batch `1d86c17a23af`. Its progress report also records the photo holds at 1802 and 1814.

The 2020 East Franklin side detail pass adds two cellar grilles and a rail following the grade. See `outputs/richmond_facade_workflow/shockoe_bottom/east-franklin-2020-side-base/art-review.json` for the original comparison cards and estimates. Free Drive assembly now applies the reviewed shell to its matching GIS snapshot, with the building collision carried into the cooked cell. Recreate the assembly recipe with `python -m tools.preview_east_franklin_gable --assembly-data godot/station_trial/assets/shockoe_materials/2020_east_franklin_shell.json` in the façade environment. For a fresh before-and-after model capture, set `RVA_FACADE_PREVIEW_SCENE` to the absolute path to the retained pre-integration `free-drive-baseline.tscn` in `outputs/realism-review/streetscape-audit-1333b63c/`.

### East Main industrial annex

Free Drive now uses the existing 12-bay profile for `osm/way/207771807/ring/0/edge/2` and a partial loading-side profile on edge 3. The Main Street wall uses pale masonry and steel window grids modeled from Mapillary `993052169180864`. Two oblique views, `365955846303403` and `724075693686812`, support the dark canopy, loading entry and visible windows on the return. The canopy dimensions and some opening positions are estimates. The model retains the GIS roof, which renders higher than the photographed annex, and uses the existing building collision.

The three fixed views and comparison are in `outputs/realism-review/east-main-industrial-annex/`. The offline cook and Godot 4.7.2 assembly passed with 23 styled façade layers. The asset gate passed in `outputs/quality-gates/run-kq10fitj/summary.json`. The opposite stone frontage stays in review because the crop includes several structures and the 3.58 m GIS wall does not bound the visible frontage.

### Five North 18th storefronts in Free Drive

The street-detail bake now consumes the existing reviewed opening profiles for 2, 2½, 4, 6 and 10 North 18th. Each input remains anchored to the stable GIS wall. The reviewed paint fields, lower storefront finish and trim are stored with the observation. The Godot material uses a shared relief texture and plain storefront glazing.

| Address | Mapillary reference | Readable features |
| --- | --- | --- |
| 2 North 18th | 926790325590145 | Red upper wall, buff shopfront and green trim |
| 2½ North 18th | 1722692091469217 | Two pale upper sashes and a dark storefront |
| 4 North 18th | 499059126613999, 583667787463679 | Charcoal wall, red fascia and canvas awning |
| 6 North 18th | 1137537074439992, 1595521614432779 | Blue storefront, four pale upper sashes and central entry |
| 10 North 18th | 1640296320172435 | Four upper windows and two distinct storefront sections |

The wall openings and trim dimensions are estimates. Poles and trees obscure lower details in several source views. The 10 North 18th storefront uses a dark painted field in the artwork area. The matched cameras in `outputs/realism-review/north-18th-storefronts/` capture the storefront groups and the view along the street.

The offline cook and Godot 4.7.2 assembly passed with 28 styled façade layers. All three fixed views captured successfully. The asset gate report is `outputs/quality-gates/run-tcpzolew/summary.json`. The paired renders show the five modeled fronts. Brick color reads brighter than the photos in the current daylight scene, and the openings remain estimates from the reviewed profiles.

### Twenty-wall Free Drive batch

This pass integrates seven existing North 18th opening profiles and thirteen estimated layouts derived from cached Mapillary views. It covers storefronts, brick side elevations, modern apartment façades, a columned porch and a church side wall. The survey checks the active GIS footprint and road distance, then projects available photographs onto those wall planes for visual selection. Selective storefront bands, awnings, porch parts and pointed window heads use reusable geometry. The GIS shell supplies wall dimensions and roof elevations. Occlusion, camera pose and differences between the shell and the photograph limit dimensional accuracy.

The wall IDs, attributed sources, camera fixtures and comparison sheets are in `outputs/realism-review/facade-batch-20/`. Regenerate the scene from the saved observation and Free Drive configuration using `tools/prepare_richmond_free_drive.py` and the standard Godot Free Drive assembly. Use the capture script with that folder's `views.json` to reproduce the comparison.

### Check building proportions before detailing

1. **Verify the frontage.** Match the address, footprint edge, neighboring buildings and visible corners. Use a rectified frontage where the camera pose is reliable, or match the Godot camera to a useful source view. Use an oblique photo and render for returns and projections. Keep the Godot camera fixed for before-and-after views.
2. **Record the main dimensions.** Start at visible local grade. Compare overall frontage width and height, story divisions, porch eave, main cornice, roof rise and the extent of any bay or projection. Where the absolute scale is uncertain, compare ratios using a common span such as the verified frontage width. Keep an estimate or range for each important dimension and the source landmark behind it. Use multiple views to estimate depth when available.
3. **Resolve shell errors first.** Check whether the GIS height comes from registered LiDAR, a height or story tag, or a generic building rule. A photo ratio anchored to the footprint can justify correcting a generated height. When sources disagree beyond their uncertainty, check the wall identity, camera fit, grade and capture date before editing. Use the existing fitted shell tools and verify the roof seams and street-level collision. Mark obscured geometry as uncertain.
4. **Accept the shape before the finish.** Compare the source, prior model and updated model at matching scale. Check the street-facing shape first, then the roof and projections at an angle. Record the source estimate or ratio, model value, evidence quality, and comparison image in the existing façade review or handoff. Keep resemblance pending when a structural mismatch or unresolved fit could materially change the street view. Batch captures for multiple façades.

Use the structural comparison for 2702 East Franklin below as the example. The diagnostic was grade, porch eave, wall cornice, and coping on the same frontage. That check found the upper-floor stretch before any further changes to sash or trim.

Before choosing components, keep one wide source frame showing both frontage boundaries, grade, and the full silhouette. Use close crops as supporting views. List the recognizable features in street order, including their connection to adjoining walls and roof bands. At 2716 East Grace the narrow crop omitted the rounded bay, and the first gable model added a horizontal trim piece below a continuous masonry wall dormer. Reviewing the full frontage catches missing parts. A close roof comparison catches incorrect joints and trim profiles before resemblance is marked passed.

### Model and review details from verified street photos

The standard Shockoe Mapillary packet includes a `detail-reference-*.jpg` for each view. A local pass projects the cached panorama directly at twice the normal review resolution, enlarges the rectified crop, and applies mild sharpening. Use this offline reference to inspect sash profiles, molding, brick courses and glazing returns. Use the original `measurement-source-*` projection for dimensions and evidence. Corroborate details that only appear after enhancement with another source view. The pass interpolates existing imagery and leaves the saved panorama, projection and camera geometry intact.

1. **Use photographs for the visible building.** Match the street view first for stories, openings, projections, roofline and finish. Use the GIS footprint and grade to register the model. Check scale, surveyed elevations and hidden roof planes against LiDAR. If the visible form conflicts with a GIS cap or LiDAR estimate, check the image alignment, date and survey provenance. Use a corroborating view to support a correction and record which measurements remain uncertain.
2. **Inventory the details before modeling.** Work across the whole frontage and its visible returns. Record shapes and placement, including roof and wall breaks, bay and porch depth, sash divisions, trim profiles, steps, rails, and visible brick or shingle courses. Model projections and recesses in geometry. Use scaled materials or relief for brick joints and shingle courses where the reference shows them. Use close views to carry those details through the stylized treatment.
3. **Compare the source to the final render.** Record each distinguishing feature under `detail_connections.features`. Plain walls still have reviewable features such as the arrangement of openings and the wall-to-roof joint. Use the frontal view to check proportions and placement, and an oblique view for depth and connections. Fix each visible omission or mismatch and rerender before approving the façade. Keep inferred dimensions labeled and leave the overall review pending if obscured areas prevent judging the visible shape reliably.

Each feature has a localized `feature` name, a `source` image ID or filename and what it shows, and a `verdict`. A `matched` verdict requires a `render` filename or comparison panel and a note showing how the geometry or finish agrees. Use `missing` or `mismatch` for visible details still needing work. Use `obscured` only when the source cannot establish the feature, and explain that in `source`. Export requires at least one matched feature and no unresolved visible features in that list.

For the left wall dormer at 2716 East Grace, the close comparison in `outputs/realism-review/facades-detail-third-pass/2716-gable-comparison.jpg` shows the side cornices stopping at the masonry, with a pointed window and sill above. The earlier render had a trim bar across the base. The revised render carries the masonry through that line. Review the rounded bay and its shingled cap as separate features using the wide and close views.

### Richmond architectural references

Search the full address, historic address ranges and the district inventory. Use exact-address photographs and measured drawings to check building massing, material, openings, porches, cornices and how the parts join. Record the source, page or sheet, date, and the feature it supports. Check whether the documented feature survives in current street imagery. Use neighboring buildings and district examples to interpret details where an exact match is unavailable. Label those interpretations as estimates.

| Source | What to look for |
| --- | --- |
| [VCU Richmond Architectural Survey Collection](https://scholarscompass.vcu.edu/ras/) | Exterior photographs and paired address-indexed survey sheets in Jackson Ward and Oregon Hill. Check the [Richmond Comprehensive Planning Slide Collection](https://scholarscompass.vcu.edu/rcp/) for other Richmond addresses. |
| Virginia DHR district nominations | Download the nomination and later updates. Find the street, block and address range. Check the inventory and accompanying photos for stories, roof form, brick bond, fenestration and porches. [The Fan](https://www.dhr.virginia.gov/historic-registers/127-0248/), [St. John's Church](https://www.dhr.virginia.gov/historic-registers/127-0192/), [Church Hill North](https://www.dhr.virginia.gov/historic-registers/127-0820/), [Jackson Ward](https://www.dhr.virginia.gov/historic-registers/127-0237/) and [Shockoe Valley and Tobacco Row](https://www.dhr.virginia.gov/historic-registers/127-0344/). |
| [Library of Congress HABS](https://www.loc.gov/collections/historic-american-buildings-landscapes-and-engineering-records/) | Search the address with `Richmond, Independent City, VA` and `Measured Drawing`. Check drawing sheets for scaled elevations, plans, sections and molding profiles where available. [Mason's Hall survey](https://www.loc.gov/resource/hhh.va0567.photos) is a local example with photographs and measured drawings. |
| [City of Richmond Old & Historic Districts Handbook](https://www.rva.gov/sites/default/files/2022-04/Old_Historic_District_Guidelines.pdf) | Annotated diagrams of local storefront and residential details. Use for construction conventions and terminology when inspecting exact-address evidence. |
| [Project Winkie](https://rosegill.com/ProjectWinkie/index.html) and [Paul S. Dulaney's *The Architecture of Historic Richmond*](https://catalog.freelibrary.org/Record/732009) | Historic photographs and address-by-address comparisons. Record the date and distinguish earlier forms from later alterations. |

For 1821 East Main, the district inventory groups 1821 through 1825 as a two-story commercial row with stretcher-bond brick and a shed roof. Its bay count is for the whole group. Use the Mapillary view for the width and layout of the 1821 storefront within that group. VCU also catalogs a 1994 slide at the exact address. [District inventory, continuation sheet 28](https://www.dhr.virginia.gov/VLR_to_transfer/PDFNoms/127-0344_ShockoeValleyAndTobaccoRowHD_1981_Final_Nomination.pdf) · [VCU slide record](https://scholarscompass.vcu.edu/rcp/4148/)

### Check architectural depth and the roof silhouette

1. Inspect a frontal source view for wall alignment and an oblique view for projecting or recessed features. Record visible parts in wall-relative coordinates. Give depth, slope and return angle an explicit estimate when the photographs establish the shape.
2. Bake bays as separate angled wall planes with glass on each visible face. Apply the same rule to door recesses, stoops, porches, cornices and canopy supports. These parts may be reusable components. A visible projection needs an oblique screenshot that shows both its front and return.
3. Compare the roof silhouette separately. Use photos to choose the roof form and identify the eaves, ridges, steps, dormers and chimneys. Cross-check their heights against registered LiDAR. A photo-supported shape can replace a flat GIS cap through the fitted roof workflow when the fit accounts for the extended roof and wall seams. Keep uncertain rear planes and hidden details labeled.
4. Review frontal and oblique Godot renders against the source. Check the roof from an elevated view when a roof replacement changes the silhouette or shell. Confirm geometry against the existing footprint and spot-check ground contact when adding projecting pieces.

At 2702 East Franklin the reference shows an upper projecting bay to the right of the two flat sash windows. The bake uses a chamfered bay with a front sash and a sash on the visible angled return. The visible upper roof and the porch roof have staggered shingle courses. The upper slope wraps the bay with a stepped crest. The depth, pitch and obscured return are estimates. The roof behind the street-facing slopes still needs coverage from an elevated or rear view.

Godot 4.7.2 built the Free Drive scene with 48 styled façade layers and captured the 20 batch views plus the corrected oblique view of 2702. The local asset gate passed. See `outputs/realism-review/facade-batch-20/bay-oblique/` and `outputs/quality-gates/run-csrz08k4/summary.json`.

The subsequent 2702 pass added the raised porch, paired stoops, painted railings, and entry transoms shown in the street view. The upper sashes now sit close to the porch roof. The latest exterior views are in `outputs/realism-review/facade-batch-20/2702-porch-review/`. The steps, deck heights, and rail dimensions are visual estimates.

The bay scale review then shortened the projecting brick body by roughly 0.55 m, narrowed its front face and widened the angled returns relative to that face. See `outputs/realism-review/facade-batch-20/2702-bay-scale-review/`. The full building height is still a generated estimate.

The structural comparison used the frontage projection of Mapillary image `1305292041300482`. The photo crop is about 0.027 m per vertical pixel at the wall plane. The approximate y positions for the street, porch fascia, wall cornice, and main coping are 439, 333, 238, and 204 pixels. The estimated heights are relative to the front sidewalk. Pose uncertainty and the depth of the porch and bay prevent survey-grade measurements.

| Frontage measurement | Photo estimate | Prior Godot | Fitted Godot |
| --- | ---: | ---: | ---: |
| Sidewalk to main coping | 6.4 m | 10.6 m | 6.4 m |
| Sidewalk to porch eave | 2.9 m | 3.3 m | 2.9 m |
| Porch eave to wall cornice | 2.6 m | 5.1 m | 2.5 m |
| Wall cornice to main coping | 0.9 m | 2.2 m | 1.0 m |

The 6.41 m GIS frontage and original physics shape anchor the edit. The Free Drive cook validates ownership of the complete visual roof and wall edges before lowering the imported shell. The street-facing shingle slope and bay are rebuilt against the fitted height. The rear roof form remains unverified. See `outputs/realism-review/facade-batch-20/2702-structure-review/` for both the original camera position and a closer street-level view.

### Next 20 frontage batch

The next pass selected 20 distinct walls from 128 cached views in the active Free Drive area. Each has an attributed Mapillary crop and a matched pair of Godot captures. Five wall rows had enough visible structure to estimate a shorter shell. The cook verifies footprint membership, original roof triangle area, and complete wall edges before lowering visual geometry. Collision retains the original shape. The table records the visual roof deltas, relative to the previous Free Drive mesh.

| Building | Lowered by |
| --- | ---: |
| 2708 East Franklin | 1.77 m |
| 2520 East Franklin | 4.14 m |
| 2616 East Grace | 1.96 m |
| 2700 East Franklin | 3.61 m |
| 406 North 23rd | 3.12 m |

The fitted heights are estimates based on a ground-to-roof comparison with the frontage crop. The review folder `outputs/realism-review/facade-batch-next-20/` contains the batch scripts, four comparison sheets, detailed photographs and Godot views, and the machine-readable wall summary. The source constraints remain on each record. Examples needing more evidence include the dormers at 2702 East Grace and the roof or returns hidden by trees at 2609 East Broad.

The follow-up for 2601 East Broad and wall 48 uses expanded Mapillary projections, which preserve the roof and all visible stories. At 2601 the spire rises from a narrow flared copper-colored skirt and sits above a three-faced bay. Wall 48 is the East Main frontage of `osm/way/207771807`. Its source shows three stories despite a two-story GIS tag. The street-facing roof is estimated at 13 m above the frontage. The added visual volume stops at the mapped seam with the lower loading annex. The reference and updated captures are in `outputs/realism-review/facade-batch-next-20/corrections/`. The source remains incomplete for the hidden roof returns and thresholds behind vehicles.

The close detail pass adds the visible roof cresting, spire seams, stepped cornice moldings and bay window surrounds on East Broad. On East Main it adds segmental stone surrounds, layered sills, door panels and the entry lamps visible in the expanded source. The lamps are modeled fixtures. The matched before-and-after close views are in `corrections/detail-before/` and `corrections/detail-after/`.

### Four detailed storefront and residential fronts

The expanded crops and matched captures in `outputs/realism-review/facades-detail-third-pass/` document four new walls. At 2716 East Grace, a second panorama corroborates the pale Gothic façade beside a red bay that belongs to the neighboring house. Comparing the sidewalk, porch eave and coping supports a frontage height of roughly 7.25 m. The visual shell was lowered by 2.27 m, then fitted with lancet tracery, a gable and a columned portico. At 2615½ East Grace the two-story canted bay has a shallow hipped hood and layered fascia. At 1823 East Main a second view shows the two upper sashes above the maroon transom storefront. At 322 North 23rd the porch and main roof have separate hip profiles with a balustrade along the visible porch front. Depth and areas beyond the available source views remain estimates.

The first 2716 crop cut off most of the right side. The wider projection shows the same house has an offset gable and entry on the left and a rounded two-story bay on the right. The follow-up uses a curved wall, separate sashes aligned to its faces, curved cornice molding and a bell-shaped shingle roof. The existing porch runs across both parts. See `2716-rounded-bay-comparison.jpg` in the review folder. The amount of projection and rear roof connection are estimates.

The next refinement added the right bay's curved masonry base and aligned the porch posts with the doorway and bay. The same block review added 2710 East Grace. The wider photograph shows its offset brick gable, circular window with a pale surround, paired upper sashes and right-hand entry. The main visual shell was lowered to match the photographed eave and ridge, with the steep front gable modeled separately. Foliage still obscures the left ground-level bay. See `comparisons-3.jpg` in the same folder.

The upper element at 2716 has since been fitted as a continuous masonry wall dormer, with a shorter peak, projecting rake trim and a shallow pointed opening. The sloped trim terminates at the shoulders above the adjacent eaves. The rear tie-in remains estimated. See `2716-gable-comparison.jpg` for the expanded source crop and matching Godot close-ups.

### Thirty-wall secondary QA batch

The review in `outputs/realism-review/facade-secondary-qa-30/` contains 30 draft walls, their wide and close references, matched Godot renders, and a status and evidence note for each secondary check. The local preview is `res://assets/rva_gis/pilot/richmond_facades_qa_preview.tscn`. Its cook uses `RVA_FREE_DRIVE_PACKAGE` and `RVA_FREE_DRIVE_OUTPUT` to load a separate package and publish the preview. Capture uses `RVA_FACADE_SCENE` to select that scene.

1821 East Main passed the visual checks after a second pass on the cream entablature, red door, glazed entry, and display bay. Its observation is in the batch's approved export and Free Drive. The other candidates remain in the preview. The wall-by-wall summary records specific follow-up work, such as the missing height break at 500 North 25th and the frontage seam at 417 North 22nd.

### Church Hill address clarification

If the photo-to-address match, party line, entrance location or a defining architectural feature remains uncertain, ask the owner for clarification before committing to a model for that address. Identify the ambiguity in the photo. Continue work on clearly matched addresses in the meantime. Keep unverified sites as plain footprints. See ch_cross_streets.md for the confirmed 111 North 28th and 208 North 27th examples.
