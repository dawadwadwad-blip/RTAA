"""Regression test for confirmed drive-recovery defect and shipped drive constants.

Confirmed drive-recovery defect (reproduced on the real Godot 4.7.2 scene,
production ``free_drive.gd``): after stepping out and re-entering SUAV, holding
``gas`` for 55 physics ticks (~0.92 s) moved the truck only ~1.72 m horizontally,
below the mobility verifier's ``driven_m >= 3.0`` recovery requirement
(``verify_church_hill_mobility.gd`` westbound_curb, driven 1.72358882427216;
``verify_north21_mobility.gd`` drive_recovery ~1.7). No wall hit and no loss of
road support occurred; the then-current normal acceleration (4.0 m/s^2) could
not recover in a normal short-input window.

Recovery fix (kept by later production commits):
  * ``RECOVERY_ACCELERATION`` = 8.0 m/s^2 for a ``RECOVERY_SECONDS`` = 1.0 s window
  * window armed ONLY on vehicle re-entry (``interact_with_truck`` on-foot ->
    seated), NOT in ``seat_driver``/``reset_spawn`` and NOT for scripted parking
    from rest (``verify_franklin_permit`` ``drive_and_stop``,
    ``verify_vehicle_interaction`` parking), so precise parking is unaffected.
  * braking unchanged (``10.0 * brake``); reverse-spool unchanged.

Production drive constants were later deliberately changed in commit 949c130
(GPS navigation integration), not by the curb fix:
  * ``ACCELERATION`` = 6.2 m/s^2 (was 4.0)
  * ``TOP_SPEED`` = 60.0 / 2.23694 m/s (~26.82 m/s, 60 mph; was 14.0)
This test previously still expected 4.0 and 14.0 and used a regex that could not
parse the fraction in ``TOP_SPEED``. It is repaired here to read the shipped
constants and keep the genuine recovery/safety assertions: normal acceleration
matches the intended shipped value, recovery exceeds normal acceleration and
still reaches 3.0 m in 55 ticks, the window is armed only on re-entry, braking
is unchanged, and top speed stays capped at 60 mph.

Real-engine regressions run by tools/quality_gate.py:
  verify_church_hill_mobility.gd (post-reentry driven_m>=3.0),
  verify_north21_mobility.gd, verify_vehicle_interaction.gd (parking+re-entry+
  reset), verify_free_drive.gd (roads/seams/bridges/obstacle/reverse/reset),
  verify_franklin_permit.gd (parking + curb + work-order + reset), +night-shift.
"""
import ast
import operator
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

# Shipped production constants confirmed in godot/station_trial/free_drive.gd
# and commit 949c130 (GPS navigation integration).
EXPECTED_ACCELERATION = 6.2
EXPECTED_TOP_SPEED = 60.0 / 2.23694  # 60 mph in m/s
EXPECTED_RECOVERY_ACCELERATION = 8.0
EXPECTED_RECOVERY_SECONDS = 1.0

_BINARY = {
    ast.Add: operator.add,
    ast.Sub: operator.sub,
    ast.Mult: operator.mul,
    ast.Div: operator.truediv,
}


def _eval_expr(node: ast.AST) -> float:
    if isinstance(node, ast.Constant) and isinstance(node.value, (int, float)):
        return float(node.value)
    if isinstance(node, ast.UnaryOp) and isinstance(node.op, (ast.UAdd, ast.USub)):
        value = _eval_expr(node.operand)
        return value if isinstance(node.op, ast.UAdd) else -value
    if isinstance(node, ast.BinOp) and type(node.op) in _BINARY:
        return _BINARY[type(node.op)](_eval_expr(node.left), _eval_expr(node.right))
    raise AssertionError("Unsupported constant expression: " + ast.dump(node))


def _const(source: str, name: str) -> float:
    match = re.search(r"^const\s+" + re.escape(name) + r"\s*:=\s*([^\n#]+)",
                      source, re.MULTILINE)
    if match is None:
        raise AssertionError(f"free_drive.gd must define `const {name} := <number>`")
    expression = match.group(1).strip()
    try:
        parsed = ast.parse(expression, mode="eval")
    except SyntaxError as exc:
        raise AssertionError(f"free_drive.gd `const {name}` is not numeric: {expression}") from exc
    return _eval_expr(parsed.body)


class VehicleDriveRecoveryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = FREE_DRIVE.read_text(encoding="utf-8")
        cls.acceleration = _const(cls.source, "ACCELERATION")
        cls.recovery_acceleration = _const(cls.source, "RECOVERY_ACCELERATION")
        cls.recovery_seconds = _const(cls.source, "RECOVERY_SECONDS")
        cls.top_speed = _const(cls.source, "TOP_SPEED")

    def test_normal_acceleration_matches_retuned_production_baseline(self):
        # Production was retuned from 4.0 to 6.2 in 949c130; the curb fix does
        # not change it. Keep the shipped value pinned so silent retunes fail.
        self.assertAlmostEqual(self.acceleration, EXPECTED_ACCELERATION, places=3)
        self.assertLess(self.acceleration, 10.0)

    def test_recovery_acceleration_recovers_three_metres_in_fifty_five_ticks(self):
        # Constant acceleration from rest: d = 0.5 * a * t^2. The post-reentry
        # window must let d >= RECOVERY_DISTANCE_M within the 55-tick gas press.
        self.assertAlmostEqual(self.recovery_seconds, EXPECTED_RECOVERY_SECONDS, places=3)
        self.assertGreaterEqual(self.recovery_seconds, RECOVERY_SECONDS)
        self.assertAlmostEqual(self.recovery_acceleration, EXPECTED_RECOVERY_ACCELERATION, places=3)
        reachable = 0.5 * self.recovery_acceleration * RECOVERY_SECONDS * RECOVERY_SECONDS
        self.assertGreaterEqual(
            reachable, RECOVERY_DISTANCE_M,
            f"RECOVERY_ACCELERATION={self.recovery_acceleration} recovers only "
            f"{reachable:.3f} m in {RECOVERY_TICKS} ticks; need >= {RECOVERY_DISTANCE_M} m")
        # The no-boost defect must not silently return: recovery stays stronger
        # than normal acceleration.
        self.assertGreater(self.recovery_acceleration, self.acceleration)
        normal_reachable = 0.5 * self.acceleration * RECOVERY_SECONDS * RECOVERY_SECONDS
        self.assertLess(normal_reachable, self.recovery_acceleration * RECOVERY_SECONDS * RECOVERY_SECONDS)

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
        # Shipped top speed is 60 mph (changed from 14.0 in 949c130); do not allow
        # an unintended higher cap.
        self.assertAlmostEqual(self.top_speed, EXPECTED_TOP_SPEED, delta=0.01)
        self.assertLessEqual(self.top_speed, 27.0)
        self.assertNotIn("const BRAKING", self.source)


if __name__ == "__main__":
    unittest.main()
