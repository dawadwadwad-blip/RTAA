# Church Hill façade backlog handoff

## Playable Windows build

[Download the verified ZIP](../outputs/development/20261127-214246-build-mo34jfhc/RVA-Richmond-Free-Drive-Windows.zip) and extract it. Run **Compare Church Hill Facades.cmd** for the isolated Church Hill start. **F6** cycles baseline, photographs with fallback, hybrid and photo-informed templates. **E** exits the truck and right-drag looks around. Use **Play Richmond.cmd** for normal Free Drive.

The 183 MB ZIP contains Godot 4.7.2, an offline pack with 127 world layers and 15 hash-checked files. The build recorded 38 stages, including two cache hits. The extracted build passed Free Drive, walking and vehicle re-entry, F6, the Church Hill showcase and story/save reloads. Night Shift passed from the source project. [Build summary](../outputs/development/20261127-214246-build-mo34jfhc/summary.json)

- [Ten buildings beside their source photos and original appearance](../outputs/facades/church_hill/ten-building-batch/delivery-comparison.jpg)
- [2101 E Broad before and after at both corners](../outputs/facades/church_hill/ten-building-batch/corner-wrap-comparison.jpg)
- [Two fitted façades at street level](../outputs/facades/church_hill/ten-building-batch/delivery-closeups.jpg)
- [Provisional source-camera comparisons](../outputs/facades/church_hill/ten-building-batch/source-matched-comparison.jpg)
- [Three modes on the same routes](../outputs/facades/church_hill/ten-building-batch/delivery-route-comparison.jpg)
- [Elevated views of Shockoe Bottom and Church Hill](../outputs/facades/church_hill/ten-building-batch/review-renders/aerial-review.jpg)
- [Commercial grid and school return bake trials](../outputs/facades/church_hill/ten-building-batch/review-renders/grid-trials.jpg)
- [Coverage, wall IDs and storage](../outputs/facades/church_hill/ten-building-batch/delivery-coverage.json)

## Appearance and coverage

| Scope | Result |
| --- | --- |
| Fixed 10 buildings | Two inferred walls with 13 openings, one existing partial photo wall and seven buildings on fallback |
| 35 street-facing walls | Two fitted walls, one partial photographic wall, one reference-informed return and 31 fallback walls |
| Blue house, edge 0 | Eight openings in three vertical stacks, a relocated downspout, level cornice and inferred 0.35 m terrain-following foundation |
| 2101 E Broad and N 21st, edges 0, 4 and 5 | Five fitted openings on edge 5. Standing-seam upper story now turns both corners. Edges 0 and 4 use inferred bays, with frontage breaks and a glazed corner entrance. |
| Reference house outside the ten | Stepped side skyline, chimneys and side sash retained for regression |
| Commercial corner, edges 7 and 8 | Retained the existing partial patch. The grid trial put four rows into a 6.8 m default-height shell and disagreed with both source views. |
| School, edge 7 | Kept fallback. The candidate return sits behind the existing front in the render and its roof and glazing project too low against both photos. |

The blue photos show 0.25–10.31 m and 0.68–10.12 m of the mapped 12.61 m wall under the provisional projection. The red neighbor obscures the far endpoint in the first view. The second shows a projecting bay, but neither camera pair establishes its footprint and depth. The test shows the range of plausible projections at 0, 0.6 and 1.2 m. The façade continues onto the hidden portion as an inferred plain finish. [Projection trials](../outputs/facades/church_hill/ten-building-batch/shell-trials.jpg)

The three additional user views establish that the metal cladding turns the corner at 2101 E Broad Street and continues along the narrow North 21st return. They show repeated breaks along the Broad Street frontage and a glazed street-corner entrance. The Godot revision joins the metal and masonry at both footprint corners, follows DEM grade, groups the Broad Street bays and adds a small entrance. The shell maps the long side as a single 79.46 m edge. The screenshot angles cannot establish every roof tier, bay or storefront dimension along that extent. The repeated bays and thin roof breaks therefore remain procedural estimates. [Street references](Richmond_Street_References.md)

The two original metal photos form a single near-duplicate viewpoint. The next upper opening is clipped and foliage covers the remainder of the wall. Metal seams, band height and the continuation beyond the observed frontage remain inferred. The blue house has two separate views. Their downspout estimates differ by 0.46 m. A planar fit makes the bottom of one tall sash fall below the terrain, so the final treatment uses shared sash dimensions and story levels. Absolute dimensions and hidden wall extents remain uncertain. [Wall profiles](../godot/station_trial/tools/facade_opening_profiles.json) · [Observations](../outputs/facades/church_hill/ten-building-batch/opening-fit.json)

The porch crop shows a porch and doors in both views. Their outline disagrees with the mapped walls, and 37–40% of the projected wall pixels are inside candidate porch boxes. The light storefront has candidate windows and a door, with 43–46% in tree boxes and about 3% in vehicle boxes. Box coverage measures detector regions and can overstate actual occlusion. It cannot establish which building owns a detected feature. [Candidate and mask report](../outputs/facades/church_hill/ten-building-batch/obstruction-review/report.json) · [Alternate-wall overlays](../outputs/facades/church_hill/ten-building-batch/alternate-wall-alignment/contact.jpg)

## What the cached imagery supports

The camera fixture scores 60 cached panoramas by wall frontality, available source pixels, unobstructed rays and angular separation. Grouping photos by camera location and bearing removes false two-view agreement. A second run returned the same fixture SHA-256. The geometry ranks views, while source review still decides the wall assignment. [Camera fixture](../outputs/facades/church_hill/ten-building-batch/camera-fixture/fixture.json) · [Ranked crops](../outputs/facades/church_hill/ten-building-batch/camera-fixture/ranked.jpg)

The terrain and roll trial reduced the combined held-out roof and wall edge error for one metal crop from about 64 px to about 9 px. The bounded blue-camera shifts reduced combined errors from 54/144 px to 47/68 px, while the tested absolute SfM projection increased them to roughly 303/326 px. These are misses on selected image lines. They do not establish absolute registration or agreement with nearby houses. At the red neighbor the first crop's mapped-corner error remains about 157 px after the shift. On the blue lower sash, terrain plus rig height moved the nominal center from −0.17 m to 0.37 m in the first view and from 0.42 m to 1.39 m in the second. Roll moved the first estimate back to approximately grade. The inconsistent results keep the absolute sill height unresolved. The fit retains the provisional wall transform and reports its uncertainty. [Pose comparisons](../outputs/facades/church_hill/ten-building-batch/pose-trials/report.json)

Reprojecting directly from the panorama improved detections from 21/26 to 24/26 annotated observations. The rectified views produced more duplicate candidates, and clipping hid two lower blue openings in one view. Across the held-out crop widths, edge fitting reduced median width error from 6.69 px to 4.0 px while median center error increased from 3.11 px to 3.16 px. The automatic pairing accepted six blue openings within 0.44–0.76 m and left two unmatched. Production retains the reviewed identities and center constraints. [Rectified views](../outputs/facades/church_hill/ten-building-batch/rectified-evaluation/comparison.jpg) · [Feature trials](../outputs/facades/church_hill/ten-building-batch/feature-trials.json)

The shared visible spans were also clipped out of the directly rectified panoramas. The per-position angular pixel estimates in the report measure sampling density. Actual detail can be lower when the source is blurred or occluded. Rendering the same profiles with and without the new interval, confidence, registration and credits produced identical mesh buffer hashes. [Clipped wall intervals](../outputs/facades/church_hill/ten-building-batch/visible-intervals/report.json) · [Metadata migration check](../outputs/facades/church_hill/ten-building-batch/metadata-migration-mesh-hashes.json)

## Elevated comparison

The Shockoe views reproduce the station tower and shed as orientation anchors, and show the viaduct and some building setbacks. The supplied aerial references show much more continuous low storefront frontage, roof parapet variation, finer rear additions and a recognizable sequence of open lots. The Godot views show broad blank ground and uniform flat roofs in those areas. Some of that difference is incomplete streamed scenery and some is coarse building height and surface data. The screenshots are qualitative reference views for the existing environment.

The Church Hill roofs show the same uniformity across neighboring footprints. The stepped reference house is an exception with surveyed image evidence for a higher middle section and chimney segments. The blue house has evidence for the visible cornice and a partially occluded projection. Footprints and bare-earth elevations alone give no reliable roof-height correction for neighboring houses. The level cornice, reference-informed metal return and stepped side profile are recorded as separate treatments. Unresolved walls retain the mapped roof. The regression checks the lower front and rear, raised middle and both chimney segments. [Roof treatment audit](../outputs/facades/church_hill/ten-building-batch/roof-treatment-audit.json)

Target-wall terrain range runs from about 0.1 m on the blue wall to about 2.1 m on the most sloped frontage. Zero-distance footprints and the blue house's roughly 0.41 m gap are recorded separately. Existing shared-wall exclusion remains the guard against duplicate finishes. The fitted blue sash bottoms clear the sampled terrain by at least 0.97 m. The two inferred corner glazing strips start 0.25–0.33 m above sampled grade, and their masonry reaches the ground. The Broad Street wrap takes up about 5.1 m of changing grade along the full footprint edge. [Fitted grade review](../outputs/facades/church_hill/ten-building-batch/grade-fit-check.json) [Grade and gaps](../outputs/facades/church_hill/ten-building-batch/shell-review/ground-and-gaps.json)

## Rebuild on Windows

From the repository root with the existing Godot 4.7.2 installation and local façade cache:

```powershell
& outputs/facades/venv/Scripts/python.exe tools/build_facades.py --stage fit-batch --area church_hill
& outputs/facades/venv/Scripts/python.exe tools/richmond_development.py build
```

To refresh one supported profile, append `--building osm/way/746447658` to the first command. The fit stage ranks local photos, creates alignment reports, reuses or regenerates rectifications, writes the wall profiles, validates them and runs the Godot baker. It uses no Mapillary token. For acquisition and framework comparison on fresh inputs use the existing build stages and their documented cache setup.

To regenerate visual diagnostics, use `tools/facade_review_views.py --render`, `tools/review_facade_obstructions.py` and `tools/facade_route_views.py --capture hybrid --repeat 2` with the same interpreter. The delivery sheet uses the ten viewpoints in `outputs/facades/church_hill/ten-building-batch/views.json` and the Hybrid render stage. [Comparison runner](../tools/facade_batch_delivery.py)

A copied-directory recovery test deleted a blue mask and left an incomplete temporary manifest. Recovery restored all nine image artifacts, matched the clean profile hash and reproduced four Godot wall mesh-buffer hashes. The four-image detector-and-fit experiment took 26.56 s cold and 1.58 s warm, with peak working sets of 2.15 GB and 150 MB. Inputs were already acquired and aligned. The recovery run took 1.90 s and peaked at 734 MB. For another four-view fit with similar input sizes and cached imagery, budget roughly 30 seconds of CPU inference and fitting after alignment. Sparse coverage could still produce zero usable new walls. The 60 panorama files total 254 MB, the rectification review 2.6 MB and all local optional façade chunks about 4.9 MB. New source acquisition and human anchor review were outside the timing. [Recovery report](../outputs/facades/church_hill/ten-building-batch/offline-retry.json)

A copied-camera dependency test also corrupted a mask, changed a single crop and perturbed only that camera's pose. Each revision left the other three camera records intact. Shrinking one blue sash in the scratch profile changed only the blue mesh hash. The full Godot bake still writes optional visual chunks as a grouped stage. [Dependency trial](../outputs/facades/church_hill/ten-building-batch/dependency-rebuild.json)

## Runtime measurements

On the Intel Arc 140V with a 1280 × 720 viewport, the six short camera paths ran with preloaded starts and nominal 60 Hz position updates. Procedural p95 was 17.07–17.73 ms with 85–108 median draw calls. Hybrid p95 was 17.25–17.42 ms with 141–256 median draw calls. End-of-route video memory readings were about 400–417 MB for procedural and 408–424 MB for hybrid. The hybrid metal band is legible from North 21st Street. Those measurements precede the three-view corner revision. The school looks almost identical in the two enhanced modes, and the blue wall is mostly hidden from the tested permitted roads. No route crossed a new façade-chunk residency boundary after the warmup.

The final corner revision ran at 17.22–17.34 ms p95 with 141–259 median draw calls in the same two six-path repeats. [Final route measurements](../outputs/facades/church_hill/ten-building-batch/corner-final-performance.json)

On a separate 297 m cold approach following permitted connections in the existing road graph, the two target Hybrid chunks became resident at about 43 m and 46 m into the path. The end-of-path view shows the fitted band and masonry. These checks use moving cameras with the same asynchronous façade loader as gameplay. The gameplay suite separately uses vehicle and walking inputs. [Cold approach trace](../outputs/facades/church_hill/ten-building-batch/cold-approach-hybrid-1/routes.json)

Fallback and photographic details account for most additional draws in these views. Two 150 m fallback-distance trials saved at most one median draw call per route, without a repeatable frame-time gain. All six compared midpoint screenshots were pixel-identical. The playable build keeps the 220 m range. [Route measurements](../outputs/facades/church_hill/ten-building-batch/delivery-route-performance.json) · [Range comparison](../outputs/facades/church_hill/ten-building-batch/fallback-range-comparison.jpg)

The isolated East Main tests reproduced a single 163–219 ms interval about 4.2 s after measurement began, with zero queued cells on each worst frame. The repeat idle control parks the vehicle controller after two unparked attempts drifted. At the default cap the worst parked idle and 90 m drive intervals were 219.13 and 169.08 ms. A 45 FPS cap changed these to 190.43 and 163.43 ms and raised the routine p95 timing. The spike persists at both settings. The measured draw span contains most of the delay, while the reported viewport CPU and GPU work are much shorter. These traces leave the exact source unresolved.

- [Default idle](../outputs/facades/church_hill/ten-building-batch/isolated-parked-default-idle/profile.json) and [default drive](../outputs/facades/church_hill/ten-building-batch/isolated-retry-default-drive/profile.json)
- [45 FPS idle](../outputs/facades/church_hill/ten-building-batch/isolated-parked-cap45-idle/profile.json) and [45 FPS drive](../outputs/facades/church_hill/ten-building-batch/isolated-retry-cap45-drive/profile.json)

## Provenance and publication

The packed `Sources/Fitted Wall Openings.json` joins wall IDs to photo IDs, creators, licenses, crop-to-rectified transforms and inferred dimensions. `Sources/Facade Provenance.json` records the separately cooked photographic wall textures. Private review uses the local cached panoramas. Public distribution needs the photo-derived textures and attribution reviewed against Mapillary's imagery license and applicable API terms, including share-alike for adapted imagery. OpenStreetMap data is credited and the source extracts are included in the ZIP. Review the treatment of any redistributed derivative database separately from rendered output. [Mapillary imagery license](https://help.mapillary.com/hc/en-us/articles/115001770409-CC-BY-SA-license-for-open-data) · [OpenStreetMap copyright and license](https://www.openstreetmap.org/copyright)

## Decision for the next pilot batch

Keep the hybrid workflow for the openings where two independent views confirm the wall, and use photo patches where the source pixels are registered and visually clean. Prioritize a same-wall match at both ends, an unobstructed approach from a playable street and a roof reference with a usable elevation. Continue to treat photographed windows and camera-derived dimensions separately. The two successful fitted walls justify a stronger in-area pilot sample. The current 3/10 coverage and near-zero public-road visibility of the blue side wall are too limited to estimate citywide results.
