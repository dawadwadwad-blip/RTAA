# Richmond realism Â· Sol execution checklist

**Outcome:** walk or drive past the ten existing Church Hill pilot buildings, recognize supported features from the street photographs, and reproduce the result offline on Windows. The first practical test is whether a player sees the blue house at a believable width, with its windows on the correct wall, from both directions of approach.

## Copy into Codex with GPT-6.2 Sol

> Work through docs/Richmond_Realism_Sol_Backlog.md in RTAA-EastMain, starting at the first unchecked card. Execute all five milestones through the verified Windows build. Inspect git status first and preserve local work. Use the existing ten-building Church Hill ledger, cached imagery and Godot 4.7.2. Implement reusable fixes, run them, inspect actual outputs and correct failures. Check a card only after its stated evidence exists. Record a short result and evidence path at each milestone so a fresh chat can resume. Continue through independent cards when a building has insufficient evidence. Batch playtests after several changes. Keep the $0 additional budget, current playable boundaries and offline runtime. Finish with the ZIP, source/render comparisons, measured coverage and remaining visual defects.

## Scope, effort and starting evidence

Treat each milestone as a sustained development run. Budget roughly **3â€“6 hours of engineering and review per milestone**, or **15â€“30 hours for the full checklist** as a planning estimate. Actual duration depends on cache coverage and debugging. Count visible improvements, reproducible experiments and verified builds as progress. Longer waits and repeated playtests add no value.

The last build fitted 13 manually marked openings across two inferred profiles. One other building has a partial photo wall and seven use fallback. The ten IDs remain the denominator. Use the reference house outside the ten as a regression control. LiDAR supplies terrain elevations. Record each building's actual roof-height source before interpreting its outline. Preserve collision, roads, gameplay and saves. Keep the raw download budget configurable with the existing 1.5 GB pilot limit.

Read the [alignment handoff](Church_Hill_Alignment_Pass.md) and [batch ledger](../outputs/facades/church_hill/ten-building-batch/ledger.json) first. The [prior comparison](../outputs/facades/church_hill/ten-building-batch/fitted-comparison.jpg) and [verified build](../outputs/development/20261127-132428-build-cetk54bc/summary.json) are the controls. Extend the existing Python stages, profile JSON and Godot baker. Run local CV on crops in bulk and inspect contact sheets before opening individual images. Use Godot or Blender MCP for interactive inspection when it saves work. Keep the build reproducible from the CLI.

## Milestone 1 Â· Find which physical wall each camera sees

- [x] **S2-105** Build a reproducible camera-and-wall fixture for all ten IDs. Join source hashes, camera poses, footprint revisions and prior decisions. Run it twice and verify identical selections.
- [x] **S2-106** Rank additional views from the existing panorama cache for each unresolved wall. Score angular separation, frontality and projected pixel width. Show where the old top-two ranking missed a useful view.
- [x] **S2-107** Cluster cameras by physical viewpoint and overlapping sightline. Demonstrate how this treats the near-duplicate metal-band photos and the separated blue-house photos. Retain the original photo IDs.
- [x] **S2-108** Build a small, versioned reference set of visible corners, cornices and junctions across distinct faÃ§ades. Reserve some points or views for evaluation. Mark occluded endpoints explicitly.
- [x] **S2-109** Compare raw heading, roll-corrected and available SfM projections on the same points. Report residuals per camera and retain the best supported pose with its source.
- [x] **S2-110** Replace the fixed eye-height assumption experimentally with local terrain plus available camera-height estimates. Show how this affects the lower blue sash and one sloping frontage.
- [x] **S2-111** Resolve shared and returning walls by testing rays against neighboring footprints and plausible vertical extents. Produce overlays for the porch, grouped glazing and blue return.
- [x] **S2-112** Fit a bounded local pose correction using visible anchors. Compare errors at the reserved points and reject corrections that align one wall by moving its neighbor out of place.
- [x] **S2-113** Estimate the visible interval of the blue wall from both cameras. Plot its inferred endpoints against the 12.61 m mapped edge and state the range the observations support.
- [x] **S2-114** Produce one decision per target wall with evidence for accepted, ambiguous and rejected matches. Compare wrong-neighbor assignments with the S2-104 baseline. Freeze the reviewed camera set for the next milestone.

## Milestone 2 Â· Recover faÃ§ade features with less hand marking

- [x] **S2-115** Rectify accepted visible wall intervals from original panoramas at a resolution their source supports. Save pixel-to-metre transforms and check round trips at wall corners.
- [x] **S2-116** Reproject the existing obstruction masks into wall coordinates. Inspect trees, parked vehicles and foreground porches separately using source/mask overlays on difficult crops.
- [x] **S2-117** Run the local opening detector on rectified and raw views. Compare duplicate rate, missed openings and runtime against the thirteen manually marked openings.
- [x] **S2-118** Refine detector candidates using frame edges, sill lines and plausible metric bounds. Measure how often refinement improves held-out center and width errors.
- [x] **S2-119** Match openings across independent views. Reject ambiguous repeated window patterns using order, story height and neighboring openings. Demonstrate one accepted and one rejected correspondence.
- [x] **S2-120** Recover story elevations from aligned sill and lintel groups. Compare them with current template heights and inspect cases where grade changes across the frontage.
- [x] **S2-121** Fit the metal upper band's roof and masonry transition lines. Estimate opening widths directly on the band and test whether the partially cropped sixth opening has sufficient evidence.
- [x] **S2-122** Fit the tall and square blue-house sash stacks independently. Place the downspout relative to both stacks and report per-feature uncertainty across cameras.
- [x] **S2-123** Extract candidate entries, porch depths and storefront openings where visible. Record the smallest feature set supported on the porch and light storefront examples, including occlusion reasons.
- [ ] **S2-124** Run the attribute stage end to end on the ten buildings without editing generated outputs. Report source-supported features, inferred dimensions, rejected candidates and human correction time against the old workflow.

## Milestone 3 Â· Make profiles produce believable building geometry

- [x] **S2-125** Extend the wall profile format to encode valid intervals, metric openings, confidence and provenance. Migrate the two existing profiles and compare a no-change bake with their prior renders.
- [x] **S2-126** Add profile validation for overlapping openings, impossible sill heights, inverted axes and missing sources. Exercise it with real accepted profiles and deliberately malformed fixtures.
- [x] **S2-127** Build a shared sash module with visible reveals, frame depth and sill projection. Compare at pedestrian range and from the truck. Measure geometry and draw-call cost.
- [x] **S2-128** Fit siding courses, corners and trim to physical scale on the blue faÃ§ade. Inspect the seam where the approved interval ends and fallback begins from both approach directions.
- [x] **S2-129** Test a shallow projecting section on the blue house against available independent views. Bake it only if its position and depth hold up. Preserve the rejected fit as evidence if the endpoint stays hidden.
- [x] **S2-130** Rebuild the metal band's openings and seams from the measured profile. Inspect band ends, clipped windows and the transition to brick from a matched oblique camera.
- [x] **S2-131** Test commercial grid spacing against both faces of the verified corner. Compare a grid-based hybrid with the current partial photo patch and keep the better-supported result.
- [x] **S2-132** Attempt the grouped-glazing return using the corrected wall assignment. Verify local grade and roofline first. Compare its source-camera render with the earlier rejected assignment.
- [x] **S2-133** Generalize roof treatment selection to distinguish a level parapet, visible step and unresolved return. Use the reference house's front, back, raised middle and chimneys as regression geometry.
- [x] **S2-134** Bake the candidates together and inspect street-level, oblique and elevated views. Fix visible z-fighting, mirrored order, misplaced openings and fallback seams. Retain a comparison for each rejected geometry change.

## Milestone 4 Â· Make the ten-building block convincing in motion

- [x] **S2-135** Resurvey the fallback buildings from the ranked cameras. Pick the most defensible local material and architectural family per visible wall, and show the evidence behind each change.
- [x] **S2-136** Fit shared brick, painted masonry and siding materials at pedestrian scale. Compare sunlit and shaded views with source colors and maintain consistent course size around corners.
- [x] **S2-137** Handle raised foundations and stepped grade along target walls. Sample the existing terrain and inspect entrance thresholds, floating trim and buried lower windows.
- [x] **S2-138** Improve the transition between adjoining rowhouses. Resolve duplicate side finishes at party walls and preserve real gaps using mapped geometry and oblique evidence.
- [x] **S2-139** Compare the existing Shockoe streetscape from qualitative aerial viewpoints around the station and market. Record roof breaks, setbacks and open lots that the existing scene already captures or misses. Use the [reference notes](Richmond_Street_References.md) and keep the screenshots as visual references.
- [x] **S2-140** Apply the resulting elevated-view review method to Church Hill using its own GIS and imagery. Identify overly uniform roof runs and validate any correction against local evidence.
- [x] **S2-141** Build a repeatable pedestrian camera sequence past the two fitted walls and one fallback. Inspect oblique reveals, eye-height scale and changes of material across each approach.
- [x] **S2-142** Build a repeatable drive-by sequence along existing permitted roads. Check when faÃ§ades stream in, how profiles read at driving speed and whether details disappear visibly.
- [x] **S2-143** Run a grouped visual comparison of procedural, direct photo and hybrid modes on identical routes. Record which mode best reproduces each faÃ§ade and why.
- [x] **S2-144** Fix recurring defects through the shared generator and rerun affected captures. Deliver a ten-row source/before/after sheet and a short list of unresolved defects with their affected wall IDs.

## Milestone 5 Â· Prove the workflow can be rebuilt and shipped

- [x] **S2-145** Wire acquisition reuse, camera selection, fitting, validation and bake into the existing master CLI. Run one building and the entire ten-building batch through that entry point.
- [x] **S2-146** Add dependency-based cache invalidation for pose, mask, crop and profile changes. Demonstrate that changing one source rebuilds its dependent outputs and preserves unrelated walls.
- [x] **S2-147** Exercise interrupted processing and retry on a copied batch directory. Compare recovered manifests and meshes against a clean run and fix partial writes or stale references.
- [x] **S2-148** Audit provenance from a packaged mesh back to its source views, creators, transformations and licenses. Ensure the portable build carries the attribution needed for local review and document unresolved publication terms.
- [ ] **S2-149** Measure cold and warm offline build time, peak memory, disk use and manual corrections per accepted wall. Estimate the cost of another comparable batch with uncertainty for sparse coverage.
- [x] **S2-150** Profile the pedestrian and drive-by routes in isolation at fixed viewport settings. Compare procedural and hybrid draw calls, primitives, memory and frame-time percentiles across repeat runs.
- [x] **S2-151** Reproduce the East Main hitch with an idle control and a moving run, with competing jobs stopped. Change one rendering or presentation variable and retain paired traces whether or not it explains the stall.
- [x] **S2-152** Address the largest measured faÃ§ade rendering cost, where justified. Compare candidate batching, visibility range or shared geometry with the baseline. Retain the original when savings do not survive repeat runs or visual review.
- [x] **S2-153** Build a fresh Windows ZIP, extract it and run grouped Free Drive, walking, F6, saves, showcase and Night Shift checks through their established entry points. Verify cooked assets, manifest hashes and offline scene loading.
- [x] **S2-154** Publish the local handoff with the playable ZIP, comparison sheets, exact rebuild command, coverage denominator, timing limits and remaining artwork issues. Make an evidence-based recommendation on the next pilot batch for user review before expanding.

The [Church Hill follow-up batch](Church_Hill_Followups.md) records the next 24 cards and the evidence for the remaining carryovers.
