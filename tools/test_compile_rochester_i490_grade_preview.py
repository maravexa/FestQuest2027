import unittest

from compile_rochester_i490_grade_preview import build_profile, qualified, smoothstep
from test_review_rochester_i490_grade_arms import arc, frame


class GradePreviewTests(unittest.TestCase):
    def test_reject_ground_at_rail_level(self):
        records=[{"s":0,"class":17,"observed_m":180},
                 {"s":10,"class":None,"ground":{"count":20,"p90":171.2,"p10":171,
                                                 "median":171.1}},
                 {"s":18,"class":None,"ground":{"count":20,"p90":180.1,"p10":180,
                                                 "median":180.05}}]
        self.assertEqual(list(qualified(records,"main")),[(0,180),(18,180.05)])
        self.assertEqual(list(qualified(records,"ramp")),[])

    def test_bounds_and_port_ties(self):
        a=arc("r",0,173.25,-173.25,0)
        a["name"]="test independent ramp"
        rows=[{"s":s,"class":2,"observed_m":100+s*.01} for s in range(-172,0,2)]
        p,anchor=build_profile("ramp",[a],rows,{"all_records":[frame("r",98.2675,100)]},100)
        self.assertEqual(anchor,-173.25)
        self.assertIsNone(p[3][0][-1])
        self.assertEqual(p[3][-1][-1],100)
        self.assertEqual(p[3][-1][0],p[4][-1][-1])
        self.assertEqual(smoothstep(-1),0)
        self.assertEqual(smoothstep(2),1)
        self.assertAlmostEqual(smoothstep(.01),.000298)

    def test_gap_is_not_extrapolated(self):
        a=arc("r",0,173.25,-173.25,0)
        a["name"]="test independent ramp"
        rows=[{"s":s,"class":2,"observed_m":100+s*.01} for s in range(-172,0,2) if not -100<s<-70]
        with self.assertRaisesRegex(ValueError,"missing classified"):
            build_profile("ramp",[a],rows,{"all_records":[frame("r",98.2675,100)]},100)


if __name__=="__main__":
    unittest.main()
