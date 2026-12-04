import gzip
import json
from pathlib import Path
import unittest

from audit_rochester_road_pack import Segment, audit, proper_crossing


def road(a, b, za, zb, source):
    return Segment(a, b, za, zb, 4.2, source, "", source, (0, 0))


class RoadPackTest(unittest.TestCase):
    def test_proper_crossing_is_open_on_both_edges(self):
        a = road((0, 0), (10, 0), 0, 0, "A")
        b = road((3, 2), (3, -2), 1, 1, "B")
        self.assertEqual(proper_crossing(a, b), (0.3, 0.5))
        c = road((3, 0), (3, -2), 0, 0, "C")
        self.assertIsNone(proper_crossing(a, c))
        self.assertIsNone(proper_crossing(a, road((2, 0), (8, 0), 0, 0, "D")))

    def test_grade_and_cross_tile_seams_differ(self):
        fixture = {"format": 1, "epsg": 26918, "roads": {
            "0,0": [[250, 100, 256, 100, 0, 0, 4, "A", "", "a"],
                    [250, 100, 245, 100, 1, 1, 4, "B", "", "b"]],
            "1,0": [[256, 100, 270, 100, 0, 0, 4, "A", "", "a"],
                    [260, 95, 260, 105, 1, 1, 4, "C", "", "c"]],
        }}
        report = audit(fixture)
        self.assertEqual(report["grade_keyed_endpoint_seams_across_tiles"], 1)
        self.assertEqual(report["same_xy_multiple_grades"], 1)
        self.assertEqual(report["interior_crossings_between_different_source_ids"],
                         {"differing_grade_do_not_join": 1})

    def test_same_grade_crossing_is_only_a_review_candidate(self):
        fixture = {"format": 1, "epsg": 26918, "roads": {
            "0,0": [[0, 0, 10, 0, 0, 0, 4, "A", "", "a"],
                    [3, 0, 3, 5, 0, 0, 4, "B", "", "b"],
                    [9, -3, 9, 5, 0, 0, 4, "C", "", "c"]]
        }}
        report = audit(fixture)
        self.assertEqual(report["interior_crossings_between_different_source_ids"],
                         {"same_grade_review": 1})
        self.assertEqual(report["interior_crossing_examples"]["same_grade_review"][0]["xz"], [9., 0.])

    def test_real_pack_remains_nontrivial_and_grade_sensitive(self):
        with gzip.open(Path(__file__).resolve().parents[1] / "ff27/data/rochester/rochester.gis.gz", "rt") as f:
            report = audit(json.load(f))
        self.assertGreater(report["rows"], 15_000)
        self.assertGreater(report["grade_keyed_endpoint_seams_across_tiles"], 2_000)
        self.assertGreater(report["same_xy_multiple_grades"], 100)
        self.assertGreater(report["junctionlike_endpoints_with_leg_under_8m"], 100)


if __name__ == "__main__":
    unittest.main()
