#!/usr/bin/env python3
"""Analyze winner lock-in, comeback depth, and average progression from Standard sim artifacts."""
import argparse
import collections
import glob
import gzip
import json
import math
import statistics
from pathlib import Path


def threat(sample):
    """Shared sim flow score for compact [DMG, HP, SHD, bodies, ATK stance, face HP]."""
    return 2 * sample[0] + sample[1] + sample[2] + 3 * sample[3] + .5 * sample[5]


def percentile(values, fraction):
    values = sorted(values)
    if not values:
        return 0
    return values[round(fraction * (len(values) - 1))]


def wilson(wins, total):
    if not total:
        return [0, 0]
    z = 1.959964
    p = wins / total
    d = 1 + z * z / total
    c = (p + z * z / (2 * total)) / d
    m = z * math.sqrt(p * (1 - p) / total + z * z / (4 * total * total)) / d
    return [round(100 * (c - m), 2), round(100 * (c + m), 2)]


def leaf_mean(turns, side, turn, path):
    value = turns.get(side, {}).get(str(turn), {})
    for key in path.split("."):
        value = value.get(key, {})
    return value.get("sum", 0) / value.get("n", 1) if value else 0


def combined_leaf_mean(turns, turn, path):
    """Mean over both seats, weighting sparse active-side-only metrics by their actual n."""
    total = samples = 0
    for side in ("p1", "p2"):
        value = turns.get(side, {}).get(str(turn), {})
        for key in path.split("."):
            value = value.get(key, {})
        if value:
            total += value.get("sum", 0)
            samples += value.get("n", 0)
    return total / samples if samples else 0


def merge_tree(target, source):
    for key, value in source.items():
        if isinstance(value, dict):
            merge_tree(target.setdefault(key, {}), value)
        elif isinstance(value, (int, float)) and not isinstance(value, bool):
            target[key] = target.get(key, 0) + value


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("logs", help="quoted glob for matches.s*.jsonl")
    parser.add_argument("--results", required=True, help="quoted glob for results_*.json")
    parser.add_argument("--out", required=True)
    args = parser.parse_args()

    log_paths = sorted(glob.glob(args.logs))
    result_paths = sorted(glob.glob(args.results))
    if not log_paths or not result_paths:
        raise SystemExit("progression analysis: logs or result shards not found")

    durations = []
    final_leads = []
    final_lead_lags = []
    lead_changes = []
    deficit_counts = collections.Counter()
    turn_lock = collections.defaultdict(collections.Counter)
    window_margin = collections.defaultdict(collections.Counter)
    winner_decks = collections.defaultdict(collections.Counter)
    total = timeouts = 0

    def margin_band(value):
        if value < 5: return "0-4"
        if value < 10: return "5-9"
        if value < 25: return "10-24"
        if value < 50: return "25-49"
        return "50+"

    def turn_window(turn):
        if turn <= 5: return "1-5"
        if turn <= 9: return "6-9"
        if turn <= 14: return "10-14"
        if turn <= 20: return "15-20"
        return "21+"

    for path in log_paths:
        opener = gzip.open if path.endswith(".gz") else open
        with opener(path, "rt", encoding="utf-8") as handle:
            for line in handle:
                row = json.loads(line)
                total += 1
                if row.get("timeout"):
                    timeouts += 1
                    continue
                won = bool(row["won"])
                turns = int(row["turns"])
                durations.append(turns)
                flow = row["flow"]
                final_turn = int(flow.get("final_lead_turn", flow.get("decisive_idx", 0) + 1))
                final_leads.append(final_turn)
                final_lead_lags.append(max(0, turns - final_turn))
                lead_changes.append(int(flow["lead_changes"]))
                tl1, tl2 = row["tl1"], row["tl2"]
                # The last timeline entry is the closing sample at the same turn, not another turn.
                samples = max(0, min(len(tl1), len(tl2)) - 1)
                max_deficit = 0
                for index in range(samples):
                    turn = index + 1
                    diff = threat(tl1[index]) - threat(tl2[index])
                    winner_advantage = diff if won else -diff
                    max_deficit = max(max_deficit, -winner_advantage)
                    stats = turn_lock[turn]
                    stats["alive"] += 1
                    if diff == 0:
                        stats["ties"] += 1
                        continue
                    correct = (diff > 0) == won
                    stats["leaders"] += 1
                    stats["leader_wins"] += int(correct)
                    key = (turn_window(turn), margin_band(abs(diff)))
                    window_margin[key]["n"] += 1
                    window_margin[key]["leader_wins"] += int(correct)
                for threshold in (0, 5, 10, 25, 50):
                    deficit_counts[str(threshold)] += int(max_deficit > threshold if threshold == 0 else max_deficit >= threshold)
                winner = row["p1"] if won else row["p2"]
                winner_decks[winner]["wins"] += 1
                winner_decks[winner]["comebacks_25"] += int(max_deficit >= 25)

    lock_rows = []
    for turn, stats in sorted(turn_lock.items()):
        leaders = stats["leaders"]
        rate = stats["leader_wins"] / leaders if leaders else 0
        lock_rows.append({"turn": turn, "alive": stats["alive"], "ties": stats["ties"],
                          "leaders": leaders, "leader_wins": stats["leader_wins"],
                          "leader_win_pct": round(100 * rate, 2),
                          "leader_loss_pct": round(100 * (1 - rate), 2) if leaders else 0,
                          "ci": wilson(stats["leader_wins"], leaders)})

    sustained = {}
    populated = [row for row in lock_rows if row["leaders"] >= 1000]
    for threshold in (.75, .90, .95, .99):
        found = None
        for index, row in enumerate(populated):
            window = populated[index:index + 3]
            if len(window) == 3 and all(x["leader_win_pct"] >= 100 * threshold for x in window):
                found = row["turn"]
                break
        sustained[str(threshold)] = found

    margins = []
    for (window, band), stats in sorted(window_margin.items()):
        margins.append({"turns": window, "margin": band, "samples": stats["n"],
                        "leader_win_pct": round(100 * stats["leader_wins"] / stats["n"], 2),
                        "ci": wilson(stats["leader_wins"], stats["n"])})

    turn_telemetry = {"p1": {}, "p2": {}}
    for path in result_paths:
        opener = gzip.open if path.endswith(".gz") else open
        with opener(path, "rt", encoding="utf-8") as handle:
            shard = json.load(handle)
        for side in ("p1", "p2"):
            merge_tree(turn_telemetry[side], shard.get("turn_telemetry", {}).get(side, {}))
    progression = []
    for turn in (1, 3, 5, 7, 10, 15, 20, 25, 30):
        if str(turn) not in turn_telemetry["p1"]:
            continue
        row = {"turn": turn, "matches_alive": int(turn_telemetry["p1"][str(turn)]["survivors"])}
        for metric in ("face_hp", "board_dmg", "board_hp", "board_shd", "board_spd", "bodies",
                       "deck_size", "cards_played_cumulative", "damage_dealt_cumulative",
                       "sp_banked", "sp_available", "sp_received_cumulative"):
            row[metric] = round(combined_leaf_mean(turn_telemetry, turn, metric), 2)
        for family in ("current_pips", "pips_given", "pips_received"):
            row[family] = round(sum(statistics.mean(
                leaf_mean(turn_telemetry, side, turn, f"{family}.{element}")
                for side in ("p1", "p2")) for element in ("0", "1", "2", "3", "7", "8", "9")), 2)
        progression.append(row)

    decided = total - timeouts
    output = {
        "meta": {"matches": total, "decided": decided, "timeouts": timeouts,
                 "log_shards": len(log_paths), "result_shards": len(result_paths)},
        "duration": {"mean": round(statistics.mean(durations), 2),
                     "median": percentile(durations, .5), "p10": percentile(durations, .1),
                     "p90": percentile(durations, .9)},
        "final_lead": {"mean": round(statistics.mean(final_leads), 2),
                       "median": percentile(final_leads, .5), "p10": percentile(final_leads, .1),
                       "p90": percentile(final_leads, .9),
                       "before_turn_10_pct": round(100 * sum(x < 10 for x in final_leads) / decided, 2),
                       "mean_turns_before_end": round(statistics.mean(final_lead_lags), 2),
                       "median_turns_before_end": percentile(final_lead_lags, .5)},
        "comebacks": {"rates": {threshold: round(100 * count / decided, 2)
                                  for threshold, count in deficit_counts.items()},
                      "lead_changes_mean": round(statistics.mean(lead_changes), 2),
                      "no_lead_change_pct": round(100 * sum(x == 0 for x in lead_changes) / decided, 2),
                      "three_plus_lead_changes_pct": round(100 * sum(x >= 3 for x in lead_changes) / decided, 2),
                      "five_plus_lead_changes_pct": round(100 * sum(x >= 5 for x in lead_changes) / decided, 2)},
        "leader_lock_by_turn": lock_rows,
        "sustained_point_threshold_turns": sustained,
        "leader_accuracy_by_turn_window_and_margin": margins,
        "average_progression_survivors_only": progression,
        "winner_deck_comeback_rates": sorted([
            {"deck": deck, "wins": stats["wins"],
             "comeback_25_pct": round(100 * stats["comebacks_25"] / stats["wins"], 2)}
            for deck, stats in winner_decks.items()], key=lambda row: -row["comeback_25_pct"]),
    }
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    Path(args.out).write_text(json.dumps(output, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(output, indent=2))


if __name__ == "__main__":
    main()
