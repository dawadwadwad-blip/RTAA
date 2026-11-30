# RVA — The Pilot

Adopted on 25 November 2026 following the creator's request to change the storyline to The Pilot. This is the current story and production direction. The [original proposal](RVA_PILOT_PROPOSAL.md) supplies the complete mission descriptions, characters, neighborhood table and set pieces. The Mara campaign documents and v2 campaign JSON are historical design and prototype references.

The visual target is a polished late PS2 or early PS3 city with Richmond's actual geography. Preserve the massing, roof shape, openings, colors and landmarks people recognize from the street. Use simplified meshes, modest textures, shared materials and inexpensive lighting. Record photo-supported and inferred features separately in façade data. The first review covers the existing Church Hill streets. [Development Gauntlet](Richmond_Gauntlet.md)

## Premise

Ren Marlowe, a local returning after a consulting layoff, takes charge of the Utopia Pilot Program. Ren has twelve months, a one-dollar program budget and Gladys, a secondhand kei truck, to assemble a Compromise Map that enough neighborhoods will sign before the Charter Day vote. Ren wants to keep the job and pay rent. A habit of agreeing with whoever spoke last makes every promise dangerous.

The game city is Bichmond, pronounced Bickmond. Streets, neighborhoods and landmarks use their real Richmond names. RVA remains local shorthand. Use The Pilot as the campaign name within the existing RVA project. Ren Marlowe remains a working name. The final commercial title and frequency of the pronunciation joke remain open.

Drive and walk to hear a neighborhood's Wish and Fear, negotiate a specific compromise, carry it out in the street, and return to see who benefited and who bore the cost. The one-dollar budget is the premise. Implementation of spending and its consequences still needs design.

At the midpoint Ren discovers that Garrett Ames's office expected the program to fail and Winslow Tate expected that failure to justify his takeover. Tate has also helped real households. His ledger of people helped and harmed can be challenged by visiting those people.

## Cast and tone

- Ren has a lanyard, clipboard and charter granting access to civic sites.
- June Castellanos is the intern with local connections and a decision about whether to stay.
- Marcus Thibodeaux is the retired engineer hoping to finish one worthwhile project.
- Dee Fairweather is the press aide who must decide whether to tell the truth on air.
- Winslow Tate funds the program and offers a tempting showpiece neighborhood.
- Lenora Pike chairs oversight and believes predictable procedure protects ordinary people.
- Miss Birdie Haskell helps jump-start Gladys on day one. Her house later stands in the rail alignment.
- Garrett Ames hands over the charter and embodies the program's concealed failure plan.
- The Standing Committee is an unadjourned municipal committee with forgotten procedural powers. Seasonal yard skeletons lead to ordinance clues and one-use Points of Order.

Every group has a real grievance. Satire targets its methods and Ren's shortcuts. Keep Jackson Ward and Shockoe Bottom sincere. Use fictional organizations, brands and officials. Text, portraits and sound effects carry the first release.

The complete neighborhood roster is Church Hill, Shockoe Bottom, Downtown, Jackson Ward, VCU and Monroe Park, the Fan, Museum District, Carytown, Scott's Addition, Manchester, and Belle Isle and the James. Each has an authored Wish, Fear, contradictory local contact and movement activity, as detailed in the proposal.

## Campaign

The twelve-month charter begins in autumn and ends in summer. Seasons group story events. Exact month-advance triggers and seasonal gates need implementation decisions. Advance through authored milestones so players can explore between commitments.

| Season | Missions in order |
| --- | --- |
| Autumn | 1 Day One, Kei Truck · 2 The Skeleton on Hanover · 3 Listening Tour · 4 Block Party Permit · 5 Folk Festival Fixer |
| Winter | 6 Ice on the Hill · 7 Public Comment · 8 The Bike Lane Behind the Parking Lane · 9 The Parking Rally · 10 Rezoning at Scott's Addition · 11 The Ledger |
| Spring | 12 Miss Birdie's House · 13 Jackson Ward Listening Walk · 14 The Donor Retreat · 15 After the Water · 16 Point of Order |
| Summer | 17 The Compromise Map · 18 Tate's Offer · 19 Charter Day |

Nineteen missions and the proposed six-to-eight-hour duration are full-campaign targets. Build the first twenty-minute experience before committing production effort to the complete slate.

Miss Birdie's House offers condemnation, refusal or a costly house move. The Donor Retreat uses an authored raft route with a pursuing surge, rescues and a floodgate consequence. Flooded neighborhoods change their Wishes and Fears. Keep both as later authored set pieces. The Craving, cargo-bike deliveries, skeleton hunt and neighborhood favors remain side activities from the proposal.

## Systems and endings

| System | Intended behavior |
| --- | --- |
| Neighborhood Trust | One 0–100 score per neighborhood. Authored decisions change it and unlock dialogue, missions and signatures. The current baseline is 50. The two local signatures require 60 Trust, completed work, both resident reviews, published protections and Scandal below 10. Wider campaign thresholds need later design. |
| Waivers | Limited seasonal exceptions to a named local rule with an affected district and expiry. Every use helps one group and irritates another. |
| Scandal | Shortcuts and lies attract reporters, records requests and process servers. Dee can help reduce it. |
| Calendar | Twelve authored months across four seasons, controlling events, weather and skeleton clues. |
| Lanyard access | Authored doors and sites check charter access and occasional Points of Order. |

The Compromise Map records signatures and promises. Track displacement explicitly when the relevant choices are implemented.

- The Annoyed Utopia requires at least eight neighborhood signatures and nobody displaced.
- The Showpiece follows acceptance of Tate's offer.
- The Expiration follows a charter that lapses.
- The Unadjourned uses the Standing Committee's procedural veto.

Each ending has neighborhood epilogues. Eligibility overlap, precedence and thresholds require explicit rules before implementing the final vote.

## Current playable adaptation

The Windows Godot Free Drive scene now introduces Ren and the Utopia Pilot Program in Shockoe Bottom. The Franklin loading-bay encounter is a local program dispute. Keeping it supports deliveries. Closing it makes room at the curb and moves deliveries elsewhere. Both paths retain their visible marking, sign and saved receipt.

This is a prologue fixture for developing choice and consequence. Mission 4 remains the Carytown block party. Day One now reaches a fictional Birdie porch on the saved East Grace footprint, with a jump-start and first-porch favor.

The avatar, staff models and truck are temporary production assets. Existing Franklin saves migrate into a shared campaign record. The current local implementation adds Shockoe Trust, revisitable conversations, a hearing, staff introductions, a twelve-month rehearsal calendar, seasonal delivery-window Waivers, a Scandal-triggered reporter, lanyard access to the outdoor field office, one Committee clue and a journal.

The [fifteen-card development batch](RVA_PILOT_TASKS.md) defines the original campaign fixtures. Birdie's Franklin contact is now a note directing Ren to her Church Hill porch. The [P2 opening batch](RVA_PILOT_P2_TASKS.md) adds the actual approach, battery inspection, cables, jump-start, parcel and first-porch choice. The [P4 local tour](RVA_PILOT_P4_TASKS.md) adds two neighborhood signatures. Full campaign calendar gates, the remaining signatures, endings and final character/vehicle art require later work.

## P1 development cards

P1-01 through P1-15 are implemented with automated and rendered review. The task table below records the initial four cards. Complete scope, balance values and evidence are in the batch plan. Human feedback remains pending.

| Card | Deliverable | Acceptance |
| --- | --- | --- |
| P1-01 · Hear both sides | Add two short, revisitable Franklin conversations expressing a delivery Wish and a walking-space Fear. Show both consequences before the decision. | Player reaches each speaker on foot and reads both perspectives. Dialogue does not require a network service. |
| P1-02 · Record one compromise | Define initial Trust and bounded effects for Shockoe Bottom. Apply one result per saved Franklin outcome using a stable decision ID and explicit treatment of older saves. | Both choices show their Trust change. Reopening, resetting and reloading cannot grant it twice. A save failure allows a safe retry. |
| P1-03 · Survive a hearing | Build one short local public-comment sequence with two witnesses and a recorded response. | An observable street result follows the response. The player can explain who benefited and who absorbed the cost. |
| P1-04 · Review the slice | Run one grouped Windows gameplay batch and inspect HUD-on scenes. Get first-player feedback when available. | Both choices and reload pass, regressions pass, and evidence distinguishes automated results from human enjoyment feedback. |

The creator extended this batch to fifteen cards. Follow the complete [P1-01 through P1-15 plan](RVA_PILOT_TASKS.md) for current scope and evidence. P2 now implements the local Church Hill opening sequence. The proposal's vertical-slice goal is a stranger playing twenty minutes and laughing twice. That human review remains pending.

## Production

Godot 4.7.2, cooked local GIS, offline play, existing driving and walking, reusable licensed assets, and Check/Build automation support this campaign. The [realism roadmap](Richmond_Realism_Roadmap.md) supplies technical and visual work. The [architecture review](Richmond_Development_Review.md) supplies measured world-pipeline evidence. Narrative choices here govern future story work.

## Current entry and checkpoints

The [P3 session batch](RVA_PILOT_P3_TASKS.md) adds New Game / Continue as the normal source and portable entry. New Game starts on foot beside Birdie's Church Hill porch in a separate local profile. Continue restores a safe opening checkpoint and carried parcel. F10 opens the pause and save-profile menu. R recovers at the active checkpoint. Both Church Hill neighbors leave listening notes. Birdie's debrief directs Ren to the Franklin field office after delivery and both conversations.

## Next task

**P5-01** defines the first post-covenant return visit at the existing sites. Give each resident an authored response to the selected promise's remaining cost and define the milestone that can advance the calendar. Keep the current manual month rehearsal until that gate is implemented and verified. Broader neighborhoods, Charter Day and final art remain later work.

*P5-01 status (OpenCode, verified):* implemented at the rules layer + minimal runtime hook. Authored per-resident `return_responses` (answering the selected promise's `cost`) in `data/pilot_work_orders.json`, validated + compiled by `tools/compile_pilot_work_orders.py`. `pilot_tour_rules.gd` adds `remaining_cost`, `return_visit_ready`, `return_response`, `return_visit` action (records `returned`, once-only, no reward), and `calendar_milestone` (`id=post_covenant_return`, `ready` after ratification + return visits at both existing sites). `pilot_tour.gd` adds a post-covenant return option on existing resident/site contacts. Verified: `python -m pytest tests`, `tools/richmond_development.py check`, `playtest --suite tour`, `--suite tour --suite night-shift`, `rule_cases()`, save/relaunch, v3 migration, all green. **Manual `act("month")` calendar rehearsal is unchanged and NOT gated on `calendar_milestone`**; wiring the milestone into advancing the calendar and any new save version remain later work. No independent visual review yet.

## Local Listening Tour chapter

M opens the offline Compromise Map, using the prepared street graph and Ren's current position. Church Hill offers porch care or a clear forecourt after Birdie's opening debrief. Shockoe Bottom offers a posted delivery plan or protected walking access after its hearing. Each promise requires a borrowed kit, a physical work point and reviews from both local residents. The work grants 6 Trust once.

Publish the shared-access and resident protections on the covenant page. With at least 60 Trust and Scandal below 10, request Church Hill's signature from Birdie and Shockoe's at the Franklin neighborhood register. Both eligible signatures allow ratification at the register. The map, journal, work signs, world notice and fourteen-entry local ledger preserve the result. Saved games shows carried kits and local-tour progress. Continue and R recover at the next local fixture.

The version 4 record migrates older saves without removing their progress. Every local transaction saves atomically before changing the live record. Repeating completed work, reviews, signatures or ratification cannot award another reward. Scandal can hold signature eligibility after signing. The existing reporter and Dee can clarify the record. Seasonal Waiver expiry leaves permanent local work intact.

The two signatures complete a local prologue chapter. They do not implement the eight-signature Charter Day ending. The protections are an authored pledge for choices that displace no households. Citywide displacement accounting, budget spending and a wider campaign calendar still need implementation. Delivery notices honor the existing open/closed bay decision and do not simulate new traffic or loading rules. The [P4 task plan](RVA_PILOT_P4_TASKS.md) records scope and verification.
