#!/usr/bin/env python3
"""Outcome-oriented analysis of turn-stamped keyword fires in Standard match logs.

This is descriptive telemetry, not a causal estimator: decks, game length, survival, and keyword
opportunity are all confounders. Use the output to nominate controlled sim experiments.
"""
import argparse
import collections
import glob
import gzip
import json
import statistics
from pathlib import Path


THRESHOLDS = (1, 2, 3, 5, 10)


def pct(numerator, denominator):
    return round(100 * numerator / denominator, 2) if denominator else 0


def median(values):
    return round(statistics.median(values), 2) if values else None


def fresh():
    return {
        "side_samples": 0, "winning_sides": 0, "fires": 0, "fires_all_matches": 0,
        "sides_with_fire": 0,
        "carrier_turns": 0,
        "winning_sides_with_fire": 0, "fires_on_winners": 0, "fires_on_losers": 0,
        "fires_before_final_lead": 0, "fires_after_final_lead": 0,
        "first_turns": [], "thresholds": collections.defaultdict(lambda: {
            "sides_reaching": 0, "winning_sides": 0, "turns_reached": []}),
    }


def summarize(keyword, stats):
    fired = stats["sides_with_fire"]
    no_fire = stats["side_samples"] - fired
    wins_without = stats["winning_sides"] - stats["winning_sides_with_fire"]
    total_windowed = stats["fires_before_final_lead"] + stats["fires_after_final_lead"]
    return {
        "keyword": keyword,
        "side_samples": stats["side_samples"],
        "fires": stats["fires"],
        "carrier_turns": stats["carrier_turns"],
        "carrier_exposed": stats["carrier_turns"] > 0,
        "fires_all_matches": stats["fires_all_matches"],
        "fires_per_100_carrier_turns": pct(stats["fires_all_matches"], stats["carrier_turns"]),
        "sides_with_fire": fired,
        "side_fire_pct": pct(fired, stats["side_samples"]),
        "win_pct_when_fired": pct(stats["winning_sides_with_fire"], fired),
        "win_pct_when_not_fired": pct(wins_without, no_fire),
        "winner_to_loser_fire_ratio": round(
            stats["fires_on_winners"] / stats["fires_on_losers"], 3
        ) if stats["fires_on_losers"] else None,
        "fires_on_winners": stats["fires_on_winners"],
        "fires_on_losers": stats["fires_on_losers"],
        "median_first_fire_turn": median(stats["first_turns"]),
        "fires_by_final_lead_pct": pct(stats["fires_before_final_lead"], total_windowed),
        "thresholds": [{
            "count": threshold,
            "sides_reaching": row["sides_reaching"],
            "win_pct": pct(row["winning_sides"], row["sides_reaching"]),
            "median_turn_reached": median(row["turns_reached"]),
        } for threshold in THRESHOLDS if (row := stats["thresholds"][threshold])["sides_reaching"]],
    }


def _carrier_sums(turns):
    """Return active-carrier sample totals from one side/deck's moment tree."""
    totals = collections.Counter()
    for values in turns.values():
        if not isinstance(values, dict):
            continue
        for keyword, moment in values.get("keyword_carriers_active", {}).items():
            if isinstance(moment, dict):
                totals[str(keyword)] += int(round(float(moment.get("sum", 0))))
    return totals


def _open_text(path):
    return gzip.open(path, "rt", encoding="utf-8") if str(path).endswith(".gz") \
        else open(path, encoding="utf-8")


def carrier_exposure_from_shards(paths):
    """Inventory keyword opportunities, including carriers whose keyword never fired."""
    global_totals = collections.Counter()
    deck_totals = collections.defaultdict(collections.Counter)
    for path in paths:
        with _open_text(path) as handle:
            blob = json.load(handle)
        names = {}
        for pair in blob.get("pairs", []):
            names[str(pair["player_index"])] = pair["player_deck"]
            names[str(pair["opponent_index"])] = pair["opponent_deck"]
        for turns in blob.get("turn_telemetry", {}).values():
            global_totals.update(_carrier_sums(turns))
        for deck_index, turns in blob.get("deck_turn_telemetry", {}).items():
            deck_name = names.get(str(deck_index), str(deck_index))
            deck_totals[deck_name].update(_carrier_sums(turns))
    return global_totals, deck_totals


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("logs", help="quoted glob for matches.s*.jsonl")
    parser.add_argument(
        "--results",
        help="quoted glob for matching audit-profile result shards; defaults to results_*.json beside logs",
    )
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    paths = sorted(glob.glob(args.logs))
    if not paths:
        raise SystemExit("keyword analysis: no match logs found")
    if args.results:
        result_paths = sorted(glob.glob(args.results))
        if not result_paths:
            raise SystemExit("keyword analysis: --results matched no result shards")
    else:
        result_paths = sorted({str(path) for log_path in paths
                               for path in Path(log_path).parent.glob("results_*.json")})
        if not result_paths:
            result_paths = sorted({str(path) for log_path in paths
                                   for path in Path(log_path).parent.glob("shard-*.json.gz")})

    global_stats = collections.defaultdict(fresh)
    deck_stats = collections.defaultdict(lambda: collections.defaultdict(fresh))
    deck_totals = collections.defaultdict(lambda: {"sides": 0, "wins": 0})
    matches = decided = timeouts = 0

    for path in paths:
        with _open_text(path) as handle:
            for line in handle:
                row = json.loads(line)
                matches += 1
                for side, deck in ((1, row["p1"]), (0, row["p2"])):
                    counts = row["k1"] if side == 1 else row["k2"]
                    for keyword, count_value in counts.items():
                        count = int(count_value)
                        if count > 0:
                            global_stats[keyword]["fires_all_matches"] += count
                            deck_stats[deck][keyword]["fires_all_matches"] += count
                if row.get("timeout"):
                    timeouts += 1
                    continue
                decided += 1
                p1_won = bool(row["won"])
                final_lead = int(row.get("flow", {}).get("final_lead_turn", row["turns"]))
                events_by_side = {1: collections.defaultdict(list), 0: collections.defaultdict(list)}
                for event in row.get("kf", []):
                    turn, side, keyword = int(event[0]), int(event[1]), str(event[2])
                    events_by_side[side][keyword].append(turn)

                for side, deck, won in ((1, row["p1"], p1_won), (0, row["p2"], not p1_won)):
                    counts = row["k1"] if side == 1 else row["k2"]
                    deck_totals[deck]["sides"] += 1
                    deck_totals[deck]["wins"] += int(won)
                    for keyword, count_value in counts.items():
                        count = int(count_value)
                        if count <= 0:
                            continue
                        turns = sorted(events_by_side[side].get(keyword, []))
                        for stats in (global_stats[keyword], deck_stats[deck][keyword]):
                            stats["fires"] += count
                            stats["sides_with_fire"] += 1
                            stats["winning_sides_with_fire"] += int(won)
                            stats["fires_on_winners" if won else "fires_on_losers"] += count
                            stats["fires_before_final_lead"] += sum(t <= final_lead for t in turns)
                            stats["fires_after_final_lead"] += sum(t > final_lead for t in turns)
                            if turns:
                                stats["first_turns"].append(turns[0])
                            for threshold in THRESHOLDS:
                                if len(turns) >= threshold:
                                    threshold_stats = stats["thresholds"][threshold]
                                    threshold_stats["sides_reaching"] += 1
                                    threshold_stats["winning_sides"] += int(won)
                                    threshold_stats["turns_reached"].append(turns[threshold - 1])

    carrier_totals, deck_carriers = carrier_exposure_from_shards(result_paths)
    for keyword, count in carrier_totals.items():
        global_stats[keyword]["carrier_turns"] = count
    for deck, carriers in deck_carriers.items():
        for keyword, count in carriers.items():
            deck_stats[deck][keyword]["carrier_turns"] = count

    for stats in global_stats.values():
        stats["side_samples"] = 2 * decided
        stats["winning_sides"] = decided
    for deck, keywords in deck_stats.items():
        for stats in keywords.values():
            stats["side_samples"] = deck_totals[deck]["sides"]
            stats["winning_sides"] = deck_totals[deck]["wins"]

    globals_out = sorted(
        (summarize(keyword, stats) for keyword, stats in global_stats.items()),
        key=lambda item: (-item["fires"], item["keyword"]),
    )
    decks_out = {
        deck: sorted(
            (summarize(keyword, stats) for keyword, stats in keywords.items()),
            key=lambda item: (-item["fires"], item["keyword"]),
        )
        for deck, keywords in sorted(deck_stats.items())
    }
    output = {
        "meta": {"matches": matches, "decided": decided, "timeouts": timeouts,
                 "log_shards": len(paths), "result_shards": len(result_paths)},
        "caution": "Associations are descriptive, not causal; control deck, matchup, game length, and opportunity in follow-up experiments.",
        "global_keywords": globals_out,
        "deck_keywords": decks_out,
    }
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(output, indent=2) + "\n", encoding="utf-8")
    zero_fire = sum(row["fires_all_matches"] == 0 and row["carrier_exposed"] for row in globals_out)
    print(f"keyword analysis: {decided:,} decided matches, {len(globals_out)} observed keywords "
          f"({zero_fire} carrier-only) -> {out}")


if __name__ == "__main__":
    main()
