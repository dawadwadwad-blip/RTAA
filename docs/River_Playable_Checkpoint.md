# The Pilot | Combined river checkpoint

Use Play-The-Pilot-Alpha.cmd in Pilot-River on integration/river-playable-checkpoint, based on 071304a. This is a local Godot 4.7.2 GL Compatibility checkout. The launcher uses the sibling .tools installation.

## Independent inputs

Use a private copy of free_drive_f79f3ddfd1a21456 and the caches pinned by integration.json. Keep generated files outside Git. Run res://tools/wire_freeway_corridors.gd with the unwired copy and a separate output as user arguments. Verify the result against the scene pin before installing it as the local richmond_free_drive.tscn. The two runs added 2 then 0 nodes with byte-identical output. The rebuilt GPS graph was byte-identical too.

Run alpha_inputs.py to check input pins. The GPS connectivity audit found zero defects across 17,630 nodes and 19,324 edges. The build fingerprint now includes the active scene and all 3,233 binary generation chunks. GPS and preflight unit tests passed (36 total).

## Local evidence under logs/river

- start.txt and settled.txt cover 720p startup on Intel Arc 140V, GPS generation verification, four overpasses and two caps after deferred creation. The rendered checks used fixed viewpoints. river.jpg compares Belle Isle and Mayo Landing at day, dusk and night. The additional bend camera was outside the modeled channel and is excluded.
- loop.csv and madison.csv show stalls turning onto Broad at Foushee and Madison. probe.txt identified the raised sidewalk. fixed.csv shows the remaining Foushee deck lip after opening the sidewalk. The procedural fix tapers the deck into those two cross streets.
- preflight/fingerprint.json is the local build inventory. Release preflight remains red because it expects two retired Richmond launchers, a root tools path for the Godot collision exporter, and a GPS graph in Git. The generated graph stays local.
- apron.csv and apron.txt record a headless 60 Hz drive using scripted steering, throttle and brake with production Gladys physics after one initial placement. The 5.577 km route ran west through Ninth-to-Tenth and Kanawha Plaza, then via Canal, Belvidere, Cary, Madison, Franklin, Foushee, Broad, I-95 and the Downtown Expressway. Finish distance was 2.67 m from start after 17,244 ticks. Minimum cap overhead measured from the body origin was 5.87 m (402 and 222 overhead hits). Zero wall contacts or streaming failures. Six initial settling ticks and 37 later ticks without floor contact, longest 13 ticks near route metre 3,828. No fall-through or reset. This test did not evaluate moving-camera pop-in.
- approach.csv records a separate 209 m Madison-to-Broad approach check, completed within 3 m of the endpoint with zero wall contacts or streaming failures.

## Landmark candidate verification

The runtime at 02f844c already includes d6511ca through ac49517. Both landmark commits have tree c27cccc32e45da1c72b3a707f6e51804b47152f6. The manifest update at 68bfb92 changed no game code. The prior driving and river checks above still apply.

Normal startup passed at 720p on Godot 4.7.2 GL Compatibility, Arc 140V. A fresh rendered run of res://tools/verify_combined_river_landmarks.gd on the same independent cook passed 59 of 59 checks. The campus and both streamers mounted once. Scripted input drove Wilson White via production walking physics from Broad Street to the Monumental sanctuary and back, and from East Clay Street to the Wickham Oval Saloon and back. Neither walk triggered recovery or fall-through. Both controllers stayed disabled with zero hidden roots. Pause, resume and three unload/reload cycles per building passed.

Local evidence is in logs/river/landmarks-20261231-210520 (start.txt, live.txt, report.json). The unchanged verifier embeds its original branch and bc83e11+fixes label. The actual tested checkout was integration/river-playable-checkpoint. The raw report SHA-256 is 24b3967831c32907e593338068f137ae940b83b512791a5be973989666e7d8c6.
