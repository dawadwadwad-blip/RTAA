import copy
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import content_check as content


class ContentCheckTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pack = content.load_json(content.PACK)
        cls.design = content.load_json(content.DESIGN)

    def mutated(self):
        return copy.deepcopy(self.pack)

    def problems(self, pack):
        return content.check_pack(pack, self.design)

    def test_checked_in_pack_passes(self):
        self.assertEqual(self.problems(self.pack), [])

    def test_pack_stays_a_proposal_until_approved(self):
        self.assertIn(self.pack["status"], content.STATUSES)
        self.assertTrue(self.pack["station"]["fictional"])

    def test_every_faction_exists_in_the_campaign_catalog(self):
        codes = content.faction_codes(self.design)
        used = {entry.get("faction") for entry in self.pack["segments"] + self.pack["ambient"]
                if entry.get("faction")}
        self.assertTrue(used <= codes, used - codes)

    def test_every_bark_uses_a_known_district(self):
        for bark in self.pack["ambient"]:
            self.assertIn(bark["district"], content.PLAYABLE_AREAS)

    def test_duplicate_ids_are_rejected(self):
        pack = self.mutated()
        pack["ambient"][1]["id"] = pack["ambient"][0]["id"]
        self.assertTrue(any("duplicate id" in problem for problem in self.problems(pack)))

    def test_duplicate_localisation_keys_are_rejected(self):
        pack = self.mutated()
        pack["segments"][1]["localisation_key"] = pack["segments"][0]["localisation_key"]
        self.assertTrue(any("duplicate localisation_key" in problem for problem in self.problems(pack)))

    def test_unknown_faction_is_rejected(self):
        pack = self.mutated()
        pack["segments"][1]["faction"] = "royalist"
        self.assertTrue(any("unknown faction" in problem for problem in self.problems(pack)))

    def test_unknown_district_is_rejected(self):
        pack = self.mutated()
        pack["ambient"][0]["district"] = "Atlantis"
        self.assertTrue(any("unknown district" in problem for problem in self.problems(pack)))

    def test_duration_must_fit_the_slot(self):
        pack = self.mutated()
        pack["segments"][1]["duration_s"] = 400
        self.assertTrue(any("duration_s" in problem for problem in self.problems(pack)))

    def test_advertisement_needs_a_faction(self):
        pack = self.mutated()
        pack["segments"][1]["faction"] = None
        self.assertTrue(any("needs a sponsoring faction" in problem for problem in self.problems(pack)))

    def test_placeholder_prose_is_rejected(self):
        pack = self.mutated()
        pack["segments"][0]["script"] = "TODO write the station ident later, thanks."
        self.assertTrue(any("TODO" in problem for problem in self.problems(pack)))

    def test_bark_lines_stay_short_enough_to_bark(self):
        pack = self.mutated()
        pack["ambient"][0]["line"] = "word " * 60
        self.assertTrue(any("line must be" in problem for problem in self.problems(pack)))

    def test_non_fictional_station_is_rejected(self):
        pack = self.mutated()
        pack["station"]["fictional"] = False
        self.assertTrue(any("fictional" in problem for problem in self.problems(pack)))


if __name__ == "__main__":
    unittest.main()
