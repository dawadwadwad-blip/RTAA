"""Deterministic regression tests for the façade reference-validation gate."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import facade_reference_gate as gate
import quality_gate as q


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2), encoding="utf-8")


def building(bid, osm_id, label, **extra):
    row = {
        "id": bid,
        "osm_id": osm_id,
        "label": label,
        "addr_street_norm": "east franklin street",
        "front_road_name": "East Franklin Street",
        "world_cx": 100.0,
        "world_cz": 100.0,
        "roof_shape": "flat",
        "roof_style": "standing_seam",
        "arch_class": "italianate_rowhouse",
        "porch_type": "full_covered",
        "bay_count": 2,
        "cornice_style": "molded",
        "window_style": "2over2",
        "wall_color": "#9e5942",
    }
    row.update(extra)
    return row


def site(osm_id, address, pilot, block, views=None):
    return {
        "id": f"osm/way/{osm_id}",
        "address": address,
        "pilot": pilot,
        "block": block,
        "views": views or [],
    }


def view(pano_id, clear_samples=3, distance_m=10.0, incidence_deg=25.0):
    return {
        "filename": pano_id + ".jpg",
        "pano_id": pano_id,
        "clear_samples": clear_samples,
        "distance_m": distance_m,
        "incidence_deg": incidence_deg,
        "primary": True,
        "pilot_front": True,
    }


class FacadeReferenceGateTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.specs_path = self.root / "specs.json"
        self.registry_path = self.root / "sites.json"
        self.imagery_path = self.root / "imagery.json"
        self.metadata_path = self.root / "metadata.json"
        self.edits_path = self.root / "edits.json"

        specs = [
            building("CH-A", 1, "2702 E Franklin St"),
            building("CH-B", 2, "2704 E Franklin St", roof_shape="gabled"),
            building("CH-C", 3, "2706 E Franklin St"),
            building("CH-D", 4, "2804 E Franklin St"),
            building("CH-E", 5, "2808 E Franklin St", bay_count=3,
                     window_style="6over6", cornice_style="bracketed"),
            building("CH-F", 6, "2810 E Franklin St", roof_shape="gabled"),
            building("CH-G", 7, "2812 E Franklin St"),
            building("CH-H", 8, "2900 E Grace Street", addr_street_norm="east grace street",
                     front_road_name="East Grace Street"),
            building("CH-I", 9, "2902 E Grace Street", addr_street_norm="east grace street",
                     front_road_name="East Grace Street"),
            building("CH-J", 10, "2910 E Grace Street", addr_street_norm="east grace street",
                     front_road_name="East Grace Street"),
        ]
        registry = [
            site(1, "2702 East Franklin Street", "CH-A", "East Franklin Street/1/2",
                 [view("pano-a", clear_samples=3)]),
            site(2, "2704 East Franklin Street", "CH-B", "East Franklin Street/1/2"),
            site(3, "2706 East Franklin Street", "CH-C", "East Franklin Street/1/2",
                 [view("pano-c", clear_samples=1)]),
            site(4, "2718 East Franklin Street", "CH-D", "East Franklin Street/1/2",
                 [view("pano-d", clear_samples=3)]),
            site(5, "2808 East Franklin Street", "CH-E", "East Franklin Street/1/2",
                 [view("pano-e", clear_samples=3)]),
            site(6, "2810 East Franklin Street", "CH-F", "East Franklin Street/1/2",
                 [view("pano-f", clear_samples=3)]),
            site(7, "2812 East Franklin Street", "CH-G", "East Franklin Street/1/2"),
            site(8, "2900 East Grace Street", "CH-H", "East Grace Street/3/4"),
            site(9, "2902 East Grace Street", "CH-I", "East Grace Street/3/4"),
            site(10, "2910 East Grace Street", "CH-J", "East Grace Street/3/4"),
        ]
        # Explicit feature/roof support for CH-E's roof only; its requested
        # 6over6 windows, bracketed cornice and third bay stay unsupported.
        registry[4]["supported_roof_shapes"] = ["gabled"]
        registry[4]["supported_features"] = ["italianate_rowhouse", "full_covered"]
        imagery = {
            "schema": "rva-mapillary-wall-candidates/2",
            "thresholds": {
                "min_quality": 0.4,
                "min_frontality": 0.35,
                "max_distance_m": 75.0,
                "min_estimated_pixels_per_m": 4.0,
            },
            "matches": [
                {
                    "building_id": "osm/way/8",
                    "wall_id": "osm/way/8/part/0/ring/0/edge/0",
                    "address": "2900 East Grace Street",
                    "match_status": "geometric_candidate_confirmed",
                    "best": {
                        "image_id": "9008", "quality_score": 0.9, "frontality": 0.9,
                        "distance_m": 12.0, "estimated_pixels_per_m": 20.0,
                    },
                },
                {
                    "building_id": "osm/way/9",
                    "wall_id": "osm/way/9/part/0/ring/0/edge/0",
                    "address": "2902 East Grace Street",
                    "match_status": "geometric_candidate_confirmed",
                    "best": {
                        "image_id": "9009", "quality_score": 0.1, "frontality": 0.9,
                        "distance_m": 12.0, "estimated_pixels_per_m": 20.0,
                    },
                },
                {
                    "building_id": "osm/way/10",
                    "wall_id": "osm/way/10/part/0/ring/0/edge/0",
                    "address": "3000 East Grace Street",
                    "match_status": "geometric_candidate_confirmed",
                    "best": {
                        "image_id": "9010", "quality_score": 0.9, "frontality": 0.9,
                        "distance_m": 12.0, "estimated_pixels_per_m": 20.0,
                    },
                },
            ],
        }
        metadata = {"panos": [{"id": "9008"}]}
        edits = {"CH-G": {"osm_id": 7, "changes": {"arch_class": "italianate_rowhouse"}}}

        write_json(self.specs_path, {"schema": "church-hill-pilot/v3", "buildings": specs})
        write_json(self.registry_path, registry)
        write_json(self.imagery_path, imagery)
        write_json(self.metadata_path, metadata)
        write_json(self.edits_path, edits)
        self.paths = {
            "specs": self.specs_path,
            "registry": self.registry_path,
            "imagery": self.imagery_path,
            "metadata": self.metadata_path,
            "authored_edits": self.edits_path,
        }

    def run_gate(self):
        return gate.run(self.paths, self.root / "out/validation.json",
                        self.root / "out/missing-photos.json")

    def test_decisions_flags_and_authored_preservation(self):
        validation, missing, _, _, _ = self.run_gate()
        by_id = {row["building_id"]: row for row in validation["buildings"]}
        self.assertEqual(by_id["CH-A"]["detail_mode"], "reference_validated")
        self.assertEqual(by_id["CH-A"]["review_flags"], [])
        self.assertEqual(by_id["CH-A"]["reliable_photo_ids"], ["pano-a"])
        self.assertTrue(by_id["CH-A"]["custom_details_allowed"])

        self.assertEqual(by_id["CH-B"]["detail_mode"], "plain_shell")
        self.assertFalse(by_id["CH-B"]["custom_details_allowed"])
        self.assertIn("missing_reference_photo", by_id["CH-B"]["review_flags"])
        self.assertIn("roof_shape", by_id["CH-B"]["suppressed_details"])

        self.assertEqual(by_id["CH-C"]["detail_mode"], "plain_shell")
        self.assertIn("photo_obscured", by_id["CH-C"]["review_flags"])

        self.assertEqual(by_id["CH-D"]["detail_mode"], "plain_shell")
        self.assertIn("address_mismatch", by_id["CH-D"]["review_flags"])

        self.assertEqual(by_id["CH-E"]["detail_mode"], "reference_validated")
        self.assertIn("unsupported_facade_detail", by_id["CH-E"]["review_flags"])
        self.assertNotIn("unsupported_roofline", by_id["CH-E"]["review_flags"])
        self.assertIsNone(by_id["CH-E"]["roof_shape_override"])
        self.assertNotIn("roof_shape", by_id["CH-E"]["suppressed_details"])

        self.assertEqual(by_id["CH-F"]["detail_mode"], "reference_validated")
        self.assertTrue(by_id["CH-F"]["custom_details_allowed"])
        self.assertIn("unsupported_roofline", by_id["CH-F"]["review_flags"])
        self.assertEqual(by_id["CH-F"]["roof_shape_override"], "flat")
        self.assertEqual(by_id["CH-F"]["suppressed_details"], ["roof_shape", "roof_style"])
        self.assertEqual(validation["decisions"]["CH-F"]["roof_shape_override"], "flat")

        self.assertEqual(by_id["CH-G"]["detail_mode"], "authored_preserved")
        self.assertTrue(by_id["CH-G"]["authored_preserved"])
        self.assertEqual(by_id["CH-G"]["review_flags"], [])

        self.assertEqual(by_id["CH-H"]["detail_mode"], "reference_validated")
        self.assertEqual(by_id["CH-H"]["reliable_photo_ids"], ["9008"])

        self.assertEqual(by_id["CH-I"]["detail_mode"], "plain_shell")
        self.assertEqual(by_id["CH-J"]["detail_mode"], "plain_shell")
        self.assertIn("address_mismatch", by_id["CH-J"]["review_flags"])

        self.assertEqual(validation["decisions"]["CH-A"]["detail_mode"], "reference_validated")
        self.assertFalse(validation["decisions"]["CH-B"]["custom_details_allowed"])
        self.assertTrue(validation["decisions"]["CH-G"]["authored_preserved"])
        self.assertTrue(validation["summary"]["review_required"])
        self.assertEqual(missing["total_buildings"], 5)

    def test_missing_photos_grouped_by_block(self):
        _, missing, _, missing_json, missing_md = self.run_gate()
        self.assertEqual(sorted(missing["blocks"]), [
            "East Franklin Street/1/2",
            "East Grace Street/3/4",
        ])
        franklin = {row["building_id"]: row for row in missing["blocks"]["East Franklin Street/1/2"]}
        grace = {row["building_id"]: row for row in missing["blocks"]["East Grace Street/3/4"]}
        self.assertEqual(sorted(franklin), ["CH-B", "CH-C", "CH-D"])
        self.assertEqual(sorted(grace), ["CH-I", "CH-J"])
        self.assertIn("photo_obscured", franklin["CH-C"]["reasons"])
        self.assertIn("address_mismatch", franklin["CH-D"]["reasons"])
        self.assertIn("no_registered_photo", franklin["CH-B"]["reasons"])
        self.assertEqual(missing_json.read_text(encoding="utf-8"),
                         json.dumps(missing, indent=2, sort_keys=True) + "\n")
        markdown = missing_md.read_text(encoding="utf-8")
        self.assertIn("## East Franklin Street/1/2", markdown)
        self.assertIn("CH-B", markdown)
        self.assertNotIn("CH-A", markdown)

    def test_output_is_deterministic(self):
        first = self.run_gate()
        second = gate.run(self.paths, self.root / "out2/validation.json",
                          self.root / "out2/missing-photos.json")
        for left, right in ((first[0], second[0]), (first[1], second[1])):
            self.assertEqual(json.dumps(left, sort_keys=True), json.dumps(right, sort_keys=True))
        self.assertEqual(first[4].read_text(encoding="utf-8"), second[4].read_text(encoding="utf-8"))

    def test_address_normalization(self):
        self.assertTrue(gate.addresses_match("2702 E Franklin St", "2702 East Franklin Street"))
        self.assertTrue(gate.addresses_match("2804 E Franklin Hipped Hood", "2804 East Franklin Street"))
        self.assertFalse(gate.addresses_match("2804 E Franklin St", "2718 East Franklin Street"))
        self.assertFalse(gate.addresses_match("Church Hill Cottage", "100 East Broad Street"))
        self.assertTrue(gate.address_conflict("2716 E Grace St", "2601 East Grace Street"))

    def test_missing_required_input_exits_nonzero(self):
        code = gate.main([
            "--specs", str(self.root / "absent.json"),
            "--registry", str(self.registry_path),
            "--imagery", str(self.imagery_path),
        ])
        self.assertEqual(code, 1)

    def test_generator_and_baker_wire_decisions(self):
        generator = (ROOT / "godot/station_trial/tools/church_hill_building_generator_v3.gd").read_text(encoding="utf-8")
        baker = (ROOT / "godot/station_trial/tools/bake_church_hill_chunks.gd").read_text(encoding="utf-8")
        for token in ('"detail_mode"', '"plain_shell"', '"reference_validated"', '"authored_preserved"'):
            self.assertIn(token, generator)
        for token in ("_apply_reference_decisions", "outputs/facade-reference-validation/validation.json",
                      "REFERENCE_GATE", "authored_preserved", "roof_shape_override"):
            self.assertIn(token, baker)


class FacadeReferenceGateRunnerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.out = self.root / "out"
        self.out.mkdir()
        for relative in (
            "data/church_hill_pilot_v3.json",
            "outputs/church-hill-all/sites.json",
            "outputs/whole-neighborhood-facades/mapillary-matches.json",
        ):
            path = self.root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("{}", encoding="utf-8")
        self.runner = q.Runner(self.root, self.out, None, self.root / "baseline.json")

    def test_gate_returns_review_when_flags_remain(self):
        def fake_py(name, args, **kw):
            if "--output" in args:
                q.write(Path(args[args.index("--output") + 1]), {
                    "schema": "rva-facade-reference-validation/1",
                    "summary": {"review_required": True, "buildings": 1},
                })
            return True, {"log": name + ".log"}

        with patch.object(self.runner, "tests", return_value=(True, {"tests_run": 6})), \
                patch.object(self.runner, "py", side_effect=fake_py):
            self.runner.gate_facade_reference()
        row = self.runner.rows[0]
        self.assertEqual(row["gate"], "facade-reference")
        self.assertEqual(row["status"], "review")
        self.assertEqual(row["summary"]["buildings"], 1)

    def test_gate_blocked_without_local_registry(self):
        (self.root / "outputs/church-hill-all/sites.json").unlink()
        with patch.object(self.runner, "tests", return_value=(True, {"tests_run": 6})), \
                patch.object(self.runner, "py") as run:
            self.runner.gate_facade_reference()
        run.assert_not_called()
        self.assertEqual(self.runner.rows[0]["status"], "blocked")

    def test_gate_failed_without_validator_report(self):
        with patch.object(self.runner, "tests", return_value=(True, {"tests_run": 6})), \
                patch.object(self.runner, "py", return_value=(False, {"log": "x.log"})):
            self.runner.gate_facade_reference()
        self.assertEqual(self.runner.rows[0]["status"], "failed")

    def test_gate_registered_in_remote_profile(self):
        self.assertIn("facade-reference", q.GATES)
        self.assertIn("facade-reference", q.REMOTE_GATES)
        self.assertEqual(q.GATE_METHODS["facade-reference"], "gate_facade_reference")
        with patch.object(self.runner, "gate_facade_reference") as method:
            self.runner.execute(["facade-reference"])
        method.assert_called_once_with()


if __name__ == "__main__":
    unittest.main()
