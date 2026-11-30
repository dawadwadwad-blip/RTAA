# RVA: The Pilot — campaign plan

Working direction from the creator's Nov 25, 2026 *The Pilot: An Alternative Direction for RVA*. The [story contract](RVA_V2_STORY.md) carries the cast, neighborhoods and tone; the [mission beats](RVA_Mission_Beats.md) carry all nineteen missions and the side activities; the [gameplay contract](RVA_V2_GAMEPLAY.md) states the intended systems. See the [architecture manifest](../ARCHITECTURE_MANIFEST.md) for the map and engine plan.

## Premise

Ren Marlowe returns to Richmond after a "synergy realignment" layoff and is handed the Utopia Pilot Program: a twelve-month charter to prove the city can be improved without anyone losing their home, parking spot or porch. Ren has a lanyard, a clipboard, a charter nobody has read, a one-dollar budget and a borrowed kei truck named Gladys. Every neighborhood wants a different utopia. At Charter Day, City Council votes on whether to make the Pilot permanent, and the player's Compromise Map decides what they are voting on.

At the midpoint Ren learns the Pilot was designed to fail: the mayor's office wanted a visible effort it could cancel, and funder Winslow Tate wanted a clean excuse to take over. The player can accept that script or break it.

## The loop

Receive a neighborhood's Wish and Fear → scout the block and the people → choose what to promise, waive or refuse → execute the errand, event or conversation → survive the public meeting → update Trust, Scandal and the world state → carry the compromise into the next neighborhood.

The Pilot deliberately swaps the previous plan's expensive verbs for cheaper, funnier ones: listening, brokering, running events, driving errands and surviving hearings, with authored chases and set pieces supplying the action.

## Five systems

None of them is a city-builder or a resource simulation. Each is a number or a toggle with authored consequences.

| System | What it does | Why it is cheap |
| --- | --- | --- |
| **Neighborhood Trust** | A 0–100 score per neighborhood, raised by granting Wishes and lowered by triggering Fears; sets which missions and endings are open | One number per district plus authored dialogue branches |
| **Waivers** | A few per season; each suspends one local rule in one neighborhood for a limited time, helping one group and irritating another | A small set of authored rule toggles, not a rules engine |
| **Scandal meter** | Rises with shortcuts and lies; high levels bring reporters, FOIA requests and process servers who chase Ren; the press aide lowers it | Reuses chase logic without violence or a wanted-level system |
| **Calendar** | Twelve months, four seasons; festivals, weather and skeleton clues change by date | Authored events keyed to a date counter |
| **Movement variety** | Gladys is the base vehicle; other verbs appear only where they pay off | A few arcade controllers and authored routes |

Supporting rules:

- **Districts replace the city–county boundary.** Each neighborhood has its own ordinance that changes the rules of play, such as noise limits in the Fan or a heavy-truck curfew in Church Hill. Whoever enforces that ordinance (inspectors, neighbors or Pike's board) gives the player a reason to learn the map.
- **Lanyard access.** Ren walks into offices and sites without a fight; certain doors need a Point of Order. Door flags on existing buildings, not a stealth system.
- **Staff perks.** June reveals dialogue options, Marcus warns before set pieces and Dee lowers Scandal. Staff beats are authored conversations, not a management sim.

## Calendar and acts

| Season | Act | Missions | Gate that changes the world |
| --- | --- | --- | --- |
| **Autumn** | I | 1–5 | The Pilot is staffed, first Trust levels exist, Tate makes contact |
| **Winter** | II | 6–11 | The Ledger reveal: the Pilot was designed to fail |
| **Spring** | III | 12–16 | The flood and the Committee's Point of Order change the world state |
| **Summer** | IV | 17–19 | Compromise Map, Tate's Offer and the Charter Day vote |

Spring holds both flagship set pieces: Miss Birdie's House and the Donor Retreat. The Charter Day vote closes Summer.

## Neighborhoods

Every neighborhood has a Wish, a Fear and a Hypocrite, and the player cannot satisfy every Wish without setting off someone's Fear. The full table is in the [story contract](RVA_V2_STORY.md#neighborhoods-wish-fear-hypocrite). Ten neighborhoods plus Belle Isle and the James:

Church Hill, Shockoe Bottom, Downtown, Jackson Ward, VCU and Monroe Park, The Fan, Museum District, Carytown, Scott's Addition, Manchester, and Belle Isle and the James.

Each has one signature verb, so the map plays differently rather than reskinning the same street:

- **Church Hill:** steep-street driving, stoop conversations.
- **Shockoe Bottom:** rail crossings, market-day deliveries.
- **Downtown:** hearings, lobbying, building access.
- **Jackson Ward:** listening walks, oral histories.
- **VCU and Monroe Park:** crowd events, scooter and bike chases.
- **The Fan:** porch diplomacy, disguise and bluff.
- **Museum District:** galas, art-handling errands.
- **Carytown:** delivery relays, crowd navigation.
- **Scott's Addition:** forklifts, construction sites.
- **Manchester:** floodgates, bridges, river crossings.
- **Belle Isle and the James:** rafting, rock hopping.

## Staff and recurring characters

June Castellanos, Marcus Thibodeaux and Dee Fairweather are the staff, each with a perk and a personal arc. Winslow Tate, Lenora Pike, Miss Birdie Haskell, Garrett Ames, the Standing Committee and Citizens for Personal Responsibility carry the institutions. Roles and arcs are in the [story contract](RVA_V2_STORY.md#protagonist-and-staff).

## Mission slate

Nineteen main missions target about six to eight hours, with side missions and the skeleton hunt filling the rest. The count is smaller than the original thirty on purpose: each mission is a set piece with a choice, not a fetch quest.

The sequence, season by season:

| Season | Missions |
| --- | --- |
| Autumn | 1 Day One, Kei Truck · 2 The Skeleton on Hanover · 3 Listening Tour · 4 Block Party Permit · 5 Folk Festival Fixer |
| Winter | 6 Ice on the Hill · 7 Public Comment · 8 The Bike Lane Behind the Parking Lane · 9 The Parking Rally · 10 Rezoning at Scott's Addition · 11 The Ledger |
| Spring | 12 Miss Birdie's House · 13 Jackson Ward Listening Walk · 14 The Donor Retreat · 15 After the Water · 16 Point of Order |
| Summer | 17 The Compromise Map · 18 Tate's Offer · 19 Charter Day |

Side activities: the skeleton hunt, cargo-bike courier runs, Belle Isle rescues, tow-truck mediation, neighbor visits, the thrash-band permit and The Craving. Full beats are in the [mission outline](RVA_Mission_Beats.md).

## Movement and vehicles

Gladys the kei truck is the base vehicle: slow, sturdy, beloved, with a flatbed that is somehow always the right size. Each upgrade unlocks through a relationship and changes how neighborhoods read Ren.

| Vehicle | Inspiration | Unlock | Perks | Trade-off |
| --- | --- | --- | --- | --- |
| **Gladys**, kei truck | Tiny secondhand import | Start | Fits narrow streets, always the right bed, beloved | Slow, small |
| **Pickup** | 2006 Subaru Outback-based | Marcus's old truck, after his personal beat in Winter | Handles ice and flood-edge roads; medium bed; Subaru drivers wave and give a small Trust bonus | Smells like wet dog; slow to impress Downtown |
| **Hybrid hatchback** | Prius | June's uncle's car, after her arc beat in Spring | Silent approach for porch diplomacy; carries the whole staff; raises Trust in VCU and the transit crowd | Truck-Nutz scorn; tiny cargo space, so no hauling |
| **Electric luxury truck** | Rivian-style pickup | Tate's gift after the Ledger reveal | Large bed, fast, quiet; raises Trust Downtown and in the Museum District | Scandal rises faster, Tate adds a line to his ledger about Ren, charging stops interrupt the route |

Each vehicle is a reskin of the same driving model with different cargo, speed and noise numbers plus a small set of Trust modifiers. The Rivian-style gift carries a story consequence, not just a stat: accepting it makes Tate's offer in Summer harder to refuse. In-game names are fictional parodies of the real brands. The truck jokes land best at the garage, where each vehicle gets a short customer review from the staff.

## Set pieces and side missions

- **The Donor Retreat (flood raft):** ride the surge to the Manchester floodgates with the wave behind the raft; rescuing a drifting coworker costs seconds; a late button press leaves Shockoe Bottom flooded for the rest of the game.
- **Miss Birdie's House (eminent domain):** condemn, refuse or move the entire house on a flatbed; the lawsuit boss fight grows from a short assessment to a many-thousand-page impact statement.
- **The Craving:** a vending-machine dash across Bichmond after Public Comment, with Gluttony as a cartoon curse and the Citizens as the obstacle.
- **Side missions:** skeleton hunt, courier runs, Belle Isle rescues, tow-truck mediation, neighbor visits, the thrash-band permit.

## Endings

The ending is computed from neighborhood Trust and the Charter Day choice: **The Annoyed Utopia** (at least eight neighborhoods sign, nobody displaced), **The Showpiece** (accept Tate's offer), **The Expiration** (the Pilot lapses) and **The Unadjourned** (use the Committee's old ordinance and veto). Each comes with a short epilogue per neighborhood. Conditions are in the [story contract](RVA_V2_STORY.md#endings).

## Production plan

| Phase | Build | Exit test |
| --- | --- | --- |
| 1 | Vertical slice: Church Hill only — Gladys, Miss Birdie, one Wish and Fear, one hearing minigame | A stranger plays twenty minutes and laughs twice |
| 2 | Systems: Trust, Waivers, Scandal meter, calendar and staff | Two neighborhoods play differently from one another |
| 3 | Autumn and Winter: missions 1–11 and the first Committee sequences | Playable from Day One to the Ledger reveal |
| 4 | Spring set pieces: Miss Birdie's House, Jackson Ward walk, Donor Retreat, After the Water | Flood changes the world state correctly |
| 5 | Summer and endings: Compromise Map, Tate's Offer, Charter Day, epilogues | All four endings reachable |
| 6 | World expansion: remaining neighborhoods and side missions | Each neighborhood has a Wish, Fear, Hypocrite and one verb |

Engine and content constraints are unchanged: Godot 4 with GDScript, procedural Richmond world generation, real OpenStreetMap and LiDAR terrain, free and open-source assets, a late-PS2 to early-PS3 graphical target, and a $0 budget beyond the existing subscription and hardware.

## What this plan does not need

Fine-grained vehicle physics beyond a few arcade controllers. A fluid simulation, a rules engine or building placement. Combat beyond the two authored boss and chase sequences. Voice acting: text with distinct portraits and sound effects is enough for a first release. Multiple vehicle controllers: the vehicles are reskins. Stealth and infiltration systems: the lanyard and the Waiver replace them. A long crime-mission ladder.

## Retained development: the Godot Work Order core

The previous direction's engine-free Godot core still verifies headlessly and is kept as the **errand and movement layer** under the new systems. It is not the campaign's story layer, and its seven mission files are prototypes from the Mara Bell plot until the Pilot mission catalog is authored.

| Built verb | Reuse under The Pilot |
| --- | --- |
| `deliver` | Market-day deliveries in Shockoe, courier relays in Carytown, ice-storm supplies in Church Hill, festival logistics Downtown |
| `tow` | Parking disputes and the Parking Rally, stranded vehicles, the flatbed house move |
| `block` | Street events, the parking rally, festival routes, flood closures |
| `stripe` | Bike-lane and parking markings, event routes, road rules the hearings argue about |
| `patch` | Marcus's street project, ice damage and post-flood recovery |
| `swap` | Event staging, sign and marker changes for hearings |
| `tail` | Escorting the flatbed house move, convoys and tour routes |

The campaign ledger, district Strain and compliance tier in that core are reusable state containers, but their names and consequences come from the old plot. Re-authoring missions and the surface vocabulary is a separate, deliberate change; do not rename the built code by search-and-replace.

## Open approvals

Carried from the source document: institutional authority for the protagonist, the Standing Committee's role, the final mission count, whether four endings or Trust-only epilogues, and who has final say on Jackson Ward and Shockoe Bottom. Trust thresholds, Waiver counts, Scandal rates and ending conditions remain tuning data until the creator approves values. The [gameplay contract](RVA_V2_GAMEPLAY.md) records which values are placeholders.
