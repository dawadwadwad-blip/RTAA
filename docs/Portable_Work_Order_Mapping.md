# Portable Work Order ↔ Pilot campaign ledger

**Status:** R-GD-01 comparison and mapping fixtures. The Pilot's Ren Marlowe campaign and its `user://franklin_permit.cfg` ConfigFile (`pilot.state`, version 4) remain authoritative. The portable Work Order core is a headless projection; it does not own or rewrite that save.

## Lifecycle comparison

| Pilot ledger | Portable order | Rule |
| --- | --- | --- |
| `opening.stage` `unstarted`–`cables` | none | The Day One opening is Pilot-only. Do not create a portable order before local work is offered. |
| `opening.stage` `started` / `chosen` | `OFFERED` / `LOADED` | The adapter may offer a portable work order once the opening reaches the first porch. The opening stage is not inferred from the portable phase. |
| `tour.districts[].stage` `offered` | `OFFERED` | The chosen `promise` is the Pilot authority. The adapter selects the portable mission and method; the method is not stored in the Pilot save. |
| `tour.districts[].stage` `supplied` | `LOADED` / `WORKING` | `tour.cargo` is the Pilot authority for the carried kit. The portable order may be in progress; it never writes `tour.cargo`. |
| `tour.districts[].stage` `implemented` | `COMPLETE` | Portable objectives met. The Pilot stage remains the authority for the neighborhood. |
| `tour.districts[].stage` `reviewed` | `COMPLETE` / `FILED` | Reviews are Pilot-only. A filed portable order is a projection; `tour.reviews` is not derived from it. |
| `signed`, `ratified`, `tour.pledge` | none | Signatures, ratification and the published-protections pledge are Pilot-only. Never infer them from a portable order. |
| `day_one_pledge` | none | The Day One Pledge is a Pilot-only campaign flag, distinct from `tour.pledge`. |
| `seen` / `events` | `file()` once; `is_resolved()` | The Pilot event keys are the repeat-interaction authority. A portable file is accepted only when the mission is unresolved and the order is complete. |
| `session.checkpoint` / `saved_unix` | `to_dict()` / `restore()` | The Pilot ConfigFile envelope is the save. A portable snapshot may be embedded later; it is not a second save file. |

## Three mapped behaviors

- **Saved choice.** A Pilot save records `opening.first` and the Church Hill `promise`; the portable order records the method and progress. The fixture uses `M13` after `M01` because Hill Climb is a Church Hill portable order. The adapter policy chooses the mission; the Pilot fields are never overwritten.
- **Repeat interaction.** A filed portable order refuses a second `file()` and `begin()`. The Pilot `events.opening_delivery` and `seen` keys remain the narrative one-time markers. The fixture restores a full ledger and asserts its counts do not move.
- **Relaunch.** The Pilot v4 version and checkpoint survive; the portable order restores phase, method and progress from `to_dict()`. The fixture restores both projections independently.

## Fixtures and checks

`godot/gameplay_core/tests/fixtures/pilot_ledger_mapping.json` contains three synthetic scenarios. `tests/run_systems.gd` loads it in `pilot_mapping_tests()` and checks the projection with the real `RVAWorkOrder` and `RVACampaignState`:

```bash
godot --headless --path godot/gameplay_core --script res://tests/run_cases.gd
godot --headless --path godot/gameplay_core --script res://tests/run_systems.gd
```

The fixture is not a playable save and does not claim that the station trial currently calls the portable core. These fixtures prove the projection contract and round-trip; they do not prove a unique semantic mapping from every Pilot promise to a portable mission. R-GD-05 owns that adapter policy.

## Non-goals and next card

- No playable adapter in this card; R-GD-05 wires one reviewed adapter into the scene.
- No new save version, no new dependency and no automatic write-back to the Pilot ledger.
- Owner-machine replay must verify migration, both first-porch choices, restore and movement before the adapter is accepted.
