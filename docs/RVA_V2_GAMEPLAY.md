# RVA: The Pilot — Gameplay & Production Contract

**Design authority:** the creator's Nov 25, 2026 document *The Pilot: An Alternative Direction for RVA*. Read [the story contract](RVA_V2_STORY.md) for cast, neighborhoods, mission order and endings, and the [campaign plan](RVA_Campaign.md) for the production phases. This document states intended systems; **do not treat it as an implemented-feature list**.

## Game identity and player loop

Drive and walk a real-scale, hilly Richmond with a lanyard, a clipboard and a charter nobody has read. Hear what each neighborhood wants and fears, broker a compromise, and survive the public meeting that follows.

**Loop:** receive a Wish and a Fear → scout the block and the people → choose what to promise, waive or refuse → execute the errand, event or conversation → survive the hearing → update Trust, Scandal and the world state → carry the compromise into the next neighborhood.

The Pilot replaces the previous plan's crime ladder with cheaper, funnier verbs: listening, brokering, running events, driving errands and surviving hearings. Action comes from authored chases and two flagship set pieces, not from a combat or stealth system.

## Must-have for the first vertical slice

The first build is Church Hill only: Gladys, Miss Birdie, one neighborhood Wish and Fear, and one hearing minigame. The exit test is that a stranger plays twenty minutes and laughs twice. Do not expand the map or the mission count before that test passes.

| System | Intended contract | Why it is cheap |
| --- | --- | --- |
| **Heavy-ish driving** | Gladys is slow, sturdy and narrow, with a flatbed that is always the right size. Ice, hills, cobbles and flood edges are route inputs. | A few arcade controllers, not fine-grained vehicle physics |
| **Neighborhood Trust** | One 0–100 score per neighborhood. Wishes raise it, Fears lower it. It gates missions, dialogue and endings. | One number per district plus authored branches |
| **Waivers** | A few per season. Each suspends one local rule in one neighborhood for a limited time, helping one group and irritating another. | Authored rule toggles, not a rules engine |
| **Scandal** | Rises with shortcuts and lies. High Scandal brings reporters, FOIA requests and process servers who chase Ren. Dee lowers it. | Chase logic without violence or a wanted-level system |
| **Calendar** | Twelve months, four seasons. Festivals, weather and skeleton clues change by date. | Authored events keyed to a date counter |
| **Hearing minigame** | Public comment, points of order and the "motion to table" sequence. The room, the clock and the record create pressure. | Dialogue and a small state machine, not a debate simulator |
| **Lanyard access** | Ren enters offices and sites without a fight; some doors need a Point of Order. | Door flags on existing buildings |

## Districts and ordinances

Each neighborhood has its own ordinance that changes the rules of play: noise limits in the Fan, a heavy-truck curfew in Church Hill, and equivalents elsewhere. Whoever enforces the ordinance (inspectors, neighbors or Pike's board) gives the player a reason to learn the map. This replaces the old city–county enforcement handoff.

**Do not** turn this into a rules engine. Ordinance effects are authored toggles with named enforcers, not simulated law.

## Movement and vehicles

Gladys the kei truck is the base vehicle. Other verbs appear only where they pay off: a cargo bike in VCU and Carytown, a pickup in Southside, a raft on the river, a flatbed for the house move and plain walking in Jackson Ward.

Three upgrades unlock in Winter and Spring, each through a relationship and each changing how neighborhoods read Ren:

| Vehicle | Inspiration | Unlock | Perks | Trade-off |
| --- | --- | --- | --- | --- |
| Gladys | Kei truck | Start | Narrow, beloved, always the right bed | Slow, small |
| Pickup | 2006 Subaru Outback-based | Marcus's old truck after his Winter beat | Ice and flood-edge roads; medium bed; small Trust bonus | Wet-dog smell; slow to impress Downtown |
| Hybrid hatchback | Prius | June's uncle's car after her Spring beat | Silent porch approach; carries the staff; Trust in VCU and transit | Truck-Nutz scorn; no hauling |
| Electric luxury truck | Rivian-style | Tate's gift after the Ledger | Large bed, fast, quiet; Trust Downtown and Museum District | Scandal rises faster; Tate's ledger line; charging stops |

Each vehicle is a reskin of the same driving model with different cargo, speed and noise numbers plus a small set of Trust modifiers. In-game names are fictional parodies; placeholder names can be finalized later. Accepting the electric truck is a story consequence: it makes Tate's Summer offer harder to refuse.

## Trust, promises and endings

- Trust is per neighborhood, 0–100. Thresholds are tuning data, not approved numbers.
- Granting a Wish raises Trust in that neighborhood and may trigger a Fear elsewhere.
- Promises made in The Compromise Map are kept as flags; breaking one lowers Trust and raises Scandal.
- At least eight neighborhoods signing the map unlocks **The Annoyed Utopia**. **The Showpiece** comes from accepting Tate's offer. **The Expiration** is the lapse. **The Unadjourned** needs the Committee's ordinance and veto.
- Every ending carries a short epilogue per neighborhood, so different Trust choices produce a different city.

## Scandal and chases

Scandal is a meter, not a wanted level. It rises when Ren takes shortcuts or lies, and high Scandal brings named pressures: reporters asking questions, FOIA requests and process servers. Dee Fairweather can lower it faster by spinning failures into headlines, at the cost of her own arc about telling the truth on air.

Chases are non-violent: vehicles, foot pursuit and paperwork, never firearms. Keep the escalation readable and avoid trapping the player in an unwinnable loop.

## Set-piece implementation limits

**The Donor Retreat:** an authored river spline, a wave shader and buoyancy points on the raft. The wave stays behind the raft; staying ahead is the challenge. No fluid simulation. A failed button press sets a persistent flooded-Shockoe flag that changes Wishes, Fears and routes.

**Miss Birdie's House:** an authored boss sequence with named filing attacks and growing phases, plus a flatbed driving mission for the third path. No procedural litigation. The derailment is never shown; it appears as a news ticker.

**The Craving:** a few machine slots per neighborhood with a removed flag; the mission picks the nearest machine still standing, and the hospital machine is guaranteed. No combat; restaurants are hazards, not enemies. The curse and the moralizers are the joke, never the people using the machines.

## State model

Per campaign, at minimum:

- `date` (month/season) and the current act.
- `trust[neighborhood]` (0–100), `promises[neighborhood]`, `fears_triggered[]`.
- `scandal` and its named thresholds.
- `waivers[]`: neighborhood, rule, expiry, helped group, irritated group.
- `vehicles` unlocked and the active one.
- `flags`: flooded districts, ledger exposed/used, Committee tier, veto available/used, Tate deal state.
- `staff_beats[]` and staff arc state.

Values and thresholds remain unapproved until the creator sets them. Do not ship inferred numbers as canon.

## De-scopes

- **No firearms or cover shooting.** Non-violent comedy and vehicle mishaps only.
- **No full stealth or infiltration system.** Lanyard access and authored door flags replace it.
- **No city-builder, building placement or resource simulation.** Trust is one number per district.
- **No fluid simulation.** The flood is an authored spline and shader.
- **No rules engine.** Waivers and ordinances are authored toggles.
- **No multiple vehicle controllers.** Vehicles reskin one arcade model.
- **No long crime-mission ladder.** Nineteen authored set pieces.
- **No voice acting.** Text with distinct portraits and sound effects for the first release.

## Retained development: the Godot Work Order core

The previous direction's engine-free Godot core remains verified and is kept as the **errand and movement layer**, not as the story layer. Its `deliver`, `tow`, `block`, `stripe`, `patch`, `swap` and `tail` drivers map to market-day deliveries, parking disputes, rallies, bike-lane markings, ice and flood recovery, event staging and the flatbed house move. Its campaign ledger, district Strain and compliance tier are reusable state containers, but their names and consequences belong to the old plot.

The seven mission files in `godot/gameplay_core/missions/` are **prototypes from the Mara Bell direction** until the Pilot mission catalog is authored. The mission contract and its tests still pass because they describe that prototype; do not present them as Pilot content. Re-authoring mission data and the surface vocabulary is a separate change with its own guards and tests.

## Open approvals

Carried from the source: institutional authority for the protagonist; the Standing Committee's role; the mission count; four endings versus Trust-only epilogues; and who has final say on Jackson Ward and Shockoe Bottom. Trust thresholds, Waiver counts, Scandal rates, vehicle stats and ending conditions are tuning data until approved.
