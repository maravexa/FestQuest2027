#!/usr/bin/env python3
"""Fold one XL sweep's sharded sim output into seat-combined matchups + rollups.
Usage: analyze_xl.py <sweep_dir> -> writes <sweep_dir>/summary.json and prints a report."""
import glob, gzip, json, math, sys, os, collections

Z = 1.959964
def wilson(w, n):
    if n <= 0: return (0.0, 1.0)
    p = w / n
    d = 1 + Z*Z/n
    c = (p + Z*Z/(2*n)) / d
    m = Z * math.sqrt(p*(1-p)/n + Z*Z/(4*n*n)) / d
    return (max(0, c-m), min(1, c+m))

GUILD_OF = {"il":"Imperial Legion","mg":"Mages Guild","tf":"Trashfighters","bc":"Bards College","gg":"Gourmet Guild","sl":"Shadow Legion","ra":"Redfang Armada"}


def add_numeric_tree(target, source):
    """Add every numeric leaf in source into target without flattening its meaning."""
    for key, value in source.items():
        if isinstance(value, dict):
            add_numeric_tree(target.setdefault(key, {}), value)
        elif isinstance(value, (int, float)) and not isinstance(value, bool):
            target[key] = target.get(key, 0) + value

def classify(stem):
    """(variant, guilds, label) from a deck file stem (optionally 'folder/stem')."""
    folder = ""
    if "/" in stem: folder, stem = stem.split("/", 1)
    if folder == "redfang_armada":
        return ("redfang_armada", ["ra"], stem)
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
    deck_telemetry = collections.defaultdict(dict)
    deck_flow = collections.defaultdict(collections.Counter)
    global_telemetry = {}
    deck_turn_telemetry = collections.defaultdict(dict)
    turn_telemetry = {"p1": {}, "p2": {}}
    shard_paths = sorted(glob.glob(os.path.join(sweep_dir, "results_*.json")))
    if not shard_paths:
        shard_paths = sorted(glob.glob(os.path.join(sweep_dir, "results", "shard-*.json.gz")))
    for f in shard_paths:
        opener = gzip.open if f.endswith(".gz") else open
        with opener(f, "rt", encoding="utf-8") as handle:
            d = json.load(handle)
        if decks is None: decks = d["meta"]["deck_files"]
        for p in d["pairs"]:
            i, j = p["player_index"], p["opponent_index"]
            decided = p["games"] - p["timeouts"]
            a = agg[(i,j)]
            a[0] += p["player_wins"]; a[1] += decided; a[2] += p["timeouts"]; a[3] += p["mean_turns"]*p["games"]
            stats = p.get("stats_totals", {})
            # Every deck plays every opponent in the player seat, so player-seat aggregation gives
            # each deck the same empirical sample shape without trying to reinterpret side-labelled
            # telemetry fields after the fact.
            add_numeric_tree(deck_telemetry[i], stats)
            add_numeric_tree(global_telemetry, stats)
            flow = p.get("flow", {})
            for deck_idx, side in ((i, 1), (j, 2)):
                out = deck_flow[deck_idx]
                out["games"] += flow.get("n", 0)
                out["samples"] += flow.get("samples_sum", 0)
                out["attack_occupancy_sum"] += flow.get(f"p{side}_atk_occupancy_sum", 0)
                out["volley_turns_sum"] += flow.get(f"p{side}_volley_turns_sum", 0)
                out["volley_kills"] += flow.get(f"p{side}_volley_kills", 0)
                out["wipe_volleys"] += flow.get(f"p{side}_wipe_volleys", 0)
                out["max_specials_sum"] += flow.get(f"p{side}_max_specials_sum", 0)
                out["lead_changes_sum"] += flow.get("lead_changes_sum", 0)
                out["final_lead_turn_sum"] += flow.get("final_lead_turn_sum", flow.get("decisive_idx_sum", 0))
                if "final_lead_before_turn_10" in flow:
                    out["final_lead_before_turn_10"] += flow["final_lead_before_turn_10"]
            turns = p.get("turn_telemetry", {})
            add_numeric_tree(turn_telemetry["p1"], turns.get("p1", {}))
            add_numeric_tree(turn_telemetry["p2"], turns.get("p2", {}))
            add_numeric_tree(deck_turn_telemetry[i], turns.get("p1", {}))
            add_numeric_tree(deck_turn_telemetry[j], turns.get("p2", {}))
        shard_turns = d.get("turn_telemetry", {})
        add_numeric_tree(turn_telemetry["p1"], shard_turns.get("p1", {}))
        add_numeric_tree(turn_telemetry["p2"], shard_turns.get("p2", {}))
        for deck_index, turns in d.get("deck_turn_telemetry", {}).items():
            add_numeric_tree(deck_turn_telemetry[int(deck_index)], turns)
    return decks, agg, deck_telemetry, deck_flow, global_telemetry, deck_turn_telemetry, turn_telemetry


def flow_row(values):
    games = max(1, values.get("games", 0))
    row = {
        "games": values.get("games", 0),
        "samples": values.get("samples", 0),
        "attack_occupancy": round(100 * values.get("attack_occupancy_sum", 0) / games, 2),
        "volley_turns_per_game": round(values.get("volley_turns_sum", 0) / games, 3),
        "volley_kills_per_game": round(values.get("volley_kills", 0) / games, 3),
        "wipe_volleys_per_game": round(values.get("wipe_volleys", 0) / games, 4),
        "max_specials_mean": round(values.get("max_specials_sum", 0) / games, 3),
        "lead_changes_mean": round(values.get("lead_changes_sum", 0) / games, 3),
        "final_lead_turn_mean": round(values.get("final_lead_turn_sum", 0) / games, 3),
    }
    if "final_lead_before_turn_10" in values:
        row["final_lead_before_turn_10"] = round(
            100 * values["final_lead_before_turn_10"] / games, 2)
    return row

def main(sweep_dir):
    (decks, agg, deck_telemetry, deck_flow, global_telemetry,
     deck_turn_telemetry, turn_telemetry) = load(sweep_dir)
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
    matchup_rows = []
    for i in range(n):
        for j in range(n):
            a = agg.get((i, j))
            if a is None:
                continue
            if i == j:
                wins, decided, timeouts = a[0], a[1], a[2]
                total_turns, games = a[3], decided + timeouts
            else:
                b = agg.get((j, i))
                if b is None:
                    continue
                wins, decided = cell[(i, j)]
                timeouts = a[2] + b[2]
                total_turns, games = a[3] + b[3], decided + timeouts
            lo, hi = wilson(wins, decided)
            matchup_rows.append({
                "deck": decks[i], "opponent": decks[j], "deck_index": i, "opponent_index": j,
                "wins": wins, "wr": round(100 * wins / max(1, decided), 2),
                "lo": round(100 * lo, 1), "hi": round(100 * hi, 1),
                "games": games, "decided": decided, "timeouts": timeouts,
                "mean_turns": round(total_turns / max(1, games), 2), "mirror": i == j,
            })

    by_deck_matchups = collections.defaultdict(list)
    for matchup in matchup_rows:
        by_deck_matchups[matchup["deck_index"]].append(matchup)

    rows = []
    for i in range(n):
        w, tot = deck_tot[i]
        v, gs, lbl = classify(decks[i])
        lo, hi = wilson(w, tot)
        non_mirrors = [m for m in by_deck_matchups[i] if not m["mirror"]]
        mirror = next((m for m in by_deck_matchups[i] if m["mirror"]), None)
        best = max(non_mirrors, key=lambda m: m["wr"])
        worst = min(non_mirrors, key=lambda m: m["wr"])
        turn_games = sum(m["games"] for m in by_deck_matchups[i])
        mean_turns = sum(m["mean_turns"] * m["games"] for m in by_deck_matchups[i]) / max(1, turn_games)
        rows.append(dict(deck=decks[i], variant=v, guilds=gs, wr=round(100*w/max(1,tot),2),
                         lo=round(100*lo,1), hi=round(100*hi,1), games=tot,
                         mirror=mirror["wr"] if mirror else 0,
                         mean_turns=round(mean_turns, 2),
                         best=[best["opponent"], best["wr"]],
                         worst=[worst["opponent"], worst["wr"]]))
    rows.sort(key=lambda r: -r["wr"])
    # variant + guild rollups
    var_tot = collections.defaultdict(lambda:[0,0]); guild_tot = collections.defaultdict(lambda:[0,0])
    for i in range(n):
        v, gs, _ = classify(decks[i]); w, tot = deck_tot[i]
        var_tot[v][0] += w; var_tot[v][1] += tot
        for g in gs: guild_tot[g][0] += w; guild_tot[g][1] += tot
    variant_rows = []
    for variant, (wins, total) in sorted(var_tot.items()):
        lo, hi = wilson(wins, total)
        variant_rows.append({"name": variant, "win": round(100*wins/max(1,total), 2),
                             "ci": [round(100*lo, 1), round(100*hi, 1)], "games": total})
    guild_rows = []
    for guild, (wins, total) in sorted(guild_tot.items()):
        lo, hi = wilson(wins, total)
        guild_rows.append({"name": GUILD_OF.get(guild, guild), "code": guild,
                           "win": round(100*wins/max(1,total), 2),
                           "ci": [round(100*lo, 1), round(100*hi, 1)], "games": total})

    # Guild-attributed matchup rows. Mixed decks contribute to each guild they contain, matching
    # the guild rollup definition above; rainbow exploit decks remain a separate variant rather
    # than being silently assigned to every guild.
    guild_matchup_totals = collections.defaultdict(lambda: [0, 0])
    for matchup in matchup_rows:
        _, left_guilds, _ = classify(matchup["deck"])
        _, right_guilds, _ = classify(matchup["opponent"])
        for left in left_guilds:
            for right in right_guilds:
                target = guild_matchup_totals[(left, right)]
                target[0] += matchup["wins"]
                target[1] += matchup["decided"]
    guild_matchups = []
    for (left, right), (wins, total) in sorted(guild_matchup_totals.items()):
        lo, hi = wilson(wins, total)
        guild_matchups.append({"guild": GUILD_OF[left], "opponent": GUILD_OF[right],
                               "win": round(100*wins/max(1,total), 2),
                               "ci": [round(100*lo, 1), round(100*hi, 1)], "games": total})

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
        variant_rows=variant_rows,
        guild_rows=guild_rows,
        matchup_rows=matchup_rows,
        guild_matchups=guild_matchups,
        deck_telemetry={decks[i]: values for i, values in deck_telemetry.items()},
        deck_flow={decks[i]: flow_row(values) for i, values in deck_flow.items()},
        global_telemetry=global_telemetry,
        deck_turn_telemetry={decks[i]: values for i, values in deck_turn_telemetry.items()},
        turn_telemetry=turn_telemetry,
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
