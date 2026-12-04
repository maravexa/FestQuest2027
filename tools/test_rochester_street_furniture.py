"""Offline geometry tests for the source-data furniture bake. No GIS service or game profile."""
import gzip
import json
import math
import unittest

from bake_rochester_street_furniture import PACK, OUT, bake, distance_to_road


def intersection(level=0, rename=None):
    rows = [[1000,1000,1000+dx,1000+dz,lv,lv,4.2,name,"",str(i)] for i,(dx,dz,lv,name) in enumerate((
        (-100,0,0,"Park Avenue"),(100,0,0,"Park Avenue"),
        (0,-100,level,"West Main Street"),(0,100,level,rename or "West Main Street")))]
    return rows


def fixture(rows):
    return bake(gzip.compress(json.dumps({"roads":{"tile":rows}}).encode(),mtime=0))


class StreetFurniture(unittest.TestCase):
    def test_real_pack_is_reproducible(self):
        self.assertEqual(bake(PACK.read_bytes()),json.loads(OUT.read_text()))

    def test_blades_align_with_source_and_clear_both_roadways(self):
        rows=intersection()
        result=fixture(rows)
        self.assertEqual(len(result["street_names"]),1)
        x,z,a,ay,b,by=result["street_names"][0]
        self.assertEqual({a,b},{"Park Ave","W Main St"})
        self.assertAlmostEqual(abs(math.sin(ay-by)),1,places=5)
        self.assertGreater(min(distance_to_road((x,z),r)-r[6] for r in rows),0.78)
        for fx,fz,nx,nz,name in result["fixtures"]:
            self.assertAlmostEqual(nx*nx+nz*nz,1,places=4)
            self.assertGreater(min(distance_to_road((fx,fz),r)-r[6] for r in rows),0.78)

    def test_bridge_or_ambiguous_transitions_get_no_name_sign(self):
        self.assertFalse(fixture(intersection(level=1))["street_names"])
        self.assertFalse(fixture(intersection(rename="Another Street"))["street_names"])
        self.assertFalse(fixture(intersection()[:3])["street_names"])

    def test_no_speed_or_route_sign_inferred(self):
        rows=intersection()
        rows[2][7]=rows[3][7]="I-490"
        self.assertFalse(fixture(rows)["street_names"])


if __name__ == "__main__":
    unittest.main()
