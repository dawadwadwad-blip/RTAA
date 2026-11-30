# RVA: The Pilot — Narrative and World Contract

**Status:** Working direction adopted from the creator's Nov 25, 2026 document *The Pilot: An Alternative Direction for RVA*. It replaces the Mara Bell plot wherever the two conflict. The Nov 18 handoff remains the source of the map, GIS and Godot pipeline work. This is a design contract, not a claim that the game is implemented or played. Companion documents: [Gameplay contract](RVA_V2_GAMEPLAY.md), [Campaign plan](RVA_Campaign.md), [Mission beats](RVA_Mission_Beats.md), [Architecture manifest](../ARCHITECTURE_MANIFEST.md).

## Pitch and thesis

**Pitch.** An open-world comedy in which Ren Marlowe has one year, a kei truck and a one-dollar budget to build a utopia in Richmond, and every neighborhood defines utopia differently.

**Core loop.** Drive and walk a real-scale Richmond, hear what each neighborhood wants and fears, broker compromises, and survive the public meetings that follow.

**Thesis.** The only workable utopia is the one where everyone is a little annoyed and nobody is displaced.

**Goal.** Arrive at the Charter Day vote with a Compromise Map enough neighborhoods will sign.

**Hidden truth, revealed at the midpoint.** The Pilot was designed to fail. The mayor's office wanted a visible effort it could cancel; a funder named Winslow Tate wanted a clean excuse to take over. The player can accept that script or break it.

**Carried over from the previous direction:** the Richmond map, Winslow Tate, Lenora Pike, the Standing Committee, the "civic life as epic drama" humor, and both set pieces already designed (the flood raft and the eminent-domain trolley problem).

**Dropped:** the forged work order, the tax lien, the crime escalation ladder, and infrastructure sabotage as the core verb.

## Rules of the satire

1. Every group has a real grievance. The joke is on its method, never on its existence.
2. The punchline is always specific: a named street, a real kind of meeting, a precise petty rule.
3. The player is a target too. Every shortcut the Pilot takes is the same kind of shortcut they mock.
4. Jackson Ward and Shockoe Bottom are handled sincerely. They anchor the game's emotional weight.
5. Real organizations and brands get fictional names.

## The city's name: Bichmond

In the game the city is called **Bichmond**, pronounced "Bickmond." The document and the rest of this repository use Richmond for the real place. Outsiders, tourists, consultants and the occasional teenager say it as "Bitchmond," in jest or ignorance; locals correct them, wearily.

- **Lenora Pike** corrects people with weary precision.
- **Tate's slide deck** prints the wrong version as a typo his team has since adopted as branding.
- **Text first.** The joke runs through captions, such as a line that starts "Bitch-" and self-corrects to "Bick-" with a bleep or a strikethrough.
- **Loading screens:** "Welcome to Bichmond. Say it right."
- **Stays real:** neighborhoods, streets and landmarks keep their real names. Only the city's name changes, and RVA remains the locals' shorthand.

Open decisions: how often the joke runs, how platform content guidance treats mild language, and whether the title becomes *Bichmond: The Pilot*.

## Protagonist and staff

**Ren Marlowe (working name)** is a Richmond native turned management consultant, laid off after a "synergy realignment," who returns home to run the Pilot.

- **Want:** keep the job, pay rent, and avoid becoming the person blamed when the Pilot fails.
- **Need:** stand for something specific instead of agreeing with whoever spoke last.
- **Flaw:** a reflexive people-pleaser who says "let's circle back" in a crisis. It is a running gag and the source of most of Ren's bad deals.
- **Authority:** a lanyard, a clipboard and a charter nobody has read. Ren can enter offices, meetings and job sites closed to everyone else. This replaces Mara's hi-vis stealth.
- **Waivers:** a few per season, each suspending one local rule inside one neighborhood for a limited time. Every Waiver helps someone and irritates someone else.

| Staff member | Role | Perk | Personal arc |
| --- | --- | --- | --- |
| **June Castellanos** | Intern, recent VCU graduate | Knows every landlord and bike lane; reveals hidden dialogue options in VCU and Broad Street | Learns whether to stay in Richmond or leave for a bigger city |
| **Marcus Thibodeaux** | Retired city engineer, part-time | Knows which pipes, bridges and rail spurs will fail; warns before set pieces | Wants one project of his built before he fully retires |
| **Dee Fairweather** | Press aide, former TV reporter | Lowers the Scandal meter faster; spins failures into headlines | Must decide whether to tell the truth about the Pilot on air |

**Gladys**, the kei truck, is the first vehicle and a companion: a tiny, secondhand import with a flatbed that is somehow always the right size, driven among Richmond's full-size pickups. She is slow, sturdy and beloved, and the player can upgrade or replace her as the year goes on.

## Recurring characters and institutions

- **Winslow Tate, the funder.** Charming and persuasive. He bankrolls the Pilot and keeps his own ledger of households helped and harmed. His Act 4 offer is the game's strongest temptation: a polished showpiece neighborhood now, at the cost of the rest. His ledger is the rival scoreboard to the player's Compromise Map. Make it auditable: the player can meet people in his "harmed" column.
- **Lenora Pike, chair of the Red-Tape Commission.** She becomes the oversight board that reviews the Pilot. She believes predictable rules protect ordinary people and quietly bends them for people she likes. She starts as an obstacle and ends as the final hearing's moral counterweight.
- **Miss Birdie Haskell, the kind old lady.** She helps Ren on the first day by jump-starting Gladys on a steep Church Hill street and pointing out which porch to knock on. She returns in Act 3 as the owner of the house that stands in the way of the rail connection.
- **The Standing Committee.** A secret society of long-memory residents who display giant yard skeletons. See below.
- **Garrett Ames, mayor's chief of staff.** A smooth, evasive staffer who hands Ren the charter and insists it is a great opportunity. He is the face of the "designed to fail" reveal.
- **Citizens for Personal Responsibility.** A faction that believes free treatment breeds dependency. Its Believer wing is cheerful willpower coaches. Its Means wing unbolts vending machines at dawn and leaves a pamphlet and a participation trophy. Its Hypocrite is the loudest protester, seen at the hospital machine after dark.

## Neighborhoods: Wish, Fear, Hypocrite

Every neighborhood has a Wish it wants granted, a Fear that an obvious fix will trigger, and a Hypocrite who contradicts their own cause. The player cannot satisfy every Wish without setting off someone's Fear, which is where the comedy and the choices come from.

| Neighborhood | Wish | Fear | Hypocrite | Signature verb |
| --- | --- | --- | --- | --- |
| **Church Hill** | Keep its character and views | Becoming a postcard nobody can afford | The preservationist with a glass addition on the back | Steep-street driving, stoop conversations |
| **Shockoe Bottom** | Be remembered honestly and come back to life | Another plan that erases its history | The bar owner who loves "history" on the sign and opposes the memorial lot | Rail crossings, market-day deliveries |
| **Downtown** | A city that lives past lunch | Empty offices and a ghost town after five | The lawyer who demands vibrancy and sues the food truck | Hearings, lobbying, building access |
| **Jackson Ward** | Acknowledgment and repair | Another plan imposed from outside | The consultant who lectures on equity from a commuter car | Listening walks, oral histories |
| **VCU and Monroe Park** | Affordable rent and safe crossings | Being treated as temporary | The student activist whose landlord is a family LLC | Crowd events, scooter and bike chases |
| **The Fan** | Quiet porches and old trees | A big building next door | The "no new buildings" neighbor who lives in a converted triplex | Porch diplomacy, disguise and bluff |
| **Museum District** | Culture, grass and calm | Noise and change on the Boulevard | The donor who wants public space and fences it off | Galas, art-handling errands |
| **Carytown** | Foot traffic and local shops | Rent hikes and chains | The "shop local" owner who leases from the Landlord Club | Delivery relays, crowd navigation |
| **Scott's Addition** | More neighbors for the breweries | Condos complaining about the taprooms | The brewery owner who petitions for housing and fights the taproom ordinance | Forklifts, construction sites |
| **Manchester** | Not being "the other side of the river" | River-view money pushing people out | The longtime resident posting "Keep Manchester Manchester" while selling | Floodgates, bridges, river crossings |
| **Belle Isle and the James** | A wild river everyone can reach | Crowds, litter and flood | The "leave no trace" guide with a motorboat | Rafting, rock hopping |

## The Standing Committee

The Committee is a recurring mystery and a toolkit, never the final villain. It was a municipal committee that was never formally adjourned, so it still holds forgotten procedural powers through old ordinances, easements and an obscure veto.

- **Skeleton calendar.** Poses and costumes change with the civic calendar and point to the ordinance or date that matters. Finding them is the optional collectible hunt.
- **Point of Order.** Each ordinance clue unlocks a one-time power, such as halting a hearing or invalidating a Waiver challenge.
- **Robert's Rules set piece.** A midgame meeting where Ren survives a "motion to table" sequence is more fun than another chase.
- **Three-tier reveal.** Skeletons (Act 1), the ordinance (Act 2), the old survey and the truth about the Pilot's charter (Act 3).
- **Cut:** The Files. It duplicates Tate's and Pike's leverage and muddies the Committee's identity.

## Structure: four seasons, four acts

The campaign runs twelve months with one season per act, and each season ends on a gate that changes the world. Spring holds both flagship set pieces, and the Charter Day vote closes Summer.

| Season | Act | Missions | Gate |
| --- | --- | --- | --- |
| Autumn | I | 1–5 | The Pilot is staffed, the first Trust levels exist, and Tate has made contact |
| Winter | II | 6–11 | The Ledger reveal: the Pilot was designed to fail |
| Spring | III | 12–16 | The flood and the Committee's Point of Order change the world state |
| Summer | IV | 17–19 | Compromise Map, Tate's Offer, and the Charter Day vote |

## Mission slate

Nineteen main missions across four seasons target about six to eight hours, with side missions and the skeleton hunt filling the rest. The count is smaller than the original thirty on purpose: each mission is a set piece with a choice, not a fetch quest.

| # | Season | Mission | Where | What happens | Choice at stake |
| --- | --- | --- | --- | --- | --- |
| 1 | Autumn | Day One, Kei Truck | Church Hill | Ren meets the staff, Gladys and Miss Birdie, who jump-starts the truck | Whose porch you knock on first |
| 2 | Autumn | The Skeleton on Hanover | The Fan | First Committee encounter; Ren learns the skeletons are signaling something | Whether to take the odd clue seriously |
| 3 | Autumn | Listening Tour | Three neighborhoods | Ren hears each Wish and Fear and sets the first Trust levels | Which neighborhood you visit last |
| 4 | Autumn | Block Party Permit | Carytown | The permit mess introduces the public-comment minigame | Approve the party or protect the noise rule |
| 5 | Autumn | Folk Festival Fixer | Downtown | Festival logistics set piece; Tate appears at the donor reception | Take Tate's money or refuse it |
| 6 | Winter | Ice on the Hill | Church Hill | Ice storm; haul salt and supplies on steep streets | Plow the main street or the side streets first |
| 7 | Winter | Public Comment | Downtown | Hearing minigame in front of Pike's board | Fight the rule or work within it |
| 8 | Winter | The Bike Lane Behind the Parking Lane | VCU and Broad | Transit versus car culture, resolved with a ridiculous compromise | Whose complaint to honor first |
| 9 | Winter | The Parking Rally | Southside approach | A pickup convoy blocks a road over parking rules | Negotiate, wait them out or call Pike |
| 10 | Winter | Rezoning at Scott's Addition | Scott's Addition | Density meets the taprooms; first Robert's Rules sequence | Waive the height limit or hold it |
| 11 | Winter | The Ledger | Downtown | Ren finds Tate's ledger and learns the Pilot was designed to fail | Expose it now or use it |
| 12 | Spring | Miss Birdie's House | Church Hill | Eminent-domain trolley problem with the lawsuit boss fight | Condemn, refuse or find a third way |
| 13 | Spring | Jackson Ward Listening Walk | Jackson Ward | A slow, earnest on-foot mission with residents and oral histories | Which stories shape the plan |
| 14 | Spring | The Donor Retreat | Belle Isle and the James | The flood-raft set piece | Rescue coworkers or beat the surge |
| 15 | Spring | After the Water | Citywide | Recovery; flooded districts change their Wishes and Fears | Whom to help first |
| 16 | Spring | Point of Order | The Fan | Major Standing Committee meeting; the truth about the charter | Use the veto or keep it secret |
| 17 | Summer | The Compromise Map | Citywide | Ren pitches neighborhoods one by one | Which promises to make |
| 18 | Summer | Tate's Offer | Downtown | Tate offers a clean showpiece win in exchange for his plan | Accept, bargain or refuse |
| 19 | Summer | Charter Day | Downtown | The final hearing and vote; the ending is calculated | The final statement |

Side missions and activities: skeleton hunt, cargo-bike courier runs, Belle Isle rescues, tow-truck mediation, neighbor visits, the thrash-band permit, and The Craving. Detail lives in the [mission beats](RVA_Mission_Beats.md).

## Set pieces

**The Donor Retreat (flood raft).** A corporate group (a parody of a Richmond-area car or real-estate data company, fictional name) is whitewater rafting for a team retreat when a thousand-year flood surges down the James. The company is one of the Pilot's donors, which is why Ren is on the raft as guest facilitator. Ride the surge to the Manchester floodgates and press the button that closes them. The wave is behind the raft the whole time, like a boulder in a platformer: staying ahead is the challenge, not outrunning a clock. Each coworker has a gag, a synergy meter tracks morale, and grabbing a drifting coworker costs seconds, so every rescue is a small trolley problem that foreshadows the eminent-domain mission. A late button press leaves Shockoe Bottom flooded for the rest of the game, and flooded districts change their Wishes and Fears. Cheap implementation: an authored river spline, a wave shader and buoyancy points on the raft. No fluid simulation.

**Miss Birdie's House (eminent domain).** Miss Birdie helped Ren on day one. Now her house stands on the alignment for a faster rail connection between Main Street Station downtown and the Staples Mill station. Ren holds the final sign-off because the charter says so. A consultant's slide says the current alignment will cause ten deaths over thirty years, with a margin of error so wide the number is almost meaningless; the identifiable victim has been baking Ren cookies. When Ren announces the condemnation, she transforms into a monstrous NIMBY who fires environmental-review lawsuits from a shotgun, with attacks named after real filings and phases that grow from a short assessment to a many-thousand-page impact statement. She is not purely a villain: the house has a history, and the alignment has a better alternative if Ren spends time on it. Three options: condemn the house, refuse the project, or pursue a third path: a driving mission to move the entire house on a flatbed, with its own costs and delays. The derailment, if it happens, is never shown; it appears as a news ticker.

**The Craving (vending-machine side mission).** Ren catches a cartoon curse called Gluttony, and the only cure is a free GLP-1-style dose from a vending machine that Citizens for Personal Responsibility keep removing. It unlocks after Public Comment. Ren's Waiver let the machines go up; the Citizens have started unbolting them. Reach a working machine before the Craving meter fills. The nearest machines are gone and the last reliable one stands outside the hospital across the city. When the meter runs high, aroma tractor beams from trendy restaurants drag Gladys toward the door; small-plates waitlists, a butter flight and a chef's counter are hazards, not enemies. Failure reads "You have been seated": a bloodless cartoon ending where Ren respawns at the last machine and Dee reads the restaurant's review aloud. At the machine, Ren can restock and guard it with a Waiver or negotiate with the group; Trust shifts by neighborhood, rising in access-minded areas and falling in "dependency"-minded ones. Implementation: a few machine slots per neighborhood with a removed flag; the mission picks the nearest machine still standing, and the hospital machine is guaranteed.

The Craving's tone is deliberate: "Gluttony" is the world's word, the machines carry a cheerful "Gluttony: Treated Here" label, and protest signs use the same word as an accusation. It is a curse, not a description of the people using the machines. NPCs who use them are shown with dignity. The machines look identical to naloxone machines, and the Citizens' slogan echoes the familiar "you're just enabling them" argument. No overdose is depicted; the punchlines land on the moralizers and on tasting-menu culture. A flyer at every removed machine is a collectible, headed **"Have you tried willpower?"** with five absurd tips and the line "Paid for by Citizens for Personal Responsibility. Not medical advice. Not responsible for anything." If the player tries the advice, it backfires: coffee makes the Craving meter jitter faster, and "not eating" makes it spike.

## Endings

The ending is computed from neighborhood Trust scores and the player's choices at Charter Day, so it comes from play instead of one late branch. Each ending comes with a short epilogue per neighborhood, so replaying with different Trust choices produces a different city.

| Ending | Condition | Result |
| --- | --- | --- |
| **The Annoyed Utopia** (best) | At least eight neighborhoods sign the Compromise Map, nobody is displaced, everyone grumbles | The Pilot becomes permanent |
| **The Showpiece** | Ren accepts Tate's offer | One beautiful neighborhood thrives, the rest are quietly sacrificed, and Tate's ledger looks excellent |
| **The Expiration** | The Pilot lapses | Richmond goes back to arguing as before, with a bittersweet epilogue of what each neighborhood did alone |
| **The Unadjourned** (secret) | Ren uses the old ordinance and the Standing Committee's veto | The Pilot becomes permanent by procedure alone; it works, to everyone's confusion |

## Tone boundaries and sensitivities

Dark comedy with slapstick props and vehicles, **without firearm combat**. The biggest risks are a social game that stops feeling like an open world and handling Richmond's history carelessly. Jackson Ward and Shockoe Bottom stay sincere, on the main path, with local historians consulted before release. Methods are the target, never ideologies or the existence of a group. The player's own shortcuts are a target too. Fictional names for real companies, groups and officials.

Open questions carried from the source:

1. Is a protagonist with institutional authority acceptable in place of an outsider doing off-books work?
2. Should the Standing Committee remain a recurring mystery, or become a more central faction?
3. Is nineteen main missions about right, or should the first release be smaller still?
4. Does the four-ending structure suit the team, or should endings be simplified to Trust-based epilogues only?
5. Who has final say on how Jackson Ward and Shockoe Bottom are presented?

## Production inheritance

The Pilot keeps the procedural Richmond world generation, the GIS and terrain work, and the Godot 4 target already in this repository. The built [Godot Work Order core](Godot_Work_Order_Core.md) is retained as the movement and errand layer for the new direction; its seven mission files are prototypes from the previous plot until the Pilot mission catalog is authored. See the [gameplay contract](RVA_V2_GAMEPLAY.md) for how the systems map.
