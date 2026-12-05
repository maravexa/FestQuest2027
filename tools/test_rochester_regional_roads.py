#!/usr/bin/env python3
"""Tests for the offline Rochester regional road supplement and release inventory."""
import gzip
import json
import math
import unittest
from collections import defaultdict

from bake_rochester_regional_roads import (
    BOUNDS, DATA, DX, DZ, E0, MAX_PACK_BYTES, N0, NORTH, OUT, PROOF, PARENTS,
    SUPPLEMENTS, build, edge, encode, guarded_row, load_parents, policy, section_length,
    sha, verified_objects,
)


def feature(id_, vertices, *, jurisdiction="03", code="A41", name="Public Road",
            status="Active", direction="TF", grade=(0., 0.)):
    return {
        "attributes": {"OBJECTID": id_, "NYSStreetID": str(id_), "SHIELD": None,
                       "HighwayNumber": None, "FCC": code, "Status": status,
                       "CompleteStreetName": name, "JURISDICTION": jurisdiction, "ACC": "5",
                       "FromZlev": grade[0], "ToZlev": grade[1], "OneWay": direction,
                       "LeftCityTownName": "Greece", "RightCityTownName": None},
        "geometry": {"paths": [[[E0 + x, N0 - z] for x, z in vertices]]},
    }


def inventory(*features):
    return {"bounds": list(BOUNDS), "object_ids": sorted(f["attributes"]["OBJECTID"] for f in features),
            "features": list(features)}


def sample(source, keep=None, blocked=None):
    return build(inventory(*source), keep or {}, blocked or {}, {}, minimum=1, minimum_localities=1)


class RegionalImportTest(unittest.TestCase):
    def test_preserve_exact_same_id_and_extend_only_uncovered_tail(self):
        original = [121., 193., 200.01, 193.03, 0., 0., 3.2, "Public Road", "TF", "101"]
        keep = {("0,0", "101"): [original]}
        pack, info = sample([feature(101, [(121., 193.), (260., 193.)])], keep)
        self.assertEqual(pack["new_rows"], 2)
        self.assertEqual(pack["roads"]["0,0"][0][:4], [200.01, 193.03, 256., 193.])
        self.assertEqual(pack["roads"]["1,0"][0][:4], [256., 193., 260., 193.])
        self.assertEqual(keep[("0,0", "101")], [original])
        self.assertEqual(info["remaining_uncovered_ids"], 0)
        self.assertEqual(info["stats"]["extended_existing_ids"], 1)

    def test_outer_edge_clipping_and_zlevel_interpolation_keep_direction(self):
        f = feature(101, [(DX - 20., -NORTH + 10.), (DX + 20., -NORTH + 10.)],
                    code="A63", direction="FT", grade=(0, 3))
        pack, _ = sample([f])
        row = pack["roads"]["35,-52"][0]
        self.assertEqual(row[:6], [DX - 20., -NORTH + 10., DX, -NORTH + 10., 0., 1.5])
        self.assertEqual(row[8], "FT")
        self.assertEqual(pack["profiles"]["101"], ["A63", "03", "ramp", 3])
        pack, info = sample([f, feature(102, [(13, DZ), (49, DZ)]),
                             feature(103, [(DX, 2), (DX, 3)])])
        self.assertEqual(pack["new_rows"], 1)
        self.assertEqual(info["exclusions"]["no nonzero centerline inside playable terrain"]["count"], 2)

    def test_policy_uses_class_and_jurisdiction_not_the_word_trail(self):
        a = feature(100, [(1, 11), (1, 39)], name="Canyon Trail")["attributes"]
        self.assertEqual(policy(a), "")
        for overrides in ({"Status": "Planned"}, {"JURISDICTION": "14"}, {"FCC": "A76"},
                          {"FCC": "A74"}, {"JURISDICTION": "10"}, {"FCC": "A54"},
                          {"CompleteStreetName": "Private Road"}):
            with self.subTest(overrides=overrides):
                self.assertTrue(policy({**a, **overrides}))
        self.assertEqual(policy({**a, "CompleteStreetName": "Privateers Lane"}), "")
        self.assertEqual(policy({**a, "CompleteStreetName": "Parkington Meadow"}), "")

    def test_no_reinstatement_of_exact_retired_span(self):
        old = [50., 60., 70., 60., 0., 0., 4.2, "Public Road", "TF", "101"]
        pack, info = sample([feature(101, [(50., 60.), (70., 60.)]),
                             feature(102, [(23, 19), (37, 19)])],
                            blocked={("0,0", "101"): [old]})
        self.assertNotIn("101", pack["profiles"])
        self.assertEqual(info["intentional_exception_centreline_m"], 20.)
        self.assertEqual(info["intentional_exception_ids_with_source_geometry"], ["101"])
        # A revised source overlapping a known exception requires manual review.
        with self.assertRaisesRegex(ValueError, "protected source ID"):
            sample([feature(101, [(50., 61.), (70., 61.)])],
                   blocked={("0,0", "101"): [old]})

    def test_cross_id_geometry_checks_preserve_grade_separation(self):
        a = feature(101, [(31, 32), (94, 32)])
        b = feature(102, [(94, 32), (31, 32)])
        with self.assertRaisesRegex(ValueError, "exact duplicate"):
            sample([a, b])
        b["attributes"].update(FromZlev=1, ToZlev=1)
        self.assertEqual(sample([a, b])[0]["new_rows"], 2)

    def test_same_id_geometry_drift_does_not_add_a_duplicate_lane(self):
        old = [40., 70., 120., 70., 0., 0., 4.2, "Public Road", "TF", "101"]
        with self.assertRaisesRegex(ValueError, "same-ID alignment changed"):
            sample([feature(101, [(45., 71.), (125., 71.)])],
                   keep={("0,0", "101"): [old]})

    def test_reject_unmatched_inventory_or_missing_public_geometry(self):
        a = feature(101, [(24, 5), (26, 5)])
        with self.assertRaisesRegex(ValueError, "does not exactly match"):
            verified_objects({**inventory(a), "object_ids": [101, 102]})
        with self.assertRaisesRegex(ValueError, "does not exactly match"):
            verified_objects(inventory(a, a))
        del a["geometry"]
        with self.assertRaisesRegex(ValueError, "Missing road geometry"):
            sample([a])

    def test_frozen_landmark_trim_is_not_citywide_name_filter(self):
        row = [-900.87, -2786.99, -1023.92, -2787.33, 0., 0., 4.2, "West Avenue A", "", "437624850"]
        keep, block = guarded_row(PARENTS[1], "-4,-11", row)
        self.assertEqual(keep[2:4], [-1002.70, -2787.27])
        self.assertEqual(block[:2], keep[2:4])
        self.assertEqual(guarded_row(PARENTS[1], "-4,-12", row), (row, None))
        self.assertEqual(guarded_row(PARENTS[0], "-4,-11", row), (row, None))


class ReleasedRegionalPackTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.packed = (DATA / OUT).read_bytes()
        cls.raw = gzip.decompress(cls.packed)
        cls.pack = json.loads(cls.raw)
        cls.proof = json.loads((DATA / PROOF).read_bytes())
        cls.baseline, cls.blocked, cls.hashes = load_parents()

    def test_pack_bound_parents_and_complete_source_accounting(self):
        self.assertLess(len(self.raw), MAX_PACK_BYTES)
        self.assertEqual(self.pack["parents"], self.hashes)
        self.assertEqual(set(self.pack["parents"]), set((*PARENTS, *SUPPLEMENTS)))
        self.assertEqual((self.pack["version"], self.pack["crs"]), (1, 26918))
        proof = self.proof
        self.assertEqual(proof["source_objects"], proof["accepted_ids"] + proof["excluded_ids"])
        self.assertEqual(proof["excluded_ids"], sum(x["count"] for x in proof["exclusions"].values()))
        self.assertEqual(proof["accepted_ids"], sum(proof["accepted_fcc"].values()))
        self.assertEqual(proof["remaining_uncovered_ids"], 0)
        self.assertEqual(proof["accepted_uncovered_m"], 0.)
        self.assertGreaterEqual(proof["accepted_ids"], 20000)
        self.assertEqual(proof["supplement_sha256"], sha(self.packed))
        self.assertEqual(proof["unpacked_bytes"], len(self.raw))
        self.assertEqual(proof["packed_bytes"], len(self.packed))

    def test_no_duplicates_or_protected_edits_and_rows_use_the_import_profile(self):
        count = 0
        length = []
        seen = {(tile, edge(row)) for index in (self.baseline, self.blocked)
                for (tile, _), rr in index.items() for row in rr}
        ids = defaultdict(list)
        for tile, records in self.pack["roads"].items():
            for row in records:
                key = tile, edge(row)
                self.assertNotIn(key, seen)
                seen.add(key)
                self.assertEqual(len(row), 10)
                ids[row[9]].append(row)
                midx, midz = [(row[i] + row[i+2]) / 2 for i in (0, 1)]
                self.assertTrue(-DX <= midx < DX and -NORTH <= midz < DZ)
                tx, tz = map(int, tile.split(","))
                # The tile owner comes from the unrounded midpoint; a join
                # within half a centimetre may round onto the shared edge.
                self.assertTrue(tx * 256 - .005 <= midx <= (tx + 1) * 256 + .005)
                self.assertTrue(tz * 256 - .005 <= midz <= (tz + 1) * 256 + .005)
                self.assertIn(row[8], ("", "FT", "TF"))
                count += 1
                length.append(section_length(row))
        profiles = self.pack["profiles"]
        self.assertEqual(set(ids), set(profiles))
        self.assertEqual(self.proof["added_ids_sha256"], sha(encode(sorted(ids))))
        for id_ in ("481561277", "481561279", "481561280", *self.proof["preserved_exception_ids"]):
            self.assertNotIn(id_, ids)
        self.assertEqual(count, self.pack["new_rows"])
        self.assertEqual(count, self.proof["additions"])
        self.assertEqual(round(math.fsum(length), 2), self.proof["added_centreline_m"])

    def test_regional_witnesses_stretch_across_the_playable_area(self):
        names = {r[9]: r[7] for rr in self.pack["roads"].values() for r in rr}
        self.assertEqual(names["437607102"], "Weather Wood Lane")
        self.assertEqual(names["437609755"], "Orchard Creek Circle")
        self.assertEqual(names["437612760"], "Maiden Lane")
        self.assertEqual(names["437643971"], "Southland Drive")
        self.assertEqual(names["443590495"], "Park Place")


if __name__ == "__main__":
    unittest.main()
