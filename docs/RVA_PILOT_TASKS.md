# The Pilot development batch P1

The [P2 batch](RVA_PILOT_P2_TASKS.md) now implements Day One at the East Grace porch. This page records the earlier Franklin batch and its original scope.

P1-01 through P1-15 are implemented and passed automated acceptance on Windows Godot 4.7.2. P1-04 includes a rendered input-driven tour and inspected dialogue, hearing and journal frames. Human humor and pacing feedback remains pending. [Final build report](../outputs/development/20261125-223813-build-out9_rud/summary.json) / [Rendered tour](../outputs/pilot-p1/rendered-20261125-223639876/story.json) / [Interface frames](../outputs/pilot-p1/interface-review)

The creator authorized the next fifteen tasks on 25 November 2026. P1-01 through P1-04 come from the adopted story. P1-05 through P1-15 develop its next systems as small playable encounters using the current Franklin pavement.

The Church Hill home, Gladys's kei-truck art and the full opening need later location and asset work. Birdie and staff use clearly temporary worker models on the prepared route. This batch's field office is the outdoor desk.

| Card | Work and acceptance |
| --- | --- |
| P1-01 | Two revisitable on-foot neighbors describe deliveries and walking space. Q opens their dialogue and records listening notes. |
| P1-02 | Start neighborhood Trust at 50. Franklin adds 4 for keep or 2 for close once. Migrate older outcomes deterministically. Save failure preserves live state and permits retry. |
| P1-03 | The desk hosts both witnesses. Acknowledge either cost for 2 Trust, or promise both for −3 Trust and +15 Scandal. The saved answer adds a public-comment notice to the bay sign. |
| P1-04 | Review the first cluster with input-driven conversations, both curb outcomes and save checks. Inspect HUD-on frames. Record human feedback as pending until available. |
| P1-05 | Birdie introduces Gladys and the next porch. Accepting the introduction saves it and names the truck in the HUD. This is an opening rehearsal on Franklin. |
| P1-06 | June introduces local listening and endorses Ren's field-office access. |
| P1-07 | Marcus gives revisitable curb/supply inspection advice. Record his introduction once. |
| P1-08 | Dee offers one honest clarification, reducing Scandal by 5 once. |
| P1-09 | Explicitly close months at the desk after Birdie and the hearing. Twelve months run September through August. Exploration leaves time under player control. |
| P1-10 | Issue up to two delivery-window Waivers each season. Each adds 3 Trust and 5 Scandal, expires next month and appears on the bay sign. New seasons replenish two tokens. |
| P1-11 | Scandal at 10 summons a reporter along the pavement and holds office exceptions. One honest response per month reduces Scandal by 10. |
| P1-12 | The field-office menu checks June's lanyard endorsement and outstanding press requests before allowing exceptions. |
| P1-13 | A Committee notice hints at Hanover and grants one Point of Order. Spend it once at the office to halt a procedural challenge and reduce Scandal by 5. |
| P1-14 | J opens a saved-progress journal showing month, Trust, Scandal, Waivers, bay decision, hearing and ordinance status. |
| P1-15 | Package the current scripts and worker asset locally. Verify both choices, real walking/Q dialogue, old-save migration, failed-save retry, seasonal transitions, expiry, bounded scores, one-time rewards and fresh-launch persistence. Run existing driving, walking and Night Shift regressions as a group. |

These are prototype balance values chosen for this batch. Unvisited districts remain at 50. Only Shockoe currently has authored score effects. The program's one-dollar budget remains narrative context. Calendar rehearsal can advance to August after the local milestone. Full campaign mission gates, neighborhood signatures, ending calculation, reporter chases and the Church Hill opening require later work.

## Verification

Use the existing launcher. G checks the source project, B verifies a fresh extracted Windows PCK. Both reuse the real permit/curb verifier and extend it with the story tour and isolated state cases. Save fixtures live under each run's user-data directory. A rendered run of the same verifier can write HUD-on frames through RVA_PERMIT_CAPTURE.

First-player humor, recognition and twenty-minute pacing require human review. Automated checks establish controls, state transitions and persistence.
