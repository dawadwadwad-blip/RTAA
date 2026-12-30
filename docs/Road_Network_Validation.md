# Road-network validation

`tools/road_network_validate.py` compares the intended road network with the
cooked Godot road chunks. It reads geometry only. It does not edit road geometry,
rebake the city or merge branches.

## Checks

- `missing_road_section`: an intended road centerline station has no road mesh.
- `disconnected_intersection`: an intended junction has covered approaches, but
  the junction center is missing or the approaches do not join through the
  junction area.
- `elevation_discontinuity`: adjacent centerline samples show a step or grade
  above `max_step_m` or `max_grade`.
- `sidewalk_gap`: a sidewalk-band sample has no road or sidewalk surface away
  from the junction corner margin.
- `collision_hole`: visual road exists, but the road collision audit has no
  collision surface at that point.

Each failure has a stable ID, category, street name, street block, Godot
coordinates `[x, y, z]`, `affected_chunk`, `affected_chunks`, and length or
grade details when applicable. The JSON report also contains summary counts,
groups by street and block, thresholds, input provenance, and the scope
(`real_map` or `synthetic_fixture`).

## Inputs and real-map validation

A real-map run uses:

- intended network: `outputs/development/cache/streets.json#network`, which is
  the road plan cooked from the saved Richmond GIS snapshot;
- visual chunks: that package plus the legacy East Main package
  `outputs/rva_gis_east_main/east_main.json`;
- collision audit: `road-collisions.json`, exported from the cooked `.scn`
  chunks by `godot/station_trial/tools/export_road_chunk_collisions.gd`.

The exporter reads the chunk paths in `richmond_free_drive.tscn` and extracts
road collision faces from the real scene resources. Godot uses millimetres in
the audit file to keep it compact. The validator converts them back to metres.

Synthetic fixture runs use `tests/fixtures/road_network/clean_city.json` and
`broken_city.json`. They have `validation_kind: "synthetic_fixture"` in the
report. Synthetic passage never counts as real-map validation. The quality gate
reports `validation_scope: "fixtures_only"` when cooked GIS assets or Godot are
missing.

## Command

```text
python tools/road_network_validate.py \
  --intended outputs/development/cache/streets.json \
  --chunks outputs/development/cache/streets.json \
  --chunks outputs/rva_gis_east_main/east_main.json \
  --collision-audit outputs/road-network-validation/road-collisions.json \
  --config data/richmond_free_drive.json \
  --output outputs/road-network-validation/validation.json \
  --map outputs/road-network-validation/road-network-map.svg \
  --validation-kind real_map
```

Fixture run:

```text
python tools/road_network_validate.py \
  --chunks tests/fixtures/road_network/broken_city.json \
  --output /tmp/broken-report.json --map /tmp/broken-map.svg
```

The command exits 0 when no failures are found and 1 when failures are found.
The annotated SVG map shows the intended roads, affected chunk outlines, and
numbered failure markers with a review panel.

## Quality gate

`python tools/quality_gate.py --gate road-network` runs
`tests/test_road_network_validate.py`. If cooked assets and Godot are present,
it exports the collision audit and runs real-map validation against Church Hill.
If they are absent, the gate returns `blocked` with
`validation_scope: "fixtures_only"` and says that real-map validation was not
run.
