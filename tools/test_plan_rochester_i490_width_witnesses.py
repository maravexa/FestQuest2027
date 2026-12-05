import unittest
from urllib.parse import parse_qs, urlparse

from plan_rochester_i490_width_witnesses import build, E0, N0


class WitnessRequestsTests(unittest.TestCase):
    def test_registered_crop_is_unreviewed_and_direction_preserved(self):
        def event(status):
            return {"status":status, "source_xz_m":[100.25,120.75], "directed_source_arc":"row/-1",
                    "station_m":50.25,"left_section":[3],"right_section":[2]}
        doc = {"schema":"fq-i490-width-intent-review-1","default_authority":False,
               "mainline_chains":{"wb":{"direction":"westbound","unverified_transitions":[
                   event("unverified_cross_section_transition"),event("unverified_lane_transition")]}}}
        out = build(doc)
        self.assertEqual(1, len(out["witness_requests"]))
        p = out["witness_requests"][0]
        self.assertEqual([E0+100.25,N0-120.75], p["utm_anchor_m"])
        self.assertEqual("westbound", p["direction"])
        self.assertEqual("unreviewed", p["evidence_status"])
        self.assertEqual(out, build(doc))
        args=parse_qs(urlparse(p["request_metadata_url"]).query)
        self.assertEqual(["26918"], args["imageSR"])
        self.assertEqual(["26918"], args["bboxSR"])
        self.assertEqual(["2048,2048"], args["size"])
        self.assertFalse(out["default_authority"])


if __name__ == "__main__":
    unittest.main()
