# Wilson White — first playable model

The player in Free Drive and The Pilot uses assets/ren/ren.glb. Ambient walkers retain the existing worker. The supplied 1280 × 720 turnaround is the texture source and proportion guide. Height is scaled to the existing 1.72 m collision capsule. Depth and joint positions are estimates from the side view.

Run python tools/ren/build.py with NumPy installed and reimport the GLB in Godot 4.7. Keep the texture embedded and immutable animation tracks enabled so returning to idle resets the limbs. The four looping clips use rigid pivot nodes. The shirt anchors the parcel and the forearm anchors the clipboard. Keep Shirt and Clipboard named when editing the model.

Run Godot with --headless --fixed-fps 60 --path godot/station_trial --script res://tools/verify_ren.gd to check idle, walking, cargo, vehicle visibility and the pedestrian fallback.

The first pass targets the third-person camera. The face uses painted features, the fingers have a fixed grip, and the shoulder and elbow seams are visible from the side. No seated cab mesh or facial animation is included.
