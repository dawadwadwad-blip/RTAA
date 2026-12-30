# The Pilot development batch P3

**P3-01 through P3-20 implemented and verified, 26 November 2026.** The final extracted Windows package passed 26 grouped stages, including P1/P2, 587 road probes, both story branches, all eight session checkpoints, a fresh-process carried-parcel Continue and the ready-bay Resume-input regression. Final runtime sources match the staged archive and payload hashes. [Build report](../outputs/development/20261125-234102-build-vnv4408w/summary.json) / [Batch summary](../outputs/pilot-p3/batch-summary.json) / [Rendered session review](../outputs/pilot-p3/rendered-final/session.json) / [Resume-guard check](../outputs/pilot-p3/guard-final.json) / [Entry frame](../outputs/pilot-p3/rendered-final/01-entry.png) / [Profile browser](../outputs/pilot-p3/rendered-final/04-profiles.png) / [Journal](../outputs/pilot-p3/rendered-final/07-journal.png)

The creator authorized twenty further tasks on 25 November 2026. This batch develops New Game / Continue, opening checkpoints and a guided transition from Church Hill to Franklin. Existing saves remain selectable and new games use separate files.

| Card | Deliverable and acceptance |
| --- | --- |
| P3-01 | Normal source and packaged launch opens New Game / Continue. New Game starts beside Wilma's Church Hill porch. |
| P3-02 | New Game creates a uniquely named local profile through the existing atomic save path. |
| P3-03 | Continue selects the most recently saved compatible profile. |
| P3-04 | A keyboard- and mouse-accessible profile browser lists saved games and paginates them. |
| P3-05 | Legacy Franklin/P1/P2 saves appear as selectable profiles with their original progress. Protected saves show an explanatory error. |
| P3-06 | Version 3 migration adds session metadata while retaining older outcomes, scores and opening stages. |
| P3-07 | Safe checkpoint poses use cooked Church Hill parking and existing East Main/Franklin road anchors. |
| P3-08 | Continue resumes each opening stage on supported ground, with the parcel restored when carried. |
| P3-09 | R recovers to the active checkpoint without repeating rewards or discarding mission state. |
| P3-10 | A pause menu offers Resume, save profiles and New Game while holding gameplay input. |
| P3-11 | Menu focus, Enter, number keys, Escape and F10 behave consistently. |
| P3-12 | Save success/failure feedback and retry keep a failed write from being presented as saved progress. |
| P3-13 | Opening guidance identifies the current fixture and distance. |
| P3-14 | A contextual marker identifies the nearby Q interaction target. |
| P3-15 | The journal shows current opening progress and stage-appropriate guidance. |
| P3-16 | Conversations with both Church Hill neighbors leave persistent listening notes. |
| P3-17 | Wilma's one-time debrief checks delivery and both notes, then directs Wilson to the Franklin office. |
| P3-18 | Test profile isolation, old saves, every checkpoint stage, parcel recovery, retry and duplicate rewards together. |
| P3-19 | Render and inspect entry, profile browser, pause and resumed-opening interfaces. |
| P3-20 | Verify a fresh Windows package and run the existing P1/P2, road, vehicle and Night Shift regressions as a group. Record the next task. |

The profile and checkpoint system uses existing prepared streets. The current character and vehicle art remain provisional. Human humor and pacing review remains pending.

Profiles live under user://pilot_saves. The legacy user://franklin_permit.cfg remains selectable as Existing Richmond game. New Game creates one complete separate record. Continue uses a fixed safe mission anchor and restores the opening stage and parcel. Ordinary Resume returns to the current scene. Source and portable builds use their existing Godot user-data identities.

The menu guard holds gameplay for two physics frames after Resume so number-key choices cannot spill into a bay decision. Save-profile allocation is unique, and record failures leave the live campaign unchanged. The final archive has 127 world layers. Character, vehicle and surrounding building art remain provisional. Render captures during repeated checkpoint loads are interface evidence. Human humor, pacing and steady-state frame performance require later review.

The successor [P4 batch](RVA_PILOT_P4_TASKS.md) implements the local Compromise Map, promises and signature rules. Consult that plan and [current development state](../DEV_STATE.md) for the latest handoff.
