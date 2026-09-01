#!/usr/bin/env python3
"""Fold a BEFORE/AFTER pair of merged sweeps into one blob for the tune-report page.

This is the data half of the "what did this tune do" report: two sweeps run at the SAME seed and
tier, one on the tree before a change and one after, so `merge_results.py` output can be diffed
cell for cell (see tools/tcg_sim/README.md, "Determinism & subsets"). Everything the page shows is
derived here, so the page carries no hand-typed numbers.

  python3 tools/tcg_sim/build_tune_report_data.py \
      --base tools/tcg_sim/out/r061_base/merged.json \
      --after tools/tcg_sim/out/r061_tf/merged.json \
      --out tools/tcg_sim/out/r061_tf/tune_report.json

`--leak-decks` names the decks the change actually touched. Cells with none of them on either side
CANNOT have been moved by the change, so whatever delta they carry is the run's noise floor — the
blob reports it as `moved.leak` rather than letting it read as signal.
"""
import argparse, collections, json


def _pct(x):
    return round(100 * x, 1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", required=True, help="merged.json from BEFORE the change")
    ap.add_argument("--after", required=True, help="merged.json from AFTER it (same seed + tier)")
    ap.add_argument("--leak-decks", default="",
                    help="comma-separated deck display names the change touched")
    ap.add_argument("--title", default="", help="headline for the report page")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    base = json.load(open(args.base, encoding="utf-8"))
    after = json.load(open(args.after, encoding="utf-8"))

    for key in ("base_seed", "difficulty_tier", "games_per_pair"):
        if base["meta"].get(key) != after["meta"].get(key):
            raise SystemExit(f"not cell-comparable: {key} differs "
                             f"({base['meta'].get(key)} vs {after['meta'].get(key)})")

    idx_name = {int(k): v for k, v in after["deck_names"].items()}
    touched = {s.strip() for s in args.leak_decks.split(",") if s.strip()}

    prior_deck = {r["deck"]: r for r in base["decks"]}
    decks = []
    for r in after["decks"]:
        b = prior_deck.get(r["deck"])
        decks.append({
            "name": r["deck"].replace("EXOTIC - ", ""),
            "guild": r["faction"],
            "win": _pct(r["win_rate"]),
            "lo": _pct(r["ci_low"]), "hi": _pct(r["ci_high"]),
            "n": r["decided"],
            "base": _pct(b["win_rate"]) if b else None,
            "delta": round(100 * (r["win_rate"] - b["win_rate"]), 1) if b else None,
            "mirror": _pct(r["mirror_win_rate"]),
            "turns": round(r["mean_turns"], 1),
            "best": [r["best"][1].replace("EXOTIC - ", ""), _pct(r["best"][0])],
            "worst": [r["worst"][1].replace("EXOTIC - ", ""), _pct(r["worst"][0])],
            "touched": r["deck"] in touched,
        })
    decks.sort(key=lambda d: -d["win"])

    # Per-guild spread: the widest gap between two decks of the same guild. A guild can sit at a
    # respectable mean while holding both the best and the worst deck in the tier, and that is the
    # number that says so.
    by_guild = collections.defaultdict(list)
    for d in decks:
        by_guild[d["guild"]].append(d["win"])

    prior_guild = {f["faction"]: f for f in base["factions"]}
    guilds = []
    for f in after["factions"]:
        b = prior_guild.get(f["faction"])
        wins = by_guild.get(f["faction"], [])
        guilds.append({
            "name": f["faction"],
            "win": _pct(f["win_rate"]),
            "lo": _pct(f["ci_low"]), "hi": _pct(f["ci_high"]),
            "n": f["decided"],
            "base": _pct(b["win_rate"]) if b else None,
            "delta": round(100 * (f["win_rate"] - b["win_rate"]), 1) if b else None,
            "top": max(wins) if wins else None,
            "bottom": min(wins) if wins else None,
            "spread": round(max(wins) - min(wins), 1) if wins else None,
        })
    guilds.sort(key=lambda g: -g["win"])

    # Moved-cell census. Determinism makes an unchanged cell bit-identical, so this is a census
    # rather than an estimate — no significance test is needed to say what moved.
    prior_cell = {k: v["win_rate"] for k, v in base["matchups"].items()}
    swings, leak = [], []
    for k, row in after["matchups"].items():
        if k not in prior_cell:
            continue
        d = 100 * (row["win_rate"] - prior_cell[k])
        if abs(d) <= 1e-9:
            continue
        i, j = (int(x) for x in k.split(":"))
        cell = {"a": idx_name[i].replace("EXOTIC - ", ""),
                "b": idx_name[j].replace("EXOTIC - ", ""),
                "d": round(d, 1), "now": _pct(row["win_rate"]),
                "was": _pct(prior_cell[k])}
        if touched and idx_name[i] not in touched and idx_name[j] not in touched:
            leak.append(cell)
        else:
            swings.append(cell)
    swings.sort(key=lambda s: -abs(s["d"]))
    leak.sort(key=lambda s: -abs(s["d"]))

    blob = {
        "title": args.title,
        "meta": {
            "seed": after["meta"].get("base_seed"),
            "tier": after["meta"].get("difficulty_tier"),
            "per_pair": after["meta"].get("games_per_pair"),
            "games": after["meta"].get("total_games"),
            "pairs": after["meta"].get("pairs_total"),
            "timeout": round(100 * after["meta"].get("timeout_rate", 0.0), 3),
            "seat": round(100 * after["meta"].get("player_seat_win_rate", 0.5), 2),
            "engine": after["meta"].get("engine"),
            "base_file": args.base, "after_file": args.after,
        },
        "guilds": guilds,
        "decks": decks,
        "moved": {
            "attributed": len(swings),
            "total": len(after["matchups"]),
            "swings": swings[:14],
            "leak": {"cells": len(leak),
                     "worst": abs(leak[0]["d"]) if leak else 0.0,
                     "top": leak[:6]},
        },
    }
    json.dump(blob, open(args.out, "w", encoding="utf-8"), indent=1)
    print(f"wrote {args.out}: {len(decks)} decks, {len(guilds)} guilds, "
          f"{len(swings)} attributed cells, {len(leak)} leaked "
          f"(worst {blob['moved']['leak']['worst']:+.1f} pts)")


if __name__ == "__main__":
    main()
