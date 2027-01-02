"""Structural checks for the SUAV curb transition fix and regression harness.

Confirmed defect (reproduced on cooked city, production free_drive.gd):
grass -> sidewalk at `osm/way/6033095/6` (North 22nd Street, mid 952.201,-1381.009)
hit the curb at ~0.30 m with contact normal.y ~0.65. The old skip rule
`col.get_position().y - body.position.y <= 0.30` failed by rounding/body offset,
so the curb was treated as a wall and the truck bounced back.

Fix:
  * `WALL_STEP_HEIGHT = 0.30` keeps buildings, props and other solid barriers.
  * `WALKABLE_STEP_HEIGHT = 0.36` applies only to road, sidewalk, metro road
    and TerrainCollision colliders (`_is_walkable_step_collider`).
  * No invisible safety floor, no disabled collision, no road geometry change.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FREE_DRIVE = ROOT / "godot" / "station_trial" / "free_drive.gd"
HARNESS = ROOT / "godot" / "station_trial" / "tools" / "verify_suav_transitions.gd"


def _const(source: str, name: str) -> float:
    match = re.search(r"^const\s+" + re.escape(name) + r"\s*:=\s*([0-9]+(?:\.[0-9]+)?)\s*$",
                      source, re.MULTILINE)
    if match is None:
        raise AssertionError(f"free_drive.gd must define `const {name} := <number>`")
    return float(match.group(1))


class SuavTransitionTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = FREE_DRIVE.read_text(encoding="utf-8")
        cls.harness = HARNESS.read_text(encoding="utf-8")

    def test_walkable_step_margin_is_small(self):
        wall = _const(self.source, "WALL_STEP_HEIGHT")
        walkable = _const(self.source, "WALKABLE_STEP_HEIGHT")
        self.assertEqual(wall, 0.30)
        self.assertGreaterEqual(walkable, 0.30)
        self.assertLessEqual(walkable, 0.36)
        self.assertGreater(walkable, wall)

    def test_margin_only_applies_to_walkable_colliders(self):
        self.assertIn("func _is_walkable_step_collider(col: KinematicCollision3D) -> bool:", self.source)
        self.assertIn("collider.collision_layer & (BASE_ROAD | SIDEWALK_LAYER | METRO_ROAD)", self.source)
        self.assertIn('collider.name == &"TerrainCollision"', self.source)
        self.assertIn(
            "var step_limit := WALKABLE_STEP_HEIGHT if _is_walkable_step_collider(col) else WALL_STEP_HEIGHT",
            self.source)
        self.assertIn("if col.get_position().y - body.position.y <= step_limit:", self.source)

    def test_no_safety_floor_or_disabled_collision_added(self):
        self.assertNotIn("invisible_floor", self.source.lower())
        self.assertNotIn("safety_floor", self.source.lower())
        self.assertIn("body.move_and_slide()", self.source)

    def test_harness_covers_required_cases(self):
        for token in ["road->walk->grass", "grass->walk->road", "walk->grass", "walk->road",
                      "slow gas0.3", "n22_e6_neg", "n22_e1_neg", "grace_e1",
                      "WALKABLE_NAMES", "max_wheel_span", "contacts",
                      "low_curb", "tall_curb", "reverse grass->road", "building_boundary",
                      "retaining_wall", "TunnelWallCollision", "bridge_guardrail",
                      "slope uphill", "slope downhill", "slope stop on grade",
                      "min_clearance", "bounce_episodes", "max_body_rise"]:
            self.assertIn(token, self.harness)


if __name__ == "__main__":
    unittest.main()
