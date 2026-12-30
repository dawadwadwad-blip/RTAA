# Church Hill street reference batch

The desktop viewer is outputs/church-hill-all/Church-Hill.html. Open it in a local browser on the machine containing the original JPEG folder. Select All matched sites for the full search. The default list shows the Godot studies. The source frame is uncropped. Yellow center marks on the separate screening sheets indicate estimated wall centers, not verified house numbers.

Review-Church-Hill-Sites.cmd opens the 64 m chunk study. Left and right change sites. Space switches between the baseline and the edited version for pilot buildings. Expanded buildings have no matching pilot baseline. This is an isolated architectural preview with a flat staging plane. It does not replace Free Drive's existing streamed shells. Side returns of new studies are deliberately plain. Collision boxes are inherited from the pilot baker and are unsuitable for final porch or alley traversal tests.

## Evidence

The 3,038-frame review snapshot produced 1,871 candidate footprints. All shortlisted sites received a visual screen. Only 15 have individual notes in data/church_hill_camera_edits.json. The other changes are provisional appearance studies. Do not use them as surveyed dimensions or proof of address. No raw image textures, scraping credentials or new network calls are used.

- frames.csv lists every indexed frame. Blank associations include frames outranked by better views. unassigned_frames.json lists frames without a passing ray.
- index.csv lists the selected view and up to three alternatives per footprint. Alternates may show another wall. Match to source using filename, never row order.
- sites.json retains the ranked view geometry, including footprints without a qualifying view. specs.json stores each provisional facade_spec and its evidence. Null means unknown. An empty openings array means no reliable proposal was extracted. It does not establish a blank wall.
- Source X is east and Z is south in EPSG 26918 relative to the metro manifest origin. Each wall chunk is floor(wall midpoint / 64). Camera offsets use that same chunk, so they may be negative or exceed 64. For grid yaw in radians, camera forward is Vector3(sin(yaw), 0, -cos(yaw)). normal_xz is the outward wall normal. Baked buildings are grouped by centroid and may occupy a different chunk.
- Opening ratios run left to right looking at the visible wall. Sills refer to the estimated wall base. Parcel corners were unavailable. Perspective analysis assumes level 65-degree horizontal FOV and 2.5 m camera height. Counts from building:levels and existing height estimates are not verified NOAA measurements. Rectangle detections may include shadows, signs and reflections. They do not drive geometry. Procedural openings, colors, roof details and steps remain approximations.
- Screen codes p, h, b, r and s indicate brick-like fronts with broad porch, compact hood, projecting bay, general masonry and side masonry respectively. a, u, g, y and m indicate apparent light, blue, gray/green, yellow and rose siding. c, t, w and x are commercial, tan, light masonry and unresolved views. Treat them as visual categories, not verified materials.
- Candidate selection uses wall visibility, angle, projected size and primary frontage. Expanded previews also require a compatible floor height range and a simple footprint. Eight front candidates remain reference only. Changes in data/church_hill_site_details.json refine porch and bay choices.

## Reproduce on Windows

Refresh-Church-Hill-Index.cmd uses the existing outputs/facades/venv Python interpreter to scan new frames. It preserves selected filenames and rejects changed or missing prior camera records. Unreviewed new sites stay in New candidates. Run it against the existing batch. Full screening sheets for a refresh are in outputs/church-hill-refresh. Old numbered sheets may be stale. Use the HTML reviewer for current records.

After editing review data, run tools/build_church_hill_screen.py with that interpreter. From the repo root run the bundled Godot console with the following arguments in order.

1. --headless --path godot/station_trial --script res://tools/bake_church_hill_chunks.gd -- --all-sites
2. --headless --path godot/station_trial --script res://tools/compare_church_hill_cameras.gd -- --all-sites
3. --resolution 960x540 --path godot/station_trial --script res://tools/compare_church_hill_cameras.gd -- --all-sites --capture

Then run tools/church_hill_site_gallery.py. The --all-sites flag is essential to keep the original pilot output separate. The screenshot pass may warn that OpenGL cannot write its shader cache in a restricted session. Check all PNGs and inspect the visuals before promotion.
