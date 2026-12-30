# Church Hill | 26th Street

Use Play-26th.cmd to start near O Street or Play-Church-Hill-Photo.cmd with --south26 or --north26 to start between Clay and Leigh or north of Nine Mile Road. Bake-Church-Hill-Photo.cmd rebuilds the corridor surface and photo chunks. The Pilot menu (F5) and Free Drive load the same Church Hill runtime as the location launchers. The original cooked cells remain intact on disk. The bake and explicit baseline comparison bypass the runtime.

## Coverage

Street26.csv identifies each of 200 candidates by OSM feature and local position. Scope includes North and South 26th centerlines, road-facing buildings and nearby corners. The separately tagged 2210 North 26th is about 742 m beyond these centerlines near Rosetta Street and is outside this corridor. No artificial link joins the split street at the southern end.

## Exterior evidence rule

Show only a neutral footprint shell with an approximate height and a flat cap until a reviewer identifies the actual exterior. Never use a neighboring building, architectural style, geocoding proximity or the presence of a photo alone to approve details. Keep hidden features plain. Retain candidate designs only for comparison.

Before adding an entry to data/ch_exterior_review.json, inspect the image, confirm the correct building and frontage, document the match and check the front and oblique renders. Local references require the listed image and its SHA-256. The three external references use manually reviewed URLs without live downloads. Recheck them if the image changes. Run test_ch_exterior_gate.gd and rebake after changes. The generated manifest records each decision. Existing baked assets require a rebake to reflect any revocation.

## December 28 corridor review

Of 195 corridor models, 183 have matched exterior references and 12 remain plain footprint shells. The 200-candidate inventory also contains two original buildings, one prior revision and two vacant sites. The full bake includes 32 earlier sites outside this count.

This pass added 131 matches from Cary through Peter Paul Boulevard. See outputs/ch-reconstruction/corridor26/Street26-review.html on the workstation for the selected photos and both isolated Godot views. Street26-gaps.csv in that folder records the reasons for the 12 remaining shells. Street26.csv in the parent folder includes all candidates. Open the local HTML directly so it can read the source photo directory.

A match identifies the visible exterior. Some street-facing walls have only partial evidence, including 500, 514, 516, 717, 1410 and 1514 North 26th. At 1514 the roof and siding are visible but the openings are screened. Side walls, roof depth, stair counts, colors and positions of openings are approximate. A photo showing open ground does not establish current vacancy. Recheck these sites against newer imagery before adding detail.

The exterior gate passed its positive case and five rejection cases. The bake registered all 227 sites in 69 rebuilt chunks. South, central and north headless tests respectively reported 481, 366 and 361 roof probes with no failures or road gaps. The main Pilot check found road support on all 22,296 samples. These checks do not cover full driving, walking, porch collision or daylight appearance in the live game.

## Previous coverage
 The April 2026 batch adds ten photo-based fronts on the 1500 block. See North26-1500.jpg and North26-1500-review.json in outputs/ch-reconstruction. Review remains pending. North 26th numbers 1205, 1207 and 1209 use matched street fronts. The 1205 footprint was unlabeled and assigned by street order between 1203 and 1207. Dimensions beyond GIS widths are estimates. See North26-1205.jpg for comparisons. Older Street26.jpg and massing26 captures are historical only. The other 32 previously reviewed sites remain separate from this pass.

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

## 1227â€“1233 duplex frontage revision

Reference order follows the local photos in data/ch_26_massing.json. For 1227/29 use 37.539385_-77.409977_pCAoSFkNJ_h135.jpg and for 1231/33 use 37.539491_-77.409874_pPXRBlybA_h135.jpg. Cross-check the gap between pairs in 37.539427_-77.409932_pCAoSF0NJ_h135.jpg. Compare outputs/ch-reconstruction/review1200 with duplex26 using the elevation and oblique views for CH-1126633923 and CH-755104101.

Both GIS fronts span 11.15 m. The supplied shell eaves are 7.78 m with no independent height provenance in these records. Retained estimated flat tops at 7.59 and 7.57 m above local datum (7.74 and 7.59 m above stair grade), no visible ridge. Decks sit 1.25 and 1.13 m above stair grade. Estimated porches measure 11.075 m wide, 2.95 m to the fascia from deck and 1.86/1.88 m deep. Upper sills start 4.64 m above datum. The 3.68 m stairs span about one third of each front.

Both rendered fronts show the bracketed frieze, six taller divided upper sash, paired glazed entries, split rail and dark treads. Oblique views confirm open brick supports, projecting trim and center rail return. Southern colors remain uncertain under glare, particularly at right. Fine hardware and bracket profiles are estimates. Side and rear openings remain unverified. These are visual checks without calibrated camera registration. Resemblance remains pending.
