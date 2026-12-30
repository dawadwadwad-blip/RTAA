"""Provider-neutral quality gate; delegates to the existing RVA verifiers."""
import argparse
import csv
import json
import math
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
SCENE = 'godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn'
GATES = ('assets', 'fixtures', 'geo', 'facade-reference', 'road-network', 'gameplay', 'performance', 'visual')
REMOTE_GATES = ('assets', 'fixtures', 'geo', 'facade-reference', 'road-network')
GATE_METHODS = {'facade-reference': 'gate_facade_reference', 'road-network': 'gate_road_network'}
ERROR = re.compile(r'^\s*(?:SCRIPT ERROR:|ERROR:|Parse Error:|FAIL:)', re.M)


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=path.parent, delete=False) as f:
        json.dump(value, f, indent=2, allow_nan=False)
        f.write('\n')
        name = f.name
    os.replace(name, path)


def git_head(root):
    try:
        return subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True, stderr=subprocess.DEVNULL).strip()
    except (OSError, subprocess.SubprocessError):
        return None


def performance_summary(folder):
    p = read(folder / 'profile.json')
    keys = ('godot', 'gpu', 'renderer', 'graphics_mode', 'window_px', 'viewport_px', 'render_scale_3d', 'vsync_mode', 'refresh_hz', 'engine_fps_cap', 'physics_hz', 'async_attach_per_frame', 'landmark_load_margin_m', 'requested_prefix_m', 'requested_idle_seconds')
    settings = {k: p[k] for k in keys}
    settings['machine'] = platform.node()
    settings['platform'] = platform.platform()
    laps = {}
    for row in p['laps']:
        label = row['label']
        with (folder / (label + '.csv')).open(encoding='utf-8', newline='') as f:
            samples = [float(r['frame_ms']) for r in csv.DictReader(f)]
        if not samples or any(not math.isfinite(v) or v < 0 for v in samples) or len(samples) != row['frames']:
            raise ValueError('Invalid frame trace: ' + label)
        laps[label] = {'median_ms': row['median_ms'], 'p95_ms': row['p95_ms'], 'max_ms': max(samples), 'frames': len(samples), 'hitches': sum(v > 100 for v in samples)}
    if set(laps) != {'cold', 'warm'}:
        raise ValueError('Full cold and warm laps required')
    if any(not math.isfinite(v) or v < 0 for l in laps.values() for v in l.values()):
        raise ValueError('Invalid performance metrics')
    return {'settings': settings, 'laps': laps, 'scene_sha256': p['scene_sha256']}


def regressions(old, new):
    if old['settings'] != new['settings']:
        return None
    result = []
    for label in ('cold', 'warm'):
        for key in ('median_ms', 'p95_ms', 'max_ms', 'hitches'):
            a, b = old['laps'][label][key], new['laps'][label][key]
            # Initial conservative relative gates; absolute tolerance absorbs minor noise.
            tolerance = max(a * 0.10, 2 if key != 'hitches' else 1)
            if b > a + tolerance:
                result.append(f'{label}.{key}: {b} > {a + tolerance:.2f} (baseline {a})')
    return result


class Runner:
    def __init__(self, root, out, godot, baseline, record=False, suites=()):
        self.root, self.out, self.godot, self.baseline, self.record = root, out, godot, baseline, record
        self.rows = []
        self.suites = suites
        self.env = {k: v for k, v in os.environ.items() if not k.upper().startswith('RVA_')}
        # Fresh isolated saves; never touch a developer's normal game profile.
        self.env.update(APPDATA=str(out/'user'), XDG_DATA_HOME=str(out/'user'), XDG_CONFIG_HOME=str(out/'config'))
        self.env.update(TEMP=str(out/'tmp'), TMP=str(out/'tmp'), TMPDIR=str(out/'tmp'))
        for p in ('user', 'config', 'tmp'):
            (out/p).mkdir(parents=True, exist_ok=True)

    def add(self, gate, status, reason, action='', **extra):
        self.rows.append(dict(gate=gate, status=status, reason=reason, remediation=action, **extra))

    def run(self, name, args, timeout=180, env=None, engine=False):
        log = self.out / (name + '.log')
        start = time.monotonic()
        try:
            with log.open('wb') as f:
                p = subprocess.run([str(x) for x in args], cwd=self.root, env=self.env | (env or {}), stdout=f, stderr=subprocess.STDOUT, timeout=timeout)
            content = log.read_text(encoding='utf-8', errors='replace')
            ok = p.returncode == 0 and (not engine or not ERROR.search(content))
            excerpt = [s[:300] for s in content.splitlines() if ERROR.search(s) or 'Traceback' in s or 'FAILED' in s or 'Error' in s][-8:]
            return ok, dict(log=log.name, exit=p.returncode, seconds=round(time.monotonic()-start, 2), errors=excerpt)
        except (OSError, subprocess.TimeoutExpired) as e:
            return False, dict(log=log.name, error=str(e)[:400], seconds=round(time.monotonic()-start, 2))

    def py(self, name, args, **kw):
        return self.run(name, [sys.executable, *args], **kw)

    def tests(self, name, pattern):
        ok, info = self.py(name, ['-m', 'unittest', 'discover', '-s', 'tests', '-p', pattern, '-v'])
        log = (self.out/info['log']).read_text(encoding='utf-8', errors='replace') if (self.out/info['log']).exists() else ''
        count = re.search(r'Ran (\d+) tests?', log)
        skipped = re.search(r'skipped=(\d+)', log)
        info['tests_run'] = int(count.group(1)) if count else 0
        info['tests_skipped'] = int(skipped.group(1)) if skipped else 0
        info['blocked'] = ok and info['tests_skipped'] > 0
        ok = ok and info['tests_run'] > 0 and not info['blocked']
        return ok, info

    def engine(self, name, project, script, *, render=False, env=None, timeout=180):
        return self.run(name, [self.godot, *([] if render else ['--headless', '--fixed-fps', '60']), '--path', project, '--script', 'res://' + script], engine=True, env=env, timeout=timeout)

    def ready(self, gate, world=False, render=False):
        absent = []
        if not self.godot: absent.append('Godot executable')
        if world and not (self.root/SCENE).is_file(): absent.append(SCENE)
        if render and sys.platform.startswith('linux') and not (os.getenv('DISPLAY') or os.getenv('WAYLAND_DISPLAY')): absent.append('render display')
        if absent:
            self.add(gate, 'blocked', 'Missing: ' + ', '.join(absent), 'Run on owner machine with complete local assets, Godot and renderer.')
        return not absent

    def gate_assets(self):
        report = self.out/'assets.json'
        ok, info = self.py('assets', ['tools/godot_project_check.py', '--report', str(report)])
        data = read(report) if report.is_file() else {}
        ok = ok and data.get('problem_count') == 0 and bool(data.get('projects'))
        missing = sorted({a for p in data.get('projects', []) for a in p.get('missing_local_assets', [])})
        self.add('assets', 'passed' if ok else 'failed', 'Checked committed resource references; local generated assets are separate.', 'Repair missing committed references; regenerate declared local assets for local gates.' if not ok or missing else '', missing_local=missing, **info)

    def gate_fixtures(self):
        if not (self.root / 'godot/gameplay_core/project.godot').is_file():
            self.add('fixtures', 'blocked', 'Portable gameplay fixture project is absent from this checkout.',
                     'Run this gate on the Godot integration branch or a checkout containing gameplay_core.')
            return
        if not self.ready('fixtures'): return
        result = [self.run('core-import', [self.godot, '--headless', '--path', 'godot/gameplay_core', '--import'], engine=True)]
        if result[0][0]:
            result += [self.engine(s, 'godot/gameplay_core', 'tests/'+s+'.gd') for s in ('run_cases', 'run_systems')]
        self.add('fixtures', 'passed' if all(x[0] for x in result) else 'failed', 'Portable Godot import and both fixture suites.', 'Inspect engine logs and repair failing fixture or source.', steps=[x[1] for x in result])

    def gate_geo(self):
        results = [self.tests(name, 'test_'+name+'.py') for name in ('richmond_free_drive', 'pilot_contract', 'pilot_building_heights')]
        status = ('failed' if any(not ok and not info.get('blocked') for ok, info in results)
                  else 'blocked' if any(info.get('blocked') for _, info in results) else 'passed')
        self.add('geo', status, 'Road topology, projection controls and building-height fixture tests; not proof of real-world facade accuracy.', 'Fix fixture failures or install existing GIS requirements; validate actual map on owner machine.', steps=[x[1] for x in results])

    def gate_facade_reference(self):
        ok, info = self.tests('facade-reference-tests', 'test_facade_reference_gate.py')
        steps = [info]
        if not ok:
            self.add('facade-reference', 'failed', 'Reference-validation regression tests failed.', 'Repair the validator, fixtures or gate wiring.', steps=steps)
            return
        required = (
            'data/church_hill_pilot_v3.json',
            'outputs/church-hill-all/sites.json',
            'outputs/whole-neighborhood-facades/mapillary-matches.json',
        )
        missing = [path for path in required if not (self.root / path).is_file()]
        if missing:
            self.add('facade-reference', 'blocked', 'Missing: ' + ', '.join(missing),
                     'Run on a checkout with the existing address registry and reference imagery inventory.', steps=steps)
            return
        report = self.out / 'facade-reference.json'
        missing_photos = self.out / 'missing-photos.json'
        ok, info = self.py('facade-reference', [
            'tools/facade_reference_gate.py', '--output', str(report), '--missing-photos', str(missing_photos),
            '--specs', str(self.root / 'data/church_hill_pilot_v3.json'),
            '--registry', str(self.root / 'outputs/church-hill-all/sites.json'),
            '--imagery', str(self.root / 'outputs/whole-neighborhood-facades/mapillary-matches.json'),
            '--metadata', str(self.root / 'outputs/whole-neighborhood-facades/mapillary-cache/metadata.json'),
            '--queue', str(self.root / 'outputs/church-hill-all/index.csv'),
            '--profiles', str(self.root / 'outputs/whole-neighborhood-facades/profiles.json'),
            '--authored-edits', str(self.root / 'data/church_hill_camera_edits.json'),
        ])
        steps.append(info)
        data = read(report) if report.is_file() else {}
        if not ok or data.get('schema') != 'rva-facade-reference-validation/1':
            self.add('facade-reference', 'failed', 'Validator did not produce a valid report.',
                     'Inspect the validator log and input schema.', steps=steps)
            return
        summary = data.get('summary', {})
        status = 'review' if summary.get('review_required') else 'passed'
        self.add('facade-reference', status,
                 'Address-matched photographic evidence gates custom façade details; other buildings remain plain footprint shells.',
                 'Review missing photos by block and flagged obscured, mismatch or unsupported-detail items before authoring detail.',
                 summary=summary, missing_photos=missing_photos.name, steps=steps)

    def gate_road_network(self):
        ok, info = self.tests('road-network-tests', 'test_road_network_validate.py')
        steps = [info]
        if not ok:
            self.add('road-network', 'failed', 'Road-network validation regression tests failed.',
                     'Repair the validator, synthetic fixtures or gate wiring.', steps=steps)
            return
        required = (
            'data/richmond_free_drive.json',
            'outputs/development/cache/streets.json',
            'outputs/rva_gis_east_main/east_main.json',
            'outputs/rva_gis/rva_roads.geojson',
            'outputs/rva_gis/rva_gis_manifest.json',
            'godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn',
        )
        missing = [path for path in required if not (self.root / path).is_file()]
        if missing:
            self.add('road-network', 'blocked',
                     'Synthetic fixture verification passed; real-map validation was not run. Missing: ' + ', '.join(missing),
                     'Run on a checkout with cooked Richmond GIS and Godot road chunks; fixture verification does not validate the real map.',
                     validation_scope='fixtures_only', steps=steps)
            return
        if not self.godot:
            self.add('road-network', 'blocked',
                     'Synthetic fixture verification passed; real-map validation needs Godot to inspect road collision in chunk scenes.',
                     'Run with --godot PATH on the owner machine; fixture verification does not validate real collision.',
                     validation_scope='fixtures_only', steps=steps)
            return
        audit = self.out / 'road-collisions.json'
        ok, info = self.engine('road-network-collisions', 'godot/station_trial',
                               'tools/export_road_chunk_collisions.gd',
                               env={'RVA_ROAD_COLLISION_OUTPUT': str(audit)}, timeout=180)
        steps.append(info)
        if not ok or not audit.is_file():
            self.add('road-network', 'failed', 'Godot road-chunk collision export failed.',
                     'Inspect road-network-collisions.log and the collision exporter.',
                     validation_scope='real_map', steps=steps)
            return
        report = self.out / 'road-network.json'
        map_file = self.out / 'road-network-map.svg'
        ok, info = self.py('road-network', [
            'tools/road_network_validate.py',
            '--intended', 'outputs/development/cache/streets.json',
            '--chunks', 'outputs/development/cache/streets.json',
            '--chunks', 'outputs/rva_gis_east_main/east_main.json',
            '--collision-audit', str(audit),
            '--config', 'data/richmond_free_drive.json',
            '--output', str(report), '--map', str(map_file),
            '--validation-kind', 'real_map',
        ], timeout=240)
        steps.append(info)
        data = read(report) if report.is_file() else {}
        summary = data.get('summary', {})
        if (data.get('schema') != 'rva-road-network-validation/1' or not map_file.is_file()
                or data.get('validation_kind') != 'real_map'):
            self.add('road-network', 'failed', 'Validator did not produce a valid real-map report and map.',
                     'Inspect the road-network log and input files.', validation_scope='real_map', steps=steps)
            return
        if not summary.get('collision_holes_verified'):
            self.add('road-network', 'failed', 'Real-map validation did not verify collision holes.',
                     'Check the exported collision audit and Godot chunk scenes.', validation_scope='real_map', steps=steps)
            return
        failures = int(summary.get('failure_count', 0))
        if failures:
            counts = summary.get('counts_by_category', {})
            detail = ', '.join(f'{key}={value}' for key, value in counts.items() if value)
            self.add('road-network', 'failed',
                     f'Real-map validation of {data.get("dataset")} found {failures} failures: {detail}.',
                     'Review the annotated map and JSON report; repair generated road chunks and rerun. Do not edit intended road geometry.',
                     validation_scope='real_map', summary=summary, report=report.name, map=map_file.name, steps=steps)
        else:
            self.add('road-network', 'passed',
                     f'Real-map validation of {data.get("dataset")}: no missing road sections, disconnected intersections, elevation discontinuities, sidewalk gaps or collision holes.',
                     'Keep generated chunks aligned with the intended network; collision was checked against cooked Godot scenes.',
                     validation_scope='real_map', summary=summary, report=report.name, map=map_file.name, steps=steps)

    def gate_gameplay(self):
        if not self.ready('gameplay', world=True): return
        args = ['tools/richmond_development.py', 'playtest' if self.suites else 'check', '--godot', self.godot]
        if self.suites:
            for suite in self.suites: args += ['--suite', suite]
        else: args += ['--gameplay']
        ok, info = self.py('gameplay', args, timeout=1800)
        steps = [info]
        if ok and (not self.suites or 'walk' in self.suites):
            report = self.out/'mobility.json'
            ok, info = self.engine('church-mobility', 'godot/station_trial', 'tools/verify_church_hill_mobility.gd', env={'RVA_CHURCH_MOBILITY_REPORT': str(report)})
            ok = ok and report.is_file() and read(report).get('passed') is True
            steps.append(info)
        self.add('gameplay', 'passed' if ok else 'failed', 'Existing grouped source and gameplay checks; targeted suites only when selected.', 'Inspect grouped summary and repair failing gameplay/geometry checks.', suites=list(self.suites), steps=steps)

    def gate_performance(self):
        if not self.ready('performance', world=True, render=True): return
        folder = self.out/'profile'; folder.mkdir()
        ok, info = self.engine('performance', 'godot/station_trial', 'tools/profile_free_drive.gd', render=True, env={'RVA_FREE_DRIVE_PROFILE': str(folder)}, timeout=900)
        if not ok:
            self.add('performance', 'failed', 'Profiler failed', 'Inspect log and restore full rendered route.', **info); return
        new = performance_summary(folder)
        write(self.out/'performance.json', new)
        if self.record:
            self.add('performance', 'review', 'Baseline candidate captured, not an acceptance pass.', 'Review and explicitly promote baseline candidate only after owner approval.', metrics=new, **info); return
        if not self.baseline.is_file():
            self.add('performance', 'blocked', 'No approved comparable performance baseline.', 'Run with --record-baseline on the unchanged verified build, review and promote candidate.', **info); return
        diff = regressions(read(self.baseline), new)
        self.add('performance', 'blocked' if diff is None else 'failed' if diff else 'passed', 'Incomparable settings' if diff is None else 'Matched cold/warm route comparison.', 'Repeat with baseline hardware/settings or investigate reported regressions.', regressions=diff, metrics=new, **info)

    def gate_visual(self):
        if not self.ready('visual', world=True, render=True): return
        report = self.out/'visual.json'
        config = read(self.root/'data/visual_regression.json')
        baseline = self.root/config['baseline']
        if not (baseline/'render-report.json').is_file():
            self.add('visual', 'blocked', 'Configured visual baseline is missing.',
                     'Recover the approved fixed-camera baseline on the owner machine.')
            return
        candidate = self.root/'outputs/facades/church_hill/quality-gates'/self.out.name
        ok, info = self.py('visual', ['tools/richmond_visual_regression.py', '--render',
                                    '--candidate', str(candidate), '--output', str(report)], timeout=1200)
        data = read(report) if report.exists() else {}
        counts = data.get('counts', {})
        if not ok or not data.get('pass') or not data.get('reviewed_image_count'):
            status = 'failed'
        else:
            status = 'review' if counts.get('review') else 'passed'
        self.add('visual', status, 'Fixed-camera comparison; artistic and geographic resemblance are not automatically verified.', 'Inspect changed/incomparable views using existing visual rules; retain independent visual review.', counts=counts, captures=str(candidate.relative_to(self.root)), subjective='unverified', **info)

    def execute(self, gates):
        for gate in gates:
            try: getattr(self, GATE_METHODS.get(gate, 'gate_'+gate))()
            except (OSError, ValueError, KeyError, TypeError) as e:
                self.add(gate, 'failed', str(e)[:400], 'Inspect gate inputs and logs; fix and rerun.')
        return self.rows


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--profile', choices=('remote', 'local'), default='remote')
    p.add_argument('--gate', action='append', choices=GATES)
    p.add_argument('--suite', action='append', help='Existing richmond_development.py playtest suite (with --gate gameplay)')
    p.add_argument('--godot', default=os.environ.get('GODOT'))
    p.add_argument('--baseline', type=Path, default=ROOT/'outputs/quality-gates/approved-performance.json')
    p.add_argument('--record-baseline', action='store_true')
    a = p.parse_args(argv)
    default = ROOT.parent/'.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe'
    godot = a.godot or shutil.which('godot') or shutil.which('godot4') or (str(default) if default.is_file() else None)
    if godot:
        godot = shutil.which(str(godot)) or str(Path(godot).resolve())
    parent = ROOT/'outputs/quality-gates'; parent.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix='run-', dir=parent))
    gates = list(dict.fromkeys(a.gate or (GATES if a.profile == 'local' else REMOTE_GATES)))
    if a.suite and 'gameplay' not in gates: p.error('--suite requires gameplay gate')
    if a.record_baseline and 'performance' not in gates: p.error('--record-baseline requires performance gate')
    rows = Runner(ROOT, out, godot, a.baseline.resolve(), a.record_baseline, a.suite or ()).execute(gates)
    code = 1 if any(r['status']=='failed' for r in rows) else 2 if any(r['status']!='passed' for r in rows) else 0
    report = {'schema': 'rva-quality-gate/1', 'commit': git_head(ROOT), 'profile': a.profile, 'exit': code, 'gates': rows, 'not_run': [g for g in GATES if g not in gates], 'subjective_visual_acceptance': 'unverified'}
    write(out/'summary.json', report)
    print(json.dumps({'report': str(out/'summary.json'), 'exit': code, 'gates': {r['gate']: r['status'] for r in rows}}, separators=(',', ':')))
    return code


if __name__ == '__main__':
    raise SystemExit(main())
