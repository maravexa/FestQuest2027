"""Local tests for the authoring-only regional elevation bake."""
import base64
import gzip
from io import BytesIO
import json
import math
import struct
import unittest

from PIL import Image, TiffImagePlugin

from build_festquest_region_tiles import (
    E0, ITEM_CRS, N0, SAMPLES, STEP, STRIDE, TILE, Window, check_source_url,
    check_seams, compare_legacy, decode_tiff, encode_pack, split_cells,
)


def tiff(values, size, nodata=None, window=None, epsg=ITEM_CRS, x_offset=0):
    image = Image.new("F", size)
    image.putdata(values)
    tags = TiffImagePlugin.ImageFileDirectory_v2()
    if nodata is not None:
        tags[42113] = str(nodata)
    if window is not None:
        west, _, _, north = window.raster_bbox
        tags[33550] = (float(STEP), float(STEP), 0.0)
        tags[33922] = (0.0, 0.0, 0.0, west + x_offset, north, 0.0)
        tags[34735] = (1, 1, 0, 2, 1025, 0, 1, 1, 3072, 0, 1, epsg)
    output = BytesIO()
    image.save(output, format="TIFF", tiffinfo=tags)
    return output.getvalue()


class RegionTileProof(unittest.TestCase):
    def setUp(self):
        self.window = Window(-1, -1, 0, 0)
        width, height = self.window.size
        self.values = [100 + z / 10 + x / 100 for z in range(height) for x in range(width)]
        self.cells = split_cells(self.window, self.values)

    def test_bounds_align_pixel_centers_and_old_grid(self):
        west, south, east, north = self.window.raster_bbox
        w, h = self.window.size
        self.assertEqual((west + STEP / 2, north - STEP / 2), (E0 - TILE, N0 + TILE))
        self.assertEqual((east - STEP / 2, south + STEP / 2), (E0 + TILE, N0 - TILE))
        self.assertEqual((east - west, north - south), (w * STEP, h * STEP))
        with self.assertRaisesRegex(ValueError, "at most"):
            Window(0, 0, 5, 5)

    def test_east_south_seams_equal_and_bad_seam_detected(self):
        self.assertEqual(check_seams(self.cells), {"neighbor_edges": 4, "max_difference_cm": 0})
        self.assertEqual(self.cells[(-1, -1)][-1], self.cells[(0, 0)][0])
        right = self.cells[(0, 0)]
        self.cells[(0, 0)] = (right[0] + 3, *right[1:])
        self.assertEqual(check_seams(self.cells)["max_difference_cm"], 30)

    def test_embedded_extent_crs_and_source_host_verified(self):
        size = self.window.size
        good = tiff(self.values, size, window=self.window)
        self.assertEqual(len(decode_tiff(good, size, self.window)), len(self.values))
        with self.assertRaisesRegex(ValueError, "host"):
            check_source_url("https://example.org/fake.tif")
        with self.assertRaisesRegex(ValueError, "CRS"):
            decode_tiff(tiff(self.values, size, window=self.window, epsg=4326), size, self.window)
        with self.assertRaisesRegex(ValueError, "lattice"):
            decode_tiff(tiff(self.values, size, window=self.window, x_offset=0.03), size, self.window)

    def test_rejects_declared_finite_nodata_and_nonfinite_values(self):
        self.assertEqual(decode_tiff(tiff([123.5] * 6, (3, 2)), (3, 2)), (123.5,) * 6)
        for marker in (-32767.0, 123.5, 123.1, math.nan):
            data = tiff([100] * 5 + [marker], (3, 2), nodata=marker)
            with self.assertRaisesRegex(ValueError, "NoData"):
                decode_tiff(data, (3, 2))

    def test_same_samples_and_provenance_encode_identically(self):
        first = encode_pack(self.cells, {"fixture": 1})
        reverse = encode_pack(dict(reversed(list(self.cells.items()))), {"fixture": 1})
        self.assertEqual(first, reverse)
        pack = json.loads(gzip.decompress(first))
        self.assertEqual(pack["samples_per_axis"], SAMPLES)
        self.assertEqual(len(base64.b64decode(pack["cells"]["-1,-1"])), SAMPLES ** 2 * 2)

    def test_canonical_legacy_grid_comparison_deduplicates_vertices(self):
        width, height = self.window.size
        raw = struct.pack(f"<{len(self.values)}h", *(round(v * 10) for v in self.values))
        pack = {"format": 1, "epsg": ITEM_CRS, "origin": [E0, N0], "step": STEP,
                "tile": TILE, "dx": TILE, "dz": TILE, "width": width, "height": height,
                "heights": base64.b64encode(raw).decode()}
        legacy = gzip.compress(json.dumps(pack).encode(), mtime=0)
        report = compare_legacy(self.cells, legacy)
        self.assertEqual(report["shared_vertices"], (2 * STRIDE + 1) ** 2)
        self.assertEqual(report["exact_vertices"], report["shared_vertices"])
        self.assertEqual(report["max_difference_cm"], 0)
        self.assertEqual(report["boundary_vertices"], 8 * STRIDE)
        self.assertEqual(report["boundary_max_difference_cm"], 0)
        altered = list(self.cells[(-1, -1)])
        altered[0] += 2
        self.cells[(-1, -1)] = altered
        self.assertEqual(compare_legacy(self.cells, legacy)["max_difference_cm"], 20)


if __name__ == "__main__":
    unittest.main()
