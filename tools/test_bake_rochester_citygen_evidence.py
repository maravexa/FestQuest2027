import json
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

from bake_rochester_citygen_evidence import (EPSG, Grid, compile_site, encode_runs,
                                            clip_segment, effective_road_mask, parking_mask,
                                            polygon_mask, read_layer, score_outline)


def rect(x0, y0, x1, y1):
    return [[x0,y0],[x1,y0],[x1,y1],[x0,y1],[x0,y0]]


def feature(i, ring=None, point=None, **attrs):
    geom = {"rings": ring} if point is None else dict(zip(("x", "y"), point))
    return {"attributes": {"OBJECTID": i, **attrs}, "geometry": geom}


def layer(path, *features, kind="esriGeometryPolygon", epsg=EPSG, **extra):
    path.write_text(json.dumps({"geometryType": kind, "spatialReference": {"wkid": epsg},
                                "features": features, **extra}))


class CityEvidenceTest(unittest.TestCase):
    def setUp(self):
        self.grid = Grid((0, 0, 100, 100), 1.0)
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.dir = Path(self.temp.name)

    def test_holes_and_tile_seams(self):
        # Outer polygon and hole cross the shared 50 m boundary; island nested in the hole.
        rings = [rect(-12,12,112,90), rect(27.6,25.8,71.7,83.2), rect(47.2,37.3,61.6,62.6)]
        full = polygon_mask(self.grid, rings)
        self.assertTrue(full[50,49]); self.assertFalse(full[30,40]); self.assertTrue(full[15,70])
        west = polygon_mask(Grid((0,0,50,100),1.0), rings)
        east = polygon_mask(Grid((50,0,100,100),1.0), rings)
        np.testing.assert_array_equal(np.column_stack((west,east)), full)
        self.assertEqual(encode_runs(np.array([[0,1,1,0,1]], bool)), [[0,[1,3,4,5]]])

    def test_reject_bad_srs_truncation_duplicate_and_invalid_ring(self):
        file = self.dir / "test.json"
        for kwargs in ({"epsg":3857}, {"exceededTransferLimit":True}):
            layer(file, **kwargs)
            with self.assertRaises(ValueError):
                read_layer(file, "esriGeometryPolygon")
        layer(file, feature(3, [rect(0,0,1,1)]), feature(3, [rect(0,0,10,10)]))
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            read_layer(file, "esriGeometryPolygon")
        with self.assertRaisesRegex(ValueError, "Invalid polygon ring"):
            polygon_mask(self.grid, [rect(1,1,8,8)[:-1]])

    def test_parking_excludes_barrier_exterior_and_green(self):
        rgb = np.full((100,100,3), 125, np.uint8)
        rgb[50:70, 22:32] = [55, 119, 48]
        blocked = self.grid.empty()
        blocked[:,45] = True
        surface = parking_mask(rgb, self.grid, blocked, (36,50), (20,20,82,82))
        self.assertTrue(surface[40,40])
        self.assertFalse(surface[40,45]); self.assertFalse(surface[40,46])
        self.assertFalse(surface[60,26]); self.assertFalse(surface[17,40])
        with self.assertRaises(ValueError):
            parking_mask(rgb, self.grid, blocked, (5,50), (20,20,82,82))

    def test_effective_road_mask_grade_and_parking_aisles(self):
        f = self.dir / "roads.json"
        x, z = -287550, 4781100
        f.write_text(json.dumps({"epsg": EPSG, "roads": {"sample": [
            [x+10,z-40,x+90,z-40,0,0,4,"Main"],
            [x+10,z-60,x+90,z-60,1,1,4,"Overpass"],
            [x+10,z-20,x+90,z-20,0,0,4,"Parking Lot"]]}}))
        mask, _ = effective_road_mask(self.grid, f)
        self.assertTrue(mask[60,50]); self.assertFalse(mask[40,50]); self.assertFalse(mask[80,50])

    def test_reference_rejects_a_mask_that_spills_outside_lot(self):
        ref = [rect(10,10,30,30)]
        perfect = polygon_mask(self.grid, ref)
        oversized = polygon_mask(self.grid, [rect(10,10,45,45)])
        self.assertEqual(score_outline(self.grid, perfect, ref)["gate"], "outline_match_only")
        metric = score_outline(self.grid, oversized, ref)
        self.assertEqual(metric["recall"], 1.0)
        self.assertLess(metric["precision"], 0.5)
        self.assertEqual(metric["gate"], "reject_geometry")

    def test_clip_trail_at_boundary_without_joining_separate_parts(self):
        line = ((-10,12),(100,12))
        self.assertEqual(clip_segment(*line, (0,0,50,50)), ((0,12),(50,12)))
        self.assertEqual(clip_segment(*line, (50,0,100,50)), ((50,12),(100,12)))
        self.assertIsNone(clip_segment((-10,60),(100,60),(0,0,100,50)))

    def test_compile_flags_cross_layer_conflict_and_does_not_invent_ids(self):
        d = self.dir
        layer(d/"parks.json", feature(1, [rect(0,0,100,100)]))
        layer(d/"pavement.json", feature(2, [rect(40,0,60,100)]))
        layer(d/"buildings.json", feature(3, [rect(5,10,24,35)]))
        layer(d/"water.json", feature(4, [rect(25,10,35,35)]))
        layer(d/"paths.json", feature(5, [rect(10,40,90,45)], Type="Path"))
        layer(d/"zoning.json", feature(6,[rect(0,0,52,100)],ZONE_LABEL="R"),
              feature(7,[rect(51,0,100,100)],ZONE_LABEL="C"))
        layer(d/"trees.json",feature(8,point=(52,55)),feature(9,point=(84,55)),kind="esriGeometryPoint")
        Image.new("RGB",(100,100),(70,116,53)).save(d/"aerial.jpg")
        out, image = compile_site(d,self.grid)
        self.assertEqual(out["readiness"],"review_only")
        self.assertEqual(image.size, (100,100))
        self.assertGreater(out["areas_m2"]["path_surface_conflict"],0)
        self.assertGreater(out["areas_m2"]["zone_overlap"],0)
        self.assertGreater(out["areas_m2"]["foliage_candidate"],0)
        self.assertEqual([(x["id"],x["review"]) for x in out["inventory_trees"]],
                         [(8,"surface_conflict"),(9,"inventory")])
        self.assertEqual(out,compile_site(d,self.grid)[0])
        Image.new("RGB",(100,100),(135,135,135)).save(d/"aerial.jpg")
        cleared = compile_site(d,self.grid)[0]
        self.assertEqual(cleared["areas_m2"]["foliage_candidate"],0)
        Image.new("RGB",(100,100),(140,75,55)).save(d/"cir.jpg")
        infrared = compile_site(d,self.grid)[0]
        self.assertIn("aerial_cir",infrared["sha256"])
        self.assertEqual(infrared["areas_m2"]["foliage_candidate"],out["areas_m2"]["foliage_candidate"])


if __name__ == "__main__":
    unittest.main()
