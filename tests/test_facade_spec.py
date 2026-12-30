import copy
from pathlib import Path
import unittest

from tools.validate_facade_spec import SCHEMA, read_json, validate


class FacadeSpecTests(unittest.TestCase):
    def setUp(self):
        self.schema = read_json(SCHEMA)
        self.examples = SCHEMA.parent.parent / "data/facade_specs/examples"
        self.spec = read_json(self.examples / "2600-east-grace.json")

    def test_examples(self):
        paths = sorted(self.examples.glob("*.json"))
        self.assertEqual(len(paths), 3)
        for path in paths:
            with self.subTest(path=path.name):
                self.assertEqual(validate(read_json(path), self.schema), [])

    def test_bad_locked_edit_and_bad_stair(self):
        updated = copy.deepcopy(self.spec)
        updated["ground"]["value"][0]["z_m"] += 0.1
        updated["stairs"]["to-door-01"]["value"]["upper_z_m"] += 0.1
        errors = validate(updated, self.schema, self.spec)
        self.assertTrue(any("locked fact" in error for error in errors))
        self.assertTrue(any("must meet the porch deck" in error for error in errors))

    def test_missing_provenance_and_invalid_confidence(self):
        updated = copy.deepcopy(self.spec)
        updated["finish"]["evidence"] = []
        self.assertTrue(any("need a provenance kind and evidence" in error
                            for error in validate(updated, self.schema)))
        updated["finish"]["conf"] = 1.25
        self.assertTrue(any("/finish/conf" in error for error in validate(updated, self.schema)))

    def test_unresolved_rights_record(self):
        updated = copy.deepcopy(self.spec)
        updated["sources"]["street"]["license_refs"].append("missing")
        self.assertTrue(any("unknown rights record" in error for error in validate(updated, self.schema)))
