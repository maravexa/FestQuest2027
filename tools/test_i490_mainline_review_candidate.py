#!/usr/bin/env python3
"""No-write regression checks; set FQ_I490_REVIEW_AUDIT for the headless fixture."""
from collections import Counter
from copy import deepcopy
import math
import os
from pathlib import Path
import unittest

from build_i490_mainline_review_candidate import (BASE_PACK, DRIFT_M, SEAM_M, SCHEMA,
                                                 START, STOP, canonical, compile_review,
                                                 continuous_ranges, read_json, source)
from probe_rochester_i490_horizontal_chain import chain_input


class NativeRoute(unittest.TestCase):
    def test_signed_route_binding_and_station_span(self):
        _,native=source(BASE_PACK.read_bytes())
        _,rows=chain_input("wb",native)
        self.assertEqual(rows[0].ends[0],START)
        self.assertEqual(rows[-1].ends[1],STOP)
        self.assertEqual(len(rows),54)
        self.assertAlmostEqual(sum(math.dist(r.a,r.b) for r in rows),2659.609472,places=5)
        self.assertTrue(all(a.ends[1] == z.ends[0] for a,z in zip(rows,rows[1:])))

    def test_never_join_across_exclusions(self):
        self.assertEqual(list(continuous_ranges(["","fork","","","deck","",""])),[(0,1),(2,4),(5,7)])
        self.assertEqual(list(continuous_ranges(["fork","width","deck"])),[])


@unittest.skipUnless(os.environ.get("FQ_I490_REVIEW_AUDIT"), "set effective output from native headless capture")
class RealEffectiveFixture(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.blob=BASE_PACK.read_bytes()
        cls.effective=read_json(Path(os.environ["FQ_I490_REVIEW_AUDIT"]))
        cls.doc,cls.frames=compile_review(cls.blob,cls.effective)

    def test_displaced_control_requires_both_reciprocal_incident_rows(self):
        used=deepcopy(self.effective)
        target=[r for r in used["rows"] if r["binding"]==["442397052",1384.43,1238.6,0.,1413.7,1247.84,0.]][0]
        target["ports"][0]["incident"].append(["mock crossing",1384.43,1238.6,0.,1374.43,1248.6,0.])
        target["ports"][0]["degree"]=3
        revised,_=compile_review(self.blob,used)
        for c in revised["chains"]:
            for node in c["control_policy"]:
                self.assertFalse(node["source_port"][:2]==[1384.43,1238.6] and node["delta_m"]>0.)

    def test_candidate_keeps_original_binding_and_proves_modeled_weld(self):
        d=self.doc
        self.assertFalse(d["runtime_eligible"])
        self.assertEqual(d["schema"],SCHEMA)
        self.assertEqual(len(d["road_compare"]["fork_source_sha256"]),3)
        self.assertEqual([c["original_row_range"] for c in d["chains"]],[[32,35],[37,42]])
        self.assertAlmostEqual(sum(c["total_m"] for c in d["chains"]),225.8158525955,places=7)
        coverage=Counter(r["reason"].split(":",1)[0] for r in d["coverage"])
        self.assertEqual(coverage["candidate"],8)
        self.assertEqual(coverage["protected-fork"],36)
        self.assertEqual(len(d["coverage"]),54)
        for c in d["chains"]:
            self.assertLess(c["audit"]["exterior_edge_gap_max_m"],SEAM_M)
            self.assertTrue(c["control_policy"][0]["locked"])
            self.assertTrue(c["control_policy"][-1]["locked"])
            self.assertTrue(any(q["delta_m"]>.01 for q in c["control_policy"]))
            self.assertLess(max(q["delta_m"] for q in c["control_policy"]),DRIFT_M)
            self.assertTrue(all(q["delta_m"]==0. for q in c["control_policy"] if q["locked"]))
            i,j=c["original_row_range"]
            self.assertEqual([r["binding"] for r in c["rows"]],[r["binding"] for r in d["coverage"][i:j]])
            for r,s in zip(c["rows"],c["rows"][1:]):
                self.assertEqual(r["samples"][-1][2:4],s["samples"][0][2:4])
                self.assertEqual(r["span_m"][1],s["span_m"][0])

    def test_strict_provenance_and_stable_output(self):
        other,_=compile_review(self.blob,self.effective)
        self.assertEqual(canonical(self.doc),canonical(other))
        broken=deepcopy(self.effective)
        broken["rows"][0]["binding"][1]+=.01
        with self.assertRaisesRegex(ValueError,"binding absent"):
            compile_review(self.blob,broken)
        dup=deepcopy(self.effective)
        dup["rows"][0]=dup["rows"][1]
        with self.assertRaisesRegex(ValueError,"duplicate"):
            compile_review(self.blob,dup)


if __name__=="__main__":
    unittest.main()
