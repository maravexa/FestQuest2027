#!/usr/bin/env python3
"""analyze_flow.py — game-flow analytics over a sim_matches.gd sweep.

Reads the per-pair `flow` blocks the simulator now records (advantage curves, decisive turns,
lead changes, comebacks, AoE volley/wipe counters, stance occupancy) and answers the questions a
win rate cannot: WHEN was a matchup decided, who steamrolls and who grinds, who wins from behind,
which decks actually assemble multi-AoE volley turns, and whether wipes land on ATTACK-stance
(overextended) boards.

Usage:
    python3 tools/tcg_sim/analyze_flow.py tools/tcg_sim/out/<sweep_dir>          # flow report
    python3 tools/tcg_sim/analyze_flow.py tools/tcg_sim/out/<sweep_dir> --ab    # A/B seat report
    ... [--json PATH]   # also write the full aggregation as JSON

The default report treats the two seats as equivalent (symmetric sweeps). --ab is for asymmetric
sweeps (per-seat --features/--tier): it reads the P1 seat as "candidate AI" and the P2 seat as
"baseline AI" and reports the candidate's strength and behavioral deltas.

Flow fields are per-pair SUMS with counts, so every mean here is exact (no per-match data needed).
Timeout matches are excluded from flow aggregates by the simulator.
"""

import argparse
import glob
import gzip
import json
import math
import os
import sys

Z = 1.959964  # 95%


def wilson(successes: int, n: int) -> tuple:
    if n <= 0:
        return (0.0, 1.0)
    p = successes / n
    denom = 1.0 + Z * Z / n
    centre = (p + Z * Z / (2 * n)) / denom
    margin = Z * math.sqrt(p * (1 - p) / n + Z * Z / (4 * n * n)) / denom
    return (max(0.0, centre - margin), min(1.0, centre + margin))


def pearson(xs: list, ys: list) -> float:
    n = len(xs)
    if n < 3:
        return float("nan")
    mx, my = sum(xs) / n, sum(ys) / n
    cov = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    vx = sum((x - mx) ** 2 for x in xs)
    vy = sum((y - my) ** 2 for y in ys)
    if vx <= 0 or vy <= 0:
        return float("nan")
    return cov / math.sqrt(vx * vy)


def load_shards(dir_path: str) -> tuple:
    files = sorted(glob.glob(os.path.join(dir_path, "results_*.json")))
    if not files:
        files = sorted(glob.glob(os.path.join(dir_path, "results", "shard-*.json.gz")))
    if not files:
        raise SystemExit(f"analyze_flow: no result shards in {dir_path}")
    meta, rows = None, []
    for path in files:
        opener = gzip.open if path.endswith(".gz") else open
        with opener(path, "rt", encoding="utf-8") as handle:
            blob = json.load(handle)
        if meta is None:
            meta = blob["meta"]
        rows.extend(blob["pairs"])
    if len({r["pair_index"] for r in rows}) != len(rows):
        raise SystemExit("analyze_flow: duplicate pair_index across shards")
    if not rows or "flow" not in rows[0]:
        raise SystemExit("analyze_flow: shards carry no flow blocks — re-run with the current sim")
    return meta, rows


def short(name: str) -> str:
    return name[9:] if name.startswith("EXOTIC - ") else name


# ---------------------------------------------------------------------------
# Per-deck aggregation (seat-aware: a deck's numbers combine its P1 rows and its P2 rows)
# ---------------------------------------------------------------------------

def deck_table(rows: list) -> dict:
    decks: dict = {}

    def d(idx, name):
        return decks.setdefault(idx, {
            "deck": name, "wins": 0, "decided": 0, "games": 0, "timeouts": 0,
            "win_decfrac_sum": 0.0, "win_comebacks": 0, "loss_collapses": 0, "losses": 0,
            "volley_turns_sum": 0.0, "wipe_volleys": 0, "volley_kills": 0,
            "max_specials_sum": 0.0, "atk_occ_sum": 0.0, "flow_n": 0,
            "lead_changes_sum": 0.0,
        })

    for r in rows:
        f = r["flow"]
        n = f.get("n", 0)
        p1_wins = f.get("p1_wins", 0)
        for seat in ("p1", "p2"):
            idx = r["player_index"] if seat == "p1" else r["opponent_index"]
            name = r["player_deck"] if seat == "p1" else r["opponent_deck"]
            e = d(idx, name)
            wins = r["player_wins"] if seat == "p1" else r["opponent_wins"]
            e["wins"] += wins
            e["decided"] += r["player_wins"] + r["opponent_wins"]
            e["games"] += r["games"]
            e["timeouts"] += r["timeouts"]
            e["flow_n"] += n
            e["lead_changes_sum"] += f.get("lead_changes_sum", 0.0)
            w = "w1" if seat == "p1" else "w2"
            other = "w2" if seat == "p1" else "w1"
            e["win_decfrac_sum"] += f.get(f"decisive_frac_{w}_sum", 0.0)
            e["win_comebacks"] += f.get(f"comebacks_{w}", 0)
            # A collapse is losing a match the OTHER side had to come back to win.
            e["loss_collapses"] += f.get(f"comebacks_{other}", 0)
            e["losses"] += (n - p1_wins) if seat == "p1" else p1_wins
            e["volley_turns_sum"] += f.get(f"{seat}_volley_turns_sum", 0.0)
            e["wipe_volleys"] += f.get(f"{seat}_wipe_volleys", 0)
            e["volley_kills"] += f.get(f"{seat}_volley_kills", 0)
            e["max_specials_sum"] += f.get(f"{seat}_max_specials_sum", 0.0)
            e["atk_occ_sum"] += f.get(f"{seat}_atk_occupancy_sum", 0.0)
    return decks


def print_flow_report(meta: dict, rows: list, decks: dict) -> dict:
    total_flow_n = sum(r["flow"].get("n", 0) for r in rows)
    print(f"\n=== game-flow report — {meta.get('deck_count')} decks, "
          f"{sum(r['games'] for r in rows)} games ({total_flow_n} decided with flow) ===")
    print(f"seats: p1 tier {meta.get('tier_p1')} features [{meta.get('features_p1')}]  "
          f"p2 tier {meta.get('tier_p2')} features [{meta.get('features_p2')}]")

    # Field-level headline numbers.
    dec_sum = sum(r["flow"].get("decisive_frac_sum", 0.0) for r in rows)
    lead_sum = sum(r["flow"].get("lead_changes_sum", 0.0) for r in rows)
    cb = sum(r["flow"].get("comebacks", 0) for r in rows)
    fb_w = sum(r["flow"].get("first_blood_by_winner", 0) for r in rows)
    fb_n = sum(r["flow"].get("first_blood_n", 0) for r in rows)
    fb_turn = sum(r["flow"].get("first_blood_turn_sum", 0.0) for r in rows)
    wipes = sum(r["flow"].get("p1_wipe_volleys", 0) + r["flow"].get("p2_wipe_volleys", 0) for r in rows)
    wv_frac = sum(r["flow"].get("wipe_victim_atk_frac_sum", 0.0) for r in rows)
    wv_n = sum(r["flow"].get("wipe_victim_atk_n", 0) for r in rows)
    if total_flow_n:
        print(f"\nmean final lead gained: {dec_sum / total_flow_n * 100:.1f}% of match length "
              f"(retrospectively, the winner never trails after this)")
        print(f"mean lead changes: {lead_sum / total_flow_n:.2f}   "
              f"comeback wins (recovered from a 25+ threat deficit): {cb / total_flow_n * 100:.1f}%")
        if fb_n:
            print(f"first blood: turn {fb_turn / fb_n:.1f} mean; drawn by the eventual winner "
                  f"{fb_w / fb_n * 100:.1f}% of matches")
        print(f"wipe turns (2+ specials cast & 3+ enemy deaths in one turn, follow-up combat "
              f"included): {wipes} ({wipes / total_flow_n * 100:.1f} per 100 games)")
        if wv_n:
            print(f"  victims of those wipes stood {wv_frac / wv_n * 100:.0f}% in ATTACK stance "
                  f"at the turn's start (overextension punished)")

    # Per-deck profile table.
    table = sorted(decks.values(), key=lambda e: -(e["wins"] / e["decided"] if e["decided"] else 0))
    print(f"\n{'deck':<26}{'win%':>6}{'decided@':>9}{'comeback%':>10}{'collapse%':>10}"
          f"{'volley/g':>9}{'wipes/100':>10}{'atkocc%':>8}")
    for e in table:
        wr = e["wins"] / e["decided"] * 100 if e["decided"] else 0
        decf = e["win_decfrac_sum"] / e["wins"] * 100 if e["wins"] else 0
        cbp = e["win_comebacks"] / e["wins"] * 100 if e["wins"] else 0
        clp = e["loss_collapses"] / e["losses"] * 100 if e["losses"] else 0
        vpg = e["volley_turns_sum"] / e["flow_n"] if e["flow_n"] else 0
        wpc = e["wipe_volleys"] / e["flow_n"] * 100 if e["flow_n"] else 0
        occ = e["atk_occ_sum"] / e["flow_n"] * 100 if e["flow_n"] else 0
        print(f"{short(e['deck']):<26}{wr:>5.1f}{decf:>8.0f}%{cbp:>9.1f}{clp:>10.1f}"
              f"{vpg:>9.2f}{wpc:>10.1f}{occ:>8.0f}")
    print("  decided@ = mean final-lead point of this deck's WINS (lower = earlier retained lead)")
    print("  collapse% = losses where the opponent recovered from a 25+ threat deficit")

    # Volley usage ↔ strength, and winner-vs-loser volley usage.
    xs = [e["volley_turns_sum"] / e["flow_n"] for e in table if e["flow_n"]]
    ys = [e["wins"] / e["decided"] for e in table if e["flow_n"] and e["decided"]]
    wv = sum(r["flow"].get("winner_volley_turns_sum", 0.0) for r in rows)
    lv = sum(r["flow"].get("loser_volley_turns_sum", 0.0) for r in rows)
    if total_flow_n:
        print(f"\nvolley turns per game: winners {wv / total_flow_n:.2f} vs losers {lv / total_flow_n:.2f}")
    if len(xs) >= 3:
        print(f"deck-level corr(volley usage, win rate): r = {pearson(xs, ys):+.2f}  "
              f"(n={len(xs)} decks — guild-confounded, read as a pointer not a verdict)")

    # Matchup texture: the most one-sided-early and the grindiest cells (seat-combined).
    cells = {}
    for r in rows:
        i, j = r["player_index"], r["opponent_index"]
        key = (min(i, j), max(i, j))
        c = cells.setdefault(key, {"decfrac": 0.0, "lead": 0.0, "n": 0,
                                   "names": (short(r["player_deck"]), short(r["opponent_deck"]))})
        c["decfrac"] += r["flow"].get("decisive_frac_sum", 0.0)
        c["lead"] += r["flow"].get("lead_changes_sum", 0.0)
        c["n"] += r["flow"].get("n", 0)
    ranked = [c for c in cells.values() if c["n"] >= 20]
    ranked.sort(key=lambda c: c["decfrac"] / c["n"])
    if ranked:
        print("\nearliest-decided matchups (stomps):")
        for c in ranked[:5]:
            print(f"  {c['names'][0]} vs {c['names'][1]}: decided at {c['decfrac']/c['n']*100:.0f}% "
                  f"({c['lead']/c['n']:.1f} lead changes)")
        ranked.sort(key=lambda c: -(c["lead"] / c["n"]))
        print("grindiest matchups (most lead changes):")
        for c in ranked[:5]:
            print(f"  {c['names'][0]} vs {c['names'][1]}: {c['lead']/c['n']:.1f} lead changes, "
                  f"decided at {c['decfrac']/c['n']*100:.0f}%")

    return {"decks": table, "headline": {
        "flow_n": total_flow_n,
        "mean_decisive_frac": dec_sum / total_flow_n if total_flow_n else 0,
        "mean_lead_changes": lead_sum / total_flow_n if total_flow_n else 0,
        "comeback_rate": cb / total_flow_n if total_flow_n else 0,
        "wipe_volleys": wipes,
        "wipe_victim_atk_frac": wv_frac / wv_n if wv_n else 0,
    }}


# ---------------------------------------------------------------------------
# A/B (asymmetric seats): P1 = candidate AI, P2 = baseline AI
# ---------------------------------------------------------------------------

def print_ab_report(meta: dict, rows: list) -> dict:
    p1_wins = sum(r["player_wins"] for r in rows)
    decided = sum(r["player_wins"] + r["opponent_wins"] for r in rows)
    lo, hi = wilson(p1_wins, decided)
    print(f"\n=== A/B seat report — P1 [{meta.get('features_p1')}] tier {meta.get('tier_p1')}  "
          f"vs  P2 [{meta.get('features_p2')}] tier {meta.get('tier_p2')} ===")
    print(f"candidate (P1) win rate: {p1_wins}/{decided} = {p1_wins/decided*100:.2f}%  "
          f"95% CI [{lo*100:.2f}, {hi*100:.2f}]"
          + ("   <-- candidate is STRONGER" if lo > 0.5 else
             ("   <-- candidate is WEAKER" if hi < 0.5 else "   (not separated from 50%)"))
          if decided else "no decided games")

    # Mirror cells: the same deck head-to-head, candidate vs baseline — the cleanest skill read.
    mirrors = [r for r in rows if r["player_index"] == r["opponent_index"]]
    if mirrors:
        mw = sum(r["player_wins"] for r in mirrors)
        md = sum(r["player_wins"] + r["opponent_wins"] for r in mirrors)
        mlo, mhi = wilson(mw, md)
        print(f"mirror-deck head-to-head: {mw}/{md} = {mw/md*100:.2f}%  "
              f"95% CI [{mlo*100:.2f}, {mhi*100:.2f}]")

    # Per-deck: how much does the candidate AI help THIS deck (its P1-seat rows vs its P2-seat rows).
    per = {}
    for r in rows:
        a = per.setdefault(r["player_index"], {"deck": r["player_deck"], "nw": 0, "nd": 0, "ow": 0, "od": 0})
        a["nw"] += r["player_wins"]
        a["nd"] += r["player_wins"] + r["opponent_wins"]
        b = per.setdefault(r["opponent_index"], {"deck": r["opponent_deck"], "nw": 0, "nd": 0, "ow": 0, "od": 0})
        b["ow"] += r["opponent_wins"]
        b["od"] += r["player_wins"] + r["opponent_wins"]
    print(f"\n{'deck':<26}{'newAI%':>8}{'oldAI%':>8}{'delta':>7}")
    deltas = []
    for e in sorted(per.values(), key=lambda e: -((e['nw']/e['nd'] if e['nd'] else 0) - (e['ow']/e['od'] if e['od'] else 0))):
        nr = e["nw"] / e["nd"] * 100 if e["nd"] else 0
        orr = e["ow"] / e["od"] * 100 if e["od"] else 0
        deltas.append((short(e["deck"]), nr - orr))
        print(f"{short(e['deck']):<26}{nr:>7.1f}{orr:>8.1f}{nr-orr:>+7.1f}")

    # Behavioral deltas: did the candidate actually volley / brace / hold width differently?
    fn = sum(r["flow"].get("n", 0) for r in rows)
    if fn:
        def seat_mean(field):
            return (sum(r["flow"].get(f"p1_{field}", 0.0) for r in rows) / fn,
                    sum(r["flow"].get(f"p2_{field}", 0.0) for r in rows) / fn)
        v1, v2 = seat_mean("volley_turns_sum")
        w1 = sum(r["flow"].get("p1_wipe_volleys", 0) for r in rows) / fn * 100
        w2 = sum(r["flow"].get("p2_wipe_volleys", 0) for r in rows) / fn * 100
        o1, o2 = seat_mean("atk_occupancy_sum")
        m1, m2 = seat_mean("max_specials_sum")
        print(f"\nbehavior (per decided game, candidate vs baseline):")
        print(f"  multi-special volley turns: {v1:.3f} vs {v2:.3f}")
        print(f"  wipe volleys per 100 games: {w1:.2f} vs {w2:.2f}")
        print(f"  peak specials in one turn:  {m1:.2f} vs {m2:.2f}")
        print(f"  ATTACK-stance occupancy:    {o1*100:.1f}% vs {o2*100:.1f}%")
    return {"p1_wins": p1_wins, "decided": decided,
            "p1_rate": p1_wins / decided if decided else 0.0, "ci": [lo, hi],
            "per_deck_delta": deltas}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("dir", help="sweep output dir holding results_*.json")
    ap.add_argument("--ab", action="store_true", help="asymmetric seat report (P1 = candidate AI)")
    ap.add_argument("--json", default="", help="also write the aggregation to this path")
    args = ap.parse_args()

    meta, rows = load_shards(args.dir)
    out: dict = {"meta": meta}
    if args.ab:
        out["ab"] = print_ab_report(meta, rows)
    else:
        out["flow"] = print_flow_report(meta, rows, deck_table(rows))
    if args.json:
        json.dump(out, open(args.json, "w"), indent=2, default=str)
        print(f"\nwrote {args.json}")


if __name__ == "__main__":
    main()
