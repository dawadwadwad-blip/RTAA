import csv
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import quality_gate as q


class GateTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.out = self.root / 'out'
        self.out.mkdir()
        self.r = q.Runner(self.root, self.out, None, self.root/'baseline.json')

    def test_missing_local_resources_block(self):
        self.r.execute(['fixtures', 'gameplay', 'performance', 'visual'])
        self.assertEqual([x['status'] for x in self.r.rows], ['blocked']*4)

    def test_zero_exit_engine_error_fails(self):
        ok, _ = self.r.run('error', [sys.executable, '-c', 'print("SCRIPT ERROR: broken")'], engine=True)
        self.assertFalse(ok)

    def test_child_failure(self):
        ok, _ = self.r.run('error', [sys.executable, '-c', 'raise SystemExit(4)'])
        self.assertFalse(ok)

    def test_asset_missing_generated_not_hidden(self):
        def fake(name, args, **kw):
            q.write(Path(args[-1]), {'problem_count': 0, 'projects': [{'missing_local_assets': ['generated.tscn']}]})
            return True, {}
        with patch.object(self.r, 'py', side_effect=fake):
            self.r.gate_assets()
        self.assertEqual(self.r.rows[0]['status'], 'passed')
        self.assertEqual(self.r.rows[0]['missing_local'], ['generated.tscn'])

    def test_performance_comparison(self):
        def sample(n, adapter='same'):
            return {'settings': {'gpu': adapter}, 'laps': {k: {'median_ms': n, 'p95_ms': n, 'max_ms': n, 'hitches': n} for k in ('cold','warm')}}
        self.assertEqual(q.regressions(sample(20), sample(20)), [])
        self.assertEqual(len(q.regressions(sample(20), sample(30))), 8)
        self.assertIsNone(q.regressions(sample(20), sample(20, 'different')))

    def test_visual_change_is_review_not_pass(self):
        def fake(name, args, **kw):
            q.write(Path(args[-1]), {'pass': True, 'reviewed_image_count': 1, 'counts': {'review': 1}})
            return True, {}
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'py', side_effect=fake):
            self.r.gate_visual()
        self.assertEqual(self.r.rows[0]['status'], 'review')
        self.assertEqual(self.r.rows[0]['subjective'], 'unverified')

    def test_fontconfig_diagnostic_is_environment_only(self):
        ok, info = self.r.run('fontconfig', [sys.executable, '-c', 'print("ERROR: Unable to load fontconfig, system font support is disabled.")'], engine=True, allow_environment_diagnostics=True)
        self.assertTrue(ok)
        self.assertEqual(len(info['environment_diagnostics']), 1)

    def test_fontconfig_diagnostic_fails_without_opt_in(self):
        ok, _ = self.r.run('fontconfig', [sys.executable, '-c', 'print("ERROR: Unable to load fontconfig, system font support is disabled.")'], engine=True)
        self.assertFalse(ok)

    def test_mixed_engine_error_still_fails(self):
        ok, _ = self.r.run('mixed', [sys.executable, '-c', 'print("ERROR: Unable to load fontconfig, system font support is disabled."); print("SCRIPT ERROR: broken")'], engine=True, allow_environment_diagnostics=True)
        self.assertFalse(ok)

    def test_fixtures_runs_both_suites_after_clean_import(self):
        calls = []
        def fake(name, *args, **kw):
            calls.append(name)
            return True, {'log': name + '.log', 'exit': 0, 'errors': []}
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'run', side_effect=fake):
            self.r.gate_fixtures()
        self.assertEqual(self.r.rows[0]['status'], 'passed')
        self.assertEqual(calls, ['core-import', 'run_cases', 'run_systems'])

    def test_fixtures_stops_on_failed_import(self):
        calls = []
        def fake(name, *args, **kw):
            calls.append(name)
            return False, {'log': name + '.log', 'exit': 0, 'errors': ['SCRIPT ERROR: broken']}
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'run', side_effect=fake):
            self.r.gate_fixtures()
        self.assertEqual(self.r.rows[0]['status'], 'failed')
        self.assertEqual(calls, ['core-import'])

    def test_no_tests_cannot_pass(self):
        (self.root/'tests').mkdir()
        self.assertFalse(self.r.tests('empty', 'test_nothing.py')[0])

    def test_setpieces_need_a_report(self):
        with patch.object(self.r, 'ready', return_value=True):
            self.r.gate_setpieces()
        self.assertEqual(self.r.rows[0]['status'], 'failed')

    def test_setpieces_need_every_prototype(self):
        def fake(name, project, script, **kw):
            q.write(Path(kw['env']['RVA_SETPIECE_REPORT']), {
                'checks': 30, 'failures': [],
                'playthroughs': [{'set_piece': 'retreat'}, {'set_piece': 'birdie'}]})
            return True, {}
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'engine', side_effect=fake):
            self.r.gate_setpieces()
        self.assertEqual(self.r.rows[0]['status'], 'failed')
        self.assertEqual(self.r.rows[0]['covered'], ['birdie', 'retreat'])

    def test_setpieces_zero_checks_cannot_pass(self):
        def fake(name, project, script, **kw):
            q.write(Path(kw['env']['RVA_SETPIECE_REPORT']), {
                'checks': 0, 'failures': [],
                'playthroughs': [{'set_piece': p} for p in q.SET_PIECES]})
            return True, {}
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'engine', side_effect=fake):
            self.r.gate_setpieces()
        self.assertEqual(self.r.rows[0]['status'], 'failed')

    def test_setpieces_pass_with_all_three_playthroughs(self):
        def fake(name, project, script, **kw):
            q.write(Path(kw['env']['RVA_SETPIECE_REPORT']), {
                'checks': 87, 'failures': [],
                'playthroughs': [{'set_piece': p} for p in q.SET_PIECES]})
            return True, {}
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'engine', side_effect=fake):
            self.r.gate_setpieces()
        self.assertEqual(self.r.rows[0]['status'], 'passed')
        self.assertEqual(self.r.rows[0]['checks'], 87)

    def test_remote_profile_includes_setpieces(self):
        self.assertIn('setpieces', q.REMOTE_GATES)
        self.assertIn('performance', q.GATES)

    def test_cli_exit_and_report(self):
        with patch.object(q, 'ROOT', self.root), patch.object(q.shutil, 'which', return_value=None), patch.dict(q.os.environ, {}, clear=True):
            code = q.main(['--gate', 'fixtures'])
        self.assertEqual(code, 2)
        report = q.read(next(self.root.glob('outputs/quality-gates/run-*/summary.json')))
        self.assertEqual(report['gates'][0]['status'], 'blocked')
        self.assertIn('visual', report['not_run'])

    def art_report(self, **overrides):
        assets = [{'id': f'asset_{family}', 'family': family,
                   'license': 'project-procedural',
                   'regeneration': 'godot --headless --script res://tools/build_art.gd',
                   'triangles': 12, 'budget': 100} for family in q.ART_FAMILIES]
        report = {'checks': 77, 'failures': [], 'assets': assets,
                  'groups': {'catalog': {'passed': True}, 'animations': {'passed': True}},
                  'benchmark': {'pedestrian_ms': 36, 'budget_ms': 4000, 'total_library_triangles': 14340},
                  'limitations': ['Headless only; visual quality unverified.']}
        report.update(overrides)
        return report

    def art_gate(self, report):
        def fake(name, project, script, **kw):
            if report is not None:
                q.write(Path(kw['env']['RVA_ART_REPORT']), report)
            return True, {}
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'engine', side_effect=fake):
            self.r.gate_art_assets()
        return self.r.rows[0]

    def test_art_assets_gate_is_registered(self):
        self.assertIn('art-assets', q.GATES)
        self.assertEqual(q.GATE_METHODS['art-assets'], 'gate_art_assets')

    def test_art_assets_need_a_report(self):
        self.assertEqual(self.art_gate(None)['status'], 'failed')

    def test_art_assets_zero_checks_cannot_pass(self):
        self.assertEqual(self.art_gate(self.art_report(checks=0))['status'], 'failed')

    def test_art_assets_require_licence_and_regeneration(self):
        report = self.art_report()
        report['assets'][0]['license'] = ''
        self.assertEqual(self.art_gate(report)['status'], 'failed')
        report = self.art_report()
        report['assets'][0]['regeneration'] = 'unknown'
        self.assertEqual(self.art_gate(report)['status'], 'failed')

    def test_art_assets_require_every_family(self):
        report = self.art_report()
        report['assets'] = [a for a in report['assets'] if a['family'] != 'skeleton']
        self.assertEqual(self.art_gate(report)['status'], 'failed')

    def test_art_assets_over_budget_fails(self):
        report = self.art_report(benchmark={'pedestrian_ms': 9000, 'budget_ms': 4000, 'total_library_triangles': 14340})
        self.assertEqual(self.art_gate(report)['status'], 'failed')

    def test_art_assets_pass_with_a_complete_report(self):
        row = self.art_gate(self.art_report())
        self.assertEqual(row['status'], 'passed')
        self.assertEqual(row['checks'], 77)
        self.assertEqual(row['subjective'], 'unverified')


    def integration_reports(self, **overrides):
        acceptance = {name: True for name in
                      ('scene', 'walk', 'drive', 'campaign', 'traffic', 'save',
                       'civic', 'preview', 'negatives')}
        report = {'schema': 'rva-integration-report/1', 'checks': 82, 'failures': [],
                  'acceptance': acceptance}
        stability = {'schema': 'rva-integration-stability/1', 'checks': 96,
                     'failures': [], 'bounded': True, 'simulated_seconds': 300.0}
        report.update(overrides.get('report', {}))
        stability.update(overrides.get('stability', {}))
        return report, stability

    def integration_gate(self, reports):
        def fake(name, project, script, **kw):
            if reports[0] is not None:
                env = kw['env']
                if 'RVA_INTEGRATION_REPORT' in env:
                    q.write(Path(env['RVA_INTEGRATION_REPORT']), reports[0])
                if 'RVA_INTEGRATION_STABILITY' in env:
                    q.write(Path(env['RVA_INTEGRATION_STABILITY']), reports[1])
            return True, {}
        with patch.object(self.r, 'ready', return_value=True), \
                patch.object(self.r, 'engine', side_effect=fake):
            self.r.gate_integration()
        return self.r.rows[0]

    def test_integration_gate_is_registered(self):
        self.assertIn('integration', q.GATES)
        self.assertIn('integration', q.REMOTE_GATES)

    def test_integration_need_reports(self):
        self.assertEqual(self.integration_gate((None, None))['status'], 'failed')

    def test_integration_zero_checks_cannot_pass(self):
        report, stability = self.integration_reports(report={'checks': 0})
        self.assertEqual(self.integration_gate((report, stability))['status'], 'failed')

    def test_integration_missing_acceptance_group_fails(self):
        report, stability = self.integration_reports()
        report['acceptance']['save'] = False
        self.assertEqual(self.integration_gate((report, stability))['status'], 'failed')
        report, stability = self.integration_reports()
        del report['acceptance']['drive']
        self.assertEqual(self.integration_gate((report, stability))['status'], 'failed')

    def test_integration_unbounded_stability_fails(self):
        report, stability = self.integration_reports(stability={'bounded': False})
        self.assertEqual(self.integration_gate((report, stability))['status'], 'failed')

    def test_integration_pass_with_complete_reports(self):
        report, stability = self.integration_reports()
        row = self.integration_gate((report, stability))
        self.assertEqual(row['status'], 'passed')
        self.assertEqual(row['checks'], 82)
        self.assertEqual(row['simulated_seconds'], 300.0)


if __name__ == '__main__':
    unittest.main()
