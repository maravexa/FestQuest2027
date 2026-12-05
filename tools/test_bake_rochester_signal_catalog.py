"""Offline synthetic and bundled-data regressions for the divided signal join."""
import gzip
import json
import unittest

from bake_rochester_signal_catalog import PACK, compile_sites

COUNTY = "   380    PARK AVENUE AND OXFORD STREET    City of Rochester    3-Color Signal"


def divided(shift=0, exit_flow="FT", outlet_level=0):
    def row(a, b, name, source, flow="", level=0):
        return [a[0]+shift, a[1], b[0]+shift, b[1], 0, level, 4.2, name, flow, source]
    c = (0, 0)
    return [
        row(c, (-45,0), "Park Avenue", "west"),
        row(c, (45,0), "Park Avenue", "east"),
        row(c, (0,-45), "Oxford Street", "north"),
        row(c, (-4,6), "Oxford Street", "exit", exit_flow, outlet_level),
        row((-4,6), (-4,45), "Oxford Street", "exit", exit_flow),
        row(c, (4,6), "Oxford Street", "entrance", "TF"),
        row((4,6), (4,45), "Oxford Street", "entrance", "TF"),
    ]


def compile_rows(rows):
    coverage = {}
    sites, counts = compile_sites({"roads":{"0,0":rows}}, COUNTY, coverage)
    return sites, counts, coverage["380"]


class DividedSignalCatalogTest(unittest.TestCase):
    def test_exact_directed_split_reduces_to_four_inbound_approaches(self):
        sites, counts, trace = compile_rows(divided())
        self.assertEqual(len(sites), 1)
        self.assertEqual(sites[0]["exit_only"], {"exit":"entrance"})
        self.assertEqual(set(sites[0]["axes"]), {"north","entrance","west","east"})
        self.assertEqual(sites[0]["axes"]["north"],sites[0]["axes"]["entrance"])
        self.assertEqual(counts["divided_candidates"],1)
        self.assertEqual(trace["state"], "candidate_divided")

    def test_grade_and_direction_conflicts_do_not_gain_signals(self):
        for graph in [divided(outlet_level=1), divided(exit_flow="TF")]:
            sites, _, trace = compile_rows(graph)
            self.assertFalse(sites)
            self.assertEqual(trace["state"],"no_safe_graph_match")

    def test_two_matching_locations_are_ambiguous_without_a_location_source(self):
        sites, _, trace = compile_rows(divided()+divided(100))
        self.assertFalse(sites)
        self.assertEqual(trace["state"],"ambiguous_name_pair")
        self.assertEqual(trace["matches"],2)

    def test_real_offline_oxford_match_joins_only_county_signal_380(self):
        pack = json.loads(gzip.decompress(PACK.read_bytes()))
        sites, counts = compile_sites(pack,COUNTY)
        self.assertEqual(counts["city_three_color"],1)
        self.assertEqual(counts["divided_candidates"],1)
        self.assertEqual(sites[0]["world"],[2150.62,392.96])
        self.assertEqual(sites[0]["exit_only"], {"437633682":"800010250"})
        self.assertEqual(set(sites[0]["axes"]), {"437633142","437633255","437633141","800010250"})


if __name__ == "__main__":
    unittest.main()
