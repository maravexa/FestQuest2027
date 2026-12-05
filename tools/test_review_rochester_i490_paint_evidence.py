import copy
import unittest

from PIL import Image, ImageDraw

from review_rochester_i490_paint_evidence import check


class ReviewEvidenceTests(unittest.TestCase):
    def fixture(self):
        request = {"witness_id": "id", "chain": "chain", "direction": "westbound", "station_m": 80.0}
        index = {"column_zero_station_m": 60.0, "row_zero_right_offset_m": -5,
                 "step_m": .3125, "image_sha256": "photo", "registration_sha256": "extent"}
        image = Image.new("RGBA", (256, 40), (30, 30, 30, 255))
        d = ImageDraw.Draw(image)
        for row in [8, 20]:
            d.line((0,row,250,row), fill=(205,205,205,255))
        review = {"image_sha256": "photo", "registration_sha256": "extent", "witness_id": "id",
                  "visible_marking_change_relative_m": [5, 10], "marking_description": "only paint",
                  "remaining_unknowns": ["where taper begins"], "cross_sections": [
                      {"relative_station_m": s, "ordered_paint_offsets_right_m": [-2.5,1.25],
                       "uncertainty_m": .75} for s in (0, 5)]}
        return review, (request, index, image)

    def test_preserves_uncertainty_and_remains_review_only(self):
        review, source = self.fixture()
        checked = check(review, source)
        self.assertEqual("partial_paint_only", checked["status"])
        self.assertFalse(checked["default_authority"])
        self.assertEqual([85,90], checked["visible_marking_change_station_bracket_m"])
        self.assertEqual(3.75, checked["cross_sections"][0]["outer_edge_span_m"])

    def test_reject_shifted_mark_on_healthy_pavement_and_stale_image(self):
        review, source = self.fixture()
        shifted = copy.deepcopy(review)
        shifted["cross_sections"][0]["ordered_paint_offsets_right_m"][0] += 1.25
        with self.assertRaisesRegex(ValueError, "brightness contrast"):
            check(shifted, source)
        review["image_sha256"] = "unrelated"
        with self.assertRaisesRegex(ValueError, "stale"):
            check(review, source)

    def test_transparent_coverage_is_not_a_mark(self):
        review, source = self.fixture()
        source[2].putpixel((64, 8),(255,255,255,0))
        with self.assertRaisesRegex(ValueError, "outside observed coverage"):
            check(review, source)


if __name__ == "__main__":
    unittest.main()
