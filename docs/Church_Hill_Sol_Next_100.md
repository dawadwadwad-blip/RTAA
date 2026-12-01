# Church Hill playable slice · Sol backlog S2-604–S2-703

**Review target.** A player drives past two recognizable fronts, stops Gladys, walks to a Church Hill work order, makes an existing Pilot choice, and returns to see its effect. Deliver a verified offline Windows build and enough matched imagery for the owner to judge it. This is a proposed next milestone after S2-603. All cards start open.

## Development assessment

The last Windows build completed 43 build and verification steps in 522.38 seconds. Its 23 payload checksums matched. A warm world refresh reused all 20 stages in 3.879 seconds. The project already has a local controller, incremental caches, visual comparisons, resumable profiles and a work-order compiler. Use those as the development path. [Build summary](../outputs/development/20261129-095142-build-97uhm0eu/summary.json) · [World refresh](../outputs/development/20261129-095142-build-97uhm0eu/world-pipeline.log) · [Automation](Richmond_Automation.md)

Old Bellevue is an engineering success with a specific visual limit. Three measured roof levels cut the 90th-percentile height error from 2.135 m to 0.597 m. A street-level comparison caught a lost row of windows that the numerical roof check passed. Tree cover still obscures most of the real frontage. The earlier ten-building handoff identified two fitted wall profiles and a partial photographic wall, and found that the blue side wall was barely visible from permitted roads. Recount coverage on the current build in this batch. [Old Bellevue comparison](../outputs/facades/church_hill/old-bellevue-roof/source-and-godot.jpg) · [Roof results](Church_Hill_Old_Bellevue_Roof.md) · [Ten-building handoff](Church_Hill_Facade_Backlog_Handoff.md)

**Priority change.** Spend the next release on the view through the windshield, the approach on foot and the consequence of one decision. Allocate automation work to a bottleneck observed on two actual frontages. Track how many fixes the player sees, how many human decisions were needed, and the elapsed time to a verified build. Measure recognition with an owner review of unlabeled gameplay frames after delivery. Until then, report matched features and visibility as proxies. The existing story calls for a first twenty-minute experience. The walkthrough below measures the current duration. [Pilot story](RVA_PILOT_STORY.md)

## Paste this into GPT-6.2 Sol with medium reasoning

> In RTAA-EastMain, execute docs/Church_Hill_Sol_Next_100.md from the first unfinished, unblocked card through S2-703. Read AGENTS.md, the latest checkpoint below and only the current batch's inputs. Inspect Git status and preserve all local edits and verified packages. Stay within the ten Church Hill buildings and existing playable streets, use cached licensed sources and the local Godot 4.7.2 toolchain, and keep the additional budget at zero. Work through multiple batches in the same run while tools, time and authorization permit. A batch boundary is a checkpoint. After recording it, immediately pick up the next ready card.
>
> Make the smallest reversible change that satisfies the card. Execute the normal pipeline and inspect actual evidence. If an existing implementation already passes, cite its current artifact or exercise it once and proceed. Combine related edits, captures and tests. Use focused checks in development and one grouped release build at the end. Preserve the previous ZIP. Keep physical road, terrain, collision and save behavior compatible.
>
> For a failure, read the first actionable error, reproduce it on one wall, route or profile, then try a specific repair. If it recurs, try a materially different recovery such as using the cached source, invoking the underlying CLI directly, or using an existing supported fallback. When the failed dependency is genuinely external or the evidence is insufficient, record the error and exact unblock condition. Continue on independent cards immediately. Weak photographic evidence can complete an evidence-selection card or lead to a verified procedural fallback. A blocked implementation card stays open. Never count a plan, placeholder, missing file or uninspected render as a completed implementation.
>
> Mark a checkbox only when its stated proof exists. At each ten-card boundary write one compact checkpoint here with completed IDs, evidence paths, blocked IDs, next ready ID and exact resume command or file. After context loss, read that checkpoint and the next ten cards. If interrupted, leave the same short checkpoint. Continue until the release packet is delivered or every remaining card has a documented dependency you cannot resolve. Ask the owner only for a consequential creative choice, scope expansion or an irreversible action. Summarize actual completion and outstanding holds honestly.

## Working conventions

- **Starting point.** Work from the RTAA-EastMain repository root. Use the saved prior ZIP and source inventory as controls. Keep scratch experiments and contact sheets under a fresh subdirectory of `outputs/facades/church_hill`. Preserve the saved before frames.
- **Evidence.** A task ID plus a relative artifact path and one observed result is enough. One report can prove several distinct cards. Capture IDs, settings and units where they matter. Use a temporary fixture for interruption and invalidation checks.
- **Dependencies.** Batch 01 supplies poses for 02, 04 and 06. Batch 03 uses accepted rows from 02. Batch 05 follows two frontage trials. Batch 07 can begin after site selection. Batch 08 uses the completed choice. Batch 09 can collect controls early and score the final candidate later. Batch 10 closes the release. A blocked frontage leaves ground, mobility and story work available.
- **Testing cadence.** Use compilation, math checks, fingerprints and still renders as appropriate during editing. Group interactive gameplay verification after mobility or story changes. The final packaging command already exercises extensive extracted-game checks.
- **Cost.** Run deterministic work locally. Record model tokens only when supplied by the runtime. Use a count of model-assisted decisions and locally verified tasks alongside any known usage. Treat missing telemetry as unknown.

### Existing commands

Run in PowerShell from the repository root. Pick the command relevant to the card.

```powershell
$py = '.\outputs\facades\venv\Scripts\python.exe'
& $py tools/build_facades.py --stage world-build
& $py tools/richmond_development.py playtest --suite drive --suite walk
& $py tools/richmond_development.py playtest --suite tour
& $py tools/richmond_development.py build
```

**Checkpoint at issue.** S2-603 is the last verified card. S2-604 is ready. The new backlog has 100 open cards. Append dated checkpoints below this line during execution.

### Checkpoint · 29 November 2026

S2-604 through S2-616, S2-619, S2-622, S2-634 through S2-636, S2-664, and S2-667 through S2-670 verified. The first cut fixes 97.8 m of bare Bellevue School wall beneath the roof extensions. Two matching player-height views show the corrected masonry. Three comparison views are pixel-identical. The fit uses an inferred finish on the mapped returns. The source crop supports brick and gives limited evidence of the opening layout. [Baseline and route endpoints](../outputs/facades/church_hill/playable-slice/baseline.json) · [Annotated source comparison](../outputs/facades/church_hill/playable-slice/school-source-and-game.jpg) · [Matched game views](../outputs/facades/church_hill/playable-slice/school-masonry-before-after.jpg)

The evidence report joins ten distinct IDs to approaches, source alignment, obstruction, photo similarity, finish decisions and camera grouping. The North 21st Street apartment pair shares a near-duplicate pose group. Old Bellevue's two obstruction estimates are 100%, so the frontage stays on the existing local finish. The school ground isolation identifies the streamed terrain orthophoto for the oversaturated sloping lawn. The ground study still needs a material trial. [Route evidence](../outputs/facades/church_hill/playable-slice/route-evidence.json) · [Ground isolation](../outputs/facades/church_hill/playable-slice/ground-layer-comparison.jpg) · [Ground measurements](../outputs/facades/church_hill/playable-slice/ground-evidence.json)

The Church Hill work point now displays a branch-specific notice after completion. The two choices and saved-state restoration pass the local Tour tests. The verifier stages earlier travel at checkpoints. The fresh-profile verification below covers the continuous player trip. [Grouped Godot report](../outputs/development/20261129-102852-playtest-90_9jh3t/summary.json)

The alignment replay rejects the WRVA crop behind the proposed wall and both incorrect uses of the 2105 Broad Street pair. The two views of 202 North 21st Street share a near-identical pose. The visible edge supports dark coping on the painted masonry. The rest of the opening fit remains inferred. Four control frames are pixel-identical. The ranked evidence sheet reproduces on repeat execution. [Alignment replay](../outputs/facades/church_hill/playable-slice/alignment-replay/report.json) · [View independence](../outputs/facades/church_hill/playable-slice/independent-views.json) · [Second frontage](../outputs/facades/church_hill/playable-slice/second-frontage.jpg) · [Ranked crops](../outputs/facades/church_hill/playable-slice/route-evidence.jpg)

The school lawn finish uses the existing aerial texture with a localized tone adjustment. Bright pixels fell from 5,541 to 363 in the selected walking rectangle and from 3,646 to 1,611 in the driving rectangle. All 306 sampled hits retained their exact position and collider name. The texture still has limited ground-level resolution. [Local lawn comparison](../outputs/facades/church_hill/playable-slice/local-lawn-comparison.jpg) · [Collision parity](../outputs/facades/church_hill/playable-slice/ground-collider-parity.json)

The road graph links both viewpoints to the authored work site. The opening verifier drove 438.04 m on the selected approach, checked 3,046 wheel samples, and exited Gladys at the curb. The branch-specific notices are readable in close views and both choices restored from copies of the prior ZIP's save profiles. The two fresh-profile runs separately verified continuous travel from the routed start through curb parking, Day One, local work, notice revisit, and descent. [Porch Care](../outputs/facades/church_hill/playable-slice/first-visit-porch_care-42a8c7f4/report.json) · [Clear Forecourt](../outputs/facades/church_hill/playable-slice/first-visit-clear_forecourt-fbf2004b/report.json) [Road graph route](../outputs/facades/church_hill/playable-slice/work-order-route.json) · [Drive and exit](../outputs/facades/church_hill/playable-slice/route-playtest.json) · [Work-order notices](../outputs/facades/church_hill/playable-slice/work-order-notices.jpg) · [Prior save restoration](../outputs/facades/church_hill/playable-slice/pre-change-saves.json)

The comparison command now matches pose and settings and writes the contact sheet and rendering counters together. Both camera sets reproduced identical sheet hashes in under 0.30 seconds per in-process repeat. A scratch corruption and interruption trial recovered nine image files. A separate scratch crop and pose change invalidated the affected camera without altering the other camera records. [Comparison timings](../outputs/facades/church_hill/playable-slice/comparison-timings.json) · [Target dependencies](../outputs/facades/church_hill/playable-slice/target-dependencies.json) · [Dependency trial](../outputs/facades/church_hill/playable-slice/dependency-rebuild.json) · [Recovery run](../outputs/facades/church_hill/playable-slice/offline-retry.json)

The offline Windows candidate passed 43 recorded build and verification steps in 551.6 seconds, including Night Shift. All 23 payload digests matched. The archive is 189,996,115 bytes, up 10,489 bytes from the last verified release. Task-level model tokens were unavailable. [Windows ZIP](../outputs/development/20261129-133123-build-lspqmfa_/RVA-Richmond-Free-Drive-Windows.zip) · [Build report](../outputs/development/20261129-133123-build-lspqmfa_/summary.json) · [Integrity report](../outputs/facades/church_hill/playable-slice/release-verification.json)

The crop-screening report now estimates sampling from a visible wall interval and leaves unsupported measurements empty. The highest viable measurements still rely on approximate crop pose. Two additional site reloads verified notice identity and saved order state. [Crop measurements](../outputs/facades/church_hill/playable-slice/route-evidence.json) · [Site reloads](../outputs/facades/church_hill/playable-slice/tour-revisits.json)

**Status.** 94 of 100 cards verified. S2-624 is the first open card. The Gauntlet prioritizes the late cold-approach stalls and the held-out façade study. [Gauntlet state](../data/richmond_gauntlet.json)

Three cold and warm camera pairs on the exact Windows package reproduced a 2.15–2.44 s cold stall at frame 2192. Warm peaks were 109–128 ms. Overall p95 was 44.6–47.7 ms on Intel(R) Arc(TM) 140V GPU (16GB). [Frozen package benchmark](../outputs/facades/church_hill/playable-slice/frozen-performance.json)

The ten-building scorecard records 35 eligible street-facing walls, with 1 receiving photo pixels, 8 using inferred treatments and 26 on fallback. Separately review the accepted frontage lengths and the visible school returns. [Scorecard](../outputs/facades/church_hill/playable-slice/ten-building-scorecard.json)

## 01 · Deliver a visible improvement in the first ten cards

Start with the latest ZIP, the ten-building ledger, `tools/facade_route_views.py` and `tools/facade_batch_delivery.py`. This batch establishes the control used by subsequent comparisons.

- [x] **S2-604 · Verify the last release.** Match the November 29 ZIP checksum to its release report. Record the branch, dirty paths and protected input hashes in the batch ledger.
- [x] **S2-605 · Choose a playable Church Hill approach.** Use the existing route and ledger to select two recognizable fronts reachable by car and foot. Save their building IDs, wall IDs and route endpoints.
- [x] **S2-606 · Pick a control.** Select an in-scope neighboring wall outside the edit. Save one driver pose, one pedestrian pose and a control pose with fixed viewport and light.
- [x] **S2-607 · Capture the actual starting scene.** Render those poses with the current working tree. Save images and build fingerprint. If it differs from the released scene, retain both identities.
- [x] **S2-608 · Find the largest street-visible defect.** Compare the two fronts to their cached sources at gameplay scale. Save one annotated pair identifying the wrong feature and the evidence for correcting it.
- [x] **S2-609 · Trace the visible surface.** Use the existing façade inspector or a local diagnostic override to identify the mesh, material, source wall and generator responsible. Save the finding.
- [x] **S2-610 · Choose a measurable correction.** Specify one checkable quantity, such as visible return width, opening count, or extent of exposed wall. Record the baseline and evidence-supported target.
- [x] **S2-611 · Fix it in the existing generator or profile.** Rebuild the affected frontage from its normal entry point. Record the input edit, generated resource and wall ID.
- [x] **S2-612 · Inspect the corrected street view.** Render the saved poses. Check feature alignment, the neighboring wall and the control. Correct spillover or recover the previous treatment if the trial fails.
- [x] **S2-613 · Deliver the first comparison.** Save a labeled before/after pair with the measurement and mode. If the first candidate fails, use the second candidate or fix a visible fallback-material defect and show that result.

## 02 · Make evidence selection reusable across the ten buildings

Use `tools/facade_camera_fixture.py`, the existing photo quality job, the cached panorama catalog and the wall-alignment records. Depend on the frozen ten IDs. This work can proceed while a particular visual fix is blocked.

- [x] **S2-614 · Join the ten records.** Produce one row per frozen building with visible road approaches, source-wall IDs, photo decisions and current finish. Assert exactly ten distinct IDs.
- [x] **S2-615 · Measure useful screen size.** Project each candidate wall into the saved driving or walking poses. Record visible width or an explicit out-of-frame result.
- [x] **S2-616 · Check for duplicate viewpoints.** Join existing image-similarity flags with position, bearing and sequence. Confirm the result on a known near-duplicate pair.
- [x] **S2-617 · Check for a wrong neighbor.** Replay the existing frontage matching against an adjoining building. Demonstrate the ambiguous or occluded wall is rejected.
- [x] **S2-618 · Estimate usable source resolution.** Report effective pixels per metre across the visible wall interval for the best source per candidate. Mark unmeasurable intervals.
- [x] **S2-619 · Measure obstruction.** Reuse the existing masks or reviewed visible intervals to estimate usable wall area. Show one clear and one tree-obstructed example.
- [x] **S2-620 · Rank by value on this route.** Combine screen visibility, reliable source coverage and current defect severity. Save the inputs beside the ranking so the ordering can be explained.
- [x] **S2-621 · Reserve independent evidence.** For the two strongest matches, withhold one distinct viewpoint for checking the fit. If all views share a pose, mark that limitation.
- [x] **S2-622 · Route weak candidates to fallback.** Attach a concrete reason and the most promising missing observation to each held wall. Test Old Bellevue as an obstructed example.
- [x] **S2-623 · Publish a compact evidence sheet.** Generate labeled thumbnails for all ten, sorted by route value. Include source IDs, attribution and verified versus inferred status. Rerun and check stable ordering.

## 03 · Make the second frontage recognizable

Use the highest-ranked viable frontage beyond the first correction. Start with the existing opening profiles, roof decisions and `godot/station_trial/tools/bake_facades.gd`. Depend on batch 02 for ranking, or reuse its verified rows as they become available.

- [ ] **S2-624 · Resolve the visible corner.** Mark both wall endpoints on the strongest accepted source. Verify direction and the adjacent wall using the footprint.
- [ ] **S2-625 · Check the player-side width.** Compare rendered frontage width against the projection from the accepted camera. Record the residual in pixels and the uncertainty.
- [ ] **S2-626 · Establish levels at grade.** Sample existing terrain along both wall ends. Tie visible sill, entrance or base lines to that local grade.
- [ ] **S2-627 · Fit the strongest repeatable feature.** Use the established profile or modular generator for the observed bay grouping, siding change or storefront band. Record which dimensions are inferred.
- [x] **S2-628 · Handle the return wall.** Clip the treatment at the mapped corner and carry around only a feature visible in the source or already established as fallback.
- [x] **S2-629 · Resolve the top edge.** Compare the fascia, cornice or eave to the existing LiDAR-backed height. Fit visible trim inside that envelope and label uncertain detail.
- [x] **S2-630 · Restore masked areas.** Fill small unsupported intervals using the selected local material. Verify that obvious cars, canopy and blank image bands do not appear on the rendered wall.
- [x] **S2-631 · Validate the fit from the held view.** Render with the second source pose and compare endpoint order and openings. If no independent view exists, use both gameplay angles and retain inferred status.
- [x] **S2-632 · Check switching and streaming.** Record a focused check of the wall in original and Hybrid modes after unloading and reloading its cell. OpenCode verified the target appears in Hybrid, hides in Original, unloads outside the cell, and returns as exactly one fresh instance. Repeated against the Windows release. [Packaged streaming check](../outputs/automation/opencode-s2-632-packaged.json)
- [x] **S2-633 · Deliver the second frontage.** Save source, before and after with the stable wall ID. If projection fails, deliver the supported modular version and record the failed fit.

## 04 · Fix the street surface players actually see

Use the material/mesh tracing method from batch 01, the existing street-detail and GIS generators, and fixed camera captures. This batch can run independently of photographic fitting once the route is chosen.

- [x] **S2-634 · Locate the worst ground artifact.** Mark an overbright, smeared or abrupt region on the selected route. If it is absent, choose the largest visible sidewalk or curb discontinuity.
- [x] **S2-635 · Identify the owner of the pixels.** Isolate terrain, road, sidewalk and decal layers in a diagnostic run. Save the toggle pair that locates the surface.
- [x] **S2-636 · Measure the defect at two angles.** Record the affected area or discontinuity length at driver and pedestrian height with fixed exposure.
- [x] **S2-637 · Check material inputs.** Trace UV scale, albedo source, color-space setting and roughness of the selected surface. Record the first setting that demonstrably changes the artifact.
- [x] **S2-638 · Check geometry overlap.** Inspect the overlap and depth separation at the same coordinates. Demonstrate whether the issue is geometry, material, lighting, or a combination.
- [x] **S2-639 · Implement the smallest supported fix.** Change the owning generator or material, regenerate the route cell and record how to reverse it.
- [x] **S2-640 · Match curb and sidewalk edges.** Verify continuity at both ends of the repaired span. Fix any newly exposed gap or UV discontinuity in the visual surface.
- [x] **S2-641 · Check standing-height detail.** Inspect a pedestrian frame for stretched texels, aliasing or a hard boundary. Tune the reusable material only as far as the sources support.
- [x] **S2-642 · Probe the protected driving surface.** Compare collision rays at the repaired point, each end and an untouched control against the saved baseline.
- [x] **S2-643 · Deliver the block comparison.** Render both approaches and the control. Record the original cause, visible result and scope of the material change.

## 05 · Reduce the cost of treating the next frontage

Use `tools/world_pipeline.py`, the current render fixtures, the controller and its asset index. Start after two real corrections so the measurements reflect actual work.

- [ ] **S2-644 · Time a representative edit.** Record preparation, bake, capture, review and package times independently using the last two repairs and one repeatable local run.
- [x] **S2-645 · Find repeated operator work.** Identify one action repeated for both fronts, such as looking up wall IDs or composing comparison sheets. Count the manual steps.
- [x] **S2-646 · Expose that action through an existing command.** Add an ID or route selector where needed. Demonstrate one invocation that produces the same result as the manual sequence.
- [x] **S2-647 · Resolve target dependencies.** Trace which source, geometry, material, and generator fingerprints affect that result. Save the dependency list for two different target walls.
- [x] **S2-648 · Check warm reuse.** Run the same selection twice. Assert the second run reuses valid results and yields the same content fingerprints.
- [x] **S2-649 · Check selective invalidation.** In scratch data, change a single wall observation. Verify its dependent artifact changes and the unconnected control is reused.
- [x] **S2-650 · Check shared input invalidation.** Change a shared material or camera input in scratch. In a scratch Godot project, the shared warehouse brick normal-scale edit invalidated the façade bake. All 37 material consumers across 19 chunks updated, including adjacent chunks. An unchanged rerun hit the cache. [Scratch bake report](../outputs/facades/church_hill/playable-slice/shared-material-invalidation/report.json)
- [x] **S2-651 · Check interrupted output.** Interrupt or simulate an incomplete output in a scratch run. Confirm the next invocation recovers and preserves the last usable output.
- [x] **S2-652 · Bound review volume.** Make the existing contact-sheet or report tool emit changed views and controls first. OpenCode verified ordering with four synthetic views in each run. The changed view moved first, followed by two marked controls. All rows remain available. [OpenCode handoff](../outputs/automation/opencode-s2-652.md)
- [ ] **S2-653 · Measure the payoff.** Repeat the timed edit and report wall-clock savings, manual steps removed, and any added maintenance. Retire a trial optimization if it yields no measurable benefit.

## 06 · Make the drive-to-walk transition legible

Use the existing Free Drive, vehicle interaction and pedestrian verification paths. Depend on the route in batch 01. Start from the shipped control scheme and current safe spawn logic.

- [x] **S2-654 · Trace the trip as a player.** Record where the driver first sees the target, where parking is feasible and where the walk starts. Use real in-bounds coordinates.
- [x] **S2-655 · Check approach visibility.** Capture the target from both travel directions. Identify the first recognizable cue or the occluder that hides it.
- [x] **S2-656 · Choose a safe stop.** Use existing road and curb data to pick a legal in-game stopping location. Verify four-wheel support and sufficient space for the avatar.
- [x] **S2-657 · Check the exit point.** Exercise the normal exit action there. Record clearance to the curb, wall and vehicle on sloping ground.
- [x] **S2-658 · Repair the first transition defect.** Correct a reproduced exit, facing, prompt or camera problem in the existing path. If all pass, preserve the behavior with a route-specific regression case.
- [x] **S2-659 · Trace the walking approach.** Walk from the vehicle to the frontage using normal movement. Record any snag, misleading entrance or abrupt height change.
- [x] **S2-660 · Fix or verify the walking line.** Resolve the first reproducible snag or ambiguity. Save before/after traces or a measured clear-path regression if the route already works.
- [x] **S2-661 · Check the return trip.** Walk back and re-enter the same vehicle. Verify input focus, heading, camera and drive controls recover.
- [x] **S2-662 · Exercise a second parking position.** Repeat the transition from the opposite direction or a nearby safe stop and ensure the fix generalizes.
- [x] **S2-663 · Run one grouped mobility check.** Run the drive and walk suites after the related changes. Deliver the route trace, street frame and verification report.

## 07 · Give one Church Hill choice a visible consequence

Use `data/pilot_work_orders.json`, `tools/compile_pilot_work_orders.py`, `pilot_tour.gd`, `pilot_tour_rules.gd` and the existing Pilot story. Build on porch care and clear forecourt. Start with the route and work-order state, independently of batch 05.

- [x] **S2-664 · Trace both Church Hill choices.** Map the current prerequisite, choice key, receipt, saved state and world effect. Confirm both branches through the existing verifier or its latest evidence.
- [x] **S2-665 · Choose one existing interaction site.** Tie both outcomes to their authored location. If it differs from the façade route, join them through existing playable streets and record the endpoints.
- [x] **S2-666 · Audit current visible consequences.** Capture the site before choice and after each existing branch. Identify what a returning player can already distinguish.
- [x] **S2-667 · Specify the missing difference.** Pick one low-cost, reversible visual or interaction cue per outcome consistent with the authored benefit and cost. Reuse current assets and story language.
- [x] **S2-668 · Bind the porch-care outcome.** Show its cue from the saved work-order state. Check it appears once only after that branch completes, or verify an equivalent existing cue.
- [x] **S2-669 · Bind the clear-forecourt outcome.** Show its distinct cue and preserve the clear approach. Verify its appearance and clearance in the corresponding save.
- [x] **S2-670 · Connect the receipt to the street.** Make the current receipt or return interaction identify the visible consequence concisely. Verify it references the chosen branch.
- [x] **S2-671 · Handle streaming and repeat visits.** Leave the cell and return twice. Assert consistent cue counts and the correct completed state.
- [x] **S2-672 · Handle old and fresh saves.** Test a pre-change completed profile, an incomplete one and a fresh start. Preserve earned outcomes and progression.
- [x] **S2-673 · Deliver both branches.** Run the grouped tour checks. Save the two comparable site frames plus the actual receipt text for each branch.

## 08 · Make the first visit understandable without an inspector

Use The Pilot opening, session, map and tour scripts. Depend on batch 07 for the return visit. Honor existing story gates and preserve the normal game entry point.

- [x] **S2-674 · Run the first-visit path.** From a fresh isolated profile follow the normal opening to the first reachable Church Hill choice. Log transitions and elapsed play time.
- [x] **S2-675 · Find the first unclear instruction.** Record the exact HUD text, location and required action. If instructions are clear, identify the longest avoidable interruption. On East Grace after the work, the HUD said “Day One complete · Drive to the Franklin field office. · 273 m” alongside “Church Hill · obtain resident reviews · 6 m”. The local action was to review the work with the residents. [Reproduction](../outputs/facades/church_hill/playable-slice/vulkan-first-visit-clear_forecourt-19026a80/04-work-notice-on-return.png)
- [x] **S2-676 · Improve destination wording.** Use an existing street, visible landmark or character cue from the route. Confirmed the East Grace work point text fits in the normal 1280×720 Windows HUD. [HUD](../outputs/facades/church_hill/playable-slice/revised-guidance-capture/hud.png) · [Map](../outputs/facades/church_hill/playable-slice/revised-guidance-capture/map.png)
- [x] **S2-677 · Align the map destination.** Check marker position against the usable interaction point and route side. Correct a demonstrated mismatch and record its distance. The old porch pin was 2.16 m from the kit and 3.36 m from the work point. Both updated pins match their fixture coordinates. [Source verification](../outputs/facades/church_hill/playable-slice/guidance-check-clear_forecourt-b204c3e4/report.json)
- [x] **S2-678 · Gate arrival and interaction prompts.** Verify behavior approaching, passing and returning to the site. Prevent premature completion or a stale prompt after leaving.
- [x] **S2-679 · Make the choice legible.** Present the existing benefit and cost before commitment. Exercise both choices using normal input. The opening verifier checks each offer title, benefit, and cost before selecting it. [Porch Care](../outputs/facades/church_hill/playable-slice/work-offer-check-porch_care-a6ee0364/report.json) · [Clear Forecourt](../outputs/facades/church_hill/playable-slice/work-offer-check-clear_forecourt-49164e6d/report.json)
- [x] **S2-680 · Check competing inputs.** Verify entering Gladys, talking and interacting near the site select the intended action. At a walkable point within range of the crate and work sign, the prompt and Q both select the sign. E leaves the dialogue open. E still enters Gladys at the truck. [Overlap run](../outputs/facades/church_hill/playable-slice/interaction-overlap-porch_care-f5903655/report.json)
- [x] **S2-681 · Restore guidance after relaunch.** Save before and after the choice, relaunch both profiles and verify the next actionable instruction and marker. Both work orders restored the choice prompt and porch pin before commitment, then the kit instruction and crate pin after commitment. [Before choice](../outputs/facades/church_hill/playable-slice/guidance-relaunch/0-before/relaunch.json) · [After Porch Care](../outputs/facades/church_hill/playable-slice/guidance-relaunch/0-after/relaunch.json) · [After Clear Forecourt](../outputs/facades/church_hill/playable-slice/guidance-relaunch/1-after/relaunch.json)
- [x] **S2-682 · Check travel without debug overlays.** Complete the route once with inspector and QA overlays closed. Save normal player-view proof at the decision and return. [Decision](../outputs/facades/church_hill/playable-slice/vulkan-first-visit-clear_forecourt-19026a80/03b-work-offer.png) · [Return](../outputs/facades/church_hill/playable-slice/vulkan-first-visit-clear_forecourt-19026a80/05-downhill-endpoint.png)
- [x] **S2-683 · Deliver the playable walkthrough.** Record the opening-to-return sequence, total time, any remaining ambiguity and a screenshot of the lasting consequence. [Walkthrough and timing](Richmond_Gauntlet.md#clear-forecourt-walkthrough)

## 09 · Improve smoothness where a player can feel it

Use the saved route timings and current camera/profiling tools. The earlier stationary hitch is a lead. Depend on the route and final scene changes for the final comparison.

- [x] **S2-684 · Freeze a performance comparison.** Record adapter, resolution, renderer, cap, profile and route start, plus the exact asset fingerprint.
- [x] **S2-685 · Measure cold arrival.** Traverse the route from a fresh launch at least three times. Record frame-time p95, worst interval, streaming events and run-to-run spread.
- [x] **S2-686 · Measure warm return.** Repeat after assets are resident. Compare the same path and event timestamps with cold arrivals.
- [x] **S2-687 · Examine the historical hitch.** The historical spike occurred about 4.2 seconds into the run. The latest package reproduced it twice at the same East Main parking position, with frame durations of 240 ms and 238 ms. [Matched repeat](../outputs/facades/church_hill/playable-slice/historical-parked-repeat-1/profile.json)
- [x] **S2-688 · Identify the largest repeatable cost.** Correlate the worst repeatable frame with loading, rendering or scripting counters. Record uncertainty where telemetry is insufficient.
- [x] **S2-689 · Run one isolated experiment.** Change only the suspected factor in a reversible comparison, such as a material batch or resource preparation point. Retain the control settings.
- [x] **S2-690 · Check visual and interaction parity.** Use saved route views and a short local interaction assertion to catch a lost detail or delayed cue.
- [x] **S2-691 · Choose the better behavior.** Keep the change only if the gain exceeds observed run variability and the visual checks pass. Otherwise restore the baseline and record the negative result.
- [x] **S2-692 · Measure the complete route again.** Report cold and warm frame-time distributions, draw calls and memory for the chosen build. Mark unavailable counters explicitly.
- [x] **S2-693 · Document the bottleneck for the next run.** Save the profiler excerpt, reproduction command and unresolved hypothesis. Close the experiment with a decision on the tested change.

## 10 · Verify and deliver one offline slice

Use the latest working tree and previous verified package. Final packaging depends on all incorporated edits. Start independent provenance and documentation checks while another card is blocked.

- [x] **S2-694 · Freeze the release candidate.** Record included task IDs, source and asset fingerprints, known holds and the previous ZIP checksum.
- [x] **S2-695 · Refresh the ten-building scorecard.** Count photo-supported, inferred and fallback walls using stable IDs. Report which improvements are visible on the normal route.
- [x] **S2-696 · Check scope and provenance.** Compare terrain, roads, footprints and bounds against the control. Verify source IDs and attribution for every newly used photo or asset.
- [x] **S2-697 · Compare gameplay views.** Produce the final driver, walker, decision and return frames alongside baseline frames. Label estimated features and any camera mismatch.
- [x] **S2-698 · Run the affected local checks.** Use the relevant Python suites and grouped gameplay verifiers. Fix failures, rerun affected checks and retain the reports.
- [x] **S2-699 · Build a new offline Windows ZIP.** Use the existing build command and a new output directory. Follow the run until it writes its summary or reports a concrete failure.
- [x] **S2-700 · Verify the extracted candidate.** Check the manifest hashes, packaged source records, launches, save/relaunch and locally bundled assets. Reuse the build’s extracted-game evidence where it covers the assertion.
- [x] **S2-701 · Verify the final playthrough.** Confirm the released package supports driving, exiting, walking, the Church Hill choice and returning to its consequence. Exercise the missing steps if separate existing suites leave a gap.
- [x] **S2-702 · Measure delivery cost.** Compare ZIP size, build time, review-image count, human decisions and measured token usage where available. Record unknowns and the prior baseline for each comparable metric.
- [x] **S2-703 · Deliver the review packet.** Link the verified ZIP, exact launcher and controls, source/render comparisons, gameplay proof and open holds. State the specific visual or gameplay decision the owner can now make.

[Windows review packet, extracted-release playthroughs, and delivery costs](Richmond_Gauntlet.md#windows-review-packet)

[North 21st Street approach and mobility evidence](Richmond_Gauntlet.md#north-21st-street-approach-and-mobility)

## Story delta · 30 November 2026

The 30 November Story Bible adds the Day One Pledge, Ren's root, Two Ledgers, the Summer Waiver Audit, the weekly action budget, alliances, tattoos, visible Waivers, day/night, the underground scene, Chesterico, staff vehicle unlocks and the Consolidation ending. These are campaign-layer additions; the Church Hill slice's scope is unchanged. SD-01 is implemented; the remaining story systems are not yet carded.

- [x] **SD-01 · Record the Day One Pledge.** Add Ren's on-camera Day One promise as one authored line and a once-only campaign flag (`day_one_pledge`, distinct from the Local Listening Tour's `pledge` protections). Acceptance: a fresh Day One records it once; the journal or campaign ledger shows it; Continue restores it; the protections pledge and existing saves are unchanged. Do not implement the weekly budget, alliances, tattoos, vehicles, day/night, Chesterico, the Waiver Audit or the fifth ending in this card.
  *Verified 1 December 2026:* `verify_pilot_opening.gd` passed the on-camera line, journal, save/reload, progressed-v4 field preservation, the porch retry for pre-Pledge saves, repeat refusal and distinct `tour.pledge`; `RVA_OPENING_RELOAD=1` restored the delivered opening and pledge.
