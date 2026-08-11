#!/usr/bin/env python3
"""
merge_results.py — folds the sharded sim_matches.gd outputs into one result set and derives the
aggregates the balance report is written from.

Usage:
    python3 tools/tcg_sim/merge_results.py [--out tools/tcg_sim/out/merged.json]
                                           [--glob 'tools/tcg_sim/out/results_*.json']
                                           [--stats tools/tcg_sim/out/deck_stats.json]

Every pair in the sweep is ORDERED (deck i in the player seat vs deck j in the opponent seat), and
both orders are played. A matchup's true win rate therefore combines two rows: i's wins as player
in (i, j) plus i's wins as opponent in (j, i). Doing it that way cancels any first-player or seat
asymmetry rather than assuming there is none.

Win rates are computed over DECIDED games only. The engine ends a match that passes
TCG_MAX_TURNS as "defeat" — an automatic loss for the player seat — so folding timeouts into the
numerator would quietly credit them to the opponent seat. They are reported separately instead.
"""

import argparse
import glob
import json
import math
from collections import defaultdict
from pathlib import Path

Z = 1.959964  # 95%


def wilson(successes: int, n: int) -> tuple:
    """95% Wilson score interval — behaves sensibly at small n and near 0/1, where the normal
    approximation does not."""
    if n <= 0:
        return (0.0, 1.0)
    p = successes / n
    denom = 1.0 + Z * Z / n
    centre = (p + Z * Z / (2 * n)) / denom
    margin = Z * math.sqrt(p * (1 - p) / n + Z * Z / (4 * n * n)) / denom
    return (max(0.0, centre - margin), min(1.0, centre + margin))


def load_shards(pattern: str) -> tuple:
    files = sorted(glob.glob(pattern))
    if not files:
        raise SystemExit(f"merge_results: no shard files matched {pattern}")
    meta, rows = None, []
    for path in files:
        blob = json.load(open(path))
        if meta is None:
            meta = blob["meta"]
        rows.extend(blob["pairs"])
    seen = {r["pair_index"] for r in rows}
    if len(seen) != len(rows):
        raise SystemExit("merge_results: duplicate pair_index across shards — shards overlap")
    meta["shard_files"] = files
    meta["pairs_total"] = len(rows)
    return meta, rows


def accumulate(dst: dict, src: dict) -> None:
    """Recursively sums the numeric leaves of src into dst (mirrors the GDScript accumulator)."""
    for key, value in src.items():
        if isinstance(value, dict):
            accumulate(dst.setdefault(key, {}), value)
        elif isinstance(value, (int, float)):
            dst[key] = dst.get(key, 0) + value


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--glob", default="tools/tcg_sim/out/results_*.json")
    ap.add_argument("--out", default="tools/tcg_sim/out/merged.json")
    ap.add_argument("--stats", default="tools/tcg_sim/out/deck_stats.json")
    args = ap.parse_args()

    meta, rows = load_shards(args.glob)

    names, faction_of = {}, {}
    if Path(args.stats).exists():
        stats_blob = json.load(open(args.stats))
        for idx, deck in enumerate(stats_blob["decks"]):
            names[idx] = deck["deck_name"]
            faction_of[deck["deck_name"]] = deck["faction_name"]
    for row in rows:
        names.setdefault(row["player_index"], row["player_deck"])

    n_decks = max(names) + 1
    by_pair = {(r["player_index"], r["opponent_index"]): r for r in rows}
    missing = [(i, j) for i in range(n_decks) for j in range(n_decks) if (i, j) not in by_pair]
    if missing:
        raise SystemExit(f"merge_results: {len(missing)} ordered pairs missing, e.g. {missing[:5]}")

    # --- Seat-combined matchups -------------------------------------------------------------
    # i's wins = its wins in the player seat of (i, j) + its wins in the opponent seat of (j, i).
    matchups = {}
    for i in range(n_decks):
        for j in range(n_decks):
            if i == j:
                a = by_pair[(i, i)]
                wins, decided = a["player_wins"], a["player_wins"] + a["opponent_wins"]
                timeouts, games, turns = a["timeouts"], a["games"], a["mean_turns"] * a["games"]
            else:
                a, b = by_pair[(i, j)], by_pair[(j, i)]
                wins = a["player_wins"] + b["opponent_wins"]
                decided = (a["player_wins"] + a["opponent_wins"]
                           + b["player_wins"] + b["opponent_wins"])
                timeouts = a["timeouts"] + b["timeouts"]
                games = a["games"] + b["games"]
                turns = a["mean_turns"] * a["games"] + b["mean_turns"] * b["games"]
            lo, hi = wilson(wins, decided)
            matchups[f"{i}:{j}"] = {
                "deck": names[i], "opponent": names[j],
                "wins": wins, "decided": decided, "games": games, "timeouts": timeouts,
                "win_rate": (wins / decided) if decided else 0.0,
                "ci_low": lo, "ci_high": hi,
                "mean_turns": turns / games if games else 0.0,
                # A matchup is only called polarized when the whole interval sits off 50%.
                "polarized": decided > 0 and (lo > 0.5 or hi < 0.5),
            }

    # --- Seat bias --------------------------------------------------------------------------
    # Across every ordered pair, how often does the player seat win? Should be ~50%; a drift means
    # going first (or the seat plumbing) matters and every other number needs that caveat.
    seat_wins = sum(r["player_wins"] for r in rows)
    seat_decided = sum(r["player_wins"] + r["opponent_wins"] for r in rows)
    seat_lo, seat_hi = wilson(seat_wins, seat_decided)

    # --- Per-deck ---------------------------------------------------------------------------
    decks_out = []
    for i in range(n_decks):
        wins = sum(matchups[f"{i}:{j}"]["wins"] for j in range(n_decks) if j != i)
        decided = sum(matchups[f"{i}:{j}"]["decided"] for j in range(n_decks) if j != i)
        lo, hi = wilson(wins, decided)
        totals: dict = {}
        for j in range(n_decks):
            accumulate(totals, by_pair[(i, j)]["stats_totals"])
        decks_out.append({
            "index": i, "deck": names[i], "faction": faction_of.get(names[i], "?"),
            "wins": wins, "decided": decided,
            "win_rate": wins / decided if decided else 0.0,
            "ci_low": lo, "ci_high": hi,
            "mirror_win_rate": matchups[f"{i}:{i}"]["win_rate"],
            "mean_turns": sum(matchups[f"{i}:{j}"]["mean_turns"] for j in range(n_decks)) / n_decks,
            "best": max(((matchups[f"{i}:{j}"]["win_rate"], names[j])
                         for j in range(n_decks) if j != i), default=(0, "")),
            "worst": min(((matchups[f"{i}:{j}"]["win_rate"], names[j])
                          for j in range(n_decks) if j != i), default=(0, "")),
            "player_seat_stats": totals,
        })
    decks_out.sort(key=lambda d: -d["win_rate"])

    # --- Per-faction ------------------------------------------------------------------------
    fac_wins, fac_decided = defaultdict(int), defaultdict(int)
    cross_faction = defaultdict(lambda: [0, 0])  # (attacker faction, defender faction) -> [w, n]
    for i in range(n_decks):
        fi = faction_of.get(names[i], "?")
        for j in range(n_decks):
            if i == j:
                continue
            m = matchups[f"{i}:{j}"]
            fj = faction_of.get(names[j], "?")
            if fi != fj:
                fac_wins[fi] += m["wins"]
                fac_decided[fi] += m["decided"]
            cell = cross_faction[f"{fi}|{fj}"]
            cell[0] += m["wins"]
            cell[1] += m["decided"]

    factions_out = []
    for fac in sorted(fac_decided):
        lo, hi = wilson(fac_wins[fac], fac_decided[fac])
        factions_out.append({
            "faction": fac, "wins": fac_wins[fac], "decided": fac_decided[fac],
            "win_rate": fac_wins[fac] / fac_decided[fac] if fac_decided[fac] else 0.0,
            "ci_low": lo, "ci_high": hi,
        })
    factions_out.sort(key=lambda f: -f["win_rate"])

    fac_matrix = {}
    for key, (w, n) in cross_faction.items():
        lo, hi = wilson(w, n)
        fac_matrix[key] = {"wins": w, "decided": n,
                           "win_rate": w / n if n else 0.0, "ci_low": lo, "ci_high": hi}

    total_games = sum(r["games"] for r in rows)
    total_timeouts = sum(r["timeouts"] for r in rows)
    merged = {
        "meta": {**meta, "total_games": total_games, "total_timeouts": total_timeouts,
                 "timeout_rate": total_timeouts / total_games if total_games else 0.0,
                 "player_seat_win_rate": seat_wins / seat_decided if seat_decided else 0.0,
                 "player_seat_ci": [seat_lo, seat_hi]},
        "deck_names": names,
        "decks": decks_out,
        "factions": factions_out,
        "faction_matrix": fac_matrix,
        "matchups": matchups,
    }
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    json.dump(merged, open(args.out, "w"), indent=2)

    print(f"merged {len(rows)} ordered pairs / {total_games} matches -> {args.out}")
    print(f"timeout rate {merged['meta']['timeout_rate']:.4f}  "
          f"player-seat win rate {merged['meta']['player_seat_win_rate']:.4f} "
          f"[{seat_lo:.3f}, {seat_hi:.3f}]")
    print(f"\n{'deck':<34}{'faction':<17}{'win%':>7}{'95% CI':>18}{'best':>8}{'worst':>8}")
    for d in decks_out:
        print(f'{d["deck"][9:]:<34}{d["faction"]:<17}{d["win_rate"]*100:>6.1f}%'
              f'  [{d["ci_low"]*100:5.1f}, {d["ci_high"]*100:5.1f}]'
              f'{d["best"][0]*100:>8.0f}{d["worst"][0]*100:>8.0f}')
    print(f"\n{'faction':<20}{'win%':>7}{'95% CI':>18}")
    for f in factions_out:
        print(f'{f["faction"]:<20}{f["win_rate"]*100:>6.1f}%  [{f["ci_low"]*100:5.1f}, {f["ci_high"]*100:5.1f}]')


if __name__ == "__main__":
    main()
