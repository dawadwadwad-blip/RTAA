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

    def test_cli_exit_and_report(self):
        with patch.object(q, 'ROOT', self.root), patch.object(q.shutil, 'which', return_value=None), patch.dict(q.os.environ, {}, clear=True):
            code = q.main(['--gate', 'fixtures'])
        self.assertEqual(code, 2)
        report = q.read(next(self.root.glob('outputs/quality-gates/run-*/summary.json')))
        self.assertEqual(report['gates'][0]['status'], 'blocked')
        self.assertIn('visual', report['not_run'])


if __name__ == '__main__':
    unittest.main()
