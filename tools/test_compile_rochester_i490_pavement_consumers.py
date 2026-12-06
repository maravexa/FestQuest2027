import copy
import unittest

from compile_rochester_i490_pavement import BANDS, bake
from compile_rochester_i490_pavement_consumers import (
    WIDTH, _section, compile_consumers, point_on_pavement,
)

from review_rochester_i490_pavement_endpoints import delta_spans, intervals, mouth_intersection


def fixture():
    # Defined in signed metres with a positive XZ winding.
    widths = [2.0, WIDTH, WIDTH, WIDTH, 1.0, 2.0, .8, WIDTH, .9]
    bounds = [-9.]
    for w in widths:
        bounds.append(bounds[-1]+w)
    rows = [{"s":s,"bounds":bounds[:],"left_dash":bounds[2],"right_dot":bounds[7]}
            for s in [-40., -22., 0., 79., 100.]]
    xyz = [[[u,10.+.08*u+.1*s,-s] for u in row["bounds"]]
           for row,s in ((r,r["s"]) for r in rows)]
    tiles,_ = bake(rows,xyz)
    return {"schema":"fq-i490-tiled-pavement-review-1","default_authority":False,
            "bands":list(BANDS),"rows":rows,"xyz":xyz,"tiles":tiles}


PROTECTION={"default_authority":False,"structure_bin":"1048642","protected_structure_relative_m":[-22.,79.]}


class ConsumersTest(unittest.TestCase):
    def test_evaluates_actual_triangles_and_refuses_virtual_gore(self):
        a=fixture()
        k,u,b=_section(a,-29.)
        lateral=(b[2]+b[3])/2
        p,owner=point_on_pavement(a,k,u,b,lateral)
        self.assertEqual(owner,2)
        self.assertAlmostEqual(p[0],lateral)
        self.assertAlmostEqual(p[1],10.+.08*lateral-2.9)
        self.assertAlmostEqual(p[2],29.)
        with self.assertRaisesRegex(ValueError,"gore"):
            point_on_pavement(a,k,u,b,(b[5]+b[6])/2)

    def test_binds_each_consumer_to_same_candidate_and_not_unverified_merges(self):
        a=fixture()
        r=compile_consumers(a,PROTECTION)
        self.assertFalse(r["default_authority"])
        self.assertEqual(r["verified_cross_lane_connections"],[])
        for name in ("through-0","through-1"):
            lane=r["lane_geometry"][name]
            self.assertEqual(lane["continuation_edges"],[[0,1],[1,2],[2,3],[3,4]])
            self.assertAlmostEqual(min(s["width_m"] for s in lane["samples"]),WIDTH)
        self.assertTrue(all(q["terrain_owner"]=="structure-protected"
                            for q in r["interval_ownership"]))
        self.assertTrue(all(r["paint_geometry"].values()))
        self.assertTrue(all(q["tile_owners"] for q in r["interval_ownership"]))

    def test_fail_on_shrunken_lane_and_invented_paint(self):
        a=fixture()
        b=copy.deepcopy(a)
        b["rows"][1]["bounds"][3]+=.05
        with self.assertRaisesRegex(ValueError,"accepted width"):
            compile_consumers(b,PROTECTION)
        b=copy.deepcopy(a)
        b["rows"][0]["right_dot"]=(b["rows"][0]["bounds"][5]+b["rows"][0]["bounds"][6])/2
        with self.assertRaisesRegex(ValueError,"gore"):
            compile_consumers(b,PROTECTION)

    def test_exact_cut_plane_retains_a_measureable_gap(self):
        face=[[0.,10.,-1.],[4.,14.,1.],[0.,10.,1.]]
        found=mouth_intersection(face,[0.,0.,0.],[0.,0.,1.],[1.,0.,0.])
        self.assertEqual(found,((0.,10.),(2.,12.)))
        self.assertEqual(intervals([found,((2.001,12.),(3.,13.))]),[[0.,3.]])
        self.assertAlmostEqual(delta_spans([[0.,4.],[5.,8.]],[[1.,3.],[7.,8.]]),4.)

    def test_outer_lane_ends_without_silently_hopping_to_through(self):
        trial=fixture()
        last=trial["rows"][-1]
        last["bounds"][8]=last["bounds"][7]
        trial["xyz"][-1][8]=trial["xyz"][-1][7]
        trial["tiles"],_=bake(trial["rows"],trial["xyz"])
        r=compile_consumers(trial,PROTECTION)
        self.assertEqual(r["lane_geometry"]["right-aux"]["samples"][-1]["section"],3)
        self.assertEqual(r["lane_geometry"]["through-1"]["samples"][-1]["section"],4)
        self.assertEqual(r["verified_cross_lane_connections"],[])


if __name__=="__main__":
    unittest.main()
