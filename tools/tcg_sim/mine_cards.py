#!/usr/bin/env python3
"""mine_cards.py — within-matchup card-impact and combo mining over the sim's match-log corpus.

Input: the JSONL files `sim_matches.gd --match-log=` writes (one line per match, carrying `c1`/`c2`
— the card ids each side actually PLAYED). Within one matchup cell the deck lists are constant and
only the draws vary, so "win rate when this card was played vs when it was not" isolates a card's
delivered impact in a way deck-list diffing (outlier_cards.py) cannot: it measures the card's
effect through draw variance, matchup held fixed.

    python3 tools/tcg_sim/mine_cards.py 'tools/tcg_sim/out/<sweep>/matches.s*.jsonl' [--min-n 30]
        [--top 25] [--pairs] [--deck <substring>]

Outputs:
  * per-card pooled lift: weighted mean over cells of WR(played) − WR(not played), the weight per
    cell being the effective sample 1/(1/n_played + 1/n_absent) — cells where the card always or
    never shows up contribute nothing, which automatically focuses the report on the 1–3 copy
    cards whose draws actually vary.
  * with --pairs: co-play synergy candidates — pairs of same-deck cards whose joint-played lift
    beats the sum of their individual lifts (both drawn = the combo assembled).

READ AS POINTERS, NOT VERDICTS. Two standing confounds: (1) survivorship — a side that is winning
lives longer and plays more cards, inflating every lift; compare cards against the report's median
lift rather than against zero. (2) A card is "played" only when the AI chose to play it, so an AI
blind spot suppresses a card's lift the same way weakness does (the §6 B-list applies).
"""

import argparse
import glob
import gzip
import json
from collections import defaultdict


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("logs", help="glob of matches.s*.jsonl files (quote it)")
    ap.add_argument("--min-n", type=int, default=30,
                    help="min games on BOTH sides of the played/absent split, per cell (default 30)")
    ap.add_argument("--top", type=int, default=25)
    ap.add_argument("--pairs", action="store_true", help="also mine co-play synergy pairs")
    ap.add_argument("--deck", default="", help="only mine cells where this deck (substring) holds the card")
    args = ap.parse_args()

    files = sorted(glob.glob(args.logs))
    if not files:
        raise SystemExit(f"mine_cards: nothing matches {args.logs}")

    # cell = (pair id, seat) -> the deck holding the cards; per cell per card: [wins_played,
    # n_played, wins_absent, n_absent]. Pair mining shares the same walk.
    cells: dict = defaultdict(lambda: defaultdict(lambda: [0, 0, 0, 0]))
    cell_deck: dict = {}
    cell_games: dict = defaultdict(list)  # (pair, seat) -> [(played_set, won)] for --pairs
    matches = 0
    for path in files:
        opener = gzip.open if path.endswith(".gz") else open
        with opener(path, "rt", encoding="utf-8") as handle:
            for line in handle:
                m = json.loads(line)
                if m.get("timeout"):
                    continue
                matches += 1
                for seat, ckey, won in (("p1", "c1", m["won"]), ("p2", "c2", not m["won"])):
                    deck = m[seat]
                    if args.deck and args.deck.lower() not in deck.lower():
                        continue
                    key = (m["pair"], seat)
                    cell_deck[key] = deck
                    played = set(m.get(ckey, {}))
                    if args.pairs:
                        cell_games[key].append((played, won))
                    # Absent counts need the card universe of the cell; collect lazily below by
                    # tracking every id ever seen in this cell and rescanning at the end. To stay
                    # single-pass, count per card here and per cell totals; absent = total - played.
                    cell = cells[key]
                    cell["__totals__"][1] += 1
                    cell["__totals__"][0] += 1 if won else 0
                    for cid in played:
                        rec = cell[cid]
                        rec[1] += 1
                        rec[0] += 1 if won else 0

    # Per-card pooled lift across cells.
    pooled: dict = defaultdict(lambda: [0.0, 0.0, 0, 0])  # id -> [w*lift sum, w sum, cells, games]
    for key, cell in cells.items():
        tw, tn = cell["__totals__"][0], cell["__totals__"][1]
        for cid, (w_p, n_p, _, _) in cell.items():
            if cid == "__totals__":
                continue
            n_a = tn - n_p
            w_a = tw - w_p
            if n_p < args.min_n or n_a < args.min_n:
                continue
            lift = w_p / n_p - w_a / n_a
            weight = 1.0 / (1.0 / n_p + 1.0 / n_a)
            agg = pooled[cid]
            agg[0] += weight * lift
            agg[1] += weight
            agg[2] += 1
            agg[3] += tn

    rows = [(cid, a[0] / a[1], a[1], a[2], a[3]) for cid, a in pooled.items() if a[1] > 0]
    if not rows:
        raise SystemExit("mine_cards: no card cleared --min-n on both sides of the split — "
                         "lower --min-n or feed a bigger corpus")
    rows.sort(key=lambda r: -r[1])
    med = rows[len(rows) // 2][1]
    print(f"=== per-card delivered impact — {matches} matches, {len(rows)} cards with draw "
          f"variance (median lift {med*100:+.1f} = the survivorship floor) ===")
    print(f"{'card':<34}{'lift%':>8}{'vs med':>8}{'cells':>7}{'weight':>8}")
    shown = rows[:args.top] + [r for r in rows[-args.top:] if r not in rows[:args.top]]
    for cid, lift, w, ncells, _ in shown:
        print(f"{cid:<34}{lift*100:>+7.1f}{(lift-med)*100:>+8.1f}{ncells:>7}{w:>8.0f}")

    if args.pairs:
        # Co-play synergy: joint lift minus the two solo lifts, within cells, pooled.
        solo = {r[0]: r[1] for r in rows}
        syn: dict = defaultdict(lambda: [0.0, 0.0, 0])
        for key, games in cell_games.items():
            tn = len(games)
            if tn < args.min_n * 2:
                continue
            ids = sorted({cid for played, _ in games for cid in played if cid in solo})
            for i in range(len(ids)):
                for j in range(i + 1, len(ids)):
                    a, b = ids[i], ids[j]
                    both = [(1 if won else 0) for played, won in games if a in played and b in played]
                    rest = [(1 if won else 0) for played, won in games if not (a in played and b in played)]
                    if len(both) < args.min_n or len(rest) < args.min_n:
                        continue
                    joint = sum(both) / len(both) - sum(rest) / len(rest)
                    weight = 1.0 / (1.0 / len(both) + 1.0 / len(rest))
                    surplus = joint - (solo.get(a, 0.0) + solo.get(b, 0.0))
                    agg = syn[(a, b)]
                    agg[0] += weight * surplus
                    agg[1] += weight
                    agg[2] += 1
        pairs = [(k, a[0] / a[1], a[1], a[2]) for k, a in syn.items() if a[1] > 0]
        pairs.sort(key=lambda p: -p[1])
        print(f"\n=== co-play synergy surplus (joint lift beyond the two solo lifts) ===")
        print(f"{'pair':<64}{'surplus%':>10}{'cells':>7}")
        for (a, b), surplus, w, ncells in pairs[:args.top]:
            print(f"{a + ' + ' + b:<64}{surplus*100:>+9.1f}{ncells:>7}")

    print("\ncaveats: lifts are inflated by survivorship (compare against the median, not zero); "
          "a card the AI misplays mines low regardless of its ceiling (audit §6 B-list).")


if __name__ == "__main__":
    main()
