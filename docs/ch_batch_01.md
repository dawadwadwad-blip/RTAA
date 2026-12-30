# Church Hill photo reconstruction | Batch 01

The selectable build runs from Play-Church-Hill-Photo.cmd. It starts at East Franklin and keeps the existing campaign and controls. The standard launch path and previous screenshots remain intact. All work is local in the existing dirty RTAA-EastMain checkout. The active map, current untracked pilot sources and large cooked GIS caches were needed together. No branch switch or publication was made.

## Evidence and limitations

The old matcher kept four views per building and collapsed different walls from a single frame. The old screen used a single selected view, filtered by frontage, distance and class and put candidate rectangles into facade_spec. Its bake passed building-level color, porch and bay choices to v3. The opening coordinates and unknown roofline fields did not control the mesh. V3 added a parapet even for a primary front without evidence and filled bays using its own spacing. The old comparison used a separate scene. The 33 pilot chunks do not automatically replace the live GIS layers. The new bake checks projected areas and cuts corresponding visible triangles and collision faces in a derived cell before loading the new chunks.

Of the 348 inputs in the old bake, 139 had a rowhouse fallback, 12 a civic fallback, one an OSM levels estimate, and 196 lacked a height_source field. The latter came through profile estimates. Terrain is a ground datum only. The six benchmark footprints with class 6 returns in the three cached NOAA tiles have the following raw orthometric elevation percentiles in metres. They are secondary checks only. Registration, roof features and adjacent returns can affect these values.

| ID | Returns | P10 | P50 | P95 |
|---|---:|---:|---:|---:|
| CH-1511169131 |19161|40.9|42.4|45.1|
| CH-746447718 |2812|51.6|55.6|58.0|
| CH-822722115 |4676|40.1|40.5|41.1|
| CH-1521978141 |1772|46.5|46.9|47.3|
| CH-753721987 |2783|26.0|26.1|26.6|
| CH-266957167 |2146|32.0|32.1|32.8|

The last two have particularly uncertain roof heights. The other six lack class 6 coverage in this extraction. No roof planes were fitted for them. See ch_house_review.md for individual evidence. The last pass additionally closed the blank side on 2519 East Grace and added the light rear terrace and metal railing on 2619 East Main.

## Pohlig Brothers Box Factory

The original five-level OSM estimate gave a 15.6 m eave and an 18 m peak. The new wall is 40.83 m along Franklin, with a 14.9 m gable wing running 26.45 m downhill. Relative to the 31.22 m building datum the eave is 10.7 m, ridge 14.7 m and high piers about 15.37 m. Grade varies, so these are local dimensions. The low secondary roof rises 1.04 m. Class 6 returns support a lower long wing and a higher corner ridge, displaced roughly 2 m across the footprint. The rectangular dormers, hidden roof intersections, basement openings behind trees and weathering remain approximate.

- 37.53012_-77.42082_pWbhRo3Nw_h180.jpg shows three rows, the raised brick gable, five-bay entrance, industrial sash, masonry headers, green curved canopy and lettering. The first pass hid the attic glass and clipped the gable. Corrected the reveal, cap, lighting and bands. The lettering and sash sizes are stylized.
- 37.530006_-77.420633_pQS0KQh3x_h270.jpg locates the dark recessed loading entrance, continued advertising, narrower bays and stepped end. Moved the entrance, lamps and plaque clear of the adjacent sash. The garage remains a closed visual model.
- 37.529855_-77.420386_pU2g-vgOl_h270.jpg establishes three dormers, downhill basement, side door and corner. The tree-hidden return remains inferred.

Median in-sample errors on manually paired camera controls are 3.88, 4.55 and 5.97 pixels respectively at 640 square. They measure calibration fit only. Review outputs/ch-reconstruction/CH-1511169131_0.jpg through _2.jpg and the elevation and oblique views. No entire building is marked fully verified.

## Continue locally

Use the next five rows with the same batch number in outputs/ch-survey/modeling_queue.csv. Confirm identity, fit the visible walls and inspect all alternates before adding geometry. The survey extends beyond the pilot, so check the playable map boundary. Rectifications are internal evidence only. Grey borders mean no projected pixels. Ray tests exclude GIS blockers but cannot establish visibility behind foliage. Missing.csv is scoped to the matcher and its 55 m search, including outbuildings.

Add address records in data/ch_reconstruction, keyed by bake ID. For new areas first register the footprint in the bake input. Edge indices are original polygon indices. Opening arrays give left-to-right fraction, relative sill, width, height and type. Parapet profile points use fraction and height above eave. All dimensions except fractions are metres. Materials and text meshes are generated offline. Full custom roofs, fine facade weathering, general-purpose historic signage and traversal collision on small projections still need work. Consolidated mesh surfaces are used without a separate MultiMesh pass.

Run from the repository root in PowerShell. The first two commands reuse existing inputs. The survey commands refresh the reference snapshot only when needed.

~~~powershell
.\Bake-Church-Hill-Photo.cmd
.\Compare-Church-Hill-Reconstruction.cmd rebuild
.\Measure-Church-Hill-Photo.cmd
C:\pinokio\bin\miniconda\python.exe tools\ch_full_survey.py
C:\pinokio\bin\miniconda\python.exe tools\ch_returns.py
C:\pinokio\bin\miniconda\python.exe tools\ch_review_ledger.py
C:\pinokio\bin\miniconda\python.exe tools\ch_queue.py
~~~

Read outputs/ch-photo-live/performance.md for the stationary measurement and limitations. Compare-Church-Hill-Reconstruction.cmd opens the standalone viewer without regenerating it. It embeds the local source images, so keep it private.
