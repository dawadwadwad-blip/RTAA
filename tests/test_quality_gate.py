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
        q.write(self.root/'data/visual_regression.json', {'baseline': 'reference'})
        q.write(self.root/'reference/render-report.json', [])
        def fake(name, args, **kw):
            q.write(Path(args[-1]), {'pass': True, 'reviewed_image_count': 1, 'counts': {'review': 1}})
            return True, {}
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'py', side_effect=fake):
            self.r.gate_visual()
        self.assertEqual(self.r.rows[0]['status'], 'review')
        self.assertEqual(self.r.rows[0]['subjective'], 'unverified')

    def test_skipped_geo_dependency_is_blocked(self):
        with patch.object(self.r, 'tests', side_effect=[
            (True, {'tests_run': 8}),
            (True, {'tests_run': 6}),
            (False, {'blocked': True, 'tests_skipped': 3}),
        ]):
            self.r.gate_geo()
        self.assertEqual(self.r.rows[0]['status'], 'blocked')

    def test_missing_visual_baseline_does_not_run_capture(self):
        q.write(self.root/'data/visual_regression.json', {'baseline': 'missing'})
        with patch.object(self.r, 'ready', return_value=True), patch.object(self.r, 'py') as run:
            self.r.gate_visual()
        run.assert_not_called()
        self.assertEqual(self.r.rows[0]['status'], 'blocked')

    def test_no_tests_cannot_pass(self):
        (self.root/'tests').mkdir()
        self.assertFalse(self.r.tests('empty', 'test_nothing.py')[0])

    def test_road_network_missing_real_assets_is_fixture_only(self):
        with patch.object(self.r, 'tests', return_value=(True, {'tests_run': 8})):
            self.r.gate_road_network()
        row = self.r.rows[0]
        self.assertEqual(row['status'], 'blocked')
        self.assertEqual(row['validation_scope'], 'fixtures_only')
        self.assertIn('Synthetic fixture', row['reason'])
        self.assertIn('real-map', row['reason'])

    def test_road_network_real_failures_fail_and_keep_report(self):
        for path in ('data/richmond_free_drive.json', 'outputs/development/cache/streets.json',
                     'outputs/rva_gis_east_main/east_main.json', 'outputs/rva_gis/rva_roads.geojson',
                     'outputs/rva_gis/rva_gis_manifest.json',
                     'godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn'):
            q.write(self.root / path, {})
        self.r.godot = 'godot'
        def fake_engine(name, project, script, **kw):
            Path(kw['env']['RVA_ROAD_COLLISION_OUTPUT']).write_text('{}', encoding='utf-8')
            return True, {}
        def fake_py(name, args, **kw):
            q.write(Path(args[args.index('--output') + 1]), {
                'schema': 'rva-road-network-validation/1', 'validation_kind': 'real_map',
                'dataset': 'Shockoe and Church Hill opening',
                'summary': {'failure_count': 1, 'collision_holes_verified': True,
                            'counts_by_category': {'sidewalk_gap': 1}},
            })
            Path(args[args.index('--map') + 1]).write_text('<svg/>', encoding='utf-8')
            return True, {}
        with patch.object(self.r, 'tests', return_value=(True, {'tests_run': 8})), \
                patch.object(self.r, 'engine', side_effect=fake_engine), \
                patch.object(self.r, 'py', side_effect=fake_py):
            self.r.gate_road_network()
        row = self.r.rows[0]
        self.assertEqual(row['status'], 'failed')
        self.assertEqual(row['validation_scope'], 'real_map')
        self.assertEqual(row['report'], 'road-network.json')
        self.assertEqual(row['map'], 'road-network-map.svg')
        self.assertIn('1 failures', row['reason'])

    def test_cli_exit_and_report(self):
        with patch.object(q, 'ROOT', self.root), patch.object(q.shutil, 'which', return_value=None), patch.dict(q.os.environ, {}, clear=True):
            code = q.main(['--gate', 'fixtures'])
        self.assertEqual(code, 2)
        report = q.read(next(self.root.glob('outputs/quality-gates/run-*/summary.json')))
        self.assertEqual(report['gates'][0]['status'], 'blocked')
        self.assertIn('visual', report['not_run'])


if __name__ == '__main__':
    unittest.main()
