#!/usr/bin/env python3
"""Fold an XL sweep's summary.json into the block the HTML balance report renders as its XL section.

Separate from analyze_xl.py so the sweep analysis stays the source of truth and this only ever
reshapes it — nothing here recomputes a win rate.

  python3 tools/tcg_sim/xl/analyze_xl.py tools/tcg_sim/out/r060_xl
  python3 tools/tcg_sim/xl/build_xl_block.py tools/tcg_sim/out/r060_xl \
      --vs tools/tcg_sim/out/r55_designer_wave/xl_mono_trio \
      --out tools/tcg_sim/out/r060_xl/xl_summary.json
"""
import argparse, json, os

VARIANT_LABEL = {"pillarmax": "Pillarmax", "mono_duo": "Mono-duo", "mono_trio": "Mono-trio",
                 "duo": "Duo", "rainbow": "Rainbow"}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("sweep_dir")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    s = json.load(open(os.path.join(args.sweep_dir, "summary.json"), encoding="utf-8"))
    rows = s["deck_rows"]
    gs = sorted(s["guilds"].items(), key=lambda t: -t[1])
    vs = sorted(s["variants"].items(), key=lambda t: -t[1])
    to_pct = 100.0 * s["timeouts"] / max(1, s["games"])

    blurb = (
        f"The same {s['decks']}-deck DeckXL pool, swept at the same seed and tier as the standard "
        f"tier above &mdash; {s['games']:,} matches across every ordered pair, both seats. XL is the "
        f"stress pool: it removes the Exotic decks' hand-authored composition and lets a guild's "
        f"pillars stack, so a mechanic that is merely strong in the standard tier shows up here as a "
        f"cliff. Guild order is <b>"
        + " &gt; ".join(f"{g} {v:.1f}" for g, v in gs) + "</b>."
    )

    stats = [
        [f"{s['spread']:.1f}", " pts", "Deck spread across the pool", True],
        [f"{gs[0][1]:.1f}", "", f"Strongest guild &mdash; {gs[0][0]}", False],
        [f"{gs[-1][1]:.1f}", "", f"Weakest guild &mdash; {gs[-1][0]}", False],
        [f"{s['games'] / 1000:.0f}k", "", "Matches swept", False],
        [f"{to_pct:.2f}", "%", "Timeout rate", False],
    ]

    top = [[r["deck"].split("/")[-1], VARIANT_LABEL.get(r["variant"], r["variant"]),
            r["wr"], f"{r['lo']:.1f}&ndash;{r['hi']:.1f}", i + 1]
           for i, r in enumerate(rows[:12])]
    bottom = [[r["deck"].split("/")[-1], VARIANT_LABEL.get(r["variant"], r["variant"]),
               r["wr"], f"{r['lo']:.1f}&ndash;{r['hi']:.1f}", len(rows) - (len(rows[-5:]) - 1 - i)]
              for i, r in enumerate(rows[-5:])]

    worst = s["extreme_cells"][0] if s["extreme_cells"] else None
    notes = (
        "<p class=\"note\" style=\"margin-top:14px\"><b>Variant means:</b> "
        + " &middot; ".join(f"{VARIANT_LABEL.get(v, v)} {w:.1f}" for v, w in vs)
        + f". Mean match length {s['mean_turns']} turns.</p>"
    )
    if worst:
        notes += (f"<p class=\"note\">Most lopsided cell: <b>{worst['a'].split('/')[-1]}</b> "
                  f"{worst['wr_a']:.1f}% vs <b>{worst['b'].split('/')[-1]}</b>.</p>")
    notes += ("<p class=\"note\">Bottom of the pool: "
              + ", ".join(f"{r[0]} {r[2]:.1f}" for r in bottom) + ".</p>")

    json.dump({"blurb": blurb, "stats": stats, "top": top, "notes": notes},
              open(args.out, "w", encoding="utf-8"), indent=1)
    print(f"wrote {args.out}: {s['decks']} decks, spread {s['spread']}, guilds {dict(gs)}")


if __name__ == "__main__":
    main()
