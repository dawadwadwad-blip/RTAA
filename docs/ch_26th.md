# Church Hill | 26th Street

Use Play-26th.cmd to start near O Street or Play-Church-Hill-Photo.cmd with --south26 or --north26 to start between Clay and Leigh or north of Nine Mile Road. Bake-Church-Hill-Photo.cmd rebuilds the corridor surface and photo chunks. The Pilot menu (F5) and Free Drive load the same Church Hill runtime as the location launchers. The original cooked cells remain intact on disk. The bake and explicit baseline comparison bypass the runtime.

## Coverage

Street26.csv identifies each of 200 candidates by OSM feature and local position. Scope includes North and South 26th centerlines, road-facing buildings and nearby corners. The separately tagged 2210 North 26th is about 742 m beyond these centerlines near Rosetta Street and is outside this corridor. No artificial link joins the split street at the southern end.

## Exterior evidence rule

Show only a neutral footprint shell with an approximate height and a flat cap until a reviewer identifies the actual exterior. Never use a neighboring building, architectural style, geocoding proximity or the presence of a photo alone to approve details. Keep hidden features plain. Retain candidate designs only for comparison.

Before adding an entry to data/ch_exterior_review.json, inspect the image, confirm the correct building and frontage, document the match and check the front and oblique renders. Local references require the listed image and its SHA-256. The three external references use manually reviewed URLs without live downloads. Recheck them if the image changes. Run test_ch_exterior_gate.gd and rebake after changes. The generated manifest records each decision. Existing baked assets require a rebake to reflect any revocation.

Of 195 new corridor models, 143 now use plain footprint shells. The April 2026 batch adds ten photo-based fronts on the 1500 block. See North26-1500.jpg and North26-1500-review.json in outputs/ch-reconstruction. Review remains pending. North 26th numbers 1205, 1207 and 1209 use matched street fronts. The 1205 footprint was unlabeled and assigned by street order between 1203 and 1207. Dimensions beyond GIS widths are estimates. See North26-1205.jpg for comparisons. Older Street26.jpg and massing26 captures are historical only. The other 32 previously reviewed sites remain separate from this pass.

2519 East Grace retains the previous revision. A blurred corner at 2514 East Marshall and a secondary 412 North 26th footprint retain existing geometry. Two lots near M Street were left open pending better evidence. The photo survey ledger covers the original 7650 frames while the local source manifest now has 8404 rows.

## Integration and checks

The photo bake contains 227 buildings in 69 chunks, including earlier batches. The extension uses prebuilt geometry and three levels of detail. Supplemental chunks load at startup. The new road and shoulders use centerline samples from the metro expansion data, interpolated terrain and road heights from the cooked scene. Cross streets beyond the cooked area, wide-area landscaping, lane markings and surrounding blocks remain simplified.

Before the evidence rule, the second pass shortened three roof spans, adjusted siding and trim, added church entrances and removed two unusable camera projections. The offline viewer passed 159 sites, 316 camera sets and 1484 embedded JPEGs. The three stationary tests reported 481, 366 and 361 roof probes with no failures. Counts overlap between tests. Shader cache writes failed during graphical runs. Startup and frame times vary. The initial separate headless centerline check sampled 1016 locations on the two mapped street sections at about two-meter spacing. Each had road support and none had a centerline collision detected between 0.25 and 2.4 m above the road on layer 1. Full driving, walking, porch collision and mission behavior remain untested.

## Normal game verification

Run Godot with --path godot/station_trial --script res://tools/verify_street26.gd -- --laptop. The test creates a separate test profile and uses the project main scene. The first normal game test caught a seam near East Clay. The supplemental surface now starts at sample 234, sixteen metres earlier, with tapered approaches over both cross-street sidewalk lips. At 929 intervals with eight subdivisions and three lateral positions, all 22,296 North 26th road probes found support. This checks the main scene, mesh loading and collision along the street. It does not check a marked screenshot boundary, every side street or end-to-end driver input. Existing Windows packages were not replaced.

## North 26th, 1200 block

Eight additional footprints cover 1201, 1203, 1211, 1215, 1221, 1223 and the paired homes 1227/1229 and 1231/1233. See North26-1200.jpg and North26-1200-review.json in outputs/ch-reconstruction. Existing 1205, 1207 and 1209 were retained. Do not interpret the open lots opposite in 2021 photos as proof of current land use.

## Remaining North 26th photo batch

31 additional model fronts across the 1000, 1100, 1300, 1400 and 1500 blocks. See outputs/ch-reconstruction/North26-Review.html and North26-remaining-review.json. Match street sequence and footprint alignment against the references before final acceptance. House numbers are not always legible. At 1106 three near-collinear surveyed segments form one visual frontage. Hidden sides, rear volumes, stairs and roof depths remain approximate. The 1513 lower door is obscured and omitted.

804 has an ambiguous shared footprint. The small rear footprint at 1312 lacks a clear street match. Trees obscure 1410 and 1514. Keep all four as shells. The corridor inventory includes other older, unresolved sites outside this photo batch.
