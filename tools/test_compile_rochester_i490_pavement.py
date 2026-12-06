import copy
import json
from pathlib import Path
import unittest

from compile_rochester_i490_pavement import area2, compile_sections, tile_faces

DOCS=Path(__file__).resolve().parents[1]/"docs/games/festquest-overworld"


def records():
    return [json.loads((DOCS/f"rochester-i490-ny204-{k}-review.json").read_text())
            for k in ("merge","pavement","downstream")]


class PavementTest(unittest.TestCase):
    def test_keeps_lanes_at_full_width_despite_distinct_paint_changes(self):
        rows,delta=compile_sections(*records())
        self.assertLess(delta,.6)
        for r in rows:
            self.assertAlmostEqual(r["bounds"][3]-r["bounds"][2],3.6576)
            self.assertAlmostEqual(r["bounds"][4]-r["bounds"][3],3.6576)
        x={r["s"]:r for r in rows}
        self.assertIsNone(x[-16.875]["left_dash"])
        self.assertIsNotNone(x[-7]["left_dash"])
        self.assertIsNotNone(x[115.625]["right_dot"])
        self.assertAlmostEqual(x[126]["bounds"][7],x[126]["bounds"][8])
        self.assertGreater(x[126]["bounds"][9]-x[126]["bounds"][8],.3)
        self.assertGreater(x[-93]["bounds"][6]-x[-93]["bounds"][5],2)
        self.assertEqual(x[-68]["bounds"][6],x[-68]["bounds"][5])

    def test_outer_stripe_is_independent_of_inner_contact(self):
        evidence=json.loads((DOCS/"rochester-i490-ny204-aux-curve-review.json").read_text())
        fit={}
        rows,holdout=compile_sections(*records(),evidence,fit)
        self.assertLess(fit["holdout_2020_max_m"],.40)
        self.assertLess(fit["lateral_second_derivative_max"],.011)
        self.assertGreater(fit["tangent_m"],-45.)
        by_station={r["s"]:r for r in rows}
        self.assertIsNotNone(by_station[-60.]["right_dot"])
        self.assertGreater(by_station[-60.]["bounds"][7]-by_station[-60.]["bounds"][4],.50)
        self.assertAlmostEqual(by_station[fit["tangent_m"]]["bounds"][7],
                               by_station[fit["tangent_m"]]["bounds"][4])
        self.assertLess(holdout,.16)
        altered=copy.deepcopy(evidence)
        altered["stripe_observations"][1][2]+=1.
        with self.assertRaisesRegex(ValueError,"independent evidence"):
            compile_sections(*records(),altered)

    def test_fails_if_asphalt_encroaches_on_a_lane(self):
        merge,profile,downstream=records()
        bad=copy.deepcopy(profile)
        bad["controls"]["right_paved"][0][1]=12
        with self.assertRaisesRegex(ValueError,"right asphalt"):
            compile_sections(merge,bad,downstream)

    def test_rejects_nonmatching_marks(self):
        merge,profile,downstream=records()
        profile["left_dash_m"]=-20
        with self.assertRaisesRegex(ValueError,"registered onset"):
            compile_sections(merge,profile,downstream)

    def test_geometric_clipping_partitions_across_negative_tile_coordinates(self):
        tri=[[-3,10,1],[3,16,1],[3,16,4]]
        faces=list(tile_faces(tri,tile=3))
        self.assertGreater(len({k for k,_ in faces}),1)
        self.assertAlmostEqual(sum(area2(f) for _,f in faces),area2(tri))
        for _,f in faces:
            self.assertGreater(area2(f),0)
            for x,y,z in f:
                self.assertAlmostEqual(y,13+x)
        with self.assertRaisesRegex(ValueError,"folded"):
            list(tile_faces(tri[::-1],tile=3))


if __name__=="__main__":
    unittest.main()
