"""Deterministic regression tests for the GPS graph builder and connectivity audit.

Synthetic fixtures only, except for one optional real-map invariant test that is
skipped when the gitignored map data (graph, scene, raw roads) is not present.
"""

import copy
import json
import math
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import audit_gps_connectivity as audit
import build_gps_graph as builder

CAR_FWD, CAR_BWD, FOOT_FWD, FOOT_BWD, FREEWAY = 1, 2, 4, 8, 16
CAR_BOTH = CAR_FWD | CAR_BWD
CAR_AND_FOOT_BOTH = CAR_FWD | CAR_BWD | FOOT_FWD | FOOT_BWD
FOOT_BOTH = FOOT_FWD | FOOT_BWD


def raw_way(way_id, tags, node_ids, points):
    return {"osm_id": way_id, "tags": tags, "osm_node_ids": list(node_ids),
            "centerline_local_xz_m": [list(point) for point in points]}


def compact_graph(nodes, edges, streets=None, manifest="manifest-a", generation="generation-a", destinations=None,
                  scene_generation=""):
    return {
        "schema": "rva-gps-graph/1",
        "scene_manifest_sha256": manifest,
        "scene_generation": scene_generation,
        "generation_hash": generation,
        "streets": streets or ["Main Street"],
        "nodes": nodes,
        "edges": edges,
        "destinations": destinations or [],
    }


def write_scene_file(path, base_net, manifest="", generation="", expanded=False):
    """Write a minimal scene text with the metadata and network block the tools parse."""
    lines = ["[gd_scene format=3]", "", '[node name="World" type="Node3D"]']
    if manifest:
        lines.append(f'metadata/source_manifest_sha256 = "{manifest}"')
    if generation:
        lines.append(f'metadata/free_drive_generation = "{generation}"')
    if expanded:
        lines.append('metadata/neighborhood_extension = {"manifest_sha256": "extension"}')
    lines.append("network = " + json.dumps(base_net))
    Path(path).write_text("\n".join(lines) + "\n", encoding="utf-8")


def fixture_sources():
    """Base road, two-way metro street, one-way metro street, footway and private road."""
    base_net = {
        "nodes": [{"id": "10", "xz": [0.0, 0.0]}, {"id": "11", "xz": [100.0, 0.0]}],
        "edges": [{"a": "10", "b": "11", "way": 100, "forward": True, "backward": True, "name": "Base Street"}],
        "spawn_xz": [0.0, 0.0],
    }
    metro = {"ways": [
        {"id": 200, "hw": "residential", "name": "Metro Street", "pts": [[100.0, 0.0, 0.0], [100.0, 0.0, 50.0], [100.0, 0.0, 100.0]]},
        {"id": 201, "hw": "residential", "name": "One Way Street", "pts": [[0.0, 0.0, 100.0], [100.0, 0.0, 100.0], [200.0, 0.0, 100.0]]},
        {"id": 202, "hw": "footway", "name": "Foot Path", "pts": [[0.0, 0.0, 0.0], [0.0, 0.0, 30.0]]},
        {"id": 203, "hw": "residential", "name": "Private Road", "pts": [[200.0, 0.0, 100.0], [300.0, 0.0, 100.0]]},
    ]}
    raw_ways = {
        100: raw_way(100, {"highway": "residential", "name": "Base Street"}, [10, 11], [[0.0, 0.0], [100.0, 0.0]]),
        # Node 3001 is the shared OSM intersection between Metro Street and One Way Street.
        200: raw_way(200, {"highway": "residential", "name": "Metro Street"}, [3000, 3002, 3001],
                     [[100.0, 0.0], [100.0, 50.0], [100.0, 100.0]]),
        201: raw_way(201, {"highway": "residential", "name": "One Way Street", "oneway": "yes"}, [3003, 3001, 3004],
                     [[0.0, 100.0], [100.0, 100.0], [200.0, 100.0]]),
        202: raw_way(202, {"highway": "footway", "name": "Foot Path", "foot": "yes"}, [10, 3005],
                     [[0.0, 0.0], [0.0, 30.0]]),
        203: raw_way(203, {"highway": "residential", "name": "Private Road", "access": "private"}, [3004, 3006],
                     [[200.0, 100.0], [300.0, 100.0]]),
    }
    return base_net, metro, raw_ways


def build_fixture_graph(manifest="manifest-a", base_net=None, metro=None, raw_ways=None, scene_generation=""):
    default_base, default_metro, default_raw = fixture_sources()
    base_net = default_base if base_net is None else base_net
    metro = default_metro if metro is None else metro
    raw_ways = default_raw if raw_ways is None else raw_ways
    metro_bytes = json.dumps(metro, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return builder.build_graph_from_sources(base_net, manifest, metro_bytes, metro, raw_ways,
                                            scene_generation=scene_generation)


def edge_flags_for_way(graph, way_id):
    return {edge[3] for edge in graph["edges"] if edge[5] == way_id}


class BuilderFixtureTests(unittest.TestCase):
    def test_build_is_deterministic_and_applies_osm_permissions(self):
        first = build_fixture_graph()
        second = build_fixture_graph()
        self.assertEqual(first, second)
        self.assertEqual(len(first["nodes"]), 7)
        self.assertEqual(len(first["edges"]), 6)
        # Two-way base road and Metro Street keep car and foot access in both directions.
        self.assertEqual(edge_flags_for_way(first, 100), {CAR_AND_FOOT_BOTH})
        self.assertEqual(edge_flags_for_way(first, 200), {CAR_AND_FOOT_BOTH})
        # One Way Street only drives forward (first point -> last point) and stays walkable both ways.
        self.assertEqual(edge_flags_for_way(first, 201), {CAR_FWD | FOOT_BOTH})
        # Footway is foot-only both ways; the private road is dropped.
        self.assertEqual(edge_flags_for_way(first, 202), {FOOT_BOTH})
        self.assertEqual(edge_flags_for_way(first, 203), set())
        # One-way sink is the node at [200, 100]; the entry node is at [0, 100].
        node_index = {tuple(point): idx for idx, point in enumerate(first["nodes"])}
        sink = node_index[(200.0, 100.0)]
        entry = node_index[(0.0, 100.0)]
        junction = node_index[(100.0, 100.0)]
        arcs = set()
        for u, v, _length, flags, _street, _way in first["edges"]:
            if flags & CAR_FWD:
                arcs.add((u, v))
            if flags & CAR_BWD:
                arcs.add((v, u))
        self.assertIn((entry, junction), arcs)
        self.assertNotIn((junction, entry), arcs)
        self.assertIn((junction, sink), arcs)
        self.assertFalse(any(u == sink for u, _v in arcs))

    def test_generation_hash_changes_with_scene_manifest(self):
        old = build_fixture_graph(manifest="manifest-a")
        new = build_fixture_graph(manifest="manifest-b")
        self.assertNotEqual(old["generation_hash"], new["generation_hash"])
        self.assertEqual(old["nodes"], new["nodes"])
        self.assertEqual(old["edges"], new["edges"])
        self.assertEqual(new["scene_manifest_sha256"], "manifest-b")

    def test_generation_hash_changes_with_metro_data(self):
        base_net, metro, raw_ways = fixture_sources()
        old = build_fixture_graph(base_net=base_net, metro=metro, raw_ways=raw_ways)
        changed = copy.deepcopy(metro)
        changed["ways"][1]["pts"].append([300.0, 0.0, 100.0])
        new = build_fixture_graph(base_net=base_net, metro=changed, raw_ways=raw_ways)
        self.assertNotEqual(old["generation_hash"], new["generation_hash"])

    def test_generation_hash_changes_with_osm_direction_tags(self):
        base_net, metro, raw_ways = fixture_sources()
        old = build_fixture_graph(base_net=base_net, metro=metro, raw_ways=raw_ways)
        changed_raw = copy.deepcopy(raw_ways)
        del changed_raw[201]["tags"]["oneway"]
        new = build_fixture_graph(base_net=base_net, metro=metro, raw_ways=changed_raw)
        # Same geometry and same metro data, but the OSM one-way tag changed: the hash must change
        # so that a graph built from the old tags is rejected as a stale generation.
        self.assertEqual(old["nodes"], new["nodes"])
        self.assertEqual([edge[:3] + edge[4:] for edge in old["edges"]],
                         [edge[:3] + edge[4:] for edge in new["edges"]])
        self.assertNotEqual(old["generation_hash"], new["generation_hash"])
        self.assertEqual(edge_flags_for_way(old, 201), {CAR_FWD | FOOT_BOTH})
        self.assertEqual(edge_flags_for_way(new, 201), {CAR_AND_FOOT_BOTH})

        reverse = copy.deepcopy(raw_ways)
        reverse[201]["tags"]["oneway"] = "-1"
        reversed_graph = build_fixture_graph(base_net=base_net, metro=metro, raw_ways=reverse)
        self.assertEqual(edge_flags_for_way(reversed_graph, 201), {CAR_BWD | FOOT_BOTH})
        self.assertNotEqual(old["generation_hash"], reversed_graph["generation_hash"])

    def test_metro_way_without_osm_metadata_fails_loudly(self):
        base_net, metro, raw_ways = fixture_sources()
        del raw_ways[201]
        with self.assertRaises(ValueError) as caught:
            build_fixture_graph(base_net=base_net, metro=metro, raw_ways=raw_ways)
        self.assertIn("201", str(caught.exception))

    def test_missing_raw_roads_file_is_an_error_not_a_two_way_fallback(self):
        with self.assertRaises(FileNotFoundError):
            builder._load_raw_ways(ROOT / "tests" / "fixtures" / "does_not_exist_rva_roads.geojson")

    def test_generation_hash_changes_with_scene_generation(self):
        old = build_fixture_graph(scene_generation="free_drive_0123456789abcdef")
        new = build_fixture_graph(scene_generation="free_drive_fedcba9876543210")
        self.assertEqual(old["scene_generation"], "free_drive_0123456789abcdef")
        self.assertEqual(new["scene_generation"], "free_drive_fedcba9876543210")
        self.assertNotEqual(old["generation_hash"], new["generation_hash"])
        self.assertEqual(old["nodes"], new["nodes"])
        self.assertEqual(old["edges"], new["edges"])

    def test_base_network_edge_requires_explicit_boolean_direction_flags(self):
        base_net, metro, raw_ways = fixture_sources()
        for key in ("forward", "backward"):
            missing = copy.deepcopy(base_net)
            del missing["edges"][0][key]
            with self.assertRaises(ValueError) as caught:
                build_fixture_graph(base_net=missing, metro=metro, raw_ways=raw_ways)
            self.assertIn("explicit boolean forward/backward", str(caught.exception))
            non_bool = copy.deepcopy(base_net)
            non_bool["edges"][0][key] = "yes"
            with self.assertRaises(ValueError):
                build_fixture_graph(base_net=non_bool, metro=metro, raw_ways=raw_ways)

    def test_base_network_edge_way_id_prefers_the_osm_edge_id(self):
        self.assertEqual(builder._edge_way_id({"id": "osm/way/900/3", "way": 100}), 900)
        self.assertEqual(builder._edge_way_id({"id": "legacy-edge", "way": 100}), 100)
        base_net = {
            "nodes": [{"id": "10", "xz": [0.0, 0.0]}, {"id": "11", "xz": [100.0, 0.0]}],
            "edges": [{"id": "osm/way/900/0", "a": "10", "b": "11", "way": 100, "forward": True,
                       "backward": False, "name": "Roseneath Road"}],
            "spawn_xz": [0.0, 0.0],
        }
        raw_ways = {
            900: raw_way(900, {"highway": "tertiary", "name": "Roseneath Road", "oneway": "yes"}, [10, 11],
                         [[0.0, 0.0], [100.0, 0.0]]),
            100: raw_way(100, {"highway": "service"}, [10, 11], [[0.0, 0.0], [100.0, 0.0]]),
        }
        graph = builder.build_graph_from_sources(base_net, "manifest-a", b'{"ways": []}', {"ways": []}, raw_ways,
                                                 scene_generation="free_drive_0123456789abcdef")
        self.assertEqual(edge_flags_for_way(graph, 900), {CAR_FWD | FOOT_FWD})
        self.assertEqual(edge_flags_for_way(graph, 100), set())


class AuditFixtureTests(unittest.TestCase):
    def test_fixture_classification_and_report_shape(self):
        base_net, metro, raw_ways = fixture_sources()
        graph = build_fixture_graph(base_net=base_net, metro=metro, raw_ways=raw_ways)
        report = audit.audit_graph(graph, [0.0, 0.0], raw_ways=raw_ways, base_net=base_net, metro=metro,
                                   closure_analysis=False)
        summary = report["summary"]
        self.assertEqual(report["schema"], "rva-gps-connectivity-audit/1")
        self.assertEqual(summary["defect_count"], 0)
        self.assertEqual(summary["node_classes"],
                         {"core": 4, "entry_only": 1, "exit_only": 1, "foot_only": 1})
        self.assertEqual(summary["disconnected_car_nodes"], 2)
        self.assertEqual(summary["components_by_reason"],
                         {"foot_only_node": 1, "one_way_entry_stub": 1, "one_way_exit_trap": 1})
        self.assertEqual(summary["terminal_reasons"], {"foot_only": 1, "osm_dead_end": 2})
        components = {comp["reason"]: comp for comp in report["components"]}
        entry = components["one_way_entry_stub"]
        self.assertEqual(entry["primary_street"], "One Way Street")
        self.assertEqual(entry["attachment"]["arcs_to_core"], 1)
        self.assertEqual(entry["attachment"]["arcs_from_core"], 0)
        self.assertEqual(entry["terminals"][0]["role"], "source")
        self.assertEqual(entry["terminals"][0]["xz"], [0.0, 100.0])
        exit_trap = components["one_way_exit_trap"]
        self.assertEqual(exit_trap["class_counts"], {"exit_only": 1})
        self.assertEqual(exit_trap["terminals"][0]["role"], "sink")
        foot = components["foot_only_node"]
        self.assertEqual(foot["node_count"], 1)
        self.assertEqual(foot["terminals"][0]["role"], "foot_only")
        self.assertEqual(foot["terminals"][0]["reason"], "foot_only")
        self.assertEqual(exit_trap["primary_street"], "One Way Street")
        self.assertEqual(report["checks"]["integrity"]["malformed_edges"], 0)
        self.assertEqual(report["checks"]["direction_and_access"]["metro_edge_flag_mismatches"], 0)
        self.assertEqual(report["checks"]["direction_and_access"]["base_network_permission_mismatches"], 0)
        self.assertEqual(report["checks"]["intersection_connectivity"]["shared_osm_nodes"], 3)
        self.assertEqual(report["checks"]["intersection_connectivity"]["represented_shared_osm_nodes"], 3)
        self.assertEqual(report["checks"]["intersection_connectivity"]["unrepresented_shared_osm_nodes"], 0)
        self.assertEqual(report["street_index"]["One Way Street"],
                         {"components": ["C001", "C002"], "node_count": 2,
                          "reasons": {"one_way_entry_stub": 1, "one_way_exit_trap": 1}})
        self.assertEqual(json.dumps(report, sort_keys=True),
                         json.dumps(audit.audit_graph(graph, [0.0, 0.0], raw_ways=raw_ways, base_net=base_net,
                                                      metro=metro, closure_analysis=False), sort_keys=True))

    def test_unselected_continuation_is_classified_as_selection_boundary(self):
        base_net, metro, raw_ways = fixture_sources()
        graph = build_fixture_graph(base_net=base_net, metro=metro, raw_ways=raw_ways)
        with_context = copy.deepcopy(raw_ways)
        # An unselected car street continues from the sink at [200, 100].
        with_context[999] = raw_way(999, {"highway": "residential", "name": "Continuation Street"}, [3004, 3007],
                                    [[200.0, 100.0], [300.0, 100.0]])
        report = audit.audit_graph(graph, [0.0, 0.0], raw_ways=with_context, base_net=base_net, metro=metro,
                                   closure_analysis=False)
        self.assertEqual(report["summary"]["defect_count"], 0)
        self.assertEqual(report["summary"]["terminal_reasons"], {"foot_only": 1, "osm_dead_end": 1, "selection_boundary": 1})
        exit_trap = next(comp for comp in report["components"] if comp["reason"] == "one_way_exit_trap")
        terminal = exit_trap["terminals"][0]
        self.assertEqual(terminal["reason"], "selection_boundary")
        self.assertEqual([way["way"] for way in terminal["open_ways"]], [999])
        self.assertEqual(exit_trap["open_ways"], [{"way": 999, "name": "Continuation Street"}])

    def test_direction_mismatch_between_graph_and_osm_tags_is_a_defect(self):
        base_net, metro, raw_ways = fixture_sources()
        graph = build_fixture_graph(base_net=base_net, metro=metro, raw_ways=raw_ways)
        # Flip One Way Street to two-way in OSM tags without regenerating the graph.
        stale_raw = copy.deepcopy(raw_ways)
        del stale_raw[201]["tags"]["oneway"]
        report = audit.audit_graph(graph, [0.0, 0.0], raw_ways=stale_raw, base_net=base_net, metro=metro,
                                   closure_analysis=False)
        self.assertEqual(report["checks"]["direction_and_access"]["metro_edge_flag_mismatches"], 1)
        defect_codes = {finding["code"] for finding in report["findings"] if finding["severity"] == "defect"}
        self.assertIn("direction_mismatch", defect_codes)

    def test_isolated_component_is_a_defect(self):
        # Core square 0-1-2-3 plus a separate two-way pair 4-5 with no link to the core.
        nodes = [[0.0, 0.0], [100.0, 0.0], [100.0, 100.0], [0.0, 100.0], [500.0, 0.0], [600.0, 0.0]]
        edges = [
            [0, 1, 100.0, CAR_BOTH, 0, 10], [1, 2, 100.0, CAR_BOTH, 0, 10],
            [2, 3, 100.0, CAR_BOTH, 0, 10], [3, 0, 100.0, CAR_BOTH, 0, 10],
            [4, 5, 100.0, CAR_BOTH, 1, 20],
        ]
        graph = compact_graph(nodes, edges, ["Core Road", "Orphan Road"])
        report = audit.audit_graph(graph, [0.0, 0.0], closure_analysis=False)
        summary = report["summary"]
        self.assertEqual(summary["components_by_reason"], {"isolated_component": 1})
        self.assertEqual(summary["node_classes"], {"core": 4, "isolated": 2})
        self.assertEqual(summary["defect_count"], 1)
        defect = next(finding for finding in report["findings"] if finding["severity"] == "defect")
        self.assertEqual(defect["code"], "isolated_component")
        self.assertEqual(defect["detail"]["street"], "Orphan Road")
        self.assertEqual(defect["detail"]["count"], 2)
        component = report["components"][0]
        self.assertEqual(component["severity"], "defect")
        self.assertEqual(component["attachment"]["arcs_from_core"], 0)
        self.assertEqual(component["attachment"]["arcs_to_core"], 0)
        self.assertEqual(component["location"]["bbox_xz"], [500.0, 600.0, 0.0, 0.0])

    def test_osm_way_missing_at_dead_end_is_a_defect(self):
        # Way 13 is in the graph (edge 2-5) and its raw geometry also passes node 4, but node 4 has no way-13 edge.
        nodes = [[0.0, 0.0], [100.0, 0.0], [100.0, 100.0], [0.0, 100.0], [200.0, 0.0], [100.0, 200.0]]
        edges = [
            [0, 1, 100.0, CAR_BOTH, 1, 10], [1, 2, 100.0, CAR_BOTH, 1, 10],
            [2, 3, 100.0, CAR_BOTH, 1, 10], [3, 0, 100.0, CAR_BOTH, 1, 10],
            [1, 4, 100.0, CAR_FWD, 0, 11],
            [2, 5, 100.0, CAR_BOTH, 1, 13],
        ]
        graph = compact_graph(nodes, edges, ["Core Road", "One Way Road", "Side Road"])
        raw_ways = {
            10: raw_way(10, {"highway": "residential", "name": "Core Road"}, [0, 1, 2, 3],
                        [[0.0, 0.0], [100.0, 0.0], [100.0, 100.0], [0.0, 100.0]]),
            11: raw_way(11, {"highway": "residential", "name": "One Way Road", "oneway": "yes"}, [1, 4],
                        [[100.0, 0.0], [200.0, 0.0]]),
            13: raw_way(13, {"highway": "residential", "name": "Side Road"}, [5, 4],
                        [[100.0, 200.0], [200.0, 0.0]]),
        }
        report = audit.audit_graph(graph, [0.0, 0.0], raw_ways=raw_ways, closure_analysis=False)
        summary = report["summary"]
        self.assertEqual(summary["components_by_reason"], {"one_way_exit_trap": 1})
        self.assertEqual(summary["defect_count"], 1)
        defect = next(finding for finding in report["findings"] if finding["severity"] == "defect")
        self.assertEqual(defect["code"], "missing_way_connection")
        self.assertEqual(defect["detail"]["node"], 4)
        self.assertEqual([way["way"] for way in defect["detail"]["missing_graph_ways"]], [13])
        component = report["components"][0]
        self.assertEqual(component["severity"], "defect")
        self.assertEqual(component["terminals"][0]["reason"], "missing_way_connection")

    def test_destination_snapping_accepts_one_way_sink_with_incoming_arc(self):
        # Core edge 0-1 (100 m, two-way) then one-way 1 -> 2 (150 m) ending at a sink that is
        # 150 m from every node with a usable outgoing car arc (the snap radius is 120 m).
        nodes = [[0.0, 0.0], [100.0, 0.0], [250.0, 0.0]]
        edges = [[0, 1, 100.0, CAR_BOTH, 0, 10], [1, 2, 150.0, CAR_FWD, 1, 11]]
        graph = compact_graph(nodes, edges, ["Core Road", "Sink Road"], destinations=[
            {"id": "sink", "name": "Sink Anchor", "xz": [250.0, 0.0]},
            {"id": "near_sink", "name": "Near Sink Anchor", "xz": [245.0, 0.0]},
            {"id": "offroad", "name": "Off Road Anchor", "xz": [250.0, 900.0]},
        ])
        report = audit.audit_graph(graph, [0.0, 0.0], closure_analysis=False)
        snapping = {row["id"]: row for row in report["snapping"]}
        sink_row = snapping["sink"]
        # Start snapping needs an outgoing car arc: the sink is rejected and node 1 is 150 m away.
        self.assertEqual(sink_row["start_snap"]["node"], -1)
        self.assertFalse(sink_row["car_startable"])
        # Destination snapping needs an incoming car arc: the sink node is accepted at 0 m.
        self.assertEqual(sink_row["destination_snap"]["node"], 2)
        self.assertEqual(sink_row["destination_snap"]["distance_m"], 0.0)
        self.assertEqual(sink_row["destination_snap"]["class"], "exit_only")
        self.assertTrue(sink_row["snap_nodes_differ"])
        self.assertTrue(sink_row["car_accessible"])
        near_row = snapping["near_sink"]
        self.assertEqual(near_row["start_snap"]["node"], -1)
        self.assertEqual(near_row["destination_snap"]["node"], 2)
        self.assertEqual(near_row["destination_snap"]["distance_m"], 5.0)
        self.assertTrue(near_row["car_accessible"])
        offroad = snapping["offroad"]
        self.assertFalse(offroad["car_accessible"])
        self.assertFalse(offroad["car_startable"])
        self.assertEqual(report["summary"]["defect_count"], 0)

    def test_destination_with_road_in_snap_range_but_no_usable_car_arc_is_a_defect(self):
        # The anchor sits on a foot-only node 200 m past the last car-usable node (snap radius 120 m).
        nodes = [[0.0, 0.0], [100.0, 0.0], [300.0, 0.0]]
        edges = [[0, 1, 100.0, CAR_BOTH, 0, 10], [1, 2, 200.0, FOOT_BOTH, 1, 11]]
        graph = compact_graph(nodes, edges, ["Core Road", "Foot Path"], destinations=[
            {"id": "foot_anchor", "name": "Foot Anchor", "xz": [300.0, 0.0]},
        ])
        report = audit.audit_graph(graph, [0.0, 0.0], closure_analysis=False)
        defect_codes = [finding["code"] for finding in report["findings"] if finding["severity"] == "defect"]
        self.assertEqual(defect_codes, ["destination_unusable_car_snap"])
        defect = next(finding for finding in report["findings"] if finding["severity"] == "defect")
        self.assertEqual(defect["detail"]["destination"], "foot_anchor")
        self.assertEqual(defect["detail"]["nearest_node"]["node"], 2)
        self.assertEqual(defect["detail"]["nearest_node"]["distance_m"], 0.0)
        self.assertEqual(defect["detail"]["nearest_node"]["class"], "foot_only")

    def test_base_edge_that_grants_a_forbidden_direction_is_a_defect(self):
        def audit_base(base_net, raw_ways):
            graph = builder.build_graph_from_sources(base_net, "manifest-a", b'{"ways": []}', {"ways": []}, raw_ways)
            return audit.audit_graph(graph, [0.0, 0.0], raw_ways=raw_ways, base_net=base_net,
                                     metro={"ways": []}, closure_analysis=False)

        nodes = [{"id": "10", "xz": [0.0, 0.0]}, {"id": "11", "xz": [100.0, 0.0]}]
        raw_ways = {
            100: raw_way(100, {"highway": "primary_link", "name": "One Way Bridge", "oneway": "yes"}, [10, 11],
                         [[0.0, 0.0], [100.0, 0.0]]),
            101: raw_way(101, {"highway": "service", "name": "Two Way Service"}, [10, 11], [[0.0, 0.0], [100.0, 0.0]]),
        }
        # A two-way flag on a one-way OSM way grants the forbidden direction: wrong-way routing risk.
        wrong_way = {"nodes": nodes, "edges": [{"id": "osm/way/100/0", "a": "10", "b": "11", "way": 100,
                                                "forward": True, "backward": True}], "spawn_xz": [0.0, 0.0]}
        report = audit_base(wrong_way, raw_ways)
        directions = report["checks"]["direction_and_access"]
        self.assertEqual(directions["base_network_permission_mismatches"], 1)
        self.assertTrue(directions["base_network_permission_mismatch_sample"][0]["grants_forbidden_direction"])
        defect_codes = {finding["code"] for finding in report["findings"] if finding["severity"] == "defect"}
        self.assertIn("base_direction_mismatch", defect_codes)
        # Flags that match the OSM tags pass: forward only on the one-way bridge.
        correct = copy.deepcopy(wrong_way)
        correct["edges"][0]["backward"] = False
        self.assertEqual(audit_base(correct, raw_ways)["checks"]["direction_and_access"]["base_network_permission_mismatches"], 0)
        # A restriction that is stricter than a two-way OSM way is also a mismatch, but not wrong-way.
        restricted = {"nodes": nodes, "edges": [{"id": "osm/way/101/0", "a": "10", "b": "11", "way": 101,
                                                 "forward": True, "backward": False}], "spawn_xz": [0.0, 0.0]}
        report_restricted = audit_base(restricted, raw_ways)
        directions = report_restricted["checks"]["direction_and_access"]
        self.assertEqual(directions["base_network_permission_mismatches"], 1)
        self.assertFalse(directions["base_network_permission_mismatch_sample"][0]["grants_forbidden_direction"])

    def test_clip_edges_are_checked_against_raw_geometry(self):
        raw_ways = {500: raw_way(500, {"highway": "residential", "name": "Clip Street", "oneway": "yes"}, [10, 11],
                                 [[0.0, 0.0], [100.0, 0.0]])}
        base_net = {
            "nodes": [{"id": "10", "xz": [0.0, 0.0]}, {"id": "clip/500/1", "xz": [50.0, 0.0]},
                      {"id": "11", "xz": [100.0, 0.0]}],
            "edges": [
                {"id": "osm/way/500/0", "way": 500, "a": "10", "b": "clip/500/1", "forward": True, "backward": False},
                {"id": "osm/way/500/1", "way": 500, "a": "clip/500/1", "b": "11", "forward": True, "backward": False},
            ],
            "spawn_xz": [0.0, 0.0],
        }
        graph = builder.build_graph_from_sources(base_net, "manifest-a", b'{"ways": []}', {"ways": []}, raw_ways)
        report = audit.audit_graph(graph, [0.0, 0.0], raw_ways=raw_ways, base_net=base_net, metro={"ways": []},
                                   closure_analysis=False)
        directions = report["checks"]["direction_and_access"]
        self.assertEqual(directions["base_network_clip_edges_checked"], 2)
        self.assertEqual(directions["base_network_unverified_edges"], 0)
        self.assertEqual(directions["base_network_permission_mismatches"], 0)
        # Point the second clip edge against the one-way raw way: the audit must flag it.
        base_net["edges"][1]["forward"] = False
        base_net["edges"][1]["backward"] = True
        graph = builder.build_graph_from_sources(base_net, "manifest-a", b'{"ways": []}', {"ways": []}, raw_ways)
        report = audit.audit_graph(graph, [0.0, 0.0], raw_ways=raw_ways, base_net=base_net, metro={"ways": []},
                                   closure_analysis=False)
        directions = report["checks"]["direction_and_access"]
        self.assertEqual(directions["base_network_unverified_edges"], 0)
        self.assertEqual(directions["base_network_permission_mismatches"], 1)
        self.assertTrue(directions["base_network_permission_mismatch_sample"][0]["clip_nodes"])
        self.assertTrue(directions["base_network_permission_mismatch_sample"][0]["grants_forbidden_direction"])

    def test_parallel_edges_from_distinct_ways_are_info_not_a_defect(self):
        nodes = [[0.0, 0.0], [100.0, 0.0]]
        parallel = compact_graph(nodes, [[0, 1, 100.0, CAR_AND_FOOT_BOTH, 0, 10], [0, 1, 100.0, CAR_AND_FOOT_BOTH, 0, 11]])
        report = audit.audit_graph(parallel, [0.0, 0.0], closure_analysis=False)
        integrity = report["checks"]["integrity"]
        self.assertEqual(integrity["duplicate_node_pairs"], 0)
        self.assertEqual(integrity["parallel_distinct_way_pairs"], 1)
        self.assertEqual(report["summary"]["defect_count"], 0)
        info = [finding["code"] for finding in report["findings"] if finding["severity"] == "info"]
        self.assertIn("parallel_distinct_way_edges", info)
        # Two edges of the same OSM way on the same node pair stay a defect.
        duplicate = compact_graph(nodes, [[0, 1, 100.0, CAR_AND_FOOT_BOTH, 0, 10],
                                          [0, 1, 100.0, CAR_AND_FOOT_BOTH, 0, 10]])
        report = audit.audit_graph(duplicate, [0.0, 0.0], closure_analysis=False)
        self.assertEqual(report["checks"]["integrity"]["duplicate_node_pairs"], 1)
        self.assertEqual(report["summary"]["defect_count"], 1)
        self.assertEqual([f["code"] for f in report["findings"] if f["severity"] == "defect"], ["duplicate_edge"])


class SceneGenerationFixtureTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def _base_net(self):
        return {
            "nodes": [{"id": "10", "xz": [0.0, 0.0]}, {"id": "11", "xz": [100.0, 0.0]}],
            "edges": [{"id": "osm/way/100/0", "way": 100, "a": "10", "b": "11", "name": "Base Street",
                       "forward": True, "backward": True}],
            "spawn_xz": [0.0, 0.0],
        }

    def _raw_file(self):
        path = self.tmp / "raw.geojson"
        path.write_text(json.dumps({"type": "FeatureCollection", "features": [
            {"properties": raw_way(100, {"highway": "residential", "name": "Base Street"}, [10, 11],
                                  [[0.0, 0.0], [100.0, 0.0]])}]}), encoding="utf-8")
        return path

    def _metro_file(self):
        path = self.tmp / "metro.json"
        path.write_text(json.dumps({"ways": []}), encoding="utf-8")
        return path

    def test_extract_scene_generation_reads_metadata_and_path(self):
        meta = self.tmp / "meta.tscn"
        meta.write_text('metadata/free_drive_generation = "free_drive_e6f14b29fe6c17cc"\n', encoding="utf-8")
        self.assertEqual(builder._extract_scene_generation(meta), "free_drive_e6f14b29fe6c17cc")
        path_only = self.tmp / "path.tscn"
        path_only.write_text('[ext_resource type="PackedScene" '
                             'path="res://assets/rva_gis/pilot/free_drive_0123456789abcdef/a.scn"]\n', encoding="utf-8")
        self.assertEqual(builder._extract_scene_generation(path_only), "free_drive_0123456789abcdef")
        empty = self.tmp / "empty.tscn"
        empty.write_text("[gd_scene format=3]\n", encoding="utf-8")
        self.assertEqual(builder._extract_scene_generation(empty), "")
        with self.assertRaises(ValueError):
            builder._extract_scene_network(empty)

    def test_build_graph_requires_scene_generation_and_manifest(self):
        raw = self._raw_file()
        metro = self._metro_file()
        no_generation = self.tmp / "no_generation.tscn"
        write_scene_file(no_generation, self._base_net(), manifest="manifest-a")
        with self.assertRaises(ValueError) as caught:
            builder.build_graph(no_generation, raw, metro)
        self.assertIn("free_drive_generation", str(caught.exception))
        no_manifest = self.tmp / "no_manifest.tscn"
        write_scene_file(no_manifest, self._base_net(), generation="free_drive_0123456789abcdef")
        with self.assertRaises(ValueError) as caught:
            builder.build_graph(no_manifest, raw, metro)
        self.assertIn("source_manifest_sha256", str(caught.exception))
        good = self.tmp / "good.tscn"
        write_scene_file(good, self._base_net(), manifest="manifest-a", generation="free_drive_0123456789abcdef")
        graph = builder.build_graph(good, raw, metro)
        self.assertEqual(graph["scene_generation"], "free_drive_0123456789abcdef")
        self.assertEqual(graph["scene_manifest_sha256"], "manifest-a")
        with self.assertRaises(FileNotFoundError):
            builder.build_graph(good, raw, self.tmp / "missing_metro.json")

    def test_expanded_scene_skips_legacy_metro_and_marks_source_mode(self):
        raw = self.tmp / "raw.geojson"
        raw.write_text(json.dumps({"type": "FeatureCollection", "features": [
            {"properties": raw_way(100, {"highway": "residential", "name": "Base Street"}, [10, 11],
                                  [[0.0, 0.0], [100.0, 0.0]])},
            {"properties": raw_way(200, {"highway": "residential", "name": "Metro Street"}, [11, 12],
                                  [[100.0, 0.0], [200.0, 0.0]])}]}), encoding="utf-8")
        metro = self.tmp / "metro.json"
        metro.write_text(json.dumps({"ways": [
            {"id": 200, "hw": "residential", "name": "Metro Street", "pts": [[100.0, 0.0, 0.0], [200.0, 0.0, 0.0]]}]}), encoding="utf-8")
        plain = self.tmp / "plain.tscn"
        write_scene_file(plain, self._base_net(), manifest="manifest-a", generation="free_drive_0123456789abcdef")
        expanded = self.tmp / "expanded.tscn"
        write_scene_file(expanded, self._base_net(), manifest="manifest-a", generation="free_drive_0123456789abcdef",
                         expanded=True)
        self.assertFalse(builder._is_expanded_scene(plain))
        self.assertTrue(builder._is_expanded_scene(expanded))
        legacy_graph = builder.build_graph(plain, raw, metro)
        self.assertEqual(legacy_graph["source_mode"], "base_plus_metro")
        self.assertEqual(len(legacy_graph["nodes"]), 3)
        self.assertEqual(len(legacy_graph["edges"]), 2)
        # An expanded scene is authoritative: the legacy metro file is not read or merged.
        expanded_graph = builder.build_graph(expanded, raw, self.tmp / "missing_metro.json")
        self.assertEqual(expanded_graph["source_mode"], "expanded_scene")
        self.assertEqual(len(expanded_graph["nodes"]), 2)
        self.assertEqual(len(expanded_graph["edges"]), 1)
        self.assertNotEqual(legacy_graph["generation_hash"], expanded_graph["generation_hash"])

    def test_load_raw_ways_skips_synthetic_way_ids(self):
        raw = self.tmp / "raw.geojson"
        raw.write_text(json.dumps({"type": "FeatureCollection", "features": [
            {"properties": raw_way(100, {"highway": "residential", "name": "Real Street"}, [10, 11],
                                  [[0.0, 0.0], [100.0, 0.0]])},
            {"properties": {"osm_id": "clip/6035734/13", "tags": {"highway": "residential"},
                           "osm_node_ids": [], "centerline_local_xz_m": []}}]}), encoding="utf-8")
        ways = builder._load_raw_ways(raw)
        self.assertEqual(sorted(ways), [100])

    def test_build_report_flags_stale_scene_generation(self):
        raw = self._raw_file()
        metro = self._metro_file()
        old_scene = self.tmp / "old.tscn"
        write_scene_file(old_scene, self._base_net(), manifest="manifest-a", generation="free_drive_0123456789abcdef")
        graph = builder.build_graph(old_scene, raw, metro)
        graph_path = self.tmp / "graph.json"
        graph_path.write_text(json.dumps(graph), encoding="utf-8")
        new_scene = self.tmp / "new.tscn"
        write_scene_file(new_scene, self._base_net(), manifest="manifest-a", generation="free_drive_fedcba9876543210")
        stale = audit.build_report(graph_path, new_scene, raw, metro, closure_analysis=False)
        self.assertFalse(stale["graph"]["scene_generation_matches_scene_file"])
        self.assertTrue(stale["graph"]["scene_manifest_matches_scene_file"])
        self.assertEqual(stale["graph"]["scene_generation_from_file"], "free_drive_fedcba9876543210")
        self.assertEqual([f["code"] for f in stale["findings"] if f["severity"] == "defect"],
                         ["stale_graph_generation"])
        self.assertEqual(stale["summary"]["defect_count"], 1)
        fresh = audit.build_report(graph_path, old_scene, raw, metro, closure_analysis=False)
        self.assertTrue(fresh["graph"]["scene_generation_matches_scene_file"])
        self.assertEqual(fresh["summary"]["defect_count"], 0)
        other_manifest = self.tmp / "other_manifest.tscn"
        write_scene_file(other_manifest, self._base_net(), manifest="manifest-b", generation="free_drive_0123456789abcdef")
        manifest_stale = audit.build_report(graph_path, other_manifest, raw, metro, closure_analysis=False)
        self.assertFalse(manifest_stale["graph"]["scene_manifest_matches_scene_file"])
        self.assertEqual([f["code"] for f in manifest_stale["findings"] if f["severity"] == "defect"],
                         ["stale_graph_generation"])


GRAPH_PATH = ROOT / "godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json"
SCENE_PATH = ROOT / "godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn"
RAW_ROADS_PATH = ROOT / "outputs/rva_gis_metro_expansion/rva_roads.geojson"
METRO_PATH = ROOT / "data/metro_drive.json"


@unittest.skipUnless(GRAPH_PATH.exists() and SCENE_PATH.exists() and RAW_ROADS_PATH.exists(),
                     "Real map data (gitignored graph, scene, raw roads) is not present in this checkout")
class RealMapAuditInvariantTests(unittest.TestCase):
    """Invariants checked against the shipped map data. These numbers are measured, not synthetic."""

    @classmethod
    def setUpClass(cls):
        cls.report = audit.build_report(closure_analysis=False)

    def test_real_map_generation_matches_scene_file(self):
        graph = self.report["graph"]
        self.assertTrue(graph["scene_manifest_matches_scene_file"])
        self.assertTrue(graph["scene_generation_matches_scene_file"])
        self.assertEqual(graph["source_mode"], "expanded_scene")
        self.assertEqual(graph["scene_generation_from_file"], "free_drive_f79f3ddfd1a21456")
        self.assertEqual(self.report["inputs"]["scene_generation_from_file"], "free_drive_f79f3ddfd1a21456")
        self.assertEqual(self.report["inputs"]["raw_roads_sha256"],
                         "ee8b55bebcf4a4f388decbfe17317a5e60435f5c16f61cc2fa90d9bc6095b658")
        self.assertEqual(self.report["inputs"]["raw_roads_status"], "available")
        self.assertEqual(self.report["inputs"]["metro_drive_status"],
                         "skipped: expanded scene network is authoritative")
        self.assertFalse(any(f["code"] == "stale_graph_generation" for f in self.report["findings"]))

    def test_real_map_has_no_connectivity_defects(self):
        integrity = self.report["checks"]["integrity"]
        directions = self.report["checks"]["direction_and_access"]
        self.assertEqual(self.report["summary"]["defect_count"], 0)
        self.assertEqual([f["code"] for f in self.report["findings"] if f["severity"] == "defect"], [])
        self.assertEqual(integrity["malformed_edges"], 0)
        self.assertEqual(integrity["flag_zero_edges"], 0)
        self.assertEqual(integrity["freeway_with_foot_edges"], 0)
        self.assertEqual(integrity["duplicate_node_pairs"], 0)
        self.assertEqual(integrity["parallel_distinct_way_pairs"], 0)
        self.assertEqual(integrity["edge_count"], 19324)
        self.assertEqual(directions["metro_edge_flag_mismatches"], 0)
        self.assertEqual(directions["base_network_permission_mismatches"], 0)
        self.assertEqual(directions["base_network_unverified_edges"], 0)
        self.assertEqual(directions["base_network_clip_edges_checked"], 13)
        intersections = self.report["checks"]["intersection_connectivity"]
        self.assertEqual(intersections["shared_osm_nodes"], 3298)
        self.assertEqual(intersections["represented_shared_osm_nodes"], 3262)
        self.assertEqual(intersections["shared_osm_nodes_outside_built_network"], 36)
        self.assertEqual(intersections["unrepresented_shared_osm_nodes"], 0)
        self.assertEqual(self.report["graph"]["node_count"], 17630)
        self.assertEqual(self.report["graph"]["street_count"], 675)
        self.assertEqual(self.report["graph"]["destination_count"], 12)
        # setUpClass runs with closure_analysis=False, so closure_critical_edges is not added here.
        findings = [(f["severity"], f["code"]) for f in self.report["findings"]]
        self.assertEqual(findings, [("warning", "one_way_entry_stub"), ("warning", "one_way_exit_trap")])

    def test_real_map_disconnected_nodes_are_explained(self):
        summary = self.report["summary"]
        classes = summary["node_classes"]
        self.assertEqual(sum(classes.values()), self.report["graph"]["node_count"])
        self.assertEqual(summary["disconnected_car_nodes"],
                         classes.get("entry_only", 0) + classes.get("exit_only", 0) + classes.get("isolated", 0))
        # Circle map (expanded scene, base network authoritative): 346 entry + 319 exit + 1 isolated car nodes.
        # The previous 19,044-node map had 2,194 car + 3 foot-only = 2,197 disconnected nodes.
        self.assertEqual(classes, {"core": 16964, "entry_only": 346, "exit_only": 319, "isolated": 1})
        self.assertEqual(summary["disconnected_car_nodes"], 666)
        self.assertEqual(classes.get("foot_only", 0), 0)
        self.assertEqual(summary["core_strongly_connected_nodes"], 16964)
        self.assertEqual(summary["components_by_reason"], {"one_way_entry_stub": 56, "one_way_exit_trap": 51})
        self.assertEqual(summary["terminal_reasons"], {"osm_dead_end": 34, "selection_boundary": 72})
        self.assertEqual(sum(summary["components_by_reason"].values()), len(self.report["components"]))
        missing_terminals = []
        for component in self.report["components"]:
            self.assertIn(component["reason"], audit.REASONS)
            self.assertTrue(component["action"])
            self.assertEqual(sum(component["terminal_reasons"].values()), len(component["terminals"]))
            for terminal in component["terminals"]:
                self.assertIn(terminal["reason"], audit.TERMINAL_REASONS)
                if terminal["reason"] == "missing_way_connection":
                    missing_terminals.append((component["id"], component["primary_street"], terminal["node"]))
            # A component without a terminal is a closed one-way loop attached only in its travel direction.
            # (exit_only loop reached from the core, or entry_only loop that only leaves to the core).
            if not component["terminals"]:
                counts = component["class_counts"]
                self.assertEqual(len(counts), 1, component["id"])
                node_class = next(iter(counts))
                self.assertEqual(counts[node_class], component["node_count"])
                attachment = component["attachment"]
                # A loop without a dead end is attached only through arcs in its travel
                # direction: an entry loop leaves to the core, an exit loop is entered from it.
                if node_class == "entry_only":
                    self.assertEqual(attachment["arcs_from_core"], 0, component["id"])
                    self.assertGreaterEqual(attachment["arcs_to_core"], 1, component["id"])
                else:
                    self.assertEqual(node_class, "exit_only", component["id"])
                    self.assertEqual(attachment["arcs_to_core"], 0, component["id"])
                    self.assertGreaterEqual(attachment["arcs_from_core"], 1, component["id"])
        self.assertEqual(missing_terminals, [])

    def test_real_map_destinations_snap_to_core(self):
        snapping = {row["id"]: row for row in self.report["snapping"]}
        for dest_id, row in snapping.items():
            if dest_id == "belle_isle_quarry":
                self.assertFalse(row["car_accessible"])
                continue
            self.assertTrue(row["car_accessible"], dest_id)
            self.assertTrue(row["car_startable"], dest_id)
            # Every anchor snaps to the main core except Broad St / I-95, which snaps to an
            # exit-only sink node that still has a usable incoming car arc.
            allowed = ("exit_only",) if dest_id == "broad_i95" else ("core",)
            self.assertIn(row["destination_snap"]["class"], allowed, dest_id)
            self.assertIn(row["start_snap"]["class"], allowed, dest_id)
            self.assertIsNotNone(row["destination_snap"]["distance_m"])
            self.assertLessEqual(row["destination_snap"]["distance_m"], audit.MAX_SNAP_M, dest_id)

    def test_report_matches_committed_json(self):
        committed = ROOT / "reports" / "gps_connectivity_report.json"
        if not committed.exists():
            self.skipTest("No committed connectivity report yet")
        stored = json.loads(committed.read_text(encoding="utf-8"))
        self.assertEqual(stored["summary"]["node_classes"], self.report["summary"]["node_classes"])
        self.assertEqual(stored["summary"]["components_by_reason"], self.report["summary"]["components_by_reason"])
        self.assertEqual(stored["checks"], self.report["checks"])
        self.assertEqual(stored["components"], self.report["components"])
        self.assertEqual(stored["graph"]["generation_hash"], self.report["graph"]["generation_hash"])
        pins = json.loads((ROOT / "integration.json").read_text(encoding="utf-8"))
        self.assertEqual(self.report["graph"]["scene_generation_from_file"], pins["generation"])
        self.assertEqual(self.report["graph"]["generation_hash"][:16], pins["graph_hash"])
        for key, name in (("graph_sha256", "rva_gps_graph.json"),
                          ("scene_file_sha256", "richmond_free_drive.tscn")):
            self.assertEqual(stored["inputs"][key], self.report["inputs"][key])
            self.assertEqual(stored["inputs"][key], pins["sha256"]["assets/rva_gis/pilot/" + name])


if __name__ == "__main__":
    unittest.main()
