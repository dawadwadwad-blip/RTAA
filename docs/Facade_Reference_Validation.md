# Façade reference validation gate

`tools/facade_reference_gate.py` validates the existing Church Hill building
specs against the address registry and reference imagery inventory before the
building generator adds architectural detail. It does not download imagery,
call a model or modify authored data.

## Inputs

| Input | Default | Role |
|---|---|---|
| Building specs | `data/church_hill_pilot_v3.json` | Building generator input: address label, roof, porch, openings, trim and colours. |
| Address registry | `outputs/church-hill-all/sites.json` | OSM/pilot identity, registered address and linked photo views. |
| Reference imagery inventory | `outputs/whole-neighborhood-facades/mapillary-matches.json` | Wall-level photo candidates, addresses, quality, frontality, distance, resolution and thresholds. |
| Pano metadata | `outputs/whole-neighborhood-facades/mapillary-cache/metadata.json` | Image inventory used to check that candidate photo IDs exist. |
| Review queue | `outputs/church-hill-all/index.csv` | Existing `obscured_or_ambiguous` and screening status. |
| Frontage profiles | `outputs/whole-neighborhood-facades/profiles.json` | Existing block names and wall flags. |
| Authored edits | `data/church_hill_camera_edits.json` | Reviewed camera edits that must be preserved. |

Every optional input is ignored when absent. The required inputs are the specs,
address registry and reference imagery inventory.

## Decision rules

Each building gets one deterministic `detail_mode`:

- `reference_validated`: at least one photo view is address-matched, not
  obscured, passes the existing quality/frontality/distance/resolution gates,
  and exists in the imagery inventory (for Mapillary matches). Custom
  architectural details are allowed.
- `authored_preserved`: the building is in the authored camera edits or its
  spec is marked authored/protected. Custom details stay intact.
- `plain_shell`: the building has no reliable address-matched photo, or its
  spec label conflicts with the registry address (`address_mismatch`), or it
  has no usable house number (`missing_address`). Address mismatch and missing
  address force a plain shell even when a photo exists, not only when photos are
  missing. The generator must emit only the footprint, plain walls and flat
  roof.

Address matching expands common abbreviations (`E`/`East`, `St`/`Street`) and
requires the house number to match and the street core to agree. A conflict
between the spec label and the registered address blocks detail until review.

## Review flags

- `address_mismatch`: label, registry or candidate photo addresses disagree.
- `missing_address`: the building has no usable house number.
- `photo_obscured`: a candidate view is marked obscured/ambiguous, has fewer
  than two clear ray samples, or the review queue flags it.
- `missing_reference_photo`: the building falls back to a plain shell.
- `unsupported_roofline`: a non-flat roof is requested without explicit roof
  evidence (`supported_roof_shapes` or `roof_evidence`) on the record. The
  building keeps its photo-validated façade detail, but the decision adds
  `roof_shape_override: "flat"` and the baker suppresses the unsupported roof
  until a reviewer confirms the roofline.
- `unsupported_facade_detail`: a requested detail is absent from the record's
  explicit `supported_features`, or no address-matched photo supports it.

## Outputs

Running the validator writes:

- `outputs/facade-reference-validation/validation.json` — summary, per-building
  decisions, evidence, review queue and decisions map for the Godot baker.
- `outputs/facade-reference-validation/missing-photos.json` — missing-photo
  list grouped by block.
- `outputs/facade-reference-validation/missing-photos.md` — the same list in
  readable form.

Block names use the existing frontage profile block when available, then the
registry block, then the street and 64 m chunk.

## Generator integration

`godot/station_trial/tools/church_hill_building_generator_v3.gd` treats detail
as opt-in: specs without `detail_mode` `reference_validated` or
`authored_preserved` emit a plain footprint shell. `bake_church_hill_chunks.gd`
reads the decisions map from `validation.json` (or
`--reference-decisions PATH`). It applies `roof_shape_override` so a validated
façade with an unsupported roofline gets a flat roof and retains only its
supported façade detail. Authored camera edits are preserved and never
overridden. If the decisions file is missing, non-authored buildings fail safe
to plain shells.

The gate does not rebake or merge the city. Existing baked assets and authored
models stay unchanged until a reviewer explicitly runs a bake.

## Quality gate

The validator is a quality gate:

```powershell
python tools/quality_gate.py --gate facade-reference
python -m unittest discover -s tests -p test_facade_reference_gate.py -v
```

The gate runs the deterministic regression tests, validates the checkout's
registry and imagery inventory, and returns `review` while any review flag
remains. It returns `blocked` when the local registry or imagery inputs are
absent, and `failed` when the validator or its tests fail.
