import unittest

from review_rochester_i490_merge_deck import compile_preview, section_sample


def case(drop):
    def strip(x, y, z, row):
        def frame(dx):
            return {k: [x + dx, y, z + dz] for k, dz in (("left", 4), ("right", -4), ("mid", 0))}
        return {"source_row": row, "frame_start_xyz": frame(0), "frame_end_xyz": frame(10),
                "frame_start_xz": [x, z], "frame_end_xz": [x + 10, z], "interval_m": 10}
    candidate = {
        "default_authority": False, "schema": "fq-i490-merge-cross-sections-review-1",
        "source_port": "0,0,0", "mainline_source_arc": "b", "ramp_source_arc": "r",
        "station_sections": [{"relative_station_m": -5, "gap_between_painted_lanes_m": 0,
                              "through_lane_edges_xz_m": [[5, -3.6576], [5, 0], [5, 3.6576]],
                              "entering_lane_edges_xz_m": [[5, 3.6576], [5, 7.3152]]}],
    }
    census = {"all_records": [strip(0, 10, 0, "a"), strip(10, 10, 0, "b"), strip(0, 10 - drop, 5, "r")]}
    arms = {"main": [{"row": "a", "arc": "a", "s1_m": 0}, {"row": "b", "arc": "b", "s0_m": 0, "s1_m": 10, "a": "0,0,0"}],
            "ramp": [{"row": "r", "arc": "r", "b": "0,0,0"}]}
    return candidate, census, arms


class DeckReviewTest(unittest.TestCase):
    def test_interpolates_bank_and_clamps_outside_support(self):
        records = case(0)[1]["all_records"][:1]
        records[0]["frame_end_xyz"]["left"][1] = 12
        self.assertEqual(section_sample((5, 2), records), (10.5, 0.0))
        self.assertEqual(section_sample((5, 6), records), (11.0, 2.0))

    def test_real_height_match(self):
        out = compile_preview(*case(0))
        self.assertTrue(out["native_alignment_within_weld_tolerance"])
        self.assertFalse(out["default_authority"])

    def test_same_tier_port_never_hides_vertical_step(self):
        out = compile_preview(*case(0.66))
        self.assertFalse(out["native_alignment_within_weld_tolerance"])
        self.assertAlmostEqual(out["unwelded_contacts"][0]["main_minus_ramp_m"], 0.66)
        self.assertNotEqual(out["sections"][0]["main"][-1][1], out["sections"][0]["ramp"][0][1])

    def test_wrong_deck_port_rejected(self):
        candidate, census, arms = case(0)
        arms["ramp"][0]["b"] = "0,0,100"
        with self.assertRaisesRegex(ValueError, "wrong source port or deck tier"):
            compile_preview(candidate, census, arms)

    def test_missing_source_row_rejected(self):
        candidate, census, arms = case(0)
        census["all_records"].pop()
        with self.assertRaisesRegex(ValueError, "incomplete native ramp"):
            compile_preview(candidate, census, arms)


if __name__ == "__main__":
    unittest.main()
