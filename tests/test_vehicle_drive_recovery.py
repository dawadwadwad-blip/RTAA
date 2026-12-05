"""Regression test for confirmed drive-recovery defect.

Confirmed defect (reproduced on the real Godot 4.7.2 scene, production
``free_drive.gd``): after stepping out and re-entering Gladys, holding ``gas``
for 55 physics ticks (~0.92 s) moved the truck only ~1.72 m horizontally, below
the mobility verifier's ``driven_m >= 3.0`` recovery requirement
(``verify_church_hill_mobility.gd`` westbound_curb, driven 1.72358882427216;
``verify_north21_mobility.gd`` drive_recovery ~1.7). No wall hit and no loss of
road support occurred; longitudinal acceleration was simply too low to recover
in a normal short-input window. The fix raises named ``ACCELERATION`` and pairs
it with stronger ``BRAKING`` so stopping distance and parking do not lengthen.

This test verifies the shipped physics constants satisfy the kinematics. The
real engine regressions are the Godot verifiers run by tools/quality_gate.py:
  - godot/station_trial/tools/verify_church_hill_mobility.gd  (post-reentry recovery)
  - godot/station_trial/tools/verify_north21_mobility.gd      (North 21st recovery)
  - godot/station_trial/tools/verify_vehicle_interaction.gd   (parking + re-entry balance)
  - godot/station_trial/tools/verify_free_drive.gd            (roads, seams, bridges, reset)
"""
import math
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
# verify_vehicle_interaction.gd parks with brake for 45 ticks then 46 settle ticks.
BRAKE_TICKS = 45
SETTLE_TICKS = 46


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
        cls.braking = _const(cls.source, "BRAKING")
        cls.top_speed = _const(cls.source, "TOP_SPEED")

    def test_acceleration_recovers_three_metres_in_fifty_five_ticks_from_rest(self):
        # Constant acceleration from rest: d = 0.5 * a * t^2. Need d >= RECOVERY_DISTANCE_M.
        reachable = 0.5 * self.acceleration * RECOVERY_SECONDS * RECOVERY_SECONDS
        self.assertGreaterEqual(
            reachable, RECOVERY_DISTANCE_M,
            f"ACCELERATION={self.acceleration} recovers only {reachable:.3f} m in "
            f"{RECOVERY_TICKS} ticks; need >= {RECOVERY_DISTANCE_M} m (drive recovery defect)")
        # The original defect value must not silently return.
        self.assertGreater(self.acceleration, 4.0)

    def test_braking_is_not_weaker_than_acceleration(self):
        # Stronger acceleration must not lengthen stopping distance or delay parking.
        self.assertGreaterEqual(self.braking, self.acceleration)

    def test_braking_kills_top_speed_within_the_parking_schedule(self):
        # Kinematic braking from TOP_SPEED must reach ~rest inside the 45-tick brake
        # window (coasting after release covers the remainder), as exercised by
        # verify_vehicle_interaction.gd. Stopping distance ~ v^2/(2*brake).
        stop_seconds = self.top_speed / self.braking
        self.assertLessEqual(stop_seconds, (BRAKE_TICKS + SETTLE_TICKS) / PHYSICS_HZ)
        # Reverse-spool target is unaffected by acceleration changes.
        self.assertIn("speed > 0.15 else -5.0", self.source)

    def test_acceleration_does_not_exceed_top_speed_logic(self):
        # Gas still caps at TOP_SPEED via move_toward; acceleration is a rate, not a speed.
        self.assertIn("move_toward(speed, TOP_SPEED, ACCELERATION * gas * delta)", self.source)
        self.assertTrue(math.isfinite(self.top_speed) and self.top_speed > RECOVERY_DISTANCE_M / RECOVERY_SECONDS)


if __name__ == "__main__":
    unittest.main()
