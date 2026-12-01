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


if __name__ == '__main__':
    unittest.main()
