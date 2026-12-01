# The Pilot — integration demo

One playable Godot 4.7.2 scene that puts the systems we verified separately into
the same neighborhood: Ren walking and driving Gladys, moving traffic and
pedestrians, the Autumn campaign's Day One and the missions after it, visible
civic consequences, save/continue, and the three set pieces behind a labelled
developer preview.

It is an **integration test neighborhood**, not Richmond. Streets, blocks and
characters are synthetic and are built on the same traffic graph the traffic
simulation was verified against. Running it never loads `station_trial`, never
touches the production version-4 profile and never rewrites the Richmond map.

```
godot --path godot/gameplay_core        # starts this scene (F5 from the editor)
```

## Controls

| Input | Action |
| --- | --- |
| `WASD` | Walk; drive Gladys when aboard |
| `Shift` | Sprint on foot |
| `Mouse` | Third-person camera (captured while playing, `Esc` releases) |
| `E` | Board or leave Gladys when in range |
| `Q` | Interact with the nearest pending objective |
| `1`–`4` | Answer a dialogue choice |
| `F` | File the mission receipt |
| `N` | Start the next mission once the receipt is filed |
| `R` | Recover Gladys to the nearest road if she is stuck |
| `J` / `M` / `C` | Journal / Compromise Map / calendar |
| `F5` | Save the session |
| `Esc` | Pause; `F10` opens the main menu |

## What is actually wired together

| System | How the demo uses it |
| --- | --- |
| `traffic/synthetic_city.json` + `rva_traffic_sim.gd` | Owns the street graph, signals, cars and pedestrians. The demo builds streets, sidewalks, crosswalks and signals from the same graph, so geometry and simulation cannot drift apart. |
| `art/rva_asset_factory.gd` + `rva_animation_library.gd` | Ren, Gladys, Miss Birdie, the cast, street furniture, civic props, vegetation, skeletons and the parked/ambient vehicles. No placeholder boxes remain in the playable path. |
| `autumn/rva_autumn_campaign.gd` + `autumn_campaign.json` | The only mission state machine. Objectives, prerequisites, choices, public-comment hearing, Trust/Scandal, journal and receipts are unchanged; the demo only *routes* each objective to a place and an interaction id. |
| `autumn/public_comment.gd` | Drives the hearing challenges (`a4_hearing_1..3`) through the same seeded committee model the trial uses. |
| `setpieces/*` | Loaded as child scenes from a clearly labelled developer preview; outcomes go through `rva_setpiece_ledger.gd` so a receipt can only pay once. |
| `core/rva_mission_catalog.gd` | Mission definitions and the objective→interaction mapping the demo uses for prompts. |

### Production interfaces the demo depends on

The demo is a consumer, not a fork. If any of these change, the demo is the thing
that must follow:

- `RVAAutumnCampaign.new(definition)`, `.interact(id, choice)`, `.file_receipt()`,
  `.active_mission()`, `.mission_state(mission)`, `.journal()`, `.save_file(path)`,
  `.load_file(path)`.
- `RVA traffic sim`: `.reset(seed)`, `.step(dt)`, `.vehicles`, `.pedestrians`,
  `.state_hash()`, plus the placement/route helpers used by `demo_world.gd`.
- `RVAArtFactory`: `build_vehicle/build_character/build_prop/build_civic/...`
  and `RVAAnimationLibrary.get_animation(...)`.
- `RVASetPieceLedger.record(receipt)` with `schema == "rva-setpiece-receipt/1"`.

## Civic consequences that are visible in the world

- A permitted loading zone changes whether Gladys can park on that apron.
- Filing the street-closure objective re-routes traffic off the closed block
  (`world.set_street_closed`) instead of only changing dialogue.
- The festival objective raises pedestrian density around the plaza.
- Notices on the board change with the campaign's posted decisions.
- A raised Scandal removes the committee's cooperative interaction.
- The restored vending machine becomes usable again.
- Set-piece receipts persist and cannot be paid twice.

## Save and session adapter

The demo keeps two of its own files, both isolated from the production save:

- `user://pilot_integration.cfg` — campaign profile written by
  `RVAAutumnCampaign.save_file` (same format, different path).
- `user://pilot_integration_world.cfg` — demo-only world state: player and
  vehicle transforms, street closures, notices and preview bookkeeping.

`save_session()` / `continue_game()` map between them; no migration of any real
developer profile happens, and the version-4 save remains authoritative for the
production game. Quitting during an active objective and continuing restores the
mission, its recorded objectives, Trust/Scandal, calendar, waivers, receipts and
the player's position.

## Automated evidence

```
godot --headless --fixed-fps 60 --path godot/gameplay_core --script res://tests/run_integration.gd
godot --headless --fixed-fps 60 --path godot/gameplay_core --script res://tests/run_integration_stability.gd
python tools/quality_gate.py --gate integration
```

`run_integration.gd` (82 checks) drives real input: it walks Ren between sites,
boards and drives Gladys far enough to prove physics movement, exits, completes
the Day One interactions in order, refuses an incomplete filing, saves, reloads,
and checks that recorded objectives cannot be replayed for a second reward. It
also asserts the scene, traffic placement, campaign wiring, civic effects, set
piece preview and negative paths.

`run_integration_stability.gd` (96 checks) runs five simulated minutes (9000
fixed ticks) in chunks and checks agent caps, node-pool integrity, unchanged
campaign state, save size and per-chunk cost. Simulation time is accelerated;
it is not a five-minute wall-clock session.

Both suites are headless. **No frame has been rendered here**, so visual quality,
camera feel and humor remain owner-machine review.

## Known limitations

- Geography and characters are synthetic; this is not the Richmond map.
- Walking speed, camera distance and vehicle acceleration are tuned for headless
  determinism, not feel.
- Traffic LOD swaps to simpler meshes at distance and cars do not collide with
  Ren or Gladys beyond a soft avoidance/recovery rule.
- Three-persona hearing is exercised programmatically, not by voice or text UI.
- Set pieces are entered through a developer preview; campaign entry points and
  the cross-mission narrative reveals are not authored here.

See [Integration_Ledger.md](Integration_Ledger.md) for the task-by-task state and
the exact next action, and [Quality_Gates.md](Quality_Gates.md) for the gate
contract.
