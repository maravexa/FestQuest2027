import unittest

import numpy as np
from PIL import Image

from render_rochester_i490_witness_strips import E0, N0, road_frame, render


class GeoregistrationTests(unittest.TestCase):
    def fixture(self, reverse=False):
        a, b = "0,0,0", "10000,0,0"
        if reverse:
            a, b = b, a
        direction = "westbound" if reverse else "eastbound"
        arc = {"a": a, "b": b, "s0_m": 0, "s1_m": 100}
        ledger = {"chains": {"route": {"class": "mainline", "arcs": ["arc"], "direction": direction}},
                  "arcs": {"arc": arc}}
        req = {"chain": "route", "arc": "arc", "station_m": 50, "direction": direction,
               "utm_anchor_m": [E0 + 50, N0], "request_extent_utm_m": [E0-270, N0-320, E0+370, N0+320]}
        info = {"extent": {"spatialReference": {"wkid": 26918}, "xmin": E0-270, "ymin": N0-320,
                           "xmax": E0+370, "ymax": N0+320}, "width": 2048, "height": 2048}
        return ledger, req, info

    def test_driver_right_and_forward_are_travel_relative(self):
        for reverse in (False, True):
            ledger, req, _ = self.fixture(reverse)
            stations, offsets, utm, valid = road_frame(ledger, req)
            m = len(stations) // 2
            n = len(offsets) // 2
            self.assertTrue(valid[m])
            self.assertFalse(valid[0])
            self.assertFalse(valid[-1])
            self.assertAlmostEqual(utm[n, m+1, 0] - utm[n, m, 0], -.3125 if reverse else .3125)
            self.assertAlmostEqual(utm[n+1, m, 1] - utm[n, m, 1], .3125 if reverse else -.3125)

    def test_raster_north_and_south_can_not_swap(self):
        ledger, req, info = self.fixture()
        data = np.zeros((2048, 2048, 3), dtype=np.uint8)
        data[:1024, :, :] = (255, 0, 0)
        data[1024:, :, :] = (0, 0, 255)
        img, record = render(ledger, req, info, Image.fromarray(data))
        m, n = img.width//2, img.height//2
        self.assertEqual((255, 0, 0, 255), img.getpixel((m, n-3)))
        self.assertEqual((0, 0, 255, 255), img.getpixel((m, n+3)))
        self.assertEqual(0, img.getpixel((0, n))[3])
        self.assertFalse(record["default_authority"])

    def test_stale_chain_anchor_and_projection_are_fatal(self):
        ledger, req, info = self.fixture()
        req["utm_anchor_m"][0] += 1
        with self.assertRaisesRegex(ValueError, "anchor disagree"):
            road_frame(ledger, req)
        info["extent"]["spatialReference"]["wkid"] = 4326
        with self.assertRaisesRegex(ValueError, "projection"):
            render(ledger, req, info, Image.new("RGB", (2048, 2048)))


if __name__ == "__main__":
    unittest.main()
