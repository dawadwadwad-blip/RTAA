"""A passing primary review must not export walls with unchecked secondary QA."""

from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from tools import facade_identity_review as review


class FacadePromotionTests(unittest.TestCase):
    def test_secondary_checks_gate_existing_review_and_refresh_export(self):
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            wid = "test-wall"
            card = folder / "comparison.jpg"
            card.write_bytes(b"comparison")
            renders = folder / "preview" / "renders"
            renders.mkdir(parents=True)
            render = renders / f"wall-{review.builder.key(wid)[:8]}-after.png"
            render.write_bytes(b"render")
            review.common.write(folder / "packet.json", {"packet_id": "batch"})
            edits = folder / "edits.json"
            review.common.write(edits, {"walls": {wid: {"status": "confirmed"}}})
            review.common.write(folder / "result.json", {
                "status": "preview_ready", "edits_sha256": review.common.sha(edits), "preview": str(renders.parent),
            })
            review.common.write(folder / "edits-observations.json", {"schema": "test", "walls": {wid: {"visible": True}}})
            with patch.object(review, "cards", return_value={wid: card}):
                review.visual_review(folder)
                file = folder / "visual-review.json"
                entry = review.common.read(file)[wid]
                entry.pop("secondary_qa")
                entry.update(identity="pass", resemblance="pass", identity_evidence="Corner matches",
                             appearance_evidence="Two stories and a stepped roof")
                review.common.write(file, {wid: entry})
                with self.assertRaisesRegex(ValueError, "secondary QA"):
                    review.visual_review(folder, export=True)
                entry = review.common.read(file)[wid]
                self.assertEqual(entry["identity"], "pass")
                self.assertEqual(review.incomplete_secondary_checks(entry), list(review.SECONDARY_CHECKS))
                entry["secondary_qa"]["wide_frontage"] = {"status": "pass", "evidence": "Source shows both party walls"}
                entry["secondary_qa"]["detail_connections"] = {"status": "pass", "evidence": " "}
                review.common.write(file, {wid: entry})
                self.assertEqual(review.visual_review(folder)["approved"], 0)
                detail = entry["secondary_qa"]["detail_connections"]
                detail["evidence"] = "Trim stops at both roof shoulders"
                review.common.write(file, {wid: entry})
                self.assertEqual(review.visual_review(folder)["approved"], 0)
                detail["features"] = [
                    {"feature": "Cornice beside wall dormer", "source": "Photo 123, cornice stops at dormer",
                     "render": "Oblique comparison, matching termination", "verdict": "matched"},
                    {"feature": "Right bay shingles", "source": "Photo 123, roof above right bay",
                     "verdict": "missing"},
                ]
                review.common.write(file, {wid: entry})
                self.assertEqual(review.visual_review(folder)["approved"], 0)
                detail["features"][1]["verdict"] = "matched"
                review.common.write(file, {wid: entry})
                self.assertEqual(review.visual_review(folder)["approved"], 0)
                detail["features"][1]["render"] = "Close render, staggered courses follow the curved roof"
                detail["features"].append({"feature": "Rear roof", "source": "Photo 123 only shows the front slope",
                                           "verdict": "obscured"})
                review.common.write(file, {wid: entry})
                self.assertEqual(review.visual_review(folder, export=True)["approved"], 1)
                render.write_bytes(b"new render")
                self.assertEqual(review.visual_review(folder)["approved"], 0)
                self.assertEqual(review.common.read(folder / "approved-observations.json")["walls"], {})
