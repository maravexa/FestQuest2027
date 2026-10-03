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
from build_balance_report import (_rebucket_histogram_rows, adaptive_win_distribution,
                                  binned_matchup_distribution, deck_guild_counterplay,
                                  decorate_card, turn_band_series)


class ElementalCardReportTests(unittest.TestCase):
    def test_wolf_report_uses_authored_scraphunter_amount(self):
        from build_report_data import parse_card
        path = Path(__file__).resolve().parents[2] / "shared/data/cards/s25/trashfighters/tf_armored_wolf.tres"
        wolf = decorate_card(parse_card(path), "")
        passive = next(a for a in wolf["display_abilities"] if a["name"] == "Scraphunter")
        self.assertEqual(passive["keyword"], "OVERSHIELD_ON_KILL")
        self.assertEqual(passive["keyword_value"], 2)
        self.assertEqual(passive["desc"], "+2 OverSHD per kill")

    def test_luna_and_staff_report_the_runtime_percentages(self):
        from build_report_data import parse_card
        root = Path(__file__).resolve().parents[2] / "shared/data/cards/s25/mages_guild"
        luna = decorate_card(parse_card(root / "mg_luna_starpaw.tres"), "")
        bite = next(a for a in luna["display_abilities"] if a["name"] == "Hex Bite")
        self.assertEqual(bite["proc_chance"], 150)
        self.assertEqual(bite["proc_pips"], [100, 50])
        for name in ("flame", "frost", "storm"):
            staff = decorate_card(parse_card(root / f"mg_{name}_staff.tres"), "")
            self.assertEqual(staff["display_abilities"][0]["elemental_chance_bonus"], 150)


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


class AdaptiveDistributionTests(unittest.TestCase):
    def test_deck_bins_focus_on_observed_range_and_keep_members(self):
        rows = [{"name": f"Deck {index}", "page": f"{index}.html", "win": win}
                for index, win in enumerate((47.2, 48.1, 49.9, 52.4, 53.8))]

        bins = adaptive_win_distribution(rows)

        self.assertLess(len(bins), 10)
        self.assertGreaterEqual(bins[0]["start"], 40)
        self.assertEqual(sum(bucket["count"] for bucket in bins), len(rows))
        self.assertCountEqual([deck["name"] for bucket in bins for deck in bucket["decks"]],
                              [row["name"] for row in rows])

    def test_matchup_bins_exclude_empty_extremes_and_keep_every_record(self):
        rows = [{"win": win, "mean_turns": turns}
                for win, turns in ((42.0, 20), (48.0, 18), (51.0, 17), (58.0, 16))]

        bins = binned_matchup_distribution(rows)

        self.assertGreaterEqual(float(bins[0]["label"].split("–")[0]), 40)
        self.assertEqual(sum(bucket["value"] for bucket in bins), len(rows))

    def test_dense_numeric_histogram_rebins_without_losing_observations(self):
        rows = [{"label": str(value), "value": value + 1, "color": "#fff"}
                for value in range(50)]

        bins = _rebucket_histogram_rows(rows)

        self.assertLess(len(bins), len(rows))
        self.assertEqual(sum(bucket["value"] for bucket in bins),
                         sum(row["value"] for row in rows))


class CounterplayMatrixTests(unittest.TestCase):
    def test_decks_are_clustered_by_guild_and_weighted_against_opponent_guilds(self):
        guilds = [
            {"name": "Imperial Legion", "color": "#f00", "contrast": "#000",
             "shadow": False, "page": "guilds/il.html"},
            {"name": "Mages Guild", "color": "#00f", "contrast": "#fff",
             "shadow": False, "page": "guilds/mg.html"},
        ]
        decks = [
            {"name": "A", "guild": "Imperial Legion", "page": "decks/a.html"},
            {"name": "B", "guild": "Mages Guild", "page": "decks/b.html"},
            {"name": "C", "guild": "Mages Guild", "page": "decks/c.html"},
        ]
        matchups = [
            {"deck": "A", "opponent": "A", "wins": 5, "decided": 10, "win": 50},
            {"deck": "A", "opponent": "B", "wins": 8, "decided": 10, "win": 80},
            {"deck": "A", "opponent": "C", "wins": 10, "decided": 20, "win": 50},
        ]

        rows = deck_guild_counterplay(matchups, decks, guilds)
        mage = next(row for row in rows if row["opponent_guild"] == "Mages Guild")

        self.assertEqual(mage["group"], "Imperial Legion")
        self.assertEqual(mage["games"], 30)
        self.assertEqual(mage["value"], 60)
        self.assertEqual(mage["opponent_color"], "#00f")


class CardPresentationTests(unittest.TestCase):
    def test_ability_sections_include_elements_and_colored_modifiers(self):
        card = {"id": "missing-art", "cls": "ICON", "abilities": [
            {"slot": "ATTACK", "name": "Strike", "desc": "+2 DMG", "keyword": "",
             "damage_modifier": 2, "shield_modifier": 0, "speed_modifier": 0,
             "health_modifier": 0, "element": 0},
            {"slot": "DEFENSE", "name": "Brace", "desc": "+1 SHD", "keyword": "",
             "damage_modifier": 0, "shield_modifier": 1, "speed_modifier": 0,
             "health_modifier": 0, "element": 2},
            {"slot": "PASSIVE", "name": "Ready", "desc": "+1 SP", "keyword": "",
             "damage_modifier": 0, "shield_modifier": 0, "speed_modifier": 0,
             "health_modifier": 0, "element": 5},
        ]}

        abilities = decorate_card(card, "../../")["display_abilities"]

        self.assertEqual((abilities[0]["element_name"], abilities[0]["element_color"]),
                         ("Fire", "#ff4d00"))
        self.assertEqual(abilities[0]["modifiers"][0]["label"], "DMG")
        self.assertEqual(abilities[1]["modifiers"][0]["color"], "#4488ff")
        self.assertEqual(abilities[2]["slot"], "PASSIVE")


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
