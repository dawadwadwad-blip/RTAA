import argparse
import json
import math
import re
import sys
from pathlib import Path

from atomic_output import write_json

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / "godot/gameplay_core"
MISSIONS = CORE / "missions"
CASES = MISSIONS / "cases/session_cases.json"
DESIGN = ROOT / "design/v2_campaign.json"
TRIAL = ROOT / "godot/station_trial/station_trial.gd"
TRIAL_CHECK = ROOT / "godot/station_trial/verify_trial.gd"
REPORT = ROOT / "reports/mission_contract.json"

MISSION_ID = re.compile(r"M(\d{2})")
TRIAL_CONSTANT = re.compile(
    r"^const\s+(ROAD_START|ROAD_FINISH|STRIPE_LANE|START_AT|STRIPE_WIDTH)\s*"
    r"(?::\s*float)?\s*:=\s*(-?\d+(?:\.\d+)?)\s*$",
    re.MULTILINE,
)
TRIAL_PIECES = re.compile(r"Shift\.COMPLETE\s+or\s+trial\.pieces\s*!=\s*(\d+)")
TRIAL_PROGRESS = re.compile(r"trial\.progress\s*!=\s*(\d+(?:\.\d+)?)")

OP_FIELDS = {
    "begin": ("mission",),
    "select_method": ("method",),
    "drive": ("from_along", "to_along"),
    "sample": ("along",),
    "file": ("outcome",),
    "abandon": (),
    "zone": ("zone",),
    "ending": ("ending",),
    "contact": ("id",),
    "committee": (),
    "restore": ("payload",),
    "roundtrip": (),
    "order_restore": ("payload",),
    "order_roundtrip": (),
    "expect": (),
}
BOOLEAN_OPS = {
    "begin", "select_method", "file", "abandon", "zone", "ending", "contact",
    "committee", "restore", "roundtrip", "order_restore", "order_roundtrip",
}
TUNING_STATES = {"authored", "outcome_values_unauthored", "illustrative_fixture"}
VERB_OBJECTIVES = {
    "stripe": {"paint_span"},
    "deliver": {"reach_warning", "deliver"},
    "swap": {"mark_site"},
    "patch": {"fill_pothole", "reopen_approach"},
    "tow": {"hitch", "tow_through_gate", "sign_receipt"},
    "block": {"block_segment", "commit_junction"},
    "tail": {"acquire_tail", "tail_gate", "tail_destination"},
}
# Mirrors design/v2_campaign.json gameplay.road_segment_states and RVARoadState.STATES.
ROAD_STATES = {"normal", "bike_lane", "closed", "reversed"}


def load_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def validate_mission(mission, verbs, methods, design):
    problems = []

    def require(condition, message):
        if not condition:
            problems.append(message)

    require(mission.get("schema_version") == 1, "schema_version must be 1")
    mission_id = mission.get("mission_id", "")
    match = MISSION_ID.fullmatch(mission_id) if isinstance(mission_id, str) else None
    require(match is not None, f"mission_id must look like M01, not {mission_id!r}")
    require(isinstance(mission.get("title"), str) and bool(mission["title"]), "title is required")
    require(isinstance(mission.get("district"), str) and mission["district"], "district is required")
    require(mission.get("verb") in verbs, f"verb {mission.get('verb')!r} is not a v2 Work Order verb")
    offered = mission.get("offered_methods")
    require(isinstance(offered, list) and bool(offered), "offered_methods must be a non-empty list")
    if isinstance(offered, list) and offered:
        require(all(method in methods for method in offered),
                "offered_methods must come from the Method Dial")
    depends_on = mission.get("depends_on", [])
    require(isinstance(depends_on, list), "depends_on must be a list")
    if isinstance(depends_on, list):
        require(all(isinstance(item, str) and MISSION_ID.fullmatch(item) for item in depends_on),
                "depends_on must list mission IDs")

    objectives = mission.get("objectives")
    require(isinstance(objectives, list) and bool(objectives), "objectives must be a non-empty list")
    if isinstance(objectives, list) and objectives:
        ids = [objective.get("id") for objective in objectives if isinstance(objective, dict)]
        require(len(ids) == len(objectives) == len(set(ids))
                and all(isinstance(item, str) and item for item in ids),
                "objective IDs must be unique and non-empty")
        allowed_kinds = VERB_OBJECTIVES.get(mission.get("verb"), set())
        for objective in objectives:
            if not isinstance(objective, dict):
                problems.append("each objective must be an object")
                continue
            kind = objective.get("kind")
            require(kind in allowed_kinds,
                    f"objective {objective.get('id')!r} kind {kind!r} is not valid for "
                    f"the {mission.get('verb')} verb")
            if kind == "paint_span":
                require(number(objective.get("length_m")) and objective["length_m"] > 0,
                        "a paint_span objective needs a positive length_m")
            if kind == "mark_site":
                require(isinstance(objective.get("site"), str) and bool(objective["site"]),
                        "a mark_site objective needs the authored site id")
            if kind == "fill_pothole":
                require(isinstance(objective.get("hole"), str) and bool(objective["hole"]),
                        "a fill_pothole objective needs the authored hole id")
            if kind == "hitch":
                require(isinstance(objective.get("target"), str) and bool(objective["target"]),
                        "a hitch objective needs the authored tow target id")
            if kind == "block_segment":
                require(isinstance(objective.get("segment"), str) and bool(objective["segment"]),
                        "a block_segment objective needs the authored segment id")
            if kind == "commit_junction":
                require(isinstance(objective.get("junction"), str) and bool(objective["junction"]),
                        "a commit_junction objective needs the authored junction id")
            if kind == "acquire_tail":
                require(isinstance(objective.get("target"), str) and bool(objective["target"]),
                        "an acquire_tail objective needs the authored load id")
            if kind == "tail_gate":
                require(isinstance(objective.get("gate"), str) and bool(objective["gate"]),
                        "a tail_gate objective needs the authored gate id")

    zone = mission.get("zone")
    require(isinstance(zone, dict), "zone is required")
    if isinstance(zone, dict):
        require(isinstance(zone.get("id"), str) and bool(zone.get("id")), "zone.id is required")
        shape = zone.get("shape", "circle")
        if shape == "corridor":
            require(number(zone.get("from_along_m")) and number(zone.get("to_along_m"))
                    and zone["to_along_m"] > zone["from_along_m"],
                    "zone corridor must run from a lower to a higher along")
            require(number(zone.get("center_lateral_m")), "zone centre must be numeric")
            full = zone.get("half_width_m")
            degraded = zone.get("degraded_half_width_m")
            require(number(full) and full > 0, "zone.half_width_m must be positive")
            require(number(degraded) and number(full) and 0 < degraded <= full,
                    "zone.degraded_half_width_m must be positive and no larger than half_width_m")
        elif shape == "circle":
            require(number(zone.get("center_along_m")) and number(zone.get("center_lateral_m")),
                    "zone centre must be numeric")
            full = zone.get("radius_m")
            degraded = zone.get("degraded_radius_m")
            require(number(full) and full > 0, "zone.radius_m must be positive")
            require(number(degraded) and number(full) and 0 < degraded <= full,
                    "zone.degraded_radius_m must be positive and no larger than radius_m")
        else:
            problems.append(f"zone.shape {shape!r} is not circle or corridor")
        require(isinstance(zone.get("requires_vest"), bool)
                and isinstance(zone.get("requires_cones"), bool),
                "zone vest and cone requirements must be booleans")

    config = mission.get("verb_config")
    require(isinstance(config, dict), "verb_config is required")
    if isinstance(config, dict):
        offered_methods = offered if isinstance(offered, list) else []
        if mission.get("verb") == "stripe":
            _check_stripe_config(problems, config, objectives)
        elif mission.get("verb") == "deliver":
            _check_deliver_config(problems, config, offered_methods)
        elif mission.get("verb") == "swap":
            _check_swap_config(problems, config, offered_methods, objectives)
        elif mission.get("verb") == "patch":
            _check_patch_config(problems, config, objectives)
        elif mission.get("verb") == "tow":
            _check_tow_config(problems, config, objectives)
        elif mission.get("verb") == "block":
            _check_block_config(problems, config, offered_methods, objectives)
        elif mission.get("verb") == "tail":
            _check_tail_config(problems, config, objectives)

    reference = mission.get("campaign_ref")
    require(isinstance(reference, dict), "campaign_ref is required")
    if isinstance(reference, dict) and match is not None:
        require(reference.get("mission_id") == mission_id,
                "campaign_ref.mission_id must match the mission")
        design_mission = next(
            (item for item in design.get("missions", [])
             if item.get("id") == int(match.group(1))), None)
        require(design_mission is not None,
                f"{mission_id} is not in design/v2_campaign.json")
        if design_mission is not None:
            require(reference.get("design_district") == design_mission.get("district"),
                    "campaign_ref.design_district must match the campaign catalog")
            require(mission.get("title") == design_mission.get("title"),
                    "the mission title must match the campaign catalog")

    status = mission.get("tuning_status")
    require(status in TUNING_STATES, f"tuning_status {status!r} is not a known state")
    if status in TUNING_STATES and status != "authored":
        require(mission.get("outcomes") is None,
                "outcome values must stay null until the creator authors them")

    sources = mission.get("sources")
    require(isinstance(sources, list) and bool(sources), "sources must record the design evidence")
    if isinstance(sources, list):
        for source in sources:
            if not isinstance(source, dict) or source.get("kind") not in {"local_file", "url"}:
                problems.append("each source needs kind local_file or url")
                continue
            ref = source.get("ref")
            if not isinstance(ref, str) or not ref:
                problems.append("each source needs a ref")
            elif source["kind"] == "url":
                require(ref.startswith("https://"), f"an external source must be https: {ref}")
            else:
                require((ROOT / ref).is_file(), f"source file is missing: {ref}")
    return problems


def _check_stripe_config(problems, config, objectives):
    """One descending painted span, sampled by the stripe driver."""

    def require(condition, message):
        if not condition:
            problems.append(message)

    fields = ("spawn_along_m", "start_along_m", "finish_along_m", "lane_offset_m",
              "lane_tolerance_m", "heading_alignment_min", "stroke_length_m", "stripe_width_m")
    require(config.get("direction") == "descending_along",
            "a stripe span must descend along its corridor")
    for field in fields:
        require(number(config.get(field)), f"verb_config.{field} must be a number")
    require(isinstance(config.get("reset_on_stall"), bool), "verb_config.reset_on_stall must be a boolean")
    if not all(number(config.get(field)) for field in fields):
        return
    start = config["start_along_m"]
    finish = config["finish_along_m"]
    stroke = config["stroke_length_m"]
    require(finish < start, "the stripe span must finish below its start")
    require(stroke > 0, "stroke_length_m must be positive")
    require(config["spawn_along_m"] > start, "the driver must spawn above the start cone")
    require(config["lane_tolerance_m"] > 0, "lane_tolerance_m must be positive")
    require(0 < config["heading_alignment_min"] <= 1,
            "heading_alignment_min must be a unit-vector dot product")
    require(config["stripe_width_m"] > 0, "stripe_width_m must be positive")
    span = start - finish
    strokes = span / stroke
    require(abs(strokes - round(strokes)) < 1e-9,
            f"the {span} m span must be a whole number of {stroke} m strokes")
    if isinstance(objectives, list):
        for objective in objectives:
            if isinstance(objective, dict) and number(objective.get("length_m")):
                require(0 < objective["length_m"] <= span + 1e-9,
                        "an objective cannot need more stripe than the span offers")


def _check_deliver_config(problems, config, offered):
    """One ascending climb with a warning, a pull-off and a drop-off."""

    def require(condition, message):
        if not condition:
            problems.append(message)

    fields = ("spawn_along_m", "warning_along_m", "pull_off_along_m", "pull_off_lateral_m",
              "pull_off_radius_m", "delivery_along_m", "delivery_lateral_m", "delivery_radius_m",
              "stop_speed_mps", "max_speed_mps", "grade_threshold", "slip_gain", "slip_step_s")
    require(config.get("direction") == "ascending_along",
            "a delivery climb must ascend along its corridor")
    for field in fields:
        require(number(config.get(field)), f"verb_config.{field} must be a number")
    grades = config.get("route_grades")
    require(isinstance(grades, dict) and bool(grades), "verb_config.route_grades is required")
    if isinstance(grades, dict):
        require(set(grades) == set(offered), "route_grades must name exactly the offered methods")
        require(all(number(value) and value > 0 for value in grades.values()),
                "every route grade must be a positive number")
    if not all(number(config.get(field)) for field in fields):
        return
    require(config["spawn_along_m"] < config["warning_along_m"] < config["pull_off_along_m"]
            < config["delivery_along_m"],
            "landmarks must ascend: spawn < warning < pull-off < delivery")
    for prefix in ("pull_off", "delivery"):
        require(config[f"{prefix}_radius_m"] > 0, f"{prefix}_radius_m must be positive")
    require(0 < config["stop_speed_mps"] <= 5, "stop_speed_mps must be a small positive speed")
    require(config["max_speed_mps"] > config["stop_speed_mps"],
            "max_speed_mps must exceed the stop speed")
    require(0 < config["grade_threshold"] < 1, "grade_threshold must be a unitless grade")
    require(config["slip_gain"] > 0, "slip_gain must be positive")
    require(0 < config["slip_step_s"] <= 1, "slip_step_s must cap one integration step")
    if isinstance(grades, dict) and grades and all(number(value) and value > 0 for value in grades.values()):
        low, high = min(grades.values()), max(grades.values())
        require(low < config["grade_threshold"],
                "the gentlest route must stay below grade_threshold so it cannot slip")
        if high > low:
            require(config["grade_threshold"] < high,
                    "grade_threshold must sit below the direct route so Hard can slip")


def _check_swap_config(problems, config, offered, objectives):
    """Survey sites marked on foot, with an optional Hard countdown."""

    def require(condition, message):
        if not condition:
            problems.append(message)

    speed = config.get("interact_speed_mps")
    require(number(speed) and 0 < speed <= 2, "interact_speed_mps must be a slow walking speed")
    if "Hard" in offered:
        limit = config.get("hard_time_limit_s")
        require(number(limit) and 5 <= limit <= 300,
                "hard_time_limit_s must match the graybox clamp of 5 to 300 seconds")
    sites = config.get("sites")
    require(isinstance(sites, list) and bool(sites), "verb_config.sites must be a non-empty list")
    site_ids = []
    if isinstance(sites, list):
        for site in sites:
            if not isinstance(site, dict):
                problems.append("each survey site must be an object")
                continue
            site_id = site.get("id")
            require(isinstance(site_id, str) and bool(site_id), "a survey site needs a non-empty id")
            if isinstance(site_id, str) and site_id:
                require(site_id not in site_ids, f"duplicate survey site {site_id!r}")
                site_ids.append(site_id)
            for field in ("along_m", "lateral_m"):
                require(number(site.get(field)), f"site {site_id!r}.{field} must be a number")
            require(number(site.get("radius_m")) and site["radius_m"] > 0,
                    f"site {site_id!r}.radius_m must be positive")
    if isinstance(objectives, list):
        marked = [objective.get("site") for objective in objectives
                  if isinstance(objective, dict) and objective.get("kind") == "mark_site"]
        require(sorted(value for value in marked if isinstance(value, str)) == sorted(site_ids),
                "every configured survey site needs exactly one mark_site objective")


def _check_patch_config(problems, config, objectives):
    """Potholes filled from a stopped truck, then the approach reopened."""

    def require(condition, message):
        if not condition:
            problems.append(message)

    stop = config.get("stop_speed_mps")
    require(number(stop) and 0 < stop <= 5, "stop_speed_mps must be a small positive speed")
    holes = config.get("holes")
    require(isinstance(holes, list) and bool(holes), "verb_config.holes must be a non-empty list")
    hole_ids = []
    if isinstance(holes, list):
        for hole in holes:
            if not isinstance(hole, dict):
                problems.append("each pothole must be an object")
                continue
            hole_id = hole.get("id")
            require(isinstance(hole_id, str) and bool(hole_id), "a pothole needs a non-empty id")
            if isinstance(hole_id, str) and hole_id:
                require(hole_id not in hole_ids, f"duplicate pothole {hole_id!r}")
                hole_ids.append(hole_id)
            for field in ("along_m", "lateral_m"):
                require(number(hole.get(field)), f"pothole {hole_id!r}.{field} must be a number")
            require(number(hole.get("radius_m")) and hole["radius_m"] > 0,
                    f"pothole {hole_id!r}.radius_m must be positive")
    approach = config.get("approach")
    require(isinstance(approach, dict), "verb_config.approach is required")
    if isinstance(approach, dict):
        for field in ("along_m", "lateral_m"):
            require(number(approach.get(field)), f"approach.{field} must be a number")
        require(number(approach.get("radius_m")) and approach["radius_m"] > 0,
                "approach.radius_m must be positive")
    if isinstance(objectives, list):
        filled = [objective.get("hole") for objective in objectives
                  if isinstance(objective, dict) and objective.get("kind") == "fill_pothole"]
        require(sorted(value for value in filled if isinstance(value, str)) == sorted(hole_ids),
                "every configured pothole needs exactly one fill_pothole objective")
        reopened = [objective for objective in objectives
                    if isinstance(objective, dict) and objective.get("kind") == "reopen_approach"]
        require(len(reopened) == 1, "a patch mission needs exactly one reopen_approach objective")


def _check_tow_config(problems, config, objectives):
    """Hook a stranded vehicle, tow it through a narrow gate, sign the receipt."""

    def require(condition, message):
        if not condition:
            problems.append(message)

    require(config.get("direction") == "ascending_along",
            "a tow run must ascend to the yard gate")
    fields = ("spawn_along_m", "stop_speed_mps", "max_tow_speed_mps", "hitch_radius_m")
    for field in fields:
        require(number(config.get(field)), f"verb_config.{field} must be a number")
    target = config.get("target")
    require(isinstance(target, dict), "verb_config.target is required")
    if isinstance(target, dict):
        require(isinstance(target.get("id"), str) and bool(target["id"]),
                "the tow target needs a non-empty id")
        for field in ("along_m", "lateral_m"):
            require(number(target.get(field)), f"target.{field} must be a number")
    gate = config.get("gate")
    require(isinstance(gate, dict), "verb_config.gate is required")
    if isinstance(gate, dict):
        for field in ("along_m", "lateral_m"):
            require(number(gate.get(field)), f"gate.{field} must be a number")
        require(number(gate.get("half_width_m")) and gate["half_width_m"] > 0,
                "gate.half_width_m must be positive")
    receipt = config.get("receipt")
    require(isinstance(receipt, dict), "verb_config.receipt is required")
    if isinstance(receipt, dict):
        for field in ("along_m", "lateral_m"):
            require(number(receipt.get(field)), f"receipt.{field} must be a number")
        require(number(receipt.get("radius_m")) and receipt["radius_m"] > 0,
                "receipt.radius_m must be positive")

    numeric = all(number(config.get(field)) for field in fields)
    if numeric:
        require(0 < config["stop_speed_mps"] <= 5,
                "stop_speed_mps must be a small positive speed")
        require(config["max_tow_speed_mps"] > config["stop_speed_mps"],
                "max_tow_speed_mps must exceed the stop speed")
        require(config["hitch_radius_m"] > 0, "hitch_radius_m must be positive")
    if isinstance(target, dict) and isinstance(gate, dict) and isinstance(receipt, dict):
        landmarks = (config.get("spawn_along_m"), target.get("along_m"),
                     gate.get("along_m"), receipt.get("along_m"))
        if all(number(value) for value in landmarks):
            require(landmarks[0] < landmarks[1] < landmarks[2] < landmarks[3],
                    "landmarks must ascend: spawn < target < gate < receipt")

    if isinstance(objectives, list):
        kinds = [objective.get("kind") for objective in objectives if isinstance(objective, dict)]
        for kind, message in (
            ("hitch", "a tow mission needs exactly one hitch objective"),
            ("tow_through_gate", "a tow mission needs exactly one tow_through_gate objective"),
            ("sign_receipt", "a tow mission needs exactly one sign_receipt objective"),
        ):
            require(kinds.count(kind) == 1, message)
        configured = target.get("id") if isinstance(target, dict) else None
        for objective in objectives:
            if isinstance(objective, dict) and objective.get("kind") == "hitch":
                require(objective.get("target") == configured,
                        "the hitch objective must name the configured tow target")


def _check_block_config(problems, config, offered, objectives):
    """Close and reroute bridge approaches through authored segment states."""

    def require(condition, message):
        if not condition:
            problems.append(message)

    stop = config.get("stop_speed_mps")
    require(number(stop) and 0 < stop <= 5, "stop_speed_mps must be a small positive speed")
    junction = config.get("junction")
    require(isinstance(junction, dict), "verb_config.junction is required")
    if isinstance(junction, dict):
        require(isinstance(junction.get("id"), str) and bool(junction["id"]),
                "the decision junction needs a non-empty id")
        for field in ("along_m", "lateral_m"):
            require(number(junction.get(field)), f"junction.{field} must be a number")
        require(number(junction.get("radius_m")) and junction["radius_m"] > 0,
                "junction.radius_m must be positive")
    segments = config.get("segments")
    require(isinstance(segments, list) and bool(segments),
            "verb_config.segments must be a non-empty list")
    segment_ids = []
    if isinstance(segments, list):
        for segment in segments:
            if not isinstance(segment, dict):
                problems.append("each approach segment must be an object")
                continue
            segment_id = segment.get("id")
            require(isinstance(segment_id, str) and bool(segment_id),
                    "an approach segment needs a non-empty id")
            if isinstance(segment_id, str) and segment_id:
                require(segment_id not in segment_ids,
                        f"duplicate approach segment {segment_id!r}")
                segment_ids.append(segment_id)
            for field in ("along_m", "lateral_m"):
                require(number(segment.get(field)), f"segment {segment_id!r}.{field} must be a number")
            require(number(segment.get("radius_m")) and segment["radius_m"] > 0,
                    f"segment {segment_id!r}.radius_m must be positive")
            states = segment.get("states")
            require(isinstance(states, dict) and set(states) == set(offered),
                    "approach segment states must name exactly the offered methods")
            if isinstance(states, dict):
                for state in states.values():
                    require(state in ROAD_STATES, f"unknown road state {state!r} for {segment_id!r}")
            if isinstance(junction, dict) and number(junction.get("along_m")) \
                    and number(segment.get("along_m")):
                require(segment["along_m"] < junction["along_m"],
                        "approach segments must sit before the decision junction")
    if isinstance(objectives, list):
        blocked = [objective.get("segment") for objective in objectives
                   if isinstance(objective, dict) and objective.get("kind") == "block_segment"]
        require(sorted(value for value in blocked if isinstance(value, str)) == sorted(segment_ids),
                "every configured approach segment needs exactly one block_segment objective")
        commits = [objective for objective in objectives
                   if isinstance(objective, dict) and objective.get("kind") == "commit_junction"]
        require(len(commits) == 1, "a block mission needs exactly one commit_junction objective")
        configured = junction.get("id") if isinstance(junction, dict) else None
        for objective in commits:
            require(objective.get("junction") == configured,
                    "the commit_junction objective must name the configured junction")


def _check_tail_config(problems, config, objectives):
    """Follow an escorted load through authored observation gates."""

    def require(condition, message):
        if not condition:
            problems.append(message)

    require(config.get("direction") == "ascending_along",
            "a tail run must ascend with its load")
    fields = ("spawn_along_m", "stop_speed_mps", "convoy_speed_mps", "max_tail_speed_mps",
              "min_gap_m", "max_gap_m", "acquire_lateral_m")
    for field in fields:
        require(number(config.get(field)), f"verb_config.{field} must be a number")
    numeric = all(number(config.get(field)) for field in fields)
    if numeric:
        require(0 < config["stop_speed_mps"] <= 5,
                "stop_speed_mps must be a small positive speed")
        require(config["convoy_speed_mps"] > config["stop_speed_mps"],
                "convoy_speed_mps must exceed the stop speed")
        require(config["max_tail_speed_mps"] > config["convoy_speed_mps"],
                "max_tail_speed_mps must exceed the escorted load's speed")
        require(config["min_gap_m"] > 0, "min_gap_m must be positive")
        require(config["max_gap_m"] > config["min_gap_m"],
                "max_gap_m must exceed min_gap_m")
        require(config["acquire_lateral_m"] > 0, "acquire_lateral_m must be positive")
    wait = config.get("lost_wait_s")
    if number(wait):
        require(wait > 0, "lost_wait_s must be positive")
    else:
        problems.append("verb_config.lost_wait_s must be a number")
    target = config.get("target")
    require(isinstance(target, dict), "verb_config.target is required")
    if isinstance(target, dict):
        require(isinstance(target.get("id"), str) and bool(target["id"]),
                "the tail target needs a non-empty id")
        for field in ("along_m", "lateral_m"):
            require(number(target.get(field)), f"target.{field} must be a number")
    gates = config.get("gates")
    require(isinstance(gates, list) and bool(gates),
            "verb_config.gates must be a non-empty list")
    gate_ids = []
    if isinstance(gates, list):
        previous = target.get("along_m") if isinstance(target, dict) else None
        for gate in gates:
            if not isinstance(gate, dict):
                problems.append("each observation gate must be an object")
                continue
            gate_id = gate.get("id")
            require(isinstance(gate_id, str) and bool(gate_id),
                    "an observation gate needs a non-empty id")
            if isinstance(gate_id, str) and gate_id:
                require(gate_id not in gate_ids, f"duplicate observation gate {gate_id!r}")
                gate_ids.append(gate_id)
            require(number(gate.get("along_m")), f"gate {gate_id!r}.along_m must be a number")
            if number(gate.get("along_m")) and number(previous):
                require(gate["along_m"] > previous,
                        "observation gates must ascend after the load")
            if number(gate.get("along_m")):
                previous = gate["along_m"]
    destination = config.get("destination")
    require(isinstance(destination, dict), "verb_config.destination is required")
    if isinstance(destination, dict):
        require(number(destination.get("along_m")),
                "destination.along_m must be a number")
        if number(destination.get("along_m")) and isinstance(gates, list) and gates \
                and isinstance(gates[-1], dict) and number(gates[-1].get("along_m")):
            require(destination["along_m"] > gates[-1]["along_m"],
                    "the destination must sit beyond the last observation gate")
        elif isinstance(target, dict) and number(target.get("along_m")) \
                and number(destination.get("along_m")):
            require(destination["along_m"] > target["along_m"],
                    "the destination must sit beyond the load's start")
    if isinstance(objectives, list):
        kinds = [objective.get("kind") for objective in objectives if isinstance(objective, dict)]
        for kind, message in (
            ("acquire_tail", "a tail mission needs exactly one acquire_tail objective"),
            ("tail_destination", "a tail mission needs exactly one tail_destination objective"),
        ):
            require(kinds.count(kind) == 1, message)
        configured = target.get("id") if isinstance(target, dict) else None
        for objective in objectives:
            if isinstance(objective, dict) and objective.get("kind") == "acquire_tail":
                require(objective.get("target") == configured,
                        "the acquire_tail objective must name the configured load")
        observed = [objective.get("gate") for objective in objectives
                    if isinstance(objective, dict) and objective.get("kind") == "tail_gate"]
        require(sorted(value for value in observed if isinstance(value, str)) == sorted(gate_ids),
                "every observation gate needs exactly one tail_gate objective")


def trial_corridor(path=TRIAL):
    text = path.read_text(encoding="utf-8")
    return {match.group(1): float(match.group(2)) for match in TRIAL_CONSTANT.finditer(text)}


def trial_expectations(path=TRIAL_CHECK):
    text = path.read_text(encoding="utf-8")
    pieces = TRIAL_PIECES.search(text)
    progress = TRIAL_PROGRESS.search(text)
    return {
        "pieces": int(pieces.group(1)) if pieces else None,
        "progress_m": float(progress.group(1)) if progress else None,
    }


def trial_agreement(mission, corridor, expectations):
    problems = []
    config = mission["verb_config"]
    wanted = {
        "ROAD_START": config["start_along_m"],
        "ROAD_FINISH": config["finish_along_m"],
        "STRIPE_LANE": config["lane_offset_m"],
        "STRIPE_WIDTH": config["stripe_width_m"],
        "START_AT": config["spawn_along_m"],
    }
    for name, value in wanted.items():
        if name not in corridor:
            problems.append(f"station_trial.gd no longer declares const {name}")
        elif abs(corridor[name] - value) > 1e-6:
            problems.append(f"trial corridor drifted: {name} is {corridor[name]}, mission says {value}")
    span = config["start_along_m"] - config["finish_along_m"]
    strokes = round(span / config["stroke_length_m"])
    if expectations["pieces"] is None:
        problems.append("verify_trial.gd no longer asserts the stripe piece count")
    elif expectations["pieces"] != strokes:
        problems.append(
            f"verify_trial.gd expects {expectations['pieces']} pieces, the mission span needs {strokes}")
    if expectations["progress_m"] is None:
        problems.append("verify_trial.gd no longer asserts the stripe progress")
    elif abs(expectations["progress_m"] - span) > 1e-6:
        problems.append(
            f"verify_trial.gd expects {expectations['progress_m']} m, the mission span is {span} m")
    return problems


def validate_cases(cases, missions):
    problems = []
    if cases.get("schema_version") != 1:
        problems.append("case schema_version must be 1")
    entries = cases.get("cases")
    if not isinstance(entries, list) or not entries:
        return problems + ["cases must be a non-empty list"]
    seen = set()
    for case in entries:
        case_id = case.get("id") if isinstance(case, dict) else None
        if not isinstance(case_id, str) or not case_id:
            problems.append("every case needs an id")
            continue
        if case_id in seen:
            problems.append(f"duplicate case id {case_id}")
        seen.add(case_id)
        steps = case.get("steps")
        if not isinstance(steps, list) or not steps:
            problems.append(f"{case_id}: steps must be a non-empty list")
            continue
        booleans = 0
        for index, step in enumerate(steps):
            op = step.get("op") if isinstance(step, dict) else None
            if op not in OP_FIELDS:
                problems.append(f"{case_id}: step {index} has unknown op {op!r}")
                continue
            missing = [field for field in OP_FIELDS[op] if field not in step]
            if missing:
                problems.append(f"{case_id}: step {index} ({op}) is missing {', '.join(missing)}")
            if op == "begin" and step.get("mission") not in missions:
                problems.append(f"{case_id}: step {index} begins unknown mission {step.get('mission')!r}")
            if op == "drive":
                require_numeric = [field for field in ("from_along", "to_along")
                                   if not number(step.get(field))]
                if require_numeric:
                    problems.append(f"{case_id}: step {index} needs numeric {', '.join(require_numeric)}")
                stride = step.get("step", 0.5)
                if not number(stride) or stride <= 0:
                    problems.append(f"{case_id}: step {index} needs a positive step")
            if op in BOOLEAN_OPS:
                booleans += 1
        if steps and steps[0].get("op") != "begin":
            problems.append(f"{case_id}: the first step must begin a mission")
        wanted = case.get("expect_results")
        if wanted is None:
            if booleans:
                problems.append(f"{case_id}: {booleans} boolean steps need expect_results")
        elif not isinstance(wanted, list) or not all(isinstance(item, bool) for item in wanted):
            problems.append(f"{case_id}: expect_results must be booleans")
        elif len(wanted) != booleans:
            problems.append(f"{case_id}: {booleans} boolean steps but {len(wanted)} expected results")
        expected = case.get("expect")
        if expected is not None and not isinstance(expected, dict):
            problems.append(f"{case_id}: expect must be an object")
        if isinstance(expected, dict):
            for field in ("progress_m", "pieces"):
                if field in expected and not number(expected[field]):
                    problems.append(f"{case_id}: expect.{field} must be numeric")
            campaign = expected.get("campaign")
            if campaign is not None and not isinstance(campaign, dict):
                problems.append(f"{case_id}: expect.campaign must be an object")
    return problems


def audit():
    design = load_json(DESIGN)
    verbs = set(design["gameplay"]["work_order_verbs"])
    methods = set(design["gameplay"]["method_dial"])
    missions = {}
    problems = []
    for path in sorted(MISSIONS.glob("M*.json")):
        mission = load_json(path)
        if not isinstance(mission, dict):
            problems.append(f"{path.name} is not a JSON object")
            continue
        mission_id = mission.get("mission_id", "")
        if not isinstance(mission_id, str) or not path.name.startswith(mission_id):
            problems.append(f"{path.name} does not start with its mission id {mission_id!r}")
        if mission_id in missions:
            problems.append(f"duplicate mission id {mission_id}")
        missions[mission_id] = mission
        problems.extend(validate_mission(mission, verbs, methods, design))
    if not missions:
        problems.append("no mission definitions found")
    corridor = trial_corridor()
    expectations = trial_expectations()
    for mission in missions.values():
        if mission.get("verb") == "stripe":
            problems.extend(trial_agreement(mission, corridor, expectations))
    cases = load_json(CASES)
    problems.extend(validate_cases(cases, missions))
    spans = {}
    for mission_id, mission in missions.items():
        if mission.get("verb") != "stripe":
            continue
        config = mission["verb_config"]
        spans[mission_id] = round(config["start_along_m"] - config["finish_along_m"], 3)
    return {"missions": missions, "cases": cases, "corridor": corridor,
            "expectations": expectations, "problems": problems, "spans": spans}


def main():
    parser = argparse.ArgumentParser(
        description="Audit the engine-independent Godot mission definitions and their cases.")
    parser.add_argument("--report", type=Path, default=REPORT)
    args = parser.parse_args()
    for path in (DESIGN, CASES, TRIAL, TRIAL_CHECK):
        if not path.is_file():
            print(f"Missing mission-contract input: {path.relative_to(ROOT)}", file=sys.stderr)
            return 3
    try:
        result = audit()
    except (OSError, ValueError, KeyError, TypeError) as exc:
        print(f"Mission contract audit failed: {exc}", file=sys.stderr)
        return 1
    for problem in result["problems"]:
        print("FAIL: " + problem)
    if result["problems"]:
        print(f"Mission contract failed with {len(result['problems'])} problem(s).", file=sys.stderr)
        return 1
    report = {
        "missions": sorted(result["missions"]),
        "titles": {mission_id: mission["title"] for mission_id, mission in result["missions"].items()},
        "stripe_spans_m": result["spans"],
        "trial_corridor": result["corridor"],
        "trial_expectations": result["expectations"],
        "case_count": len(result["cases"]["cases"]),
        "case_ids": [case["id"] for case in result["cases"]["cases"]],
    }
    write_json(args.report, report)
    print(f"PASS: {len(result['missions'])} mission definition(s) satisfy the v1 mission contract")
    print("PASS: mission data matches the shipped East Main trial corridor and its engine assertions")
    print(f"PASS: {report['case_count']} acceptance case(s) are well formed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
