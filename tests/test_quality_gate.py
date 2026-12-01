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
            q.write(Path(args[-1]), {'problem_count': 0, 'projects': [{
                'missing_gis_assets': ['gis/scene.tscn'],
                'missing_bake_assets': ['bake/facades.tscn'],
                'missing_local_assets': ['generated.tscn'],
                'missing_checked_in_assets': []}]})
            return True, {}
        with patch.object(self.r, 'py', side_effect=fake):
            self.r.gate_assets()
        self.assertEqual(self.r.rows[0]['status'], 'passed')
        self.assertEqual(self.r.rows[0]['missing_gis'], ['gis/scene.tscn'])
        self.assertEqual(self.r.rows[0]['missing_bake'], ['bake/facades.tscn'])
        self.assertEqual(self.r.rows[0]['missing_local'], ['generated.tscn'])
        self.assertEqual(self.r.rows[0]['missing_checked_in'], [])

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

    def test_no_tests_cannot_pass(self):
        (self.root/'tests').mkdir()
        self.assertFalse(self.r.tests('empty', 'test_nothing.py')[0])

    def test_skipped_tests_block(self):
        (self.root/'tests').mkdir()
        (self.root/'tests'/'test_skip.py').write_text(
            'import unittest\n'
            'class T(unittest.TestCase):\n'
            '    @unittest.skip("optional dependency")\n'
            '    def test_skip(self):\n'
            '        pass\n', encoding='utf-8')
        ok, info = self.r.tests('skip', 'test_skip.py', python=sys.executable)
        self.assertFalse(ok)
        self.assertEqual(info['outcome'], 'blocked')
        self.assertEqual(info['skipped'], 1)

    def test_geo_without_gis_python_blocks(self):
        self.r.gis_python = None
        self.r.gate_geo()
        self.assertEqual(self.r.rows[0]['status'], 'blocked')

    def test_geo_gis_dependency_blocks(self):
        self.r.gis_python = sys.executable
        with patch.object(self.r, 'run', return_value=(False, {'log': 'geo-python.log', 'exit': 1})):
            self.r.gate_geo()
        self.assertEqual(self.r.rows[0]['status'], 'blocked')

    def test_geo_failure_outranks_block(self):
        def fake(name, pattern, python=None):
            outcome = 'failed' if name == 'richmond_free_drive' else 'blocked'
            return False, {'outcome': outcome, 'log': name + '.log'}
        self.r.gis_python = sys.executable
        with patch.object(self.r, 'gis_ready', return_value=True), patch.object(self.r, 'tests', side_effect=fake):
            self.r.gate_geo()
        self.assertEqual(self.r.rows[0]['status'], 'failed')

    def test_cli_exit_and_report(self):
        with patch.object(q, 'ROOT', self.root), patch.object(q.shutil, 'which', return_value=None), patch.dict(q.os.environ, {}, clear=True):
            code = q.main(['--gate', 'fixtures'])
        self.assertEqual(code, 2)
        report = q.read(next(self.root.glob('outputs/quality-gates/run-*/summary.json')))
        self.assertEqual(report['gates'][0]['status'], 'blocked')
        self.assertIn('visual', report['not_run'])


if __name__ == '__main__':
    unittest.main()
