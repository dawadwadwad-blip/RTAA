# Freeway crossing diagnostics for The Pilot
# Extends verify_freeways.gd with an opt-in diagnostic mode

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Any, Dict, List, Optional

__all__ = [
    "StopReason",
    "VehicleState",
    "DiagnosticCapture",
    "DiagnosticReport",
    "make_report",
    "compare_reports",
    "fixture_path",
]


class StopReason(Enum):
    """Why the vehicle stopped progressing along the freeway route."""

    SUPPORT_FAILURE = "support_failure"       # No road collision / no support surface
    TERRAIN_MISSING = "terrain_missing"       # No terrain under the road
    BELOW_TERRAIN = "below_terrain"           # Road is below terrain by > 0.4 m
    BOUNDARY_MESSAGE = "boundary_message"     # Boundary message triggered
    STALL = "stall"                           # Vehicle speed < 0.4 m/s for too long
    COMPLETED = "completed"                   # Route finished successfully
    UNKNOWN = "unknown"                       # Unclassified stop reason


@dataclass
class VehicleState:
    """Snapshot of the vehicle state at the stop point."""

    position: tuple[float, float, float] = (0.0, 0.0, 0.0)  # x, y, z
    yaw: float = 0.0
    speed_mps: float = 0.0
    velocity: tuple[float, float, float] = (0.0, 0.0, 0.0)
    on_floor: bool = False
    boundary_message: str = ""
    elapsed_ticks: int = 0


@dataclass
class CollisionContact:
    """A collision contact recorded at the stop point."""

    collider_path: str = ""
    normal: tuple[float, float, float] = (0.0, 0.0, 1.0)
    position: tuple[float, float, float] = (0.0, 0.0, 0.0)


@dataclass
class SupportRaycast:
    """Result of a support/surface raycast at the stop point."""

    supported: bool = False
    hit_collider: str = ""
    hit_normal: tuple[float, float, float] = (0.0, 0.0, 1.0)
    hit_position: tuple[float, float, float] = (0.0, 0.0, 0.0)
    hit_distance: float = 0.0


@dataclass
class RouteSegment:
    """Identifies the route segment where the stop occurred."""

    way_id: int = 0
    route_index: int = 0  # index into the route array
    segment_index: int = 0  # progress along the way
    progress_m: float = 0.0  # meters along the full route


@dataclass
class DiagnosticCapture:
    """Full diagnostic capture from an opt-in diagnostic run."""

    stop_reason: StopReason = StopReason.UNKNOWN
    progress_m: float = 0.0
    route_length_m: float = 0.0
    progress_ratio: float = 0.0
    route_segment: RouteSegment = field(default_factory=RouteSegment)
    road_elevation_m: float = 0.0
    terrain_elevation_m: float = 0.0
    elevation_gap_m: float = 0.0
    vehicle_state: VehicleState = field(default_factory=VehicleState)
    collision_contacts: list[CollisionContact] = field(default_factory=list)
    support_raycast: SupportRaycast = field(default_factory=SupportRaycast)
    nearby_loaded_cells: list[str] = field(default_factory=list)
    # Additional raw fields for extensibility
    raw: dict[str, Any] = field(default_factory=dict)


@dataclass
class DiagnosticReport:
    """Concise machine-readable report suitable for comparing two cooked map generations."""

    generation: str  # e.g. "generation_1", "generation_2"
    focus: str  # e.g. "i95-under-broad"
    stop_reason: StopReason
    progress_m: float
    route_length_m: float
    progress_ratio: float
    elevation_gap_m: float
    vehicle_state: VehicleState
    collision_contact_count: int = 0
    support_raycast_supported: bool = False
    nearby_loaded_cells_count: int = 0
    pass_fail: dict[str, bool] = field(default_factory=dict)
    # Comparison key: stable identifier for diffing two generations
    comparison_key: str = ""


def make_report(capture: DiagnosticCapture, generation: str, focus: str = "i95-under-broad") -> DiagnosticReport:
    """Produce a concise machine-readable report from a diagnostic capture."""
    # Determine pass/fail based on the existing verifier's criteria but using diagnostic data
    # Original verifier: stopped or peak_step > 0.20 or progress < length-3 or not driver.body.is_on_floor()
    # Diagnostic: use the captured data
    gap_ok = abs(capture.elevation_gap_m) <= 0.40  # original step threshold
    progress_ok = capture.progress_m >= capture.route_length_m - 3.0
    on_floor_ok = capture.vehicle_state.on_floor
    not_stopped = capture.stop_reason != StopReason.UNKNOWN or capture.progress_m >= capture.route_length_m - 3.0

    # build comparison key from stable fields
    key_parts = [
        capture.route_segment.way_id,
        capture.route_segment.route_index,
        round(capture.progress_m, 1),
        round(capture.elevation_gap_m, 2),
    ]
    comparison_key = "|".join(str(p) for p in key_parts)

    # collision contact count for diagnostics
    cc_count = len(capture.collision_contacts)

    # support raycast
    sr_supported = capture.support_raycast.supported

    # nearby loaded cells
    nlc_count = len(capture.nearby_loaded_cells)

    return DiagnosticReport(
        generation=generation,
        focus=focus,
        stop_reason=capture.stop_reason,
        progress_m=capture.progress_m,
        route_length_m=capture.route_length_m,
        progress_ratio=capture.progress_ratio,
        elevation_gap_m=capture.elevation_gap_m,
        vehicle_state=capture.vehicle_state,
        collision_contact_count=cc_count,
        support_raycast_supported=sr_supported,
        nearby_loaded_cells_count=nlc_count,
        pass_fail={
            "progress_complete": progress_ok,
            "elevation_within_tolerance": gap_ok,
            "vehicle_on_floor": on_floor_ok,
            "not_unknown_stop": capture.stop_reason != StopReason.UNKNOWN,
        },
        comparison_key=comparison_key,
    )


def compare_reports(
    report_a: DiagnosticReport, report_b: DiagnosticReport
) -> dict[str, Any]:
    """Compare two DiagnosticReports and return a diff suitable for CI/gate checking."""
    diff: dict[str, Any] = {
        "generation_a": report_a.generation,
        "generation_b": report_b.generation,
        "deltas": {},
        "same_stop_reason": report_a.stop_reason == report_b.stop_reason,
        "same_progress_ok": report_a.pass_fail["progress_complete"]
        == report_b.pass_fail["progress_complete"],
        "same_elevation_ok": report_a.pass_fail["elevation_within_tolerance"]
        == report_b.pass_fail["elevation_within_tolerance"],
        "same_on_floor": report_a.pass_fail["vehicle_on_floor"]
        == report_b.pass_fail["vehicle_on_floor"],
    }

    # compute per-field deltas
    fields = [
        ("progress_m", report_a.progress_m, report_b.progress_m),
        ("route_length_m", report_a.route_length_m, report_b.route_length_m),
        ("progress_ratio", report_a.progress_ratio, report_b.progress_ratio),
        ("elevation_gap_m", report_a.elevation_gap_m, report_b.elevation_gap_m),
        ("collision_contact_count", report_a.collision_contact_count, report_b.collision_contact_count),
        ("support_raycast_supported", report_a.support_raycast_supported, report_b.support_raycast_supported),
        ("nearby_loaded_cells_count", report_a.nearby_loaded_cells_count, report_b.nearby_loaded_cells_count),
    ]
    for name, va, vb in fields:
        if va != vb:
            diff["deltas"][name] = {"from": va, "to": vb}

    # vehicle state deltas (compare position, speed, on_floor)
    va = report_a.vehicle_state
    vb = report_b.vehicle_state
    vd: dict[str, Any] = {}
    if va.position != vb.position:
        vd["position"] = {"from": va.position, "to": vb.position}
    if va.speed_mps != vb.speed_mps:
        vd["speed_mps"] = {"from": va.speed_mps, "to": vb.speed_mps}
    if va.on_floor != vb.on_floor:
        vd["on_floor"] = {"from": va.on_floor, "to": vb.on_floor}
    if vd:
        diff["deltas"]["vehicle_state"] = vd

    return diff


def fixture_path(name: str) -> str:
    """Return the path to a fixture JSON file under tests/fixtures/."""
    import pathlib

    base = pathlib.Path(__file__).resolve().parents[2] / "tests" / "fixtures" / "freeway_crossing_diagnostics"
    return str(base / name)

def _parse_tuple3(value: Any, default: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> tuple[float, float, float]:
    if isinstance(value, (list, tuple)) and len(value) >= 3:
        return (float(value[0]), float(value[1]), float(value[2]))
    return default


def _parse_stop_reason(value: Any) -> StopReason:
    if isinstance(value, str):
        for sr in StopReason:
            if sr.value == value:
                return sr
        return StopReason.UNKNOWN
    return StopReason.UNKNOWN


def capture_from_dict(data: dict[str, Any]) -> DiagnosticCapture:
    """Parse a diagnostic capture from a JSON-compatible dictionary."""
    capture = DiagnosticCapture()
    capture.stop_reason = _parse_stop_reason(data.get("stop_reason", "unknown"))
    capture.progress_m = float(data.get("progress_m", 0.0))
    capture.route_length_m = float(data.get("route_length_m", 0.0))
    capture.progress_ratio = float(data.get("progress_ratio", 0.0))
    if capture.progress_ratio == 0.0 and capture.route_length_m > 0:
        capture.progress_ratio = capture.progress_m / capture.route_length_m

    rs = data.get("route_segment", {}) or {}
    capture.route_segment = RouteSegment(
        way_id=int(rs.get("way_id", 0)),
        route_index=int(rs.get("route_index", 0)),
        segment_index=int(rs.get("segment_index", 0)),
        progress_m=float(rs.get("progress_m", capture.progress_m)),
    )

    capture.road_elevation_m = float(data.get("road_elevation_m", 0.0))
    capture.terrain_elevation_m = float(data.get("terrain_elevation_m", 0.0))
    capture.elevation_gap_m = float(data.get("elevation_gap_m", 0.0))
    if capture.elevation_gap_m == 0.0:
        capture.elevation_gap_m = capture.road_elevation_m - capture.terrain_elevation_m

    vs = data.get("vehicle_state", {}) or {}
    capture.vehicle_state = VehicleState(
        position=_parse_tuple3(vs.get("position", [0.0, 0.0, 0.0])),
        yaw=float(vs.get("yaw", 0.0)),
        speed_mps=float(vs.get("speed_mps", 0.0)),
        velocity=_parse_tuple3(vs.get("velocity", [0.0, 0.0, 0.0])),
        on_floor=bool(vs.get("on_floor", False)),
        boundary_message=str(vs.get("boundary_message", "")),
        elapsed_ticks=int(vs.get("elapsed_ticks", 0)),
    )

    for cc in data.get("collision_contacts", []) or []:
        capture.collision_contacts.append(
            CollisionContact(
                collider_path=str(cc.get("collider_path", "")),
                normal=_parse_tuple3(cc.get("normal", [0.0, 0.0, 1.0])),
                position=_parse_tuple3(cc.get("position", [0.0, 0.0, 0.0])),
            )
        )

    sr = data.get("support_raycast", {}) or {}
    capture.support_raycast = SupportRaycast(
        supported=bool(sr.get("supported", False)),
        hit_collider=str(sr.get("hit_collider", "")),
        hit_normal=_parse_tuple3(sr.get("hit_normal", [0.0, 0.0, 1.0])),
        hit_position=_parse_tuple3(sr.get("hit_position", [0.0, 0.0, 0.0])),
        hit_distance=float(sr.get("hit_distance", 0.0)),
    )

    capture.nearby_loaded_cells = [str(c) for c in (data.get("nearby_loaded_cells", []) or [])]
    capture.raw = data.get("raw", {}) or {}
    return capture


def report_to_dict(report: DiagnosticReport) -> dict[str, Any]:
    """Convert a DiagnosticReport to a JSON-serializable dictionary."""
    return {
        "schema": "rva-freeway-crossing-diagnostics/1",
        "generation": report.generation,
        "focus": report.focus,
        "stop_reason": report.stop_reason.value,
        "progress_m": report.progress_m,
        "route_length_m": report.route_length_m,
        "progress_ratio": report.progress_ratio,
        "elevation_gap_m": report.elevation_gap_m,
        "vehicle_state": {
            "position": list(report.vehicle_state.position),
            "yaw": report.vehicle_state.yaw,
            "speed_mps": report.vehicle_state.speed_mps,
            "velocity": list(report.vehicle_state.velocity),
            "on_floor": report.vehicle_state.on_floor,
            "boundary_message": report.vehicle_state.boundary_message,
            "elapsed_ticks": report.vehicle_state.elapsed_ticks,
        },
        "collision_contact_count": report.collision_contact_count,
        "support_raycast_supported": report.support_raycast_supported,
        "nearby_loaded_cells_count": report.nearby_loaded_cells_count,
        "pass_fail": report.pass_fail,
        "comparison_key": report.comparison_key,
    }


def load_capture(path: str) -> DiagnosticCapture:
    """Load a diagnostic capture from a JSON file."""
    import json
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    return capture_from_dict(data)


def dump_report(report: DiagnosticReport, path: str) -> None:
    """Write a DiagnosticReport to a JSON file."""
    import json
    with open(path, "w", encoding="utf-8") as f:
        json.dump(report_to_dict(report), f, indent=2, sort_keys=True)
        f.write("\n")


def main(argv: list[str] | None = None) -> int:
    import argparse
    import json
    import pathlib

    parser = argparse.ArgumentParser(description="Freeway crossing diagnostic report generator")
    parser.add_argument("--capture", required=True, help="Path to diagnostic capture JSON")
    parser.add_argument("--generation", required=True, help="Generation name (e.g. generation_1)")
    parser.add_argument("--focus", default="i95-under-broad", help="Focus area")
    parser.add_argument("--output", required=True, help="Output report JSON path")
    parser.add_argument("--compare", default=None, help="Second capture to compare against")
    parser.add_argument("--compare-generation", default=None, help="Generation name for second capture")
    args = parser.parse_args(argv)

    capture = load_capture(args.capture)
    report = make_report(capture, args.generation, args.focus)
    dump_report(report, args.output)
    print("REPORT:", args.output)

    if args.compare:
        gen_b = args.compare_generation or "generation_2"
        capture_b = load_capture(args.compare)
        report_b = make_report(capture_b, gen_b, args.focus)
        diff = compare_reports(report, report_b)
        diff_path = pathlib.Path(args.output).with_name(
            pathlib.Path(args.output).stem + "_diff.json"
        )
        with open(diff_path, "w", encoding="utf-8") as f:
            json.dump(diff, f, indent=2, sort_keys=True)
            f.write("\n")
        print("DIFF:", diff_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
