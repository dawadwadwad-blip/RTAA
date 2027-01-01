"""Deterministic tests for the First in Dright PR asset content pack."""

import json
import sys
from pathlib import Path

import unittest

PACK = Path(__file__).resolve().parents[1] / "data" / "pr_assets.json"
VALIDATOR = Path(__file__).resolve().parents[1] / "tools" / "validate_pr_assets.py"


class PrAssetsTests(unittest.TestCase):
    """Deterministic tests for required fields and unique content IDs."""

    def test_json_parses(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        self.assertIsInstance(data, dict)

    def test_required_sections_present(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content")
        self.assertIsNotNone(content)
        for section in ["slogans", "event_signage", "press_releases", "countdown_announcements", "headlines"]:
            self.assertIn(section, content, f"Missing section: {section}")

    def test_slogans_have_required_fields(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content", {})
        for idx, item in enumerate(content.get("slogans", [])):
            for field in ["id", "text", "category"]:
                with self.subTest(section="slogans", idx=idx, field=field):
                    self.assertIn(field, item, f"slogans[{idx}] missing {field}")

    def test_event_signage_have_required_fields(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content", {})
        for idx, item in enumerate(content.get("event_signage", [])):
            for field in ["id", "text", "location", "status"]:
                with self.subTest(section="event_signage", idx=idx, field=field):
                    self.assertIn(field, item, f"event_signage[{idx}] missing {field}")

    def test_press_releases_have_required_fields(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content", {})
        for idx, item in enumerate(content.get("press_releases", [])):
            for field in ["id", "headline", "body", "date", "status"]:
                with self.subTest(section="press_releases", idx=idx, field=field):
                    self.assertIn(field, item, f"press_releases[{idx}] missing {field}")

    def test_countdown_announcements_have_required_fields(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content", {})
        for idx, item in enumerate(content.get("countdown_announcements", [])):
            for field in ["id", "text", "category"]:
                with self.subTest(section="countdown_announcements", idx=idx, field=field):
                    self.assertIn(field, item, f"countdown_announcements[{idx}] missing {field}")

    def test_headlines_success_have_required_fields(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content", {})
        for idx, item in enumerate(content.get("headlines", {}).get("success", [])):
            for field in ["id", "text"]:
                with self.subTest(section="headlines.success", idx=idx, field=field):
                    self.assertIn(field, item, f"headlines.success[{idx}] missing {field}")

    def test_headlines_failure_have_required_fields(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content", {})
        for idx, item in enumerate(content.get("headlines", {}).get("failure", [])):
            for field in ["id", "text"]:
                with self.subTest(section="headlines.failure", idx=idx, field=field):
                    self.assertIn(field, item, f"headlines.failure[{idx}] missing {field}")

    def test_all_ids_are_unique(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        ids = []
        content = data.get("content", {})
        for section in ("slogans", "event_signage", "press_releases", "countdown_announcements"):
            for item in content.get(section, []):
                if "id" in item:
                    ids.append(item["id"])
        for group in ("success", "failure", "building_damage"):
            for item in content.get("headlines", {}).get(group, []):
                if "id" in item:
                    ids.append(item["id"])
        self.assertEqual(len(ids), len(set(ids)), f"Duplicate content ids found: {[i for i in ids if ids.count(i) > 1]}")

    def test_mission_slogan_present(self):
        """Regression check: the exact mission slogan 'First in Dright' must appear."""
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        def collect_strings(obj):
            out = []
            if isinstance(obj, str):
                out.append(obj)
            elif isinstance(obj, dict):
                for v in obj.values():
                    out.extend(collect_strings(v))
            elif isinstance(obj, list):
                for v in obj:
                    out.extend(collect_strings(v))
            return out
        all_text = " ".join(collect_strings(data))
        self.assertIn("First in Dright", all_text,
            "Mission slogan 'First in Dright' must be present in the pack")

    def test_spelling_regressions(self):
        """Regression check: the event name is always spelled 'First in Dright'."""
        import re
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        def collect_strings(obj):
            out = []
            if isinstance(obj, str):
                out.append(obj)
            elif isinstance(obj, dict):
                for v in obj.values():
                    out.extend(collect_strings(v))
            elif isinstance(obj, list):
                for v in obj:
                    out.extend(collect_strings(v))
            return out
        all_text = " ".join(collect_strings(data))
        self.assertNotIn("dight", all_text.lower().replace("dright", ""),
            "Found a misspelling of Dright in the pack")
        for variant in re.findall(r"first in ([A-Za-z]+)", all_text, flags=re.IGNORECASE):
            self.assertEqual(variant.lower(), "dright",
                f"Unexpected spelling: 'First in {variant}'")
        for group, items in data["content"]["headlines"].items():
            for item in items:
                self.assertEqual(item["text"], item["text"].upper(),
                    f"Headline {item.get('id')} in {group} must be all capitals")

    def test_headline_variants_have_unique_ids(self):
        """Verify success, failure, and building-damage headline variants have unique IDs."""
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content", {})
        headlines = content.get("headlines", {})
        for group in ("success", "failure", "building_damage"):
            ids = [item.get("id") for item in headlines.get(group, []) if "id" in item]
            with self.subTest(group=group):
                self.assertEqual(len(ids), len(set(ids)),
                    f"Duplicate ids in headlines.{group}: {[i for i in ids if ids.count(i) > 1]}")

    def test_headlines_building_damage_have_required_fields(self):
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        content = data.get("content", {})
        for idx, item in enumerate(content.get("headlines", {}).get("building_damage", [])):
            for field in ["id", "text"]:
                with self.subTest(section="headlines.building_damage", idx=idx, field=field):
                    self.assertIn(field, item, f"headlines.building_damage[{idx}] missing {field}")

    def test_validator_passes(self):
        import subprocess
        result = subprocess.run(
            [sys.executable, str(VALIDATOR), str(PACK)],
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_validator_fails_on_missing_field(self):
        """Verify validator returns non-zero when a required field is removed."""
        import json, tempfile, os, subprocess
        with PACK.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
        item = data["content"]["slogans"][0]
        del item["category"]
        with tempfile.NamedTemporaryFile(suffix=".json", mode="w", delete=False) as tmp:
            json.dump(data, tmp)
            tmp_path = tmp.name
        try:
            result = subprocess.run(
                [sys.executable, str(VALIDATOR), tmp_path],
                capture_output=True, text=True,
            )
            self.assertNotEqual(result.returncode, 0, "Validator should fail when required field is missing")
        finally:
            os.unlink(tmp_path)


if __name__ == "__main__":
    unittest.main()
