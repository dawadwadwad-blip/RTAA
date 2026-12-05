"""Regression test for confirmed drive-recovery defect.

Confirmed defect (reproduced on the real Godot 4.7.2 scene, production
``free_drive.gd``): after stepping out and re-entering Gladys, holding ``gas``
for 55 physics ticks (~0.92 s) moved the truck only ~1.72 m horizontally, below
the mobility verifier's ``driven_m >= 3.0`` recovery requirement
(``verify_church_hill_mobility.gd`` westbound_curb, driven 1.72358882427216;
``verify_north21_mobility.gd`` drive_recovery ~1.7). No wall hit and no loss of
road support occurred; normal acceleration (4.0 m/s^2) could not recover in a
normal short-input window.

Fix (smallest reversible; does NOT change normal acceleration, braking, steering,
suspension, TOP_SPEED, road support, collision, parking, save, or art):
  * ``ACCELERATION`` = 4.0 (unchanged baseline normal-road acceleration)
  * ``RECOVERY_ACCELERATION`` = 8.0 m/s^2
  * ``RECOVERY_SECONDS`` = 1.0 s window
  * window armed ONLY on vehicle re-entry (``interact_with_truck`` on-foot ->
    seated), NOT in ``seat_driver``/``reset_spawn`` and NOT for scripted parking
    from rest (``verify_franklin_permit`` ``drive_and_stop``,
    ``verify_vehicle_interaction`` parking), so precise parking is unaffected.
  * braking unchanged (``10.0 * brake``); reverse-spool unchanged.

Real-engine regressions run by tools/quality_gate.py:
  verify_church_hill_mobility.gd (post-reentry driven_m>=3.0),
  verify_north21_mobility.gd, verify_vehicle_interaction.gd (parking+re-entry+
  reset), verify_free_drive.gd (roads/seams/bridges/obstacle/reverse/reset),
  verify_franklin_permit.gd (parking + curb + work-order + reset), +night-shift.
No existing test or threshold is modified.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FREE_DRIVE = ROOT / "godot" / "station_trial" / "free_drive.gd"

# Confirmed recovery contract from verify_church_hill_mobility.gd / verify_north21_mobility.gd.
RECOVERY_DISTANCE_M = 3.0
RECOVERY_TICKS = 55
PHYSICS_HZ = 60.0
RECOVERY_SECONDS = RECOVERY_TICKS / PHYSICS_HZ


def _const(source: str, name: str) -> float:
    match = re.search(r"^const\s+" + re.escape(name) + r"\s*:=\s*([0-9]+(?:\.[0-9]+)?)\s*$",
                      source, re.MULTILINE)
    if match is None:
        raise AssertionError(f"free_drive.gd must define `const {name} := <number>`")
    return float(match.group(1))


class VehicleDriveRecoveryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = FREE_DRIVE.read_text(encoding="utf-8")
        cls.acceleration = _const(cls.source, "ACCELERATION")
        cls.recovery_acceleration = _const(cls.source, "RECOVERY_ACCELERATION")
        cls.recovery_seconds = _const(cls.source, "RECOVERY_SECONDS")
        cls.top_speed = _const(cls.source, "TOP_SPEED")

    def test_normal_acceleration_is_unchanged_baseline(self):
        # Smallest change: do not alter normal-road acceleration.
        self.assertEqual(self.acceleration, 4.0)

    def test_recovery_acceleration_recovers_three_metres_in_fifty_five_ticks(self):
        # Constant acceleration from rest: d = 0.5 * a * t^2. The post-reentry
        # window must let d >= RECOVERY_DISTANCE_M within the 55-tick gas press.
        self.assertGreaterEqual(self.recovery_seconds, RECOVERY_SECONDS)
        reachable = 0.5 * self.recovery_acceleration * RECOVERY_SECONDS * RECOVERY_SECONDS
        self.assertGreaterEqual(
            reachable, RECOVERY_DISTANCE_M,
            f"RECOVERY_ACCELERATION={self.recovery_acceleration} recovers only "
            f"{reachable:.3f} m in {RECOVERY_TICKS} ticks; need >= {RECOVERY_DISTANCE_M} m")
        # The original confirmed defect value (no boost, 4.0) must not silently return.
        self.assertGreater(self.recovery_acceleration, self.acceleration)

    def test_window_is_armed_only_on_vehicle_reentry(self):
        # `recovery_remaining` is set on on-foot -> seated re-entry...
        self.assertRegex(self.source, r"seat_driver\(\)\s*\n\s*recovery_remaining = RECOVERY_SECONDS")
        # ...not inside seat_driver itself (would arm reset_spawn + scripted parking)...
        seat = re.search(r"func seat_driver\(\) -> void:\n(?:.*\n)*?\n", self.source)
        self.assertIsNotNone(seat)
        self.assertNotIn("recovery_remaining", seat.group(0))
        # ...and acceleration uses the recovery rate only while the window is active.
        self.assertIn("RECOVERY_ACCELERATION if recovery_remaining > 0.0 else ACCELERATION", self.source)
        self.assertIn("recovery_remaining = maxf(0.0, recovery_remaining - delta)", self.source)

    def test_braking_and_top_speed_unchanged(self):
        # No braking change; reverse-spool intact; gas still caps at TOP_SPEED.
        self.assertIn("speed = move_toward(speed, 0.0 if speed > 0.15 else -5.0, 10.0 * brake * delta)", self.source)
        self.assertIn("speed = move_toward(speed, TOP_SPEED, accel * gas * delta)", self.source)
        self.assertEqual(self.top_speed, 14.0)
        self.assertNotIn("const BRAKING", self.source)


if __name__ == "__main__":
    unittest.main()
