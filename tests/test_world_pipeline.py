"""Regression tests for correction durability, independent gates and bounded work."""
import copy
from pathlib import Path
import sys
import tempfile
import unittest

import numpy as np
from shapely.geometry import Point, box, shape

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from world_pipeline_core import StageCache, apply_overrides, fingerprint, read, wall_signature, write
from world_pipeline import metrics_and_exceptions, union_length
from world_block_alignment import project, solve_camera
from world_frontages import frontage_polygon
from world_review_views import prepare_review_views
from world_finishes import plan_finishes


def wall():
    return dict(id="osm/way/1/ring/0/edge/0", a_xz=[0.,0.], b_xz=[10.,0.], base_m=[0.,0.],
                roof_m=10., outward_xz=[0.,1.], length_m=10., shared=False, street_facing=True)


def profile():
    return dict(family="siding", source_ids=["source"], openings=[dict(x_m=0., row_fraction=.5, size_m=[1.,1.])])


class WorldPipelineTests(unittest.TestCase):
    def test_review_camera_remains_outside_footprint_and_above_grade(self):
        class Terrain:
            def height(self,east,north):
                return 3.0 + east * 0.02

        target = wall()
        building = {"id":"osm/way/1","footprint_xz":box(0,-5,10,0).__geo_interface__,"walls":[target]}
        blocker = {"id":"osm/way/2","footprint_xz":box(3,8,7,11).__geo_interface__,"walls":[]}
        view = {"building_id":building["id"],"position":[5.,2.,9.],"target":[5.,5.,0.]}
        ledger = [{"building_id":building["id"],"camera_wall_id":target["id"]}]
        result = prepare_review_views([view],ledger,[building,blocker],Terrain())[0]
        self.assertEqual(result["camera_review"],"repositioned_on_visible_side")
        self.assertEqual(len(result["original_issues"]),2)
        x,y,z = result["position"]
        self.assertAlmostEqual(y-Terrain().height(x,-z),1.65)
        self.assertFalse(box(3,8,7,11).buffer(.45).covers(Point(x,z)))
        self.assertEqual(view["position"],[5.,2.,9.])

    def test_reviewed_finishes_respect_shared_walls_gaps_and_geometry_identity(self):
        frontage = wall()
        owner = "osm/way/1"
        frontage.update(building_id=owner,geometry_signature=wall_signature(frontage))
        owner_outline = box(0,-5,10,0).__geo_interface__
        neighbor_outline = box(0,.30,10,3).__geo_interface__
        buildings = [{"id":owner,"footprint_xz":owner_outline},{"id":"osm/way/2","footprint_xz":neighbor_outline}]
        registry = {"scope_building_ids":[owner],"buildings":{owner:{"id":owner,"wall_ids":[frontage["id"]]}},
                    "walls":{frontage["id"]:frontage},"cameras":{}}
        choice = {"style":"plain_brick","geometry_signature":frontage["geometry_signature"]}
        reviews = {"schema":"rva-church-hill-finish-review/1","reviews":[
            {"building_id":owner,"basis":"mapped tag","review":"keep shallow brick","walls":{"0":choice},"source_ids":[]}]}
        planned = plan_finishes(registry,buildings,reviews)
        self.assertLess(planned["decisions"][frontage["id"]]["projection_budget_m"],.11)
        frontage["shared"] = True
        with self.assertRaises(ValueError):
            plan_finishes(registry,buildings,reviews)
        frontage["geometry_signature"] = "remapped wall"
        held = plan_finishes(registry,buildings,reviews)
        self.assertEqual(held["decisions"],{})
        self.assertEqual(held["held"][0]["reason"],"mapped_wall_changed")

    def test_override_survives_regeneration_and_stale_geometry_is_held(self):
        w, p = wall(), profile()
        document = dict(schema="rva-world-overrides/1",patches=[dict(wall_id=w["id"],geometry_signature=wall_signature(w),
                        reviewer="test reviewer",evidence=["fixture"],set={"downspout_x_m":2.})])
        for _ in range(2):
            result,decisions = apply_overrides({w["id"]:p},{w["id"]:w},document)
            self.assertEqual(result[w["id"]]["downspout_x_m"],2.)
            self.assertEqual(decisions[0]["status"],"applied")
            self.assertNotIn("downspout_x_m",p)
        w["a_xz"][0] += .1
        result,decisions = apply_overrides({w["id"]:p},{w["id"]:w},document)
        self.assertEqual(decisions[0]["reason"],"geometry_changed")
        self.assertNotIn("downspout_x_m",result[w["id"]])

    def test_invalid_parameter_patch_cannot_publish_overlapping_or_outside_windows(self):
        w = wall()
        for openings in ([dict(x_m=20.,row_fraction=.5,size_m=[1.,1.])],
                         [dict(x_m=0.,row_fraction=.5,size_m=[1.,1.])]*2):
            document = dict(schema="rva-world-overrides/1",patches=[dict(wall_id=w["id"],geometry_signature=wall_signature(w),
                            reviewer="reviewer",evidence=["fixture"],set={"openings":openings})])
            with self.assertRaises(ValueError):
                apply_overrides({w["id"]:profile()},{w["id"]:w},document)

    def test_edge_reversal_invalidates_metric_corrections(self):
        w = wall()
        reversed_wall = w | {"a_xz":w["b_xz"],"b_xz":w["a_xz"]}
        self.assertNotEqual(wall_signature(w),wall_signature(reversed_wall))

    def test_cache_rebuilds_only_changed_stage_and_recovers_corruption(self):
        with tempfile.TemporaryDirectory(dir=ROOT/"outputs/facades") as name:
            root = Path(name)
            a,b = root/"a.json",root/"b.json"
            cache = StageCache(root/"cache")
            calls=[]
            def build(path,value):
                calls.append(path.name)
                write(path,value)
            cache.run("a",{"pose":1},lambda:build(a,1),[a])
            cache.run("b",{"pose":1},lambda:build(b,1),[b])
            cache.run("a",{"pose":2},lambda:build(a,2),[a])
            cache.run("b",{"pose":1},lambda:build(b,1),[b])
            self.assertEqual(calls,["a.json","b.json","a.json"])
            a.write_text("damaged",encoding="utf-8")
            cache.run("a",{"pose":2},lambda:build(a,2),[a])
            self.assertEqual(read(a),2)
            self.assertEqual(cache.steps[-2]["status"],"cached")
            (root/"cache/a.json").write_text("[",encoding="utf-8")
            cache.run("a",{"pose":2},lambda:build(a,2),[a])
            self.assertEqual(read(a),2)

    def test_failed_cache_action_cannot_commit_success(self):
        with tempfile.TemporaryDirectory(dir=ROOT/"outputs/facades") as name:
            cache = StageCache(name)
            def fail():
                raise RuntimeError("interrupted")
            with self.assertRaises(RuntimeError):
                cache.run("fail",{},fail,[Path(name)/"output"])
            self.assertFalse((Path(name)/"fail.json").exists())

    def test_shared_frontage_avoids_roads_buildings_and_disconnected_islands(self):
        w = wall()
        walks = box(-2,3,12,5)
        forbidden = box(-2,5,12,10).union(box(4,-1,6,2))
        polygon = frontage_polygon(w,walks,forbidden,4.)
        self.assertGreater(polygon.area,20)
        self.assertLess(polygon.intersection(forbidden).area,1e-8)
        self.assertLess(polygon.intersection(walks).area,1e-8)
        self.assertLess(polygon.distance(walks),.025)
        self.assertTrue(frontage_polygon(w,box(0,9,10,10),forbidden,4.).is_empty)

    def pose_fixture(self):
        camera = dict(position_xyz=[0.,2.,0.],heading_deg=0.,fov_deg=70.,size_wh=[1024,720])
        config = read(ROOT/"data/world_pipeline.json")
        points = [[-5,1,-16],[-5,6,-16],[5,1,-20],[5,6,-20],[-4,3,-16],[4,3,-20]]
        true = [.25,.10,-.1,.35]
        observations = project(points,camera,true)
        anchors=[dict(wall_id=f"osm/way/{1 if i in (0,1,4) else 2}/ring/0/edge/0",world_xyz=p,
                      image_xy=xy.tolist(),role="train" if i<4 else "heldout")
                 for i,(p,xy) in enumerate(zip(points,observations))]
        return camera,config,anchors

    def test_block_fit_requires_neighbor_and_heldout_anchors(self):
        camera,config,anchors=self.pose_fixture()
        result=solve_camera(camera,[a for a in anchors if "/way/1/" in a["wall_id"]],config)
        self.assertEqual(result["status"],"needs_evidence")
        self.assertEqual(solve_camera(camera,anchors[:4],config)["status"],"needs_evidence")

    def test_block_fit_recovers_shared_pose_with_heldout_validation(self):
        camera,config,anchors=self.pose_fixture()
        result=solve_camera(camera,anchors,config)
        self.assertEqual(result["status"],"accepted")
        self.assertLess(max(c["after_max_px"] for c in result["controls"]),.01)

    def test_block_fit_rejects_neighbor_regression(self):
        camera,config,anchors=self.pose_fixture()
        neighbor=anchors[-1]
        neighbor["image_xy"]=project([neighbor["world_xyz"]],camera)[0].tolist()
        config["rules"]["max_neighbor_regression_px"]=.01
        result=solve_camera(camera,anchors,config)
        self.assertEqual(result["status"],"rejected")

    def test_single_building_fit_and_correction_leave_sibling_unchanged(self):
        from fit_facade_openings import fit
        alignment=read(ROOT/"outputs/facades/church_hill/world-pipeline/aligned-walls.json")
        # Use the individual camera records because the legacy aggregate report
        # may predate the last incremental per-building run.
        folder=ROOT/"outputs/facades/church_hill/ten-building-batch/rectified-evaluation"
        evaluation=[read(p)["row"] for p in folder.glob("*-evaluation.json")]
        profiles=read(ROOT/"godot/station_trial/tools/facade_opening_profiles.json")
        sibling=next(wid for wid in profiles if "252837453" in wid)
        before=fingerprint(profiles[sibling])
        fitted,_=fit(alignment,evaluation,building="osm/way/746447658")
        self.assertEqual(len(fitted),1)
        combined=profiles|fitted
        self.assertEqual(fingerprint(combined[sibling]),before)
        wid=next(iter(fitted))
        walls={w["id"]:w for b in read(ROOT/"outputs/facades/church_hill/buildings.json") for w in b["walls"]}
        corrected,_=apply_overrides(combined,walls,dict(schema="rva-world-overrides/1",patches=[
            dict(wall_id=wid,geometry_signature=wall_signature(walls[wid]),reviewer="fixture reviewer",evidence=["fixture"],
                 set={"downspout_x_m":.3})]))
        self.assertEqual(fingerprint(corrected[sibling]),before)

    def test_metrics_do_not_count_generated_or_stale_work_as_accepted(self):
        w,p=wall(),profile()
        bid="osm/way/1"
        w.update(building_id=bid,geometry_signature=wall_signature(w),view_groups=[],photo_intervals=[[0,.6]],source_image_ids=[])
        registry=dict(walls={w["id"]:w},buildings={bid:{"height_status":"inferred"}},frontages={},cameras={},scope_building_ids=[bid])
        reviews=dict(schema="rva-world-acceptance/1",reviews=[])
        metrics,queue=metrics_and_exceptions(registry,{w["id"]:p},[],reviews,{})
        self.assertEqual(metrics["enhanced_interval_m"],10.)
        self.assertEqual(metrics["visually_accepted_source_supported_m"],0.)
        self.assertIsNone(metrics["total_tokens"])
        reviews["reviews"]=[dict(wall_id=w["id"],geometry_signature=w["geometry_signature"],profile_signature=fingerprint(p),
            reviewer="reviewer",evidence=["fixture"],status="source_supported",accepted_intervals_m=[[0,3],[2,4]],correction_minutes=2.)]
        usage=dict(schema="rva-world-usage/1",total_tokens=100,source="actual fixture accounting")
        metrics,queue=metrics_and_exceptions(registry,{w["id"]:p},[],reviews,{},usage)
        self.assertEqual(metrics["visually_accepted_source_supported_m"],4.)
        self.assertEqual(metrics["tokens_per_accepted_meter"],25.)
        previous={r["wall_id"]:r for r in queue}
        _,queue=metrics_and_exceptions(registry,{w["id"]:p},[],reviews,previous,usage)
        self.assertFalse(queue[0]["evidence_changed"])
        p["downspout_x_m"]=2.
        metrics,queue=metrics_and_exceptions(registry,{w["id"]:p},[],reviews,previous,usage)
        self.assertEqual(metrics["visually_accepted_source_supported_m"],0.)
        self.assertIn("visual_acceptance_stale",queue[0]["reasons"])

    def test_actual_frontage_mesh_has_no_road_or_building_overlap(self):
        from world_frontages import pavement_geometry
        from shapely.ops import unary_union
        data=read(ROOT/"godot/station_trial/assets/church_hill_facades/frontages.json")
        streets=read(ROOT/"outputs/development/cache/streets.json")
        protected=pavement_geometry(streets,lambda m:"road" in m or "asphalt" in m or "curb" in m)
        protected=protected.union(unary_union([shape(b["footprint_xz"]) for b in read(ROOT/"outputs/facades/church_hill/buildings.json")]))
        self.assertLess(data["max_terrain_interpolation_error_m"],.001)
        self.assertGreater(data["triangles"],0)
        polygons=[shape(p["polygon_xz"]) for p in data["plans"] if p["inferred_area_m2"]>.02]
        for polygon in polygons:
            self.assertLess(polygon.intersection(protected).area,.0001)
        self.assertAlmostEqual(sum(p.area for p in polygons),unary_union(polygons).area,places=4)


if __name__ == "__main__":
    unittest.main()
