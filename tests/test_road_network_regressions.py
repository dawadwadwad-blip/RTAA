import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "tools" / "road_network_validate.py"
FIXTURES = ROOT / "tests" / "fixtures" / "road_network"


def run_tool(chunks_path, output, map_path, intended_path=None):
    cmd = [sys.executable, str(TOOL), "--chunks", str(chunks_path), "--output", str(output), "--map", str(map_path)]
    if intended_path:
        cmd.extend(["--intended", str(intended_path)])
    return subprocess.run(cmd, cwd=ROOT, text=True, capture_output=True)


class RoadNetworkRegressionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.clean_data = json.loads((FIXTURES / "clean_city.json").read_text(encoding="utf-8"))
        cls.broken_data = json.loads((FIXTURES / "broken_city.json").read_text(encoding="utf-8"))

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.out = Path(self.temp.name)

    def test_malformed_edge_link_missing_key(self):
        data = json.loads(json.dumps(self.clean_data))
        # Remove 'b' key from first edge
        if data["network"]["edges"]:
            del data["network"]["edges"][0]["b"]
        chunks_path = self.out / "malformed_edge.json"
        chunks_path.write_text(json.dumps(data), encoding="utf-8")
        report_path = self.out / "report.json"
        map_path = self.out / "map.svg"

        res = run_tool(chunks_path, report_path, map_path)
        self.assertNotEqual(res.returncode, 0)

    def test_invalid_node_reference_unknown_id(self):
        data = json.loads(json.dumps(self.clean_data))
        # Set 'b' key to an unknown node id
        if data["network"]["edges"]:
            data["network"]["edges"][0]["b"] = "missing_node"
        chunks_path = self.out / "invalid_node.json"
        chunks_path.write_text(json.dumps(data), encoding="utf-8")
        report_path = self.out / "report.json"
        map_path = self.out / "map.svg"

        res = run_tool(chunks_path, report_path, map_path)
        self.assertNotEqual(res.returncode, 0)

    def test_disconnected_network_intersection(self):
        chunks_path = self.out / "broken_city.json"
        chunks_path.write_text(json.dumps(self.broken_data), encoding="utf-8")
        report_path = self.out / "report.json"
        map_path = self.out / "map.svg"

        res = run_tool(chunks_path, report_path, map_path)
        self.assertEqual(res.returncode, 1)
        report = json.loads(report_path.read_text(encoding="utf-8"))
        disconnected = [row for row in report["failures"] if row["category"] == "disconnected_intersection"]
        self.assertTrue(len(disconnected) > 0)


if __name__ == "__main__":
    unittest.main()
