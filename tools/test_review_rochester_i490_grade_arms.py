import unittest

import numpy as np

from plan_rochester_i490_width_witnesses import E0, N0
from review_rochester_i490_grade_arms import audit, find_tie, read_native, station_points


def arc(row, start, end, s0, s1, reversed=False):
    return {"row":row,"arc":row+("/-1" if reversed else "/+1"),
            "a":f"{int(start*100)},0,0","b":f"{int(end*100)},0,0","s0_m":s0,"s1_m":s1}


def frame(row, y0, y1):
    return {"source_row":row,"from_fraction":0,"to_fraction":1,
            "frame_start_xyz":{"mid":[0,y0,0]},"frame_end_xyz":{"mid":[0,y1,0]}}


class GradeArmTest(unittest.TestCase):
    def test_taper_branch_has_own_signed_station_and_ends(self):
        arm=[arc("r",0,12,-12,0)]
        pts=np.array([[E0-3,N0,7,2], [E0+4,N0+1,8,2],
                      [E0+6,N0+2.2,9,2], [E0+16,N0,10,2]])
        self.assertEqual(station_points(pts,arm).tolist(),[[-8,8,2]])

    def test_reversed_native_row_preserves_travel_direction(self):
        arm=[arc("reverse",1,11,-10,0,True)]
        self.assertEqual(read_native(arm,{"all_records":[frame("reverse",40,35)]}),[(-10,35),(0,40)])

    def test_explicit_protection_rejects_ground_under_bridge(self):
        arm=[arc("r",0,12,-12,0)]
        pts=np.array([[E0+x,N0,2,2] for x in np.linspace(3.1,4.9,10)]+
                     [[E0+x,N0,9.85,17] for x in np.linspace(5.1,6.9,10)])
        rows={b["s"]:b for b in audit(arm,{"all_records":[frame("r",10,10)]},pts,-10,-2,[(-8,-6)])}
        self.assertIsNone(rows[-8]["observed_m"])
        self.assertEqual(rows[-6]["class"],17)
        self.assertAlmostEqual(rows[-6]["delta_m"],.15)

    def test_reject_noncontiguous_exact_chain(self):
        with self.assertRaisesRegex(ValueError,"broken"):
            station_points(np.empty((0,4)),[arc("x",0,12,0,12),arc("y",20,29,12,21)])

    def test_tie_requires_sustained_near_height_and_slope(self):
        rows=[{"s":s,"class":2,"observed_m":10+.01*s,"delta_m":.02,
               "native_grade":.01} for s in range(0,24,2)]
        self.assertEqual(find_tie(rows,0,22),[[4,18]])
        # A convincing single height match with an invalid tangent is not a tie.
        for i in (5,7): rows[i]["native_grade"]=.02
        self.assertEqual(find_tie(rows,0,22),[])


if __name__=="__main__":
    unittest.main()
