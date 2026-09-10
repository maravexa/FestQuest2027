#!/usr/bin/env python3
"""Narrow regression checks for telemetry analysis/report transformations."""
import json
import gzip
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from analyze_keywords import carrier_exposure_from_shards, fresh, summarize
from build_balance_report import turn_band_series


class TurnBandSeriesTests(unittest.TestCase):
    def test_moment_only_deck_series_is_retained_without_claiming_percentiles(self):
        telemetry = {"deck": {"4": {
            "survivors": 4,
            "face_hp": {"n": 4, "sum": 72, "sum_sq": 1320},
            "keyword_carriers_active": {
                "DODGE": {"n": 2, "sum": 3, "sum_sq": 5},
            },
        }}}

        series = {row["metric"]: row for row in turn_band_series(telemetry)}

        face = series["face_hp"]["sides"]["deck"][0]
        self.assertEqual(face["mean"], 18)
        self.assertFalse(face["has_percentiles"])
        self.assertEqual((face["p10"], face["p50"], face["p90"]), (18, 18, 18))
        dodge = series["keyword_carriers_active.DODGE"]["sides"]["deck"][0]
        self.assertEqual(dodge["n"], 4)
        self.assertEqual(dodge["mean"], 0.75)

    def test_histogram_series_keeps_percentile_bands(self):
        telemetry = {"p1": {"1": {
            "survivors": 3,
            "face_hp": {"n": 3, "sum": 50, "sum_sq": 900,
                        "hist": {"10": 1, "20": 2}},
        }}}

        point = turn_band_series(telemetry)[0]["sides"]["p1"][0]

        self.assertTrue(point["has_percentiles"])
        self.assertEqual((point["p10"], point["p50"], point["p90"]), (10, 20, 20))


class KeywordCarrierTests(unittest.TestCase):
    def test_result_moments_expose_keywords_that_never_fire(self):
        shard = {
            "pairs": [{
                "player_index": 0, "opponent_index": 1,
                "player_deck": "Alpha", "opponent_deck": "Beta",
            }],
            "turn_telemetry": {
                "p1": {"1": {"keyword_carriers_active": {
                    "DODGE": {"n": 2, "sum": 3, "sum_sq": 5, "hist": {"1": 1, "2": 1}},
                }}},
                "p2": {"1": {"keyword_carriers_active": {
                    "DODGE": {"n": 1, "sum": 1, "sum_sq": 1, "hist": {"1": 1}},
                }}},
            },
            "deck_turn_telemetry": {
                "0": {"1": {"keyword_carriers_active": {
                    "DODGE": {"n": 2, "sum": 3, "sum_sq": 5},
                }}},
                "1": {"1": {"keyword_carriers_active": {
                    "DODGE": {"n": 1, "sum": 1, "sum_sq": 1},
                }}},
            },
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "results_0.json"
            path.write_text(json.dumps(shard), encoding="utf-8")

            global_counts, deck_counts = carrier_exposure_from_shards([path])

        self.assertEqual(global_counts["DODGE"], 4)
        self.assertEqual(deck_counts["Alpha"]["DODGE"], 3)
        self.assertEqual(deck_counts["Beta"]["DODGE"], 1)

    def test_carrier_rate_uses_all_match_fires(self):
        stats = fresh()
        stats.update({"carrier_turns": 10, "fires": 3, "fires_all_matches": 5})
        row = summarize("DODGE", stats)
        self.assertEqual(row["fires"], 3)
        self.assertEqual(row["fires_all_matches"], 5)
        self.assertEqual(row["fires_per_100_carrier_turns"], 50)

    def test_compressed_result_shards_are_supported(self):
        shard = {"pairs": [], "turn_telemetry": {"p1": {"1": {
            "keyword_carriers_active": {
                "DODGE": {"n": 1, "sum": 2, "sum_sq": 4, "hist": {"2": 1}},
            },
        }}}, "deck_turn_telemetry": {}}
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "shard-00000.json.gz"
            with gzip.open(path, "wt", encoding="utf-8") as handle:
                json.dump(shard, handle)
            global_counts, _ = carrier_exposure_from_shards([path])
        self.assertEqual(global_counts["DODGE"], 2)


if __name__ == "__main__":
    unittest.main()
