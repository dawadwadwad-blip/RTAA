"""Regression checks for publisher coordinates and the bounded visual roof gate."""
import copy
from pathlib import Path
import sys
import tempfile
import unittest

from shapely.geometry import Polygon, box

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from build_church_hill_roof_evidence import select_tiles
from church_hill_roof_plan import plan
from world_pipeline_core import fingerprint


def fixture():
    bid = "osm/way/1"
    outline = Polygon([(0,0),(0,10),(10,10),(10,20),(20,20),(20,0)])
    walls = [dict(id=bid+"/ring/0/edge/"+str(edge), edge=edge,ring=0,shared=False,
                  a_xz=a,b_xz=b,base_m=[0,0],roof_m=7,outward_xz=normal)
             for edge,a,b,normal in ((0,[0,0],[0,10],[-1,0]),(1,[0,10],[10,10],[0,1]))]
    building = {"id":bid,"footprint_xz":outline.__geo_interface__,"roof_m":7,"walls":walls}
    cells = [[x,z,17] for x in range(1,10,2) for z in range(1,10,2)]
    cells.extend([x,z,13] for x in range(11,20,2) for z in range(1,20,2))
    band = {"registered_median_m":17,"cell_count":25,"spread_m":.12,"split_delta_m":.04}
    observation = {"building_id":bid,"footprint_signature":fingerprint(building["footprint_xz"]),
                   "ground_control":{"spread_m":.16},"registered_cells_xzy_m":cells,
                   "near_wall_roof_bands":{wall["id"]:dict(band) for wall in walls}}
    evidence = {"schema":"rva-church-hill-roof-evidence/1","scope":[bid],"terrain_manifest_sha256":"terrain",
                "buildings":[observation],"roof_cell_m":2,"source":{"tiles":[]}}
    reviews = {"schema":"rva-church-hill-roof-reviews/1","reviews":[dict(building_id=bid,front_edges=[0,1],
                source_ids=["view1","view2"],review_note="Two visible sides",visual_grid_rows=4,short_base_glazing=True)]}
    return building,evidence,reviews


class ChurchHillRoofTests(unittest.TestCase):
    def run_fixture(self, building, evidence, reviews):
        return plan([building],[building["id"]],evidence,reviews,"terrain")

    def test_noaa_index_supports_wrapped_numeric_fields(self):
        with tempfile.TemporaryDirectory(dir=ROOT/"outputs/facades") as folder:
            index=Path(folder)/"extents.csv"
            index.write_text("Filename, min_x, max_x, min_y, max_y\n"
                             "20250214_7791_23NE.copc.laz, 1, 10, 2, (np.float64(18), 0)\n"
                             "20250214_7791_32SW.copc.laz, 20, 30, 20, 30\n",
                             encoding="utf-8")
            self.assertEqual(select_tiles(index,box(4,4,8,8)),["20250214_7791_23NE.copc.laz"])

    def test_coherent_front_repeats_and_does_not_cover_lower_rear(self):
        building,evidence,reviews = fixture()
        result = self.run_fixture(building,evidence,reviews)
        self.assertEqual(result,self.run_fixture(building,evidence,reviews))
        correction, = result["additions"]
        self.assertEqual(correction["roof_m"],17)
        self.assertEqual(correction["support"]["area_m2"],100)
        self.assertEqual(correction["support"]["lower_rear_cells_outside_block"],50)
        self.assertTrue(result["visual_only"])

    def test_disagreement_between_adjacent_bands_blocks_raise(self):
        building,evidence,reviews = fixture()
        evidence["buildings"][0]["near_wall_roof_bands"][building["walls"][0]["id"]]["registered_median_m"]=19
        result=self.run_fixture(building,evidence,reviews)
        self.assertEqual(result["additions"],[])
        self.assertEqual(result["decisions"][0]["reason"],"corner_bands_disagree")

    def test_stale_footprint_and_wrong_terrain_block_reuse(self):
        building,evidence,reviews = fixture()
        stale = copy.deepcopy(evidence)
        stale["buildings"][0]["footprint_signature"]="old"
        result=self.run_fixture(building,stale,reviews)
        self.assertEqual(result["additions"],[])
        self.assertEqual(result["decisions"][0]["reason"],"footprint_changed")
        with self.assertRaises(ValueError):
            plan([building],[building["id"]],evidence,reviews,"different terrain")

    def test_empty_rear_evidence_blocks_front_sector(self):
        building,evidence,reviews = fixture()
        row=evidence["buildings"][0]
        row["registered_cells_xzy_m"]=[p for p in row["registered_cells_xzy_m"] if p[2]>15]
        result=self.run_fixture(building,evidence,reviews)
        self.assertEqual(result["additions"],[])
        self.assertEqual(result["decisions"][0]["reason"],"independent_front_block_support_insufficient")


    def lowered_fixture(self):
        building,evidence,reviews = fixture()
        observation = evidence["buildings"][0]
        observation.update(gate="passes_single_band", baseline_roof_m=7, registered_median_roof_m=4.2,
                           inset_cell_coverage_estimate=.95,
                           roof_band={"median_m":3.0,"spread_m":.07,"split_delta_m":.02,"cell_count":45},
                           ground_control={"dem_minus_lidar_m":1.2,"spread_m":.16})
        building["walls"][0].update(street_facing=True,length_m=10)
        reviews["reviews"] = []
        reviews["lower_reviews"] = [{"building_id":building["id"],"source_ids":["view1"],
                                    "review_note":"Coherent low roof", "shutter_edge":0}]
        return building,evidence,reviews

    def test_shorter_roof_binds_measured_height_and_frontage(self):
        building,evidence,reviews = self.lowered_fixture()
        result=self.run_fixture(building,evidence,reviews)
        replacement, = result["replacements"]
        self.assertEqual(replacement["roof_m"],4.2)
        self.assertEqual(replacement["prior_roof_m"],7)
        self.assertEqual(replacement["shutter_wall_id"],building["walls"][0]["id"])
        self.assertEqual(result["additions"],[])

    def test_shorter_roof_rejects_bad_elevation_and_datums(self):
        for field,value in (("registered_median_roof_m",4.3),("baseline_roof_m",7.25),
                            ("gate","needs_review"),("inset_cell_coverage_estimate",.42)):
            with self.subTest(field=field):
                building,evidence,reviews=self.lowered_fixture()
                evidence["buildings"][0][field]=value
                result=self.run_fixture(building,evidence,reviews)
                self.assertEqual(result["replacements"],[])
                self.assertEqual(result["decisions"][0]["reason"],"shorter_shell_evidence_insufficient")

    def test_shutter_must_belong_to_reviewed_street_wall(self):
        building,evidence,reviews=self.lowered_fixture()
        building["walls"][0]["shared"]=True
        with self.assertRaises(ValueError):
            self.run_fixture(building,evidence,reviews)


if __name__=="__main__":
    unittest.main()
