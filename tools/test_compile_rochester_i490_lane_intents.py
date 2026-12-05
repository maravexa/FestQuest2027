import copy
import unittest

from compile_rochester_i490_lane_intents import build


def fixture():
    def arc(row, start, end, sign, a, b):
        return {"row": row, "s0_m": start, "s1_m": end, "sign": sign, "a": a, "b": b,
                "native_slices": [{"station_m": [start, end], "source_lane_count": 99}]}
    ledger = {"schema": "fq-i490-review-1", "default_authority": False,
              "chains": {"east": {"class": "mainline", "arcs": ["a", "b"], "direction": "eastbound"},
                         "west": {"class": "mainline", "arcs": ["c"], "direction": "westbound"}},
              "arcs": {"a": arc("a", 0, 18, 1, "0,0,0", "1800,0,0"), "b": arc("b", 18, 38, 1, "1800,0,0", "3800,0,0"),
                       "c": arc("c", 0, 20, -1, "2000,100,0", "0,100,0")}}
    rows = {"a": {"a":"0,0,0","b":"1800,0,0","flow":"FT","fork":"","bands":[[0,1,3,3.66,1,2,0,1,0]]},
            "b": {"a":"1800,0,0","b":"3800,0,0","flow":"FT","fork":"","bands":[[0,.5,3,3.66,1,2,0,2,0],[.5,.9,4,3.66,1,2,0,3,0]]},
            "c": {"a":"0,100,0","b":"2000,100,0","flow":"TF","fork":"","bands":[[0,.25,2,3.5,1,2,0,4,0]]}}
    return ledger, rows


class IntentTests(unittest.TestCase):
    def test_exact_bands_not_sampled_paint(self):
        plan = build(*fixture())
        spans = plan["mainline_chains"]["east"]["width_spans"]
        self.assertEqual([0,28], [spans[0]["from_m"],spans[0]["to_m"]])
        self.assertEqual([1,2], spans[0]["inventory_oids"])
        self.assertEqual([3,3.66,1,2], spans[0]["section"])
        self.assertEqual([28,36], [spans[1]["from_m"],spans[1]["to_m"]])
        self.assertEqual("no_registered_inventory", spans[2]["status"])
        self.assertEqual(28, plan["mainline_chains"]["east"]["unverified_transitions"][0]["station_m"])
        self.assertEqual([28,0], plan["mainline_chains"]["east"]["unverified_transitions"][0]["source_xz_m"])
        self.assertFalse(plan["default_authority"])

    def test_reverse_direction_and_unsupported_station(self):
        plan = build(*fixture())
        spans = plan["mainline_chains"]["west"]["width_spans"]
        self.assertEqual(["no_registered_inventory","inventory_width_only"], [s["status"] for s in spans])
        self.assertEqual([15,20], [spans[1]["from_m"],spans[1]["to_m"]])

    def test_authored_fork_not_replaced(self):
        ledger, rows = fixture()
        rows["b"]["fork"] = "a_real_fork"
        plan = build(ledger, rows)
        self.assertEqual(20, plan["directional_metres_by_status"]["authored_fork_needs_lane_witness"])
        self.assertEqual(0, plan["unverified_transition_count"])

    def test_reject_identity_mismatch_and_conflicting_overlap(self):
        ledger, rows = fixture()
        bad = copy.deepcopy(rows)
        bad["b"]["a"] = "other_tile"
        with self.assertRaisesRegex(ValueError, "ports differ"):
            build(ledger, bad)
        bad = copy.deepcopy(rows)
        bad["b"]["bands"][1][0] = .4
        with self.assertRaisesRegex(ValueError, "overlapping"):
            build(ledger, bad)
        bad = copy.deepcopy(rows)
        del bad["b"]
        with self.assertRaisesRegex(ValueError, "missing source row"):
            build(ledger, bad)


if __name__ == "__main__":
    unittest.main()
