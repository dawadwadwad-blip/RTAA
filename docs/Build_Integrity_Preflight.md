# Build Integrity Preflight

`tools/run_preflight.py` is a single lightweight command that inventories The
Pilot build inputs, seals a deterministic release manifest, and validates that
all release artifacts reference the same build.

It is story-agnostic and isolated: it never modifies the active RC, generated
geometry, approved baselines, or the main checkout. All work happens in its own
branch/worktree (`codex/build-integrity-preflight`).

## Usage

    python tools/run_preflight.py --root <root> --out <dir>

Modes:

- default: build the manifest, validate, and write `preflight-validate.json`
- `--inventory`: write `preflight-inventory.json` only
- `--manifest`: write `release-manifest.json` and `fingerprint.json` only
- `--validate`: also run validation; the process exits with code 0 when valid and 1 otherwise

The `--root` override points at a fixture or CI checkout without changing the
caller checkout.

## Outputs in --out

- `preflight-inventory.json`: root, source commit, worktree list, RC state,
  committed requirements, local generated assets, launchers, GPS graph,
  cooked chunk hashes, feature config and recent quality-gate reports.
- `release-manifest.json`: deterministic release manifest with source commit,
  active map generation (scene and GPS graph identity fields), cooked chunk
  hashes, GPS generation hash, feature configuration, and relevant test
  reports. A GPS graph that cannot be parsed is recorded under
  `gps_parse_error` / `gps_graph.parse_error`; manifest and fingerprint
  writing still succeed.
- `fingerprint.json`: compact hash fingerprint for the release inputs.
- `preflight-validate.json`: validation result with `valid` flag and
  actionable `issues`.

## Validation rules

- Required checked-in source files must exist in the HEAD tree.
- Required files on disk must match their HEAD tree hashes (mixed-generation
  detection for the GPS builder, feature config).
- The GPS graph, scene, feature config and required tooling must be present;
  a disk-only generated graph is recorded but is not a release anchor.
- Launchers must exist; missing launchers are an error.
- The latest quality-gate summary must reference the current source commit;
  failed or incomplete gates are errors.

## Fixtures

`tests/test_build_integrity_preflight.py` covers clean builds, stale
(disk-only) GPS graphs, mixed-generation chunks, missing committed assets,
mismatched quality-gate report commits, and unparseable GPS graph JSON.
