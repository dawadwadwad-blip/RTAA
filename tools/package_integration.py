#!/usr/bin/env python3
"""Package the Pilot integration demo for a developer.

Produces a portable, offline Godot project archive plus launchers, controls,
known issues, asset provenance, a file manifest and SHA-256 checksums. With
--verify it extracts the archive to a temporary directory and runs the
integration suite from the extracted copy, so the package is checked
independently of the source tree.

No engine export templates are required: the archive contains the project and
launchers that use a local Godot 4.7.2 binary. A Windows .exe is only produced
when export templates are installed, which this host does not have.
"""
import argparse
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = 'godot/gameplay_core'
DOCS = ('docs/Integration_Demo.md', 'docs/Integration_Ledger.md')
SKIP_DIRS = {'.godot', 'outputs', '.import', '__pycache__'}
SKIP_SUFFIXES = {'.uid', '.tmp'}

README = """The Pilot - unified playable demo
=================================

This is the integration test neighborhood: Ren walks and drives Gladys through
synthetic streets with moving traffic and pedestrians, completes the Autumn
campaign's objectives, sees civic consequences, saves and continues, and can
open the three signature set pieces from a labelled developer preview.

It is not the Richmond map and it never touches the production save.

Requirements
------------
Godot 4.7.2 (standard build, no Mono). No other dependency, no network access.

Windows
-------
Double-click "Play Pilot Demo.cmd", or drag the project folder onto the Godot
editor. If Godot is not on PATH, set the GODOT environment variable first:
    set GODOT=C:\\path\\to\\Godot_v4.7.2-stable_win64.exe

Linux / macOS
-------------
    ./play-pilot-demo.sh
    # or: godot --path godot/gameplay_core

Controls: see CONTROLS.txt
Known issues: see KNOWN_ISSUES.md
Design and integration notes: docs/Integration_Demo.md
"""

CONTROLS = """Pilot demo controls
===================

WASD            walk; drive Gladys while aboard
Shift           sprint on foot
Mouse           camera (captured while playing; Esc releases the mouse)
E               board or leave Gladys when close enough
Q               interact with the highlighted objective
1 - 4           answer a dialogue choice
F               file the mission receipt
N               start the next mission after filing
R               recover Gladys to the nearest road
J / M / C       journal / compromise map / calendar
F5              save
Esc             pause
F10             main menu (new game, continue, developer preview, settings)
"""

KNOWN_ISSUES = """Known issues and honest limitations
===================================

1. Synthetic geography. The neighborhood is an integration test world built on
   the traffic graph. It is not Richmond and does not replace the production map.
2. Not visually reviewed. Every check in this package is headless. The demo has
   never been rendered for review here, so lighting, camera framing, typography
   and comedy are unverified.
3. Feel is not tuned. Walk speed, camera distance and vehicle acceleration are
   chosen for deterministic tests. Expect to retune them by hand.
4. Traffic is suggestive, not a simulation of drivers. Cars follow lanes,
   signals and each other; they do not collide with Ren or Gladys beyond a soft
   avoidance rule and Gladys's "recover" action.
5. Set pieces open from the developer preview. Campaign entry points and the
   later narrative reveals are not authored in this package on purpose.
6. The campaign's later missions (A2-A5) have sites and prompts but are only
   driven to completion by tests for Day One. Expect rough edges after A1.
7. Saves are isolated: user://pilot_integration.cfg and
   user://pilot_integration_world.cfg. Real developer profiles are never
   migrated or overwritten.
8. A Windows .exe is not included. The launchers use your installed Godot
   4.7.2; export templates were not available on the build host.
"""

PROVENANCE = """Asset provenance
===============

Every mesh, material and animation in this demo is generated at run time by the
project's own procedural factory:

  godot/gameplay_core/art/rva_asset_factory.gd
  godot/gameplay_core/art/rva_animation_library.gd

Licence: project-procedural (generated in-repository, no third-party licence
obligations). There are no downloaded models, textures, fonts, sounds or GIS
datasets in this package. The street graph is the project's synthetic
traffic/synthetic_city.json fixture, not a Richmond extract.

Build provenance and checksums are in manifest.json and SHA256SUMS.
"""

LAUNCH_SH = """#!/bin/sh
# Launch the Pilot integration demo with a local Godot 4.7.2 binary.
set -e
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
GODOT_BIN=${GODOT:-godot}
exec "$GODOT_BIN" --path "$HERE/godot/gameplay_core" "$@"
"""

LAUNCH_CMD = """@echo off
setlocal
if "%GODOT%"=="" set GODOT=godot
"%GODOT%" --path "%~dp0godot\\gameplay_core" %*
"""


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            digest.update(chunk)
    return digest.hexdigest()


def git(*args):
    try:
        return subprocess.check_output(['git', *args], cwd=ROOT, text=True,
                                       stderr=subprocess.DEVNULL).strip()
    except (OSError, subprocess.SubprocessError):
        return None


def collect():
    files = []
    project = ROOT / PROJECT
    for path in sorted(project.rglob('*')):
        if not path.is_file():
            continue
        if SKIP_DIRS & set(path.relative_to(project).parts):
            continue
        if path.suffix in SKIP_SUFFIXES:
            continue
        files.append((path, path.relative_to(ROOT).as_posix()))
    for name in DOCS:
        path = ROOT / name
        if not path.is_file():
            raise SystemExit('missing documentation: ' + name)
        files.append((path, name))
    return files


def stage(folder):
    files = collect()
    for source, relative in files:
        target = folder / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
    for name, text in (('README.txt', README), ('CONTROLS.txt', CONTROLS),
                       ('KNOWN_ISSUES.md', KNOWN_ISSUES),
                       ('ASSET_PROVENANCE.md', PROVENANCE),
                       ('play-pilot-demo.sh', LAUNCH_SH),
                       ('Play Pilot Demo.cmd', LAUNCH_CMD)):
        (folder / name).write_text(text, encoding='utf-8')
    (folder / 'play-pilot-demo.sh').chmod(0o755)
    return files


def build(out_dir, name):
    out_dir.mkdir(parents=True, exist_ok=True)
    archive = out_dir / (name + '.zip')
    with tempfile.TemporaryDirectory() as tmp:
        stage_dir = Path(tmp) / 'pilot-demo'
        files = stage(stage_dir)
        with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
            for path in sorted(stage_dir.rglob('*')):
                if path.is_file():
                    zf.write(path, Path(name) / path.relative_to(stage_dir))
        checksums = []
        for path in sorted(stage_dir.rglob('*')):
            if path.is_file():
                checksums.append('%s  %s' % (sha256(path), path.relative_to(stage_dir).as_posix()))
        (out_dir / 'SHA256SUMS').write_text('\n'.join(checksums) + '\n', encoding='utf-8')
    manifest = {
        'schema': 'rva-integration-package/1',
        'name': name,
        'archive': archive.name,
        'archive_sha256': sha256(archive),
        'archive_bytes': archive.stat().st_size,
        'source_head': git('rev-parse', 'HEAD'),
        'source_branch': git('rev-parse', '--abbrev-ref', 'HEAD'),
        'source_files': len(files),
        'project': PROJECT,
        'engine': 'Godot 4.7.2 (standard build)',
        'launchers': ['play-pilot-demo.sh', 'Play Pilot Demo.cmd'],
        'excluded': sorted(SKIP_DIRS) + sorted(SKIP_SUFFIXES),
        'windows_executable': False,
        'notes': 'Portable project archive; launchers require Godot 4.7.2 installed.',
    }
    (out_dir / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
    return archive, manifest


def verify(archive, godot):
    with tempfile.TemporaryDirectory() as tmp:
        with zipfile.ZipFile(archive) as zf:
            names = zf.namelist()
            bad = [n for n in names if n.startswith('/') or '..' in Path(n).parts]
            if bad:
                raise SystemExit('unsafe archive paths: %r' % bad[:3])
            if any(n.endswith('.uid') for n in names):
                raise SystemExit('generated .uid files leaked into the package')
            zf.extractall(tmp)
        roots = list(Path(tmp).iterdir())
        project = roots[0] / PROJECT / 'project.godot'
        if not project.is_file():
            raise SystemExit('extracted package has no project.godot')
        # A fresh extraction has no .godot cache, so the global script-class names
        # are not registered yet. Import once before running any suite.
        subprocess.run([godot, '--headless', '--path', str(project.parent), '--import'],
                       cwd=tmp, text=True, timeout=600,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        report = Path(tmp) / 'report.json'
        cmd = [godot, '--headless', '--fixed-fps', '60', '--path', str(project.parent),
               '--script', 'res://tests/run_integration.gd']
        env = dict(**__import__('os').environ, RVA_INTEGRATION_REPORT=str(report))
        result = subprocess.run(cmd, cwd=tmp, env=env, text=True, timeout=600,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        data = json.loads(report.read_text(encoding='utf-8')) if report.is_file() else {}
        checks = data.get('checks', 0)
        failures = data.get('failures', [])
        print('extracted verification: exit=%d checks=%s failures=%s'
              % (result.returncode, checks, len(failures or [])))
        if result.returncode != 0 or not checks or failures:
            print(result.stdout[-4000:])
            raise SystemExit('extracted package failed its integration suite')
        return {'exit': result.returncode, 'checks': checks, 'failures': failures}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=ROOT / 'outputs' / 'integration-package')
    parser.add_argument('--name', default='pilot-integration-demo')
    parser.add_argument('--verify', action='store_true')
    parser.add_argument('--godot', default=__import__('os').environ.get('GODOT', 'godot'))
    args = parser.parse_args(argv)
    archive, manifest = build(args.out, args.name)
    if args.verify:
        result = verify(archive, args.godot)
        manifest['verification'] = {'extracted_integration_suite': result}
        (args.out / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({k: manifest[k] for k in ('archive', 'archive_bytes', 'archive_sha256',
                                               'source_files', 'source_head')}, indent=2))
    return 0


if __name__ == '__main__':
    sys.exit(main())
