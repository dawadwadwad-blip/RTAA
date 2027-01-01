# First in Dright — implementation handoff

Standalone test mission for The Pilot, on branch `feat/first-in-dright-prototype`
(base `origin/main`, commit `47cc962`). Sponsored by Earl's Mustard. Wilson
White is mistaken for a certified pilot by the eccentric inventor of a
solar-powered flying car.

The mission is self-contained in `godot/station_trial/first_in_dright/`. It is
not added to the campaign flow, the approved playable build, the launcher
scripts or the save data.

## Files

- `godot/station_trial/first_in_dright/first_in_dright_rules.gd` — deterministic
  state machine, ramp launch, flight motion, landing checks, collisions, bad PR
  zone and retry cycle.
- `godot/station_trial/first_in_dright/first_in_dright.gd` — standalone scene
  controller: generic test course, winged hybrid-car placeholder, chase camera,
  HUD, transient cartoon crash effects.
- `godot/station_trial/first_in_dright/first_in_dright.tscn` — entry scene.
- `godot/station_trial/first_in_dright/data/first_in_dright_dialogue.json` —
  all headings, sponsor text, dialogue lines, objectives and prompts.
- `godot/station_trial/tools/test_first_in_dright.gd` — deterministic headless
  fixtures.

## Run

From the repository root:

```shell
godot --path godot/station_trial res://first_in_dright/first_in_dright.tscn
```

On this machine:

```shell
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64.exe --path godot/station_trial res://first_in_dright/first_in_dright.tscn
```

### Controls

- `Enter`, `Space`: start the mission from the briefing, or retry from a
  landing, crash or bad PR result.
- `R`: retry from a landing, crash or bad PR result.
- Launch: automatic up the orange ramp after the countdown.
- Flight: `W` / `S` throttle, `A` / `D` turn, `Up` / `Down` climb or dive.
- `Escape`: quit.

## Mission states

`briefing` → `countdown` → `launch` → `flight` → `landed` | `crash` | `bad_pr`
→ `retry` → `countdown` (cycles again).

- **countdown**: 3 seconds, then launch.
- **launch**: automatic acceleration up the ramp. At the ramp end the car is
  airborne with ramp pitch and launch speed, and the state becomes `flight`.
- **landed**: touchdown must be on the yellow runway (x within ±12 m, z from
  140 m to 260 m), aligned within 0.30 rad of runway heading, pitch within
  0.25 rad, sink rate at most 5 m/s, and speed between 5 and 40 m/s.
- **crash**: failed touchdown outside the press zone, obstacle collision,
  out-of-bounds flight, or a dive into the ground away from the press stand.
- **bad_pr**: any crash or failed touchdown inside the press zone box
  (x 18–55 m, z 82–114 m) in front of the Earl's Mustard press stand.
- **retry**: resets pose, speed, failure reason and effects, waits 0.75 s,
  then starts a new countdown. Attempts increase once per retry. Retry is only
  accepted from `landed`, `crash` or `bad_pr`.

The test course is a generic flat field with an orange ramp, yellow landing
runway, press stand, workshop, radio mast, barn and distant placeholder blocks.
A crash adds temporary cartoon stars, smoke puffs and a "POW!" / "OH NO!" word
under the transient `CrashEffects` node. Retry, or the 1.6 s effect timer,
removes them. The environment nodes never change, and no city, Jefferson Park,
Mayo Island, playable build or campaign save file is touched.

## Revising story dialogue

Edit `godot/station_trial/first_in_dright/data/first_in_dright_dialogue.json`.
Every state has a beat with `heading`, `lines` (`speaker` is optional), 
`objective` and `prompt`. The mission title, sponsor banner and tagline are in
`mission`. No script change is needed for text edits. The test checks that all
eight states keep a heading, objective, prompt and at least one line.

## Checks

```shell
godot --headless --path godot/station_trial --script res://tools/test_first_in_dright.gd
```

Verified on 1 January 2027 with Godot 4.7.2: **119 checks passed, 0 failed**.

The fixtures cover:

- dialogue data: title, sponsor, all states present, mistaken-pilot and
  solar-car briefing lines;
- launch transitions: briefing → countdown → launch → flight, ramp height
  tracking, launch exit pose, speed and pitch;
- landing conditions: valid runway landing, plus misaligned, off-runway,
  sink rate, too fast, too slow and nose-too-steep failures, and runway edge;
- collision failure: radio mast, press stand (bad PR), ground crash in and
  outside the press zone, out of bounds, ceiling clamp;
- repeatable retries: three identical launch-to-crash cycles, attempts
  counting, event order, clean pose reset, plus two full dive-crash-retry runs;
- scene integration: scene boots in briefing, starts, reaches flight, spawns
  transient effects on bad PR, clears effects and resets the vehicle on retry,
  returns to countdown, leaves environment nodes unchanged and leaves
  `user://franklin_permit.cfg` unchanged;
- source check: mission scripts and scene contain no save or campaign paths.

## Limits

- Art is a code-built placeholder (box car, box wings, flat colors). No audio.
- The chase camera is fixed behind the car. No pause menu or settings screen.
- The course bounds, obstacles and press zone are constants in
  `first_in_dright_rules.gd`; the scene builds matching placeholder meshes
  from `RULES.OBSTACLES`.
