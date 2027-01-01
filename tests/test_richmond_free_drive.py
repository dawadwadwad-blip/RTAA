from copy import deepcopy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import prepare_richmond_free_drive as free


def way(number, name, nodes, points, **tags):
    return {"properties": {"osm_id": number, "osm_node_ids": nodes,
                           "centerline_local_xz_m": points,
                           "tags": {"name": name, "highway": "residential", **tags}}}


class FreeDriveNetworkTest(unittest.TestCase):
    def setUp(self):
        self.config = {"streets": ["South", "West", "North", "East", "Middle"],
                       "corners": [["South", "East"], ["South", "West"], ["North", "West"], ["North", "East"]],
                       "perimeter_streets": ["South", "West", "North", "East"],
                       "road_width_m": {}, "default_road_width_m": 8}
        self.features = [way(1, "South", [1, 2], [[200, 200], [0, 200]]),
                         way(2, "West", [2, 3, 4], [[0, 200], [0, 100], [0, 0]]),
                         way(3, "North", [4, 5], [[0, 0], [200, 0]]),
                         way(4, "East", [5, 6, 1], [[200, 0], [200, 100], [200, 200]]),
                         way(5, "Middle", [3, 6], [[0, 100], [200, 100]])]

    def test_all_connected_and_deterministic_under_input_order(self):
        a = free.plan_network(self.features, self.config)
        b = free.plan_network(list(reversed(self.features)), self.config)
        self.assertEqual(a[:4], b[:4])
        self.assertEqual(len(a[1]), 7)
        self.assertEqual(a[3][0], a[3][-1])

    def test_annex_keeps_original_perimeter_and_shared_node_access(self):
        config = deepcopy(self.config)
        config["streets"] += ["Outer", "Link"]
        config["extensions"] = [{
            "corners": [["North", "East"], ["North", "Outer"],
                        ["Link", "Outer"], ["Link", "East"]],
            "streets": ["North", "Outer", "Link", "East"],
        }]
        features = self.features + [
            way(10, "North", [5, 7], [[200, 0], [300, 0]]),
            way(11, "Outer", [7, 8], [[300, 0], [300, 100]]),
            way(12, "Link", [8, 6], [[300, 100], [200, 100]]),
        ]
        original = free.plan_network(self.features, self.config)
        expanded = free.plan_network(features, config)
        self.assertEqual(expanded[2:4], original[2:4])
        self.assertIn("8", expanded[0])
        self.assertGreater(expanded[4].area, original[4].area)
        self.assertEqual(expanded[:4], free.plan_network(list(reversed(features)), config)[:4])

    def test_annex_rejects_an_unmapped_boundary(self):
        config = deepcopy(self.config)
        config["extensions"] = [{"corners": [["North", "East"], ["South", "West"]],
                                  "streets": ["North", "South"]}]
        with self.assertRaisesRegex(ValueError, "No permitted driving route"):
            free.plan_network(self.features, config)

    def test_overpass_and_private_and_foot_roads_do_not_connect(self):
        for tags in ({"bridge": "yes"}, {"layer": "1"}, {"tunnel": "yes"},
                     {"access": "private"}, {"highway": "pedestrian"}):
            self.assertFalse(free.ground_road({"highway": "residential", **tags}))
        features = self.features + [way(9, "Middle", [81, 82], [[100, 210], [100, -10]], bridge="yes")]
        nodes, edges, *_ = free.plan_network(features, self.config)
        self.assertNotIn("81", nodes)
        self.assertNotIn(9, {edge["way"] for edge in edges})

    def test_one_way_is_used_for_route_validation(self):
        features = deepcopy(self.features)
        features[0]["properties"]["tags"]["oneway"] = "-1"
        with self.assertRaisesRegex(ValueError, "No permitted driving route"):
            free.plan_network(features, self.config)

    def test_coincident_crossing_without_shared_osm_node_is_not_a_junction(self):
        features = deepcopy(self.features)
        features[4] = way(5, "Middle", [30, 60], [[0, 100], [200, 100]])
        with self.assertRaisesRegex(ValueError, "No permitted driving route"):
            free.plan_network(features, self.config)

    def test_clipped_endpoints_have_separate_identity(self):
        features = self.features + [way(6, "Middle", [None, None], [[900, 100], [950, 100]]),
                                    way(7, "Middle", [None, None], [[1000, 100], [1100, 100]])]
        nodes, *_ = free.plan_network(features, self.config)
        self.assertEqual(len(nodes), 6)

    def test_conflicting_source_node_is_rejected(self):
        features = deepcopy(self.features)
        features[4]["properties"]["centerline_local_xz_m"][0][0] = 2
        with self.assertRaisesRegex(ValueError, "conflicting positions"):
            free.plan_network(features, self.config)

    def test_neighborhood_expansion_respects_ground_and_return_access(self):
        self.config["sidewalk_width_m"] = 1.8
        original = free.plan_network(self.features, self.config)
        extent = free.box(190, -20, 420, 230)
        terrain = free.box(-20, -20, 390, 230)
        features = self.features + [
            way(10, "New", [5, 7], [[200, 0], [300, 0]]),
            way(11, "One way", [7, 8], [[300, 0], [320, 0]], oneway="yes"),
            way(12, "Bridge", [7, 9], [[300, 0], [340, 0]], bridge="yes"),
            way(13, "Terrain edge", [7, 10], [[300, 0], [388, 0]]),
        ]
        nodes, edges, corners, circuit, report = free.extend_network(
            features, self.config, original, ({"Test": extent}, terrain, extent))
        self.assertEqual((corners, circuit), original[2:4])
        base_count = len(original[1])
        self.assertEqual(edges[:base_count], original[1])
        added = edges[base_count:]
        self.assertEqual([edge["id"] for edge in added],
                         ["osm/way/10/0", "osm/way/11/0"])
        self.assertEqual(set(nodes) - set(original[0]), {"7", "8"})
        self.assertEqual(report["added_centerline_m"], 120)
        self.assertEqual([(row["id"], row["reason"]) for row in report["skipped"]],
                         [("osm/way/13/0", "terrain_edge")])
        # Membership uses the undirected road component, but the one-way edge
        # keeps its direction: node 8 is reachable and has no permitted return.
        one_way = next(edge for edge in added if edge["id"] == "osm/way/11/0")
        self.assertEqual((one_way["forward"], one_way["backward"]), (True, False))
        self.assertIn("8", free.reachable("5", edges))
        self.assertNotIn("8", free.reachable("5", edges, reverse=True))


if __name__ == "__main__":
    unittest.main()
