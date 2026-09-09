#!/usr/bin/env python3
"""Attribute lopsided matchups to the cards that actually differ between the two decks.

The sweep tells you THAT "Magical Music loses 27-73 to Dark Shadows"; it does not tell you which
cards are doing it. This tool answers that by working on the DIFFERENCE between the two deck lists:
in any one matchup the cards both decks share cannot explain the result, so only the cards unique to
one side are candidates.

Two outputs, in increasing order of how much you should trust them:

  1. PER-MATCHUP DIFF (`--matchups`) — for every matchup more lopsided than --threshold, the cards
     unique to the winning side and unique to the losing side. This is a fact about the data, not a
     model: those really are the only cards that differ.

  2. PER-CARD SWING — each card's mean matchup deviation across every matchup where its deck holds
     it and the opponent does not, signed so positive = present on the winning side. This is a
     first-order attribution and it is CONFOUNDED: cards travel together, so a card in the same deck
     as a genuinely strong card inherits its score. Treat a high swing as "look here", never as
     "this card is worth +N%". `n` (the number of distinguishing matchups) and `decks` (how many
     decks run it) are printed so a score built on two matchups is visibly weak.

     A card every deck runs, or one only ever seen in mirror-ish matchups, has no distinguishing
     matchups at all and is dropped — it cannot explain a difference it does not create.

Usage:
    python3 tools/tcg_sim/outlier_cards.py [merged.json] [--threshold 0.15] [--matchups] [--top N]
    python3 tools/tcg_sim/outlier_cards.py a.json --vs b.json    # what MOVED between two sweeps
"""
import argparse
import collections
import glob
import json
import os
import re
import statistics

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_DECK_GLOB = os.path.join(ROOT, "shared/data/decks/exotic/*.tres")
CARD_GLOB = os.path.join(ROOT, "shared/data/cards/s25/**/*.tres")


def load_decks(deck_glob):
    """deck_name -> Counter(card_id -> copies), and deck_name -> guild."""
    decks, guilds = {}, {}
    for path in sorted(glob.glob(deck_glob)):
        src = open(path).read()
        name = re.search(r'deck_name = "(.+?)"', src).group(1)
        ids = re.findall(r'&"([a-z0-9_]+)"', re.search(r"card_ids = .+", src).group(0))
        decks[name] = collections.Counter(ids)
        # The guild is the deck FILE's prefix (imperial_legion_fury_of_the_empress.tres). Taking it
        # from the filename rather than from a card keeps a deck that splashes a neighbour's card
        # filed under its own guild.
        base = os.path.basename(path)[:-5]
        guilds[name] = "_".join(base.split("_")[:2])
    return decks, guilds


def load_card_names():
    names = {}
    for path in glob.glob(CARD_GLOB, recursive=True):
        src = open(path).read()
        cid = re.search(r"^id = (.+)$", src, re.M)
        nm = re.search(r'^card_name = "(.*?)"', src, re.M)
        cls = re.search(r"^card_class = (\d+)", src, re.M)
        if cid:
            key = cid.group(1).strip('&" ')
            names[key] = (nm.group(1) if nm else key,
                          {0: "Icon", 1: "Minion", 2: "Gear", 3: "Special"}.get(
                              int(cls.group(1)) if cls else 1, "?"))
    return names


def matchup_rows(merged, decks):
    """Non-mirror matchups as (deck, opponent, win_rate, deviation), deduped to one row per pair.

    The merge already folds both seat orders into one row per ORDERED pair, so (A,B) and (B,A) are
    both present and carry mirrored win rates. Keeping both would double-count every card; one row
    per unordered pair is taken, and the deviation is signed from that row's `deck`.
    """
    seen, rows = set(), []
    for row in merged["matchups"].values():
        a, b = row["deck"], row["opponent"]
        if a == b:
            continue  # a mirror cannot distinguish cards: both sides hold the identical list
        if a not in decks or b not in decks:
            continue
        key = tuple(sorted((a, b)))
        if key in seen:
            continue
        seen.add(key)
        rows.append((a, b, row["win_rate"], row["win_rate"] - 0.5, row["decided"]))
    return rows


def unique_split(decks, a, b):
    """Cards unique to A and unique to B, by COPY COUNT.

    Copies matter: three Ring Toss against one is a real difference even though both lists contain
    the card, so the split is on counter subtraction rather than set difference.
    """
    return decks[a] - decks[b], decks[b] - decks[a]


def per_card_swing(rows, decks):
    swing = collections.defaultdict(list)
    for a, b, _wr, dev, _n in rows:
        only_a, only_b = unique_split(decks, a, b)
        for cid in only_a:
            swing[cid].append(dev)
        for cid in only_b:
            swing[cid].append(-dev)
    return swing


def fmt_card(cid, names):
    nm, cls = names.get(cid, (cid, "?"))
    return f"{nm[:26]:28s}{cls:8s}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("merged", nargs="?",
                    default=os.path.join(ROOT, "tools/tcg_sim/out/round19/merged_r19.json"))
    ap.add_argument("--decks", default=DEFAULT_DECK_GLOB,
                    help="deck resource glob matching the sweep (default: S25 Exotic)")
    ap.add_argument("--vs", help="second merged.json; report the CHANGE in swing between the two")
    ap.add_argument("--threshold", type=float, default=0.15,
                    help="matchup counts as an outlier past 50%%±threshold (default 0.15)")
    ap.add_argument("--matchups", action="store_true", help="print the per-matchup unique-card diff")
    ap.add_argument("--top", type=int, default=25)
    ap.add_argument("--within-guild", action="store_true",
                    help="attribute using SAME-GUILD matchups only — far less confounded (see below)")
    ap.add_argument("--min-n", type=int, default=4,
                    help="drop cards with fewer than this many distinguishing matchups")
    args = ap.parse_args()

    decks, guilds = load_decks(args.decks)
    names = load_card_names()
    merged = json.load(open(args.merged))
    rows = matchup_rows(merged, decks)
    if args.within_guild:
        # Same-guild decks share their whole minion/Icon core and differ by 12-28 card copies, where
        # a cross-guild pair differs by 60-80 — every card in one list is "unique" against the other,
        # so a cross-guild matchup attributes its result to essentially the entire deck. Restricting
        # to same-guild pairs is what turns this from a guild-strength readout into card isolation.
        rows = [r for r in rows if guilds[r[0]] == guilds[r[1]]]
        print(f"[within-guild] {len(rows)} same-guild pairs kept")

    outliers = [r for r in rows if abs(r[3]) >= args.threshold]
    outliers.sort(key=lambda r: -abs(r[3]))

    print(f"decks={len(decks)}  pairs={len(rows)}  "
          f"outliers past 50%±{args.threshold*100:.0f}pts = {len(outliers)} "
          f"({len(outliers)/max(1,len(rows))*100:.0f}%)")

    if args.matchups:
        print("\n" + "=" * 78)
        print("PER-MATCHUP UNIQUE-CARD DIFF — the only cards that can explain each result")
        print("=" * 78)
        for a, b, wr, dev, n in outliers:
            win, lose = (a, b) if dev > 0 else (b, a)
            only_w, only_l = unique_split(decks, win, lose)
            print(f"\n{win.replace('EXOTIC - ','')} beats {lose.replace('EXOTIC - ','')} "
                  f"{max(wr,1-wr)*100:.1f}%  (n={n})")
            print(f"   only in {win.replace('EXOTIC - ','')}:")
            for cid, k in sorted(only_w.items(), key=lambda x: -x[1]):
                print(f"      {k}x {fmt_card(cid, names)}")
            print(f"   only in {lose.replace('EXOTIC - ','')}:")
            for cid, k in sorted(only_l.items(), key=lambda x: -x[1]):
                print(f"      {k}x {fmt_card(cid, names)}")

    swing = per_card_swing(rows, decks)
    owners = {cid: sum(1 for d in decks.values() if cid in d) for cid in swing}
    scored = [(statistics.mean(v) * 100, len(v), cid) for cid, v in swing.items()
              if len(v) >= args.min_n]
    scored.sort(reverse=True)

    if args.vs:
        other = json.load(open(args.vs))
        other_rows = matchup_rows(other, decks)
        if args.within_guild:
            other_rows = [r for r in other_rows if guilds[r[0]] == guilds[r[1]]]
        other_swing = per_card_swing(other_rows, decks)
        print("\n" + "=" * 78)
        print(f"SWING CHANGE  {os.path.basename(args.vs)} -> {os.path.basename(args.merged)}")
        print("=" * 78)
        delta = []
        for cid, v in swing.items():
            if len(v) < args.min_n or cid not in other_swing:
                continue
            delta.append((statistics.mean(v) * 100 - statistics.mean(other_swing[cid]) * 100,
                          statistics.mean(v) * 100, len(v), cid))
        delta.sort(reverse=True)
        print(f"{'Card':28s}{'Type':8s}{'now':>8s}{'Δ':>9s}{'n':>5s}{'decks':>7s}")
        for d, now, n, cid in delta[:args.top] + [(None, None, None, None)] + delta[-args.top:]:
            if cid is None:
                print("   ...")
                continue
            print(f"{fmt_card(cid, names)}{now:8.1f}{d:+9.1f}{n:5d}{owners[cid]:7d}")
        return

    print("\n" + "=" * 78)
    print("PER-CARD SWING — mean matchup deviation where this card is a DIFFERENCE")
    print("  positive = its deck tends to win the matchups this card distinguishes")
    print("  CONFOUNDED by co-occurrence: a pointer to look, not a measured card value")
    print("=" * 78)
    print(f"{'Card':28s}{'Type':8s}{'swing':>8s}{'n':>5s}{'decks':>7s}")
    for s, n, cid in scored[:args.top]:
        print(f"{fmt_card(cid, names)}{s:8.1f}{n:5d}{owners[cid]:7d}")
    print("   ...")
    for s, n, cid in scored[-args.top:]:
        print(f"{fmt_card(cid, names)}{s:8.1f}{n:5d}{owners[cid]:7d}")


if __name__ == "__main__":
    main()
