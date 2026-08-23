#!/usr/bin/env python3
"""Fold one XL sweep's sharded sim output into seat-combined matchups + rollups.
Usage: analyze_xl.py <sweep_dir> -> writes <sweep_dir>/summary.json and prints a report."""
import glob, json, math, sys, os, collections

Z = 1.959964
def wilson(w, n):
    if n <= 0: return (0.0, 1.0)
    p = w / n
    d = 1 + Z*Z/n
    c = (p + Z*Z/(2*n)) / d
    m = Z * math.sqrt(p*(1-p)/n + Z*Z/(4*n*n)) / d
    return (max(0, c-m), min(1, c+m))

GUILD_OF = {"il":"Imperial Legion","mg":"Mages Guild","tf":"Trashfighters","bc":"Bards College","gg":"Gourmet Guild","sl":"Shadow Legion"}

def classify(stem):
    """(variant, guilds, label) from a deck file stem (optionally 'folder/stem')."""
    folder = ""
    if "/" in stem: folder, stem = stem.split("/", 1)
    if folder in ("rainbow",) or stem in ("aura_stampede","mead_engine","phantom_court","venom_cavalry","permafrost_lock","infinite_encore"):
        return ("rainbow", [], stem)
    if "__" in stem:  # duo: il_merc__mg_flame
        a, b = stem.split("__")
        return ("duo", [a.split("_")[0], b.split("_")[0]], stem)
    parts = stem.split("_")
    g = parts[0]
    if stem.endswith("_trio"): return ("mono_trio", [g], stem)
    if folder == "mono_duo" or len(parts) == 3: return ("mono_duo", [g], stem)
    return ("pillarmax", [g], stem)

def load(sweep_dir):
    decks = None; agg = collections.defaultdict(lambda: [0,0,0,0.0])  # (i,j) -> [wins_i, decided, timeouts, turns]
    for f in sorted(glob.glob(os.path.join(sweep_dir, "results_*.json"))):
        d = json.load(open(f))
        if decks is None: decks = d["meta"]["deck_files"]
        for p in d["pairs"]:
            i, j = p["player_index"], p["opponent_index"]
            decided = p["games"] - p["timeouts"]
            a = agg[(i,j)]
            a[0] += p["player_wins"]; a[1] += decided; a[2] += p["timeouts"]; a[3] += p["mean_turns"]*p["games"]
    return decks, agg

def main(sweep_dir):
    decks, agg = load(sweep_dir)
    n = len(decks)
    # seat-combined matchup i vs j (i<j): wins_i = wins as player in (i,j) + (games - wins_j-as-player) in (j,i)
    cell = {}
    for i in range(n):
        for j in range(n):
            if i == j: continue
            a = agg.get((i,j)); b = agg.get((j,i))
            if a is None or b is None: continue
            w = a[0] + (b[1] - b[0]); tot = a[1] + b[1]
            cell[(i,j)] = (w, tot)
    deck_tot = collections.defaultdict(lambda: [0,0])
    for (i,j),(w,tot) in cell.items():
        deck_tot[i][0] += w; deck_tot[i][1] += tot
    rows = []
    for i in range(n):
        w, tot = deck_tot[i]
        v, gs, lbl = classify(decks[i])
        lo, hi = wilson(w, tot)
        rows.append(dict(deck=decks[i], variant=v, guilds=gs, wr=round(100*w/max(1,tot),2),
                         lo=round(100*lo,1), hi=round(100*hi,1), games=tot))
    rows.sort(key=lambda r: -r["wr"])
    # variant + guild rollups
    var_tot = collections.defaultdict(lambda:[0,0]); guild_tot = collections.defaultdict(lambda:[0,0])
    for i in range(n):
        v, gs, _ = classify(decks[i]); w, tot = deck_tot[i]
        var_tot[v][0] += w; var_tot[v][1] += tot
        for g in gs: guild_tot[g][0] += w; guild_tot[g][1] += tot
    # extreme cells
    cells_list = []
    for (i,j),(w,tot) in cell.items():
        if i < j and tot > 0:
            cells_list.append(dict(a=decks[i], b=decks[j], wr_a=round(100*w/tot,1), games=tot))
    cells_list.sort(key=lambda c: -abs(c["wr_a"]-50))
    # timeouts + turns
    to = sum(a[2] for a in agg.values()); games = sum(a[1]+a[2] for a in agg.values())
    turns = sum(a[3] for a in agg.values())/max(1,games)
    out = dict(
        sweep=os.path.basename(sweep_dir.rstrip("/")), decks=n, games=games,
        timeouts=to, mean_turns=round(turns,1),
        deck_rows=rows,
        variants={v: round(100*w/max(1,t),2) for v,(w,t) in sorted(var_tot.items())},
        guilds={GUILD_OF.get(g,g): round(100*w/max(1,t),2) for g,(w,t) in sorted(guild_tot.items())},
        extreme_cells=cells_list[:15],
        spread=round(rows[0]["wr"]-rows[-1]["wr"],2) if rows else 0,
    )
    json.dump(out, open(os.path.join(sweep_dir,"summary.json"),"w"), indent=1)
    print(f"== {out['sweep']}: {n} decks, {games} games, {to} timeouts, mean {out['mean_turns']} turns, spread {out['spread']}")
    print(" variants:", out["variants"]); print(" guilds:", out["guilds"])
    print(" top5:", [(r['deck'],r['wr']) for r in rows[:5]])
    print(" bot5:", [(r['deck'],r['wr']) for r in rows[-5:]])
if __name__ == "__main__":
    main(sys.argv[1])
