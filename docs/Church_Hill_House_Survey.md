# Church Hill house survey, December 30

The current Free Drive checkout uses the 104 additions in data/ch_reconstruction/survey_homes.json. Source metadata and approvals live in data/ch_exterior_review.json. The review flag identifies an exterior match. Heights, porch depths, grades, trim colors, sash patterns and occluded roof returns remain estimates. No Street View pixels were applied to game materials.

## Review

Run Review-House-Survey.cmd locally. Its search covers address and evidence notes. The gallery compares each photograph with isolated front and angled renders, plus five street-level captures from the game. Local source links require the original rva_streetview/church_hill folder. Open the unresolved list to inspect alternate views. The coverage CSV includes the original projection and a separate source_used field for confirmed models.

## Coverage

The pre-bake queue contained 4,590 unique OSM candidates after earlier approved sites were excluded. The source table includes generic buildings and can include commercial or multi-unit properties. Photo projection alone does not establish identity.

| Scan result | Residential tag | Unspecified use |
| --- | ---: | ---: |
| Added | 29 | 75 |
| Mesh matched, unresolved | 103 | 510 |
| No corresponding mesh tested | 666 | 3169 |
| Insufficient triangle or roof overlap | 9 | 25 |
| Footprint or terrain issue | 1 | 3 |

The mesh scan requires six triangle hits and 80% projected roof area. Absence from the scan does not establish absence from the city. Recheck untested footprints after map expansion. Resolve individual lot boundaries before replacing shared structures such as 2301 and 2311 Jefferson. Check alternate headings, adjacent units, trees, blur and the direction of the facade. Do not assign a neighboring photo by proximity. Six new homes use a combined frontage across almost collinear GIS segments. Their survey IDs stay unchanged.

## Reproduction

Use the GIS Python environment from RTAA-EastMain. The frozen scan uses outputs/ch-winter-survey/survey-input.csv, sites.json and housing-bounds.json plus outputs/fullscan.txt. The current unmodeled queue is housing-review.csv. Keep the two queues separate. tools/ch_housing_bounds.py prepares the scan script for Godot with --scan. tools/ch_survey_status.py joins the frozen input to the scan results. tools/ch_housing_queue.py refreshes the remaining candidates from the active manifest.

Run Godot headless against godot/station_trial with res://tools/test_ch_exterior_gate.gd, bake_ch_photo.gd, verify_east_roofs.gd and ch_photo_drive.gd with -- --measure --franklin05. The rendered route uses outputs/survey_final.gd with -- --measure. The batch gallery tool checks the exact delta against the preserved before-manifest.json, image hashes, collision cuts and unique placement. Regenerate the historical gallery only against this batch snapshot. These tests check geometry and selected views. They do not establish every stoop is walkable or every dimension is accurate.
