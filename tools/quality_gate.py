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
GATES = ('art-assets', 'assets', 'fixtures', 'campaign', 'traffic', 'geo', 'gameplay', 'performance', 'visual', 'setpieces', 'integration')
REMOTE_GATES = ('art-assets', 'assets', 'fixtures', 'campaign', 'traffic', 'geo', 'setpieces', 'integration')
SET_PIECES = ('retreat', 'birdie', 'craving')
ERROR = re.compile(r'^\s*(?:SCRIPT ERROR:|ERROR:|Parse Error:|FAIL:)', re.M)
# Logged by Godot's editor startup on a desktop without fontconfig. Headless
# fixture suites do not use system fonts, so this alone is not a source failure.
ENVIRONMENT_ONLY = re.compile(r'^\s*ERROR: Unable to load fontconfig, system font support is disabled\.$')
ART_FAMILIES = ('vehicle', 'character', 'prop', 'civic', 'vegetation', 'skeleton', 'pedestrian', 'material')
GATE_METHODS = {'art-assets': 'gate_art_assets'}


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
        for p in ('user', 'config'):
            (out/p).mkdir(parents=True, exist_ok=True)

    def add(self, gate, status, reason, action='', **extra):
        self.rows.append(dict(gate=gate, status=status, reason=reason, remediation=action, **extra))

    def run(self, name, args, timeout=180, env=None, engine=False, allow_environment_diagnostics=False):
        log = self.out / (name + '.log')
        start = time.monotonic()
        try:
            with log.open('wb') as f:
                p = subprocess.run([str(x) for x in args], cwd=self.root, env=self.env | (env or {}), stdout=f, stderr=subprocess.STDOUT, timeout=timeout)
            content = log.read_text(encoding='utf-8', errors='replace')
            lines = content.splitlines()
            engine_errors = [line for line in lines if ERROR.search(line)]
            diagnostics = []
            if engine and allow_environment_diagnostics:
                diagnostics = sorted({line for line in engine_errors if ENVIRONMENT_ONLY.match(line)})
                engine_errors = [line for line in engine_errors if not ENVIRONMENT_ONLY.match(line)]
            ok = p.returncode == 0 and (not engine or not engine_errors)
            excerpt = [s[:300] for s in lines if ERROR.search(s) or 'Traceback' in s or 'FAILED' in s or 'Error' in s][-8:]
            info = dict(log=log.name, exit=p.returncode, seconds=round(time.monotonic()-start, 2), errors=excerpt)
            if diagnostics:
                info['environment_diagnostics'] = diagnostics
            return ok, info
        except (OSError, subprocess.TimeoutExpired) as e:
            return False, dict(log=log.name, error=str(e)[:400], seconds=round(time.monotonic()-start, 2))

    def py(self, name, args, **kw):
        return self.run(name, [sys.executable, *args], **kw)

    def tests(self, name, pattern):
        ok, info = self.py(name, ['-m', 'unittest', 'discover', '-s', 'tests', '-p', pattern, '-v'])
        log = (self.out/info['log']).read_text(encoding='utf-8', errors='replace') if (self.out/info['log']).exists() else ''
        count = re.search(r'Ran (\d+) tests?', log)
        ok = ok and bool(count and int(count.group(1)) > 0) and not re.search(r'skipped=\d+|\bskipped\s+[\'\"]', log)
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
        if not self.ready('fixtures'): return
        result = [self.run('core-import', [self.godot, '--headless', '--path', 'godot/gameplay_core', '--import'], engine=True, allow_environment_diagnostics=True)]
        if result[0][0]:
            result += [self.engine(s, 'godot/gameplay_core', 'tests/'+s+'.gd') for s in ('run_cases', 'run_systems')]
        self.add('fixtures', 'passed' if all(x[0] for x in result) else 'failed', 'Portable Godot import and both fixture suites.', 'Inspect engine logs and repair failing fixture or source.', steps=[x[1] for x in result])

    def gate_campaign(self):
        if not self.ready('campaign'): return
        result = [self.engine('autumn-playtest', 'godot/gameplay_core', 'tests/run_autumn.gd'),
                  self.engine('autumn-trial', 'godot/gameplay_core', 'tests/run_autumn_trial.gd')]
        report = self.root/'outputs/autumn_campaign/report.json'
        data = read(report) if report.is_file() else {}
        assertions = data.get('assertions', {})
        ok = all(x[0] for x in result) and assertions.get('failed') == 0 and int(assertions.get('checks', 0)) > 0
        self.add('campaign', 'passed' if ok else 'failed', 'Portable Autumn campaign playtester and interactive trial; the production Pilot save and scene are untouched.', 'Inspect the playtest report and repair the campaign data, state machine or trial scene.', report=str(report.relative_to(self.root)) if report.is_file() else '', steps=[x[1] for x in result])

    def gate_traffic(self):
        ok, info = self.engine('traffic', 'godot/gameplay_core', 'tests/run_traffic.gd')
        report = self.root/'outputs/traffic_sim/report.json'
        data = read(report) if report.is_file() else {}
        benchmark = data.get('benchmark', {})
        acceptance = data.get('acceptance', {})
        ok = ok and int(data.get('checks', 0)) > 0 and data.get('failed') == 0 \
            and benchmark.get('passed') is True and bool(acceptance) and all(acceptance.values())
        self.add('traffic', 'passed' if ok else 'failed', 'Portable lane-aware traffic, signals, stop signs, spawning, pedestrians, neighborhood density, time-of-day and distance LOD on a synthetic grid; no rendered or Richmond-geography validation.', 'Inspect outputs/traffic_sim/report.json; repair the graph, agents or benchmark, then validate a rendered build on the owner machine.', report=str(report.relative_to(self.root)) if report.is_file() else '', steps=[info])

    def gate_setpieces(self):
        if not self.ready('setpieces'): return
        report = self.out/'setpieces.json'
        ok, info = self.engine('setpieces', 'godot/gameplay_core', 'tests/run_setpieces.gd',
                               env={'RVA_SETPIECE_REPORT': str(report)}, timeout=600)
        data = read(report) if report.is_file() else {}
        checks = data.get('checks')
        failed = data.get('failures')
        runs = data.get('playthroughs', [])
        covered = {r.get('set_piece') for r in runs if isinstance(r, dict)}
        playable = set(SET_PIECES) <= covered
        valid = bool(report.is_file() and ok and isinstance(checks, int) and checks > 0 and not failed and playable)
        self.add('setpieces', 'passed' if valid else 'failed',
                 'Deterministic input-driven playthroughs cover all three set pieces.' if valid else
                 'Set-piece report missing, empty, failing, or not covering all three prototypes.',
                 'Inspect the set-piece log and report; repair the failing scenario or restore the report path.',
                 checks=checks, failed=len(failed or []), playthroughs=len(runs),
                 covered=sorted(covered), **info)

    def gate_art_assets(self):
        if not self.ready('art-assets'): return
        report = self.out/'art-assets.json'
        ok, info = self.engine('art-assets', 'godot/gameplay_core', 'tests/run_art_assets.gd',
                               env={'RVA_ART_REPORT': str(report)}, timeout=600)
        data = read(report) if report.is_file() else {}
        checks = data.get('checks')
        failed = data.get('failures')
        assets = [a for a in data.get('assets', []) if isinstance(a, dict)]
        groups = data.get('groups', {})
        families = sorted({a.get('family') for a in assets})
        licensed = all(isinstance(a.get('license'), str) and a['license'].strip() for a in assets)
        regenerative = all('build_art.gd' in str(a.get('regeneration', '')) for a in assets)
        benchmark = data.get('benchmark', {})
        pedestrians = benchmark.get('pedestrian_ms')
        budget_ms = benchmark.get('budget_ms')
        triangles = benchmark.get('total_library_triangles', 0)
        measured = isinstance(pedestrians, int) and isinstance(budget_ms, int) and 0 <= pedestrians <= budget_ms
        valid = bool(report.is_file() and ok and isinstance(checks, int) and checks > 0
                     and not failed and assets and licensed and regenerative
                     and set(ART_FAMILIES) <= set(families) and measured
                     and isinstance(triangles, int) and triangles > 0
                     and groups and all(g.get('passed') for g in groups.values())
                     and data.get('limitations'))
        self.add('art-assets', 'passed' if valid else 'failed',
                 'Procedural assets build deterministically within budget; look and feel remain unverified without rendered evidence.' if valid else
                 'Art report missing, empty, failing, unlicensed, missing a family, or over its provisional budget.',
                 'Inspect the art log and outputs/art/report.json; repair the factory, the suite or the catalogue.',
                 checks=checks, failed=len(failed or []), assets=len(assets), families=families,
                 triangles=triangles, pedestrian_ms=pedestrians, subjective='unverified', **info)

    def gate_integration(self):
        if not self.ready('integration'): return
        report = self.out/'integration.json'
        stability = self.out/'integration-stability.json'
        results = [self.engine('integration', 'godot/gameplay_core', 'tests/run_integration.gd',
                               env={'RVA_INTEGRATION_REPORT': str(report)}, timeout=900)]
        results.append(self.engine('integration-stability', 'godot/gameplay_core',
                                   'tests/run_integration_stability.gd',
                                   env={'RVA_INTEGRATION_STABILITY': str(stability)}, timeout=900))
        data = read(report) if report.is_file() else {}
        long_run = read(stability) if stability.is_file() else {}
        checks = data.get('checks')
        stability_checks = long_run.get('checks')
        acceptance = data.get('acceptance', {})
        required = {'scene', 'walk', 'drive', 'campaign', 'traffic', 'save', 'civic', 'preview', 'negatives'}
        valid = bool(all(x[0] for x in results)
                     and report.is_file() and isinstance(checks, int) and checks > 0
                     and not data.get('failures')
                     and required <= set(acceptance) and all(acceptance.values())
                     and stability.is_file() and isinstance(stability_checks, int)
                     and stability_checks > 0 and not long_run.get('failures')
                     and long_run.get('bounded') is True)
        self.add('integration', 'passed' if valid else 'failed',
                 'One playable sandbox: real walking and driving input, moving traffic and pedestrians, the Autumn campaign bound to street locations, visible civic consequences, save/continue and a set-piece preview; still a synthetic neighborhood with no rendered review.' if valid else
                 'Integration report missing, empty, failing, missing an acceptance group, or the bounded stability session failed.',
                 'Inspect the integration logs and reports; repair the demo scene, its campaign wiring or the stability failures.',
                 checks=checks, acceptance=sorted(k for k, v in acceptance.items() if v),
                 stability_checks=stability_checks,
                 simulated_seconds=long_run.get('simulated_seconds'), **results[-1][1])

    def gate_geo(self):
        results = [self.tests(name, 'test_'+name+'.py') for name in ('richmond_free_drive', 'pilot_contract', 'pilot_building_heights')]
        self.add('geo', 'passed' if all(x[0] for x in results) else 'failed', 'Road topology, projection controls and building-height fixture tests; not proof of real-world facade accuracy.', 'Fix fixture failures or install existing GIS requirements; validate actual map on owner machine.', steps=[x[1] for x in results])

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
        ok, info = self.py('visual', ['tools/richmond_visual_regression.py', '--render', '--output', str(report)], timeout=1200)
        data = read(report) if report.exists() else {}
        counts = data.get('counts', {})
        if not ok or not data.get('pass') or not data.get('reviewed_image_count'):
            status = 'failed'
        else:
            status = 'review' if counts.get('review') else 'passed'
        self.add('visual', status, 'Fixed-camera comparison; artistic and geographic resemblance are not automatically verified.', 'Inspect changed/incomparable views using existing visual rules; retain independent visual review.', counts=counts, subjective='unverified', **info)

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
