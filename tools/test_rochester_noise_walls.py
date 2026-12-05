"""Deterministic station ownership and corridor clipping without networking."""
from collections import Counter
import json
import math
import unittest

from bake_rochester_noise_walls import BOUNDS, OUT, TILE, clip, dot, sample_run, sub


class NoiseWallInventory(unittest.TestCase):
    def test_two_planes_clip_not_rescale(self):
        a, b = (2100.0, 1270.0), (4000.0, 1117.0)
        left, right = clip(a, b)
        self.assertEqual(a, left)
        self.assertAlmostEqual(0.0, dot(sub(right, BOUNDS[0][0]), BOUNDS[0][1]), places=7)
        self.assertIsNone(clip((4300.0, 1222.0), (4100.0, 1255.0)))

    def test_station_split_does_not_split_or_snap_the_tangent(self):
        frames, length = sample_run([(252.0, 1023.0), (256.0, 1024.0), (258.0, 1029.0)])
        at_cut = [frame for frame in frames if frame[:2] == [256.0, 1024.0]]
        self.assertEqual(1, len(at_cut))
        self.assertGreater(at_cut[0][2], 4.0)
        self.assertAlmostEqual(length, frames[-1][2], places=3)

    def test_production_pack_reconstructs_five_runs_and_welds_all_tile_ports(self):
        pack = json.loads(OUT.read_text())
        self.assertEqual({476, 484}, {int(x) for x in pack["source_records"]})
        self.assertEqual(5, len(pack["corridor_runs"]))
        self.assertEqual(12, len(pack["tiles"]))
        self.assertTrue(pack["model"]["model_inferred"])
        source_starts, source_ends, seams = Counter(), Counter(), Counter()
        length = 0.0
        for cell, runs in pack["tiles"].items():
            for run in runs:
                frames = run["frames"]
                for a, b in zip(frames, frames[1:]):
                    derived = ",".join(str(math.floor((a[axis] + b[axis]) / (2 * TILE))) for axis in range(2))
                    self.assertEqual(cell, derived)
                    self.assertGreater(b[2], a[2])
                    self.assertLessEqual(b[2] - a[2], 4.0001)
                    length += b[2] - a[2]
                if run["terminal_a"]:
                    source_starts[run["id"]] += 1
                else:
                    seams[(run["id"], tuple(frames[0]))] += 1
                if run["terminal_b"]:
                    source_ends[run["id"]] += 1
                else:
                    seams[(run["id"], tuple(frames[-1]))] += 1
        self.assertEqual(source_starts, source_ends)
        self.assertEqual([1] * 5, list(source_starts.values()))
        self.assertEqual({2}, set(seams.values()))
        self.assertAlmostEqual(length, 2606.878, places=2)


if __name__ == "__main__":
    unittest.main()
