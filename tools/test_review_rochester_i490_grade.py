import unittest

from review_rochester_i490_grade import fit_grade, seating_gap, survey_grade_reference


class GradeReviewTest(unittest.TestCase):
    settings = {"grade_fit_relative_m": [79, 165], "protected_structure_relative_m": [-22, 79]}

    def test_maintains_endpoints_and_finite_difference_tangents(self):
        pts = [(s, 180.0) for s in range(-50, 180)]
        pts[150] = (100, 182.0)
        f, knots = fit_grade(pts, self.settings)
        for station, height, slope in knots:
            self.assertAlmostEqual(f(station), height)
            self.assertAlmostEqual((f(station + .001) - f(station - .001)) / .002, slope, 6)
        self.assertEqual(f(31.875), 180.0)

    def test_rejects_fit_inside_rail_guard(self):
        pts = [(s, 180.0) for s in range(-50, 180)]
        with self.assertRaisesRegex(ValueError, "protected structure"):
            fit_grade(pts, {**self.settings, "grade_fit_relative_m": [60, 165]})

    def test_does_not_fill_an_intentional_gap(self):
        self.assertEqual(seating_gap(180, 171, True), "protected_opening_no_fill")
        self.assertEqual(seating_gap(180, 176, False), "structure_or_fill_review")
        self.assertEqual(seating_gap(180, 180.1, True), "terrain_obstruction")
        self.assertEqual(seating_gap(180, 179.7, False), "seat_candidate")

    def test_grade_reference_ignores_ground_under_a_bridge(self):
        def measured(y):
            return {"count":20,"median":y,"p10":y-.1,"p90":y+.1}
        bins=[]
        for s in range(-100,164,2):
            bins.append({"station_m":s,"ground":measured(170 if -16<=s<=72 else 180),
                         "bridge":measured(180) if -16<=s<=72 else {"count":0}})
        r=survey_grade_reference({"records":bins}, self.settings)
        self.assertAlmostEqual(r["reference_max_abs_grade_pct"],0)
        self.assertLess(r["holdout_max_abs_error_m"],.001)

    def test_grade_reference_refuses_missing_deck_evidence(self):
        with self.assertRaisesRegex(ValueError,"unsubstantiated bridge grade"):
            survey_grade_reference({"records":[]},self.settings)


if __name__ == "__main__":
    unittest.main()
