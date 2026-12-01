# Portable Work Orders against The Pilot's campaign ledger

R-GD-01: compare the engine-free Work Order lifecycle with the playable campaign, keep The Pilot authoritative, and pin the mapping with fixtures for saved choice, repeat interaction and relaunch.

## What stays authoritative

- **The Pilot.** `godot/station_trial/pilot_campaign.gd` owns Ren Marlowe's campaign: a `ConfigFile` under the profile path, section `pilot/state`, `VERSION = 4`, a full `valid()` schema, atomic `persist()` (temporary file + rename) and `reload()` on construction. Nothing in this card changes that file, its version or its fields.
- **The portable core.** `RVACampaignState` and `RVAWorkOrder` in `godot/gameplay_core/` stay engine-free fixtures. They have no save file and no shipped content; the mapping fixtures are the only place the two rule sets are compared.

## Mapping

| Behaviour | Portable core | Pilot ledger |
| --- | --- | --- |
| Saved choice | `chosen_method`, `progress_m`, `pieces` in `to_dict()`; the caller decides when to keep it | `data.outcome` (`keep`/`close`), `opening.first` (`character`/`affordable`) and the tour fields, written by `persist()` on every action |
| Repeat interaction | `begin()` refuses a resolved mission and `file()` refuses a second filing; `apply_outcome()` refuses a duplicate mission ID | `act()` refuses any duplicate `events` key ("Already entered in the local record"); `commit_outcome()` returns true when the same bay outcome is re-applied; `listen()` returns true when a contact was already heard |
| Relaunch | the caller creates fresh objects, restores the campaign dict first, then the order dict; a resolved job is not reoffered | `_init()` → `reload()` validates the stored dict before use; `pilot_profiles` lists compatible profiles and the session menu reloads the world |

Two differences matter when wiring the two together:

1. **Refusal versus idempotent success.** The Pilot reports a repeated action that awards nothing as success (`commit_outcome` on the same outcome, `listen` on a heard contact), while the portable API returns `false` for a duplicate filing. Both prevent double counting; the fixtures assert the portable refusal because its boolean means "this call applied" rather than "the record already agrees".
2. **Phases versus event keys.** The portable order carries explicit phases (`IDLE … COMPLETE → FILED`). The Pilot has no filed phase: a completed local choice is an event key plus the stored `outcome`/`opening.stage`. Mapping a portable filing onto the Pilot means writing an event, not a phase.

No arithmetic equivalence is claimed: the portable ledger counts helped/harmed households, Collateral, compliance tier and per-district Strain, while the Pilot tracks per-district Trust, Scandal, Waivers and the month.

## Fixtures

`godot/gameplay_core/tests/fixtures/pilot_mapping_cases.json` is loaded by `tests/run_cases.gd` alongside the session cases. The runner gained one operation, `relaunch`, which mirrors the Pilot profile load: build fresh instances, restore the campaign dict, and reattach an order only when its mission is not already resolved.

| Case | What it pins |
| --- | --- |
| `mapping_saved_choice_survives_relaunch` | The chosen method, progress and stripe pieces survive a relaunch; the resumed order finishes and files exactly once. |
| `mapping_repeat_interaction_is_refused_after_relaunch` | After a relaunch, the resolved job is not reoffered: `begin` and `file` return false and the totals do not move. |
| `mapping_relaunch_keeps_district_totals` | A relaunch restores compliance tier, district Strain and household totals, not just the active order. |

Run them with the rest of the suite:

```sh
godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd
godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd
```

Remote result: `run_cases.gd` 156 checks / 0 failures, `run_systems.gd` 267 checks / 0 failures on Godot 4.7.2.

## Not verified here

- The fixtures replay the Pilot's documented rules against the portable core. They do not execute `pilot_campaign.gd`, write a real profile or load the playable scene.
- Owner machine: save a choice in a packaged profile, quit, relaunch, repeat the interaction and confirm no second award, using the version-4 save.
- Adapter wiring into the playable scene remains R-GD-05.
