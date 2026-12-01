# Portable Autumn campaign (fixture)

**Status:** implemented and verified headlessly; merged into `main` at `ff2da73` (PR #31). Production integration and any visual/owner-machine verification remain pending. This is a portable gameplay fixture, not the Richmond build.

## What this is, and is not

- It is the five-mission Autumn campaign — Day One → Skeleton on Hanover → Listening Tour → Block Party Permit → Folk Festival Fixer — playable from the beginning through Tate's donor reception with genuine progression.
- It lives in the existing fixture project [`godot/gameplay_core`](../godot/gameplay_core/project.godot), reusing that project's JSON loader and headless test conventions. No second game architecture, no second quality harness.
- It does **not** load the production Richmond scene, does **not** write The Pilot's production version-4 save, and does **not** modify `godot/station_trial/pilot_campaign.gd`. The Franklin prologue and the two-neighborhood covenant are untouched.
- Church Hill and Shockoe reuse their production names and canon. **Hanover/The Fan, Carytown and the Festival Grounds are explicitly synthetic fixtures** with simple geometry. No geographic expansion is authorized by this work.

## Files

| File | Purpose |
| --- | --- |
| [`autumn/autumn_campaign.json`](../godot/gameplay_core/autumn/autumn_campaign.json) | Authored missions, objectives, interactions, dialogue choices, effects, diplomacy data, clues and the public-comment challenges. Marked `PROVISIONAL PROTOTYPE`. |
| [`autumn/rva_autumn_campaign.gd`](../godot/gameplay_core/autumn/rva_autumn_campaign.gd) | `RVAAutumnCampaign` state machine: availability, start/interact/choose/finish, once-only objectives and choices, requirement checks, effect clamps, journal, calendar, versioned save/migrate/validate. |
| [`autumn/autumn_trial.gd`](../godot/gameplay_core/autumn/autumn_trial.gd), [`autumn_trial.tscn`](../godot/gameplay_core/autumn/autumn_trial.tscn) | Interactive trial scene: synthetic plaza, walkable Ren, one pedestal per active interaction, dialogue/choice panels, journal, calendar, hearing panel, save/continue/menu. |
| [`autumn/public_comment.gd`](../godot/gameplay_core/autumn/public_comment.gd) | `RVAPublicComment`: seeded public-comment minigame with evidence/testimony variants, response effects, one Point of Order, transcript and save validation. |
| [`autumn/presentation.gd`](../godot/gameplay_core/autumn/presentation.gd) | Configurable screen-print palette, paper/stamp style boxes and ink label helper. Presentation tokens only; no production art pipeline touched. |
| [`tests/run_autumn.gd`](../godot/gameplay_core/tests/run_autumn.gd) | Deterministic campaign playtester: three full routes plus boundary/save/recovery checks and a compact JSON report. |
| [`tests/run_autumn_trial.gd`](../godot/gameplay_core/tests/run_autumn_trial.gd) | Headless scene test: real Input actions, interaction range, choices through the same handler the buttons use, receipt/next, save/continue, and A2–A4 played through all three hearing rounds answered by pressing their buttons, including the Point of Order. It also fails when any interaction node in the campaign has no pedestal asset. |
| [`tools/quality_gate.py`](../tools/quality_gate.py) | New `campaign` gate runs both suites and rejects a report with zero checks or any failure. |

## Missions

All prerequisites are data (`requires_missions`); the engine refuses a mission whose predecessor has no receipt.

| ID | Mission | District | Requires | Interactions and choices |
| --- | --- | --- | --- | --- |
| A1 | Day One, Kei Truck | Church Hill | — | Meet Birdie, inspect battery, collect cables, jump-start (single choice), first porch (`character` / `affordable`), deliver parcel. Six required objectives. |
| A2 | The Skeleton on Hanover | The Fan (synthetic fixture) | A1 | Walk Hanover, examine meeting pose, examine calendar prop, read the ordinance marginal note, ask the neighbor (**optional**), decide `investigate` / `decline`. Five required objectives. |
| A3 | Listening Tour | Church Hill | A2 | Church Hill and Shockoe each get wish → fear → compromise, then a post-covenant return visit. Compromises: `porch_care` / `clear_forecourt` and `delivery_plan` / `walking_access`. Eight required objectives. |
| A4 | Block Party Permit | Carytown (synthetic fixture) | A3 | Request, resident, shop owner, noise rule, three public-comment rounds, decide `approve` / `waiver` / `deny`, observe the consequence. Nine required objectives. |
| A5 | Folk Festival Fixer | Festival Grounds (synthetic fixture) | A4 | Deliver equipment, resolve access (`vendors` / `neighbors`), recover supplies, hear the vendor, attend the reception, answer Tate `accept` / `refuse`. Six required objectives. Completing it sets month 3 (December), season Winter and `autumn_complete`. |

Persistent effects are authored data: Trust deltas per district, Scandal, Waivers, flags (`first_porch`, `skeleton_investigation`, `point_available` / `point_used`, `permit_approved` / `permit_denied`, `tate_funding`, `showpiece`, `autumn_complete`) and journal entries. Trust starts at 50 and clamps, scandal at 0–10, two Waivers per campaign; a Waiver sets expiry to month + 1.

## Progression, calendar and save

- **Availability** is the first uncompleted mission whose prerequisites have receipts. There is no manual state injection in ordinary play; the playtest that proves the full run starts at A1 and files real receipts.
- **Once-only**: an interaction records its objective and cannot be replayed; a choice records once and a repeat is refused. Filing a mission receipt requires every required objective.
- **Calendar**: September (month 0) at start; A5 moves to December/Winter. `calendar()` reports month name, season, Waivers, expiry, active state and the last milestone.
- **Save**: `user://autumn_trial.cfg`, `ConfigFile` section `autumn`, a `schema = "rva-autumn-save/1"` record with version 1, validated and clamped on load. Version 0 records migrate; future versions and corrupt records are rejected without overwriting the running state. A failed write reports the error rather than claiming success. The production Pilot save is a different file and format.

## Public-comment minigame

Three authored Carytown challenges (`pc_ordinance`, `pc_curfew`, `pc_record`) with per-round evidence and testimony variants. A seed chooses the variants and shuffles responses; the same seed reproduces a round exactly and different seeds vary it. Responses apply Trust and Scandal to the session ledger and map to the campaign's authored hearing choice (`cite`, `promise`, `curfew`, `dismiss`, `review`, `point`). A Point of Order is offered only when the campaign flag allows it, only once per session, and only on the record challenge where the campaign has a matching choice. The trial opens this panel from the three `a4_hearing_*` pedestals, and only after the campaign's own mission, prerequisite and once-only checks pass; a scene test answers a round by pressing the panel button so the signal wiring and `_answer_hearing` handler are what record the response and its mapped campaign choice. Effects are **provisional authored values for creative review**, not policy.

## Play the trial

```sh
godot --path godot/gameplay_core            # main scene is the trial
```

WASD move, `Q` interact, `1`–`4` choose, `F` file receipt, `N` start the next mission, `J` journal, `C` calendar, `F5` save, `F10` menu. A failed Q keypress (nothing in range) or a repeat interaction reports the refusal instead of changing state.

The trial uses a flat plaza with labelled pedestals, not neighborhood geometry. It has **not been visually reviewed**: this environment has no display or GPU, and no screenshot or art claim is made.

## Verify

```sh
godot --headless --path godot/gameplay_core --script res://tests/run_autumn.gd
godot --headless --path godot/gameplay_core --script res://tests/run_autumn_trial.gd
python tools/quality_gate.py --gate campaign
python tools/quality_gate.py                # remote profile: assets, fixtures, campaign, geo
```

Actual results on `main` at `ff2da73`:

| Check | Result |
| --- | --- |
| `run_autumn.gd` | exit 0 — **250 checks, 0 failures**; report at `outputs/autumn_campaign/report.json` |
| `run_autumn_trial.gd` | exit 0 — **101 checks, 0 failures** (includes the pedestal-art coverage guard) |
| `python tools/quality_gate.py` | exit 0 — assets, fixtures, campaign, geo all `passed` |
| `test_quality_gate.py` | OK |

The playtest report contains, per route: missions started/completed in order, per-mission objective results, choices, Trust with deltas from 50, Scandal, funding decision, skeleton participation, permit decision, persistent flags, calendar, journal count. It also records `acceptance` (five missions in order, alternative route, funding both ways, Waiver spent and expiring, optional skeleton visit, save/continue, invalid skips refused, duplicate rewards prevented), `recovery` (boundary checks, save/reload, partial mission restore, corrupt/future rejection, v0 migration) and a `public_comment` summary. The three routes exercise approve/investigate/accept, deny/decline/refuse and a Waiver path.

## Integration instructions for the owner machine (Codex)

1. Keep `godot/station_trial/pilot_campaign.gd` and its version-4 profile authoritative. Do **not** copy the fixture save over the production profile; use an adapter or a separate file.
2. Add `godot/gameplay_core/autumn/` to the playable project (or keep the fixture project as a subproject) and load `RVAAutumnCampaign` with the JSON definition through the existing catalog loader.
3. Map each authored interaction id (`a1_*` … `a5_*`) to the corresponding production NPC trigger or set piece. Replace synthetic pedestals with the real locations; A2/A4/A5 stay at synthetic stand-ins until their maps exist. Do not add geography.
4. Route production dialogue choices through `campaign.interact(interaction_id, choice_id)` so effects, once-only rules and the journal stay in one authority. File receipts with `campaign.finish(mission_id)`.
5. Decide the production save relationship deliberately — mirror the engagement flags into the v4 profile, or keep the Autumn record beside it. If mirrored, write a migration test before shipping.
6. Repeat the commands above plus the owner-machine local gates after integration. The real Richmond campaign is **not** claimed playable until that run verifies movement, dialogue, save/recovery and the two-signature covenant.

## Provisional decisions and remaining work

- A5 festival staging is an authored prototype requiring creative review; the story does not specify the set piece.
- Trust/Scandal effect sizes and the hearing's comedy are provisional; change them in data, not code.
- The screen-print tokens are unverified beside the production facade work and must not be treated as approved art direction.
- Winter progression stops at the A5 receipt and funding flag, as documented; it is not implemented.
- Not covered by this work: production scene adapter (R-AU-02), visual review, packaged Windows verification, GIS/facade evidence.
