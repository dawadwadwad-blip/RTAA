# Pilot integration ledger

Persistent state for the integration gauntlet. Every entry is evidence, not
intent: a task is only `done` when the command beside it passed on this branch.
Branch: `freebuff/integration-demo`, cut from `main` at `47cc962`.

Verification commands used throughout:

```
V1  python -m unittest discover -s tests -p test_quality_gate.py -v
V2  python tools/quality_gate.py --profile remote
V3  godot --headless --fixed-fps 60 --path godot/gameplay_core --script res://tests/run_integration.gd
V4  godot --headless --fixed-fps 60 --path godot/gameplay_core --script res://tests/run_integration_stability.gd
V5  python tools/package_integration.py --verify
```

| ID | Task | Deps | Status | Attempts | Evidence | Next action |
| --- | --- | --- | --- | --- | --- | --- |
| INT-01 | Audit branch ancestry and subsystem interfaces | — | done | 1 | PR #28–#31 ancestry read; interfaces listed in `docs/Integration_Demo.md` | Re-check only if a subsystem's public API changes |
| INT-02 | Unified synthetic environment | INT-01 | done | 3 | `integration/demo_layout.gd`, `demo_world.gd`; V3 scene/layout checks; 60 buildings, aprons, signage, festival | Add a second commercial block if owner review asks for more variety |
| INT-03 | Player movement and Gladys | INT-02 | done | 6 | `demo_walker.gd`, `demo_vehicle.gd`; V3 walk/drive/board/exit checks. Fixed here: duplicate `build()` gave Ren and Gladys a second collider, which stalled the truck on Ren's leftover capsule | Tune speed/acceleration with a rendered build |
| INT-04 | Traffic vehicle integration | INT-03 | done | 2 | `demo_world.sync_traffic` + art vehicles; V3 traffic checks; V4 caps | Add a rendered traffic review on the owner machine |
| INT-05 | Animated pedestrian integration | INT-03 | done | 2 | Pedestrian presets with `AnimationPlayer` playback; V3 pedestrian checks | Review animation choice at walking speed |
| INT-06 | Main character and prop integration | INT-03 | done | 2 | Art-library Ren, Birdie, civic props, skeletons, vending; V3 asset checks | Replace remaining simple signage text if art review requires it |
| INT-07 | Complete Day One gameplay loop | INT-03 | done | 5 | V3: battery → drive → jump-start choice → porch choice → delivery → receipt → next mission, all through movement | Add a scripted alternative (both porch choices) playthrough |
| INT-08 | Remaining Autumn mission integration | INT-07 | partial | 2 | Missions A2–A5 receive sites from `demo_layout` and are reachable; V3 covers A1 completion and A2 start | Drive A2–A5 end to end in the suite |
| INT-09 | Visible civic consequences | INT-07 | partial | 2 | Street closure, loading zone, festival density, notices, scandal gate, vending restore; V3 civic checks | Assert each consequence individually after its objective |
| INT-10 | Unified interface and controls | INT-07 | done | 3 | Screen-printed menu/pause/journal/map/calendar, prompts, toasts; V3 checks | Typography/spacing review with rendered frames |
| INT-11 | Save and session adapters | INT-07 | done | 3 | `save_session`/`continue_game` + world-state file; V3 save/continue/resume-during-objective checks | Verify a mid-hearing interruption once the hearing is driveable |
| INT-12 | Signature set-piece transitions | INT-10 | done | 2 | Preview entry, receipt recording, dedupe, return; V3 preview checks | Add campaign entry points once narrative gating is authored |
| INT-13 | End-to-end automated playtester | INT-07 | partial | 3 | V3 covers campaign progression, alternatives (choices), interruption, obstruction/recovery, set-piece preview, duplicate rewards | Split into scenario files with per-scenario reports |
| INT-14 | Long-duration stability testing | INT-14 deps INT-04 | done | 2 | V4: 5 simulated minutes, 9000 ticks, 96 checks, 4.9 s wall, save 1233 B, static memory 54 MB | Extend to 15/30/60 simulated minutes if runtime budget allows |
| INT-15 | Integrated quality gate | INT-07, INT-14 | done | 1 | `gate_integration` + 6 harness tests (31 total); V2 | Keep the gate runtime inside the remote profile budget |
| INT-16 | Portable demonstration package | INT-15 | done | 1 | `tools/package_integration.py`; archive + checksums + extraction verification (V5) | Produce a Windows export only when export templates exist |
| INT-17 | Full regression and handoff | INT-16 | partial | 1 | V1, V2 and branch push recorded below | Owner-machine playtest and visual review |

## Repair log worth keeping

1. **Duplicate colliders.** `demo_walker.gd`/`demo_vehicle.gd` built their art both
   from `_ready` and from an explicit `build()`. The second capsule made Gladys
   collide with Ren's invisible body, which looked exactly like broken vehicle
   physics: speed rose, position froze, `get_slide_collision()` reported `Ren`.
   Both `build()` methods now return early when the art exists.
2. **Ambiguous nearest objective.** The porch, truck and jump-start markers share
   a courtyard, so the geometrically nearest pending marker was often the *later*
   objective and the campaign refused it. Prompt selection now takes the earliest
   pending objective inside range; the campaign still enforces the real order.
3. **Queued frees look like leaks** in a synchronous tick loop. The stability
   suite lets the frame flush before measuring the node pool.

## Resuming

1. `git checkout freebuff/integration-demo && git pull --ff-only`
2. Run V1, V2, V3, V4. If a gate fails, fix the cause rather than the assertion.
3. Highest-value open work: finish INT-08 (A2–A5 driven end to end) then INT-09
   per-consequence assertions, then INT-13 scenario split, then INT-14 longer
   durations.
4. After any change to a demo or suite file, rerun V3 and V4 before committing;
   V2 at milestones only.
