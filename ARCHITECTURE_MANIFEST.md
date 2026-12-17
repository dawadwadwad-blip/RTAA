# RVA: Aggressive Altruism

## Project contract

**Offline play is mandatory.** The installed Richmond game must launch and run
without an account, internet check, live GIS service or companion world server.
Cook geographic data and assets during development, then stream the completed
city from local storage. The current Godot development target is the
[six-block offline Free Drive slice](docs/Richmond_Offline_Free_Drive.md), extending
the preserved East Main Night Shift prototype. The older Unreal integration plan
below records existing systems work; it does not require an engine migration for
this slice.

RVA is an original Richmond open-world civic sandbox. Competing groups agree on a few goals and fight over who pays, who benefits, who gets displaced and who runs the meeting. Play takes place at street level and on a physical city map. Decisions change traffic, storefronts, permits and the people who show up in the next neighborhood. Crude humor, profanity, fictional talk radio and cartoon physics make these consequences visible. Factions and characters belong to the game world.

Use Godot 4.7.2 for the current playable game, with cooked local GIS and free reusable assets. The [architecture review](docs/Richmond_Development_Review.md) records the measured pipeline decisions and expansion gates. The native Unreal systems below are existing prototype references.

## Church Hill facade research

The [incremental world pipeline](docs/Richmond_World_Pipeline.md) extends the existing ten-building batch through `tools/build_facades.py --stage world-build` (`fit-batch` remains an alias). Versioned observations and geometry-bound reviewed overrides feed the existing fitter/baker. The shared registry and bounded exception packet are development artifacts. Shared frontage infill is inferred visual-only Hybrid art; it changes no original collision. Block camera corrections require independent building anchors and held-out neighbor checks; no production corrections are accepted without that evidence. The pipeline performs no acquisition or model/API calls.

The [executed facade pilot](docs/Church_Hill_Facades.md) uses pinned Orthofacade and OpenFACADES components with shared cached Mapillary data and the original GIS snapshot. `tools/build_facades.py` separates acquisition, processing, quality, baking and visual validation. Generated assets are optional local 126 m visual chunks; F6 compares A/B/C/D. There is no gameplay network/model dependency or new collision. The normal game keeps the original baseline, and the isolated comparison launcher starts beside the reviewed house.

Only four partial facade regions among 78 existing Church Hill buildings passed; realism and citywide readiness are not established. Full OpenFACADES InternVL/ZenSVI is untested; the detector-family CPU adapter and geometry/crop routines did execute. Geographic expansion requires creator approval. Keep photo-derived assets/provenance separate; public API-terms/redistribution review remains unresolved. The report and handoff preserve failed experiments and actual test scope.

## Current campaign

[The Pilot](docs/RVA_PILOT_STORY.md) is the adopted story. Ren Marlowe runs the Utopia Pilot Program in Bichmond, a fictional city using Richmond geography. Twelve months, Gladys the kei truck and a one-dollar budget lead to a neighborhood Compromise Map and the Charter Day vote. Neighborhood Trust, seasonal Waivers, Scandal, the calendar and lanyard access are the intended campaign systems.

Franklin and the Church Hill Day One opening are the current choice-and-consequence fixtures. Version 4 saves preserve earlier progress and add a two-neighborhood local Listening Tour. Normal entry provides New Game / Continue, separate profiles and safe mission checkpoints, including carried work-kit recovery. M opens the Compromise Map from the cooked street graph. Each local promise requires supplies, implementation, two resident reviews and an in-person signature. Both eligible signatures allow the Franklin register to record the local covenant. The wider eight-signature Charter Day ending remains future work. The next narrative card is P5-01 in the [current story](docs/RVA_PILOT_STORY.md).

`pilot_tour_rules.gd` owns pure local eligibility and transaction rules, `pilot_tour.gd` owns physical fixtures and conversations, and `pilot_map.gd` owns the offline map interface. `pilot_campaign.gd` validates and atomically saves their shared record. Street fixtures are cooked onto supported pavement by `prepare_pilot_opening.py`. Trust 60, Scandal below 10, both resident reviews, an earlier neighborhood milestone and published protections gate signatures. Work grants 6 Trust once. The local ledger and signs persist independently of streamed cells and seasonal Waivers. The [P4 plan](docs/RVA_PILOT_P4_TASKS.md) records the forty-card batch and evidence. Existing Trust, Scandal, calendar rehearsal, lanyard access and journal remain available. The [original proposal](docs/RVA_PILOT_PROPOSAL.md) records nineteen missions, four endings, the staff, and the flood and house-move set pieces.


The active game uses `station_trial` for scenes, stream loading, vehicle and walking mechanics, campaign state and the save boundary. The separate `gameplay_core` project exercises portable Freebuff work-order rules and fixtures without loading the city. Use the [remote queue](docs/Remote_Development_Queue.md) to coordinate adapter work between them. The current art target is late PS2 to early PS3. Classic Richmond proportions, streets and landmark silhouettes guide the simplified assets. The GIS and façade processing stages bake data offline.

## Historical Unreal civic design

The remaining sections record the existing native prototype and earlier civic tools. Refer to The Pilot when adapting their ideas into the Godot campaign.

### Current civic prototype

`UCivicFactionSubsystem` owns one active game or PIE world. The existing prototype keeps its broader reputation keys, fiscal calculations, permit eligibility, heat and Layer overrides. These keys support the tested prototypes. Campaign wing contacts and jurisdiction are future integrations. Enforcement at heat 60 currently drives a prototype override. The campaign ladder needs the ordered response behaviors in the mission outline.

### In-game actions

| Tool | Graybox behavior |
|---|---|
| Industrial Line-Striper | Paint a car or mark the road. Marked road segments use an overlap trigger to lift a sufficiently fast simulated vehicle once per marking. |
| Pneumatic Pothole Patcher | Fill a tagged, authored pothole actor. On a simulated towable, a temporary Chaos world constraint stands in for sticky asphalt. |
| High-Velocity Leaf-Blower and Compost Launcher | The launcher applies a short-range falloff impulse to physics bodies and walking characters. Every affected actor gets a single impulse and solid obstructions can block the burst. The held blower variant belongs to a later tools pass. |

Use by-player swept routes and short-lived physics props, with bounded use range and placement count. Create all tool visuals and dialogue in-house or from rights-cleared free assets. Use façade signage slots, event-tagged street barks and the entirely fictional `WRVA-UNHINGED` radio parody. Provide independent controls for strong language and voice volume as the audio systems are added.

### Council and street-audit loops

- **Public Comment.** Reuse the floor map for witnesses, exhibits and points of order. Physical props and the hearing clock create pressure. The hearing puts a workable alternative on record before the procedural freeze in Act IV.
- **The Listening Tour.** Scout a moving inspector's route and mark or repair an approach before the visit. Reuse the same work zones and street state as regular jobs.
- **Implementation status.** The council timer, convoy checks, campaign AI, authored faction contacts, arrival routes, audio and saving need map or systems work. Existing tools supply callable state and physical interactions.

## Engine integration

Copy [Plugins/RVACivic](Plugins/RVACivic) into the UE5 C++ project and enable it through the project plugin list. The runtime module uses C++20 and targets the UE5.5+ Runtime Data Layer API. The subsystem initializes itself in Game and PIE worlds. Add `UCivicToolComponent` to the player pawn and call `UseTool` from each tool action using the world-space camera direction. A Blueprint may bind the tool-result and city-state delegates for UI, radio and VFX. [Runtime Data Layer API](https://dev.epicgames.com/documentation/en-us/unreal-engine/API/Runtime/Engine/WorldPartition/DataLayer/UDataLayerManager?application_version=5.5)

- On BeginPlay, pass authored Runtime Data Layer assets to `ConfigureLayerOverrides`. Set both active and inactive states. A failed return means at least one binding could not apply. Call `RefreshLayerOverrides` after the manager and assets are available. Keep managed asset layers unparented or explicitly account for their parent's effective state.
- Terrain and placeholder props should block the configured aim trace. Enable overlap events on the simulated Chaos vehicle mesh, with object type Vehicle or the actor tag `CivicTowable`. Tool impacts apply to the simulated body on the hit component. The owner ignores its own traps.
- Author a detachable pothole surface actor tagged `CivicPothole` over an intact traffic surface. The repair hides that actor and disables its collision. Use `CivicPermittedSite` for authored legal sites.
- The current module runs its changes on the local authority. A networked build needs replication and request validation. Game-world state ends on world travel until save and restore are added.

### Verification gate

Compile the plugin with UnrealBuildTool and UnrealHeaderTool in the target editor version. In PIE, cross the reputation and enforcement thresholds on two Runtime Data Layers. Verify a slow and a fast Chaos vehicle, an attached paint marker, a repaired pothole, a towable that releases after five seconds, a compost burst with an occluding wall and effect cleanup on pawn destruction. The standalone tests compile the policy calculations and check their numeric gates. The editor build and physics behavior require that PIE run.

## Integration guardrails

Keep station_trial as the production scene/save authority and gameplay_core as the portable fixture boundary. Integrate one bounded adapter at a time; preserve existing save compatibility, player controls and offline startup. Use opt-in/default-off switches for experimental runtime integration when practical, and keep rollback paths. Avoid parallel writers to shared scenes, campaign state or generated assets.

For visual work, validate geometry and provenance before scaling; prefer reusable architectural components, measured LOD/instancing and cached offline assets. Preserve collision and navigation independently of experimental visual meshes. The current art direction is authoritative; GTA III is a minimum fidelity reference, not a requirement to imitate its style. No additional paid dependencies.
