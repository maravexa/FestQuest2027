import copy
import json
from pathlib import Path
import unittest

from compile_rochester_i490_merge_cross_sections import (
    audit_width_and_witnesses, bind_port, sections, verify_world_strips,
)


class Ny204ReviewTests(unittest.TestCase):
    def setUp(self):
        self.case=json.loads((Path(__file__).parents[1] /
            "docs/games/festquest-overworld/rochester-i490-ny204-merge-review.json").read_bytes())
        self.nominal=(2,3.6576)
        self.hold=[s for s,*_ in self.case["held_out_paint_marks"]]

    def test_two_through_lanes_keep_width_at_and_across_contact(self):
        rows=sections(self.case,self.nominal,self.hold)
        audit_width_and_witnesses(self.case,rows,self.nominal)
        touch=next(i for i,r in enumerate(rows) if r["relative_station_m"]==-60)
        self.assertEqual(rows[touch]["through_lane_edges_right_m"][-1],
                         rows[touch]["entering_lane_edges_right_m"][0])
        self.assertEqual("parallel",rows[touch-1]["connection_state"])
        self.assertEqual("shared_apron",rows[touch]["connection_state"])
        self.assertTrue(all(x["gap_between_painted_lanes_m"]==0 for x in rows[touch:]))
        self.assertTrue(all(b["gap_between_painted_lanes_m"]<=a["gap_between_painted_lanes_m"]
                            for a,b in zip(rows,rows[1:])))

    def test_wrong_side_and_through_pinch_fail_on_real_holdout(self):
        left=copy.deepcopy(self.case)
        left["side"]="left"
        with self.assertRaisesRegex(ValueError,"held-out paint"):
            audit_width_and_witnesses(left,sections(left,self.nominal,self.hold),self.nominal)
        rows=sections(self.case,self.nominal,self.hold)
        rows[12]["through_lane_edges_right_m"][1]+=1
        with self.assertRaisesRegex(ValueError,"lane squeezed"):
            audit_width_and_witnesses(self.case,rows,self.nominal)

    def test_overlap_and_extra_gaps_fail(self):
        rows=sections(self.case,self.nominal,self.hold)
        rows[-2]["entering_lane_edges_right_m"][0]-=.03
        with self.assertRaisesRegex(ValueError,"overlaps"):
            audit_width_and_witnesses(self.case,rows,self.nominal)
        shifted=copy.deepcopy(self.case)
        shifted["entering_lane_gap_controls"][2][1]=7
        with self.assertRaisesRegex(ValueError,"unique contact"):
            sections(shifted,self.nominal,self.hold)

    def test_reverse_input_sort_is_byte_equivalent(self):
        reversed_case=copy.deepcopy(self.case)
        for k in ("through_left_edge_controls","entering_lane_gap_controls"):
            reversed_case[k].reverse()
        self.assertEqual(sections(self.case,self.nominal,self.hold),
                         sections(reversed_case,self.nominal,reversed(self.hold)))

    def test_same_xy_different_deck_must_not_connect(self):
        k="branch/+"; m="main/+"
        ledger={"arcs":{k:{"owner":"branch","b":"0,0,100","road_successors":[m]},
                         m:{"a":"0,0,0"}},"chains":{"branch":{"class":"branch"}}}
        case={"ramp_source_arc":k}
        with self.assertRaisesRegex(ValueError,"grade-aware"):
            bind_port(ledger,case,{"arc":m})
        ledger["arcs"][k]["b"]="0,0,0"
        self.assertEqual("0,0,0",bind_port(ledger,case,{"arc":m}))

    def test_geometrically_folded_strip_is_rejected(self):
        a={"through_lane_edges_xz_m":[[0,0],[-1,0]], "entering_lane_edges_xz_m":[[-1,0],[-2,0]]}
        b={"through_lane_edges_xz_m":[[0,1],[-1,1]], "entering_lane_edges_xz_m":[[-1,1],[-2,1]]}
        verify_world_strips([a,b])
        b["through_lane_edges_xz_m"].reverse()
        with self.assertRaisesRegex(ValueError,"folds"):
            verify_world_strips([a,b])


if __name__=="__main__":
    unittest.main()
