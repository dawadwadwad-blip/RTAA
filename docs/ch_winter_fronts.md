# Church Hill exterior continuation

The current Free Drive checkout uses the baked assets in godot/station_trial/assets/ch_photo. The 315 entries include 303 reviewed exteriors and 12 plain shells. Review status means the source matches the building. It does not imply that every opening or roof has been resolved.

Seven additional footprints are in data/ch_reconstruction/winter_fronts.json. Four formerly blank fitted masses now have fronts in east_mass.json. The East Grace blue duplex (OSM 751156545) is visible again after repairing a mismatched text label in houses.json and ch_exterior_review.json. Its house numbers remain unconfirmed.

Use outputs/ch-reconstruction/winter-fronts/index.html locally for the eleven source and model comparisons and review.json for opening schedules, dimensions and uncertainty. The source JPGs remain outside the game. The grade, heights, story divisions and projections are visual estimates except for retained east_roof_profiles.json geometry. I did not independently measure LiDAR or obtain additional Mapillary detail views. The Virginia DHR St John's Church district inventory 127-0192 (1990 amendment, PDF page 19) lists 2212, 2300 and 2302 East Grace. Current photographs govern the visible features.

| Address | Work and remaining questions |
| --- | --- |
| 2115 East Broad | Taupe siding and straight porch. Check left openings behind foliage. |
| 2300 and 2308 East Broad | Kept the fitted profiles and added porch or raised stairs. Confirm roof pitch and basement detailing. |
| 2802 East Franklin | Turned porch and shared stair arrangement beside 2800. Check party line in a closer view. |
| 2212 East Grace | Cream surrounds and dark right door. Right upper opening obscured. |
| 2300 and 2302 East Grace | Three-storey corner portico and the neighboring raised entry. Existing red roof at 2302 appears steep. Pediment simplified. |
| 316 North 24th | Shuttered clapboard and small entrance hood. Verify upper center behind tree. |
| 504 North 25th | Turned porch and upper windows only. Ground openings hidden. |
| 110 North 27th | Four upper windows, five lower axes and dark brackets. Arches simplified. |
| 103 North 28th | Partial porch frontage only. Confirm entrance behind maple. |

## Next review

The new outputs/ch-winter-survey directory contains the 11,126-frame local inventory, projected views and numbered contact sheets. Run tools/ch_housing_queue.py after each bake. Its housing-review.csv skips existing reviewed IDs. Start with named house candidates with multiple panoramas. Confirm the street, boundaries, entrances and live footprint before authoring. Generic building tags require separate use checks. Do not promote a projected candidate automatically. In particular, resolve the 2304 and 2306 Broad boundary before adding the turned porch. Some imagery spans both footprints.

The Franklin and North 25th tests use the same collision geometry from different spawns. The test now checks the roof height at the centroid of each convex face using the vertex pairs written by bake_ch_photo.gd. The previous ridge comparison generated false failures on pitched triangles. The 5 cm tolerance and body identity checks remain intact. These checks do not establish stair walkability or GPU performance.

The final bake retained 96 chunks. All 12 changes appeared once. The exterior gate passed at three detail levels and the 15-profile geometry check passed 106 faces. Franklin and North 25th each passed 728 probes. Intermittent headless RID errors during chunk instantiation warrant follow-up. The first graphical run hit shader cache write errors. A repeat with writable local APPDATA passed. The refreshed housing queue lists 808 residential candidates, including 396 ready for identity checks. Generic building tags are counted separately.
