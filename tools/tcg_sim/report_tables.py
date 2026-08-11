#!/usr/bin/env python3
"""
report_tables.py — renders the markdown tables that docs/S25_EXOTIC_BALANCE_AUDIT.md is built
from, out of deck_stats.json (static) and merged.json (empirical).

Usage:
    python3 tools/tcg_sim/report_tables.py [section ...]

Sections: overview, matrix, faction, factionmatrix, statlines, keywords, elements,
          telemetry, polarized, guild <NAME>. With no arguments it prints them all.
"""

import json
import sys
from pathlib import Path

STATS = Path("tools/tcg_sim/out/deck_stats.json")
MERGED = Path("tools/tcg_sim/out/merged.json")

ELEMENTS = {0: "Fire", 1: "Storm", 2: "Frost", 3: "Poison", 4: "Magic",
            5: "Physical", 6: "Heal", 7: "Sanguine", 8: "Hex", 9: "Shred"}
CLASSES = {0: "Icon", 1: "Minion", 2: "Gear", 3: "Special"}
ATTACK_TYPES = {0: "Melee", 1: "Ranged", 2: "Spell"}


def short(name: str) -> str:
    """'EXOTIC - Wild Growth' -> 'Wild Growth'."""
    return name.split(" - ", 1)[1] if " - " in name else name


def load():
    if not STATS.exists() or not MERGED.exists():
        raise SystemExit("report_tables: run deck_stats.gd and merge_results.py first")
    return json.load(open(STATS)), json.load(open(MERGED))


def overview(stats, merged):
    print("### Deck win rates\n")
    print("| Rank | Deck | Guild | Win rate | 95% CI | Mirror | Best matchup | Worst matchup |")
    print("|-----:|------|-------|---------:|--------|-------:|--------------|---------------|")
    for rank, d in enumerate(merged["decks"], 1):
        print(f'| {rank} | {short(d["deck"])} | {d["faction"]} | **{d["win_rate"]*100:.1f}%** | '
              f'{d["ci_low"]*100:.1f}–{d["ci_high"]*100:.1f} | {d["mirror_win_rate"]*100:.0f}% | '
              f'{short(d["best"][1])} ({d["best"][0]*100:.0f}%) | '
              f'{short(d["worst"][1])} ({d["worst"][0]*100:.0f}%) |')


def matrix(stats, merged):
    names = {int(k): v for k, v in merged["deck_names"].items()}
    order = sorted(names, key=lambda i: (stats["decks"][i]["faction_name"], names[i]))
    print("\n### Matchup matrix — row deck's win rate vs column deck\n")
    head = "| vs → | " + " | ".join(short(names[j])[:11] for j in order) + " |"
    print(head)
    print("|---|" + "---:|" * len(order))
    for i in order:
        cells = []
        for j in order:
            m = merged["matchups"][f"{i}:{j}"]
            v = f'{m["win_rate"]*100:.0f}'
            cells.append(f"**{v}**" if m["polarized"] else v)
        print(f'| {short(names[i])} | ' + " | ".join(cells) + " |")
    print("\nBold = the whole 95% interval sits off 50% (a genuinely polarized matchup).")


def faction(stats, merged):
    print("\n### Guild win rates (cross-guild games only)\n")
    print("| Guild | Win rate | 95% CI | Decided games |")
    print("|-------|---------:|--------|--------------:|")
    for f in merged["factions"]:
        print(f'| {f["faction"]} | **{f["win_rate"]*100:.1f}%** | '
              f'{f["ci_low"]*100:.1f}–{f["ci_high"]*100:.1f} | {f["decided"]:,} |')


def factionmatrix(stats, merged):
    facs = [f["faction"] for f in sorted(merged["factions"], key=lambda x: x["faction"])]
    print("\n### Guild vs guild — row guild's win rate vs column guild\n")
    print("| vs → | " + " | ".join(f[:12] for f in facs) + " |")
    print("|---|" + "---:|" * len(facs))
    for a in facs:
        cells = []
        for b in facs:
            cell = merged["faction_matrix"].get(f"{a}|{b}")
            if a == b or cell is None or cell["decided"] == 0:
                cells.append("–")
            else:
                v = f'{cell["win_rate"]*100:.0f}'
                cells.append(f"**{v}**" if cell["ci_low"] > 0.5 or cell["ci_high"] < 0.5 else v)
        print(f"| {a} | " + " | ".join(cells) + " |")


def statlines(stats, merged):
    rates = {d["deck"]: d["win_rate"] for d in merged["decks"]}
    print("\n### Statlines (copy-weighted over all 40 cards)\n")
    print("| Deck | Guild | Creature HP | Atk-stance dmg | Def-stance shield | Dmg/phase | "
          "Median hit | Spawn cost | Win% |")
    print("|------|-------|------------:|---------------:|------------------:|----------:|"
          "-----------:|-----------:|-----:|")
    for r in sorted(stats["decks"], key=lambda r: -rates.get(r["deck_name"], 0)):
        s = r["stats_all"]
        print(f'| {short(r["deck_name"])} | {r["faction_name"]} | {s["hp_total"]} | '
              f'{s["eff_damage_total"]} | {s["eff_shield_total"]} | {s["damage_per_phase"]} | '
              f'{r["hit_size"]["median"]:.0f} | {r["tempo"]["total_spawn_cost"]} | '
              f'{rates.get(r["deck_name"], 0)*100:.1f} |')


def keywords(stats, merged):
    rates = {d["deck"]: d["win_rate"] for d in merged["decks"]}
    print("\n### Keyword tech density (copy-weighted)\n")
    print("| Deck | Guild | Defensive | Offensive | HP-scalers | Sustain | Auras | Win% |")
    print("|------|-------|----------:|----------:|-----------:|--------:|------:|-----:|")
    for r in sorted(stats["decks"], key=lambda r: -rates.get(r["deck_name"], 0)):
        t = r["keyword_tech_totals"]
        print(f'| {short(r["deck_name"])} | {r["faction_name"]} | {t["defensive"]} | '
              f'{t["offensive"]} | {t["hp_scalers"]} | {t["sustain"]} | {t["auras"]} | '
              f'{rates.get(r["deck_name"], 0)*100:.1f} |')


def elements(stats, merged):
    rates = {d["deck"]: d["win_rate"] for d in merged["decks"]}
    print("\n### Offensive element mix and defensive coverage\n")
    print("| Deck | Attack elements (share of damage) | Melee% | RESIST covers | RESIST_ALL | "
          "Antidote | Mean dodge | Win% |")
    print("|------|-----------------------------------|-------:|---------------|-----------:|"
          "---------:|-----------:|-----:|")
    for r in sorted(stats["decks"], key=lambda r: -rates.get(r["deck_name"], 0)):
        off = r["offense_profile"]["damage_share_by_element"]
        top = sorted(off.items(), key=lambda kv: -kv[1])[:3]
        mix = ", ".join(f"{ELEMENTS[int(e)]} {v*100:.0f}%" for e, v in top)
        dp = r["defense_profile"]
        cov = dp["resist_element_coverage"]
        cov_s = ", ".join(f"{ELEMENTS[int(e)]}×{n}" for e, n in sorted(cov.items())) or "–"
        print(f'| {short(r["deck_name"])} | {mix} | '
              f'{r["offense_profile"]["melee_damage_share"]*100:.0f}% | {cov_s} | '
              f'{dp["resist_all_bodies"]} | {dp["antidote_bodies"]} | '
              f'{dp["mean_dodge"]*100:.0f}% | {rates.get(r["deck_name"], 0)*100:.1f} |')


def telemetry(stats, merged):
    print("\n### Match telemetry, summed over each deck's player-seat games\n")
    print("| Deck | Dmg dealt | Dmg taken | Resisted | Healing | Kills | Losses | Dodges | Stuns |")
    print("|------|----------:|----------:|---------:|--------:|------:|-------:|-------:|------:|")
    for d in merged["decks"]:
        t = d["player_seat_stats"]
        kills = sum(t.get("enemy_slain_by_class", {}).values())
        losses = sum(t.get("ally_slain_by_class", {}).values())
        print(f'| {short(d["deck"])} | {t.get("player_damage_dealt",0):,.0f} | '
              f'{t.get("opponent_damage_dealt",0):,.0f} | {t.get("player_damage_resisted",0):,.0f} | '
              f'{t.get("player_healing",0):,.0f} | {kills:,.0f} | {losses:,.0f} | '
              f'{t.get("dodges_self",0):,.0f} | {t.get("stuns_enemy",0):,.0f} |')


def polarized(stats, merged):
    rows = [m for m in merged["matchups"].values()
            if m["polarized"] and m["deck"] != m["opponent"]]
    rows.sort(key=lambda m: -m["win_rate"])
    print(f"\n### Most polarized matchups ({len(rows)} of "
          f"{18*17} directed pairs are decided beyond their error bar)\n")
    print("| Winner | Loser | Win rate | 95% CI | Games |")
    print("|--------|-------|---------:|--------|------:|")
    for m in rows[:20]:
        print(f'| {short(m["deck"])} | {short(m["opponent"])} | **{m["win_rate"]*100:.1f}%** | '
              f'{m["ci_low"]*100:.1f}–{m["ci_high"]*100:.1f} | {m["decided"]:,} |')


def guild(stats, merged, target: str):
    """Every matchup for one guild's decks, grouped by opposing guild."""
    names = {int(k): v for k, v in merged["deck_names"].items()}
    fac = {d["deck_name"]: d["faction_name"] for d in stats["decks"]}
    mine = [i for i in names if fac.get(names[i], "").lower() == target.lower()]
    if not mine:
        raise SystemExit(f"report_tables: no decks for guild '{target}'")
    print(f"\n### {fac[names[mine[0]]]} — every matchup\n")
    others = sorted((i for i in names if i not in mine), key=lambda i: (fac[names[i]], names[i]))
    print("| Opponent | Guild | " + " | ".join(short(names[i]) for i in mine) + " |")
    print("|---|---|" + "---:|" * len(mine))
    for j in others:
        cells = []
        for i in mine:
            m = merged["matchups"][f"{i}:{j}"]
            v = f'{m["win_rate"]*100:.0f}%'
            cells.append(f"**{v}**" if m["polarized"] else v)
        print(f"| {short(names[j])} | {fac[names[j]]} | " + " | ".join(cells) + " |")


SECTIONS = {
    "overview": overview, "matrix": matrix, "faction": faction,
    "factionmatrix": factionmatrix, "statlines": statlines, "keywords": keywords,
    "elements": elements, "telemetry": telemetry, "polarized": polarized,
}


def main() -> None:
    stats, merged = load()
    args = sys.argv[1:]
    if not args:
        for fn in SECTIONS.values():
            fn(stats, merged)
        return
    i = 0
    while i < len(args):
        name = args[i]
        if name == "guild":
            i += 1
            guild(stats, merged, args[i])
        elif name in SECTIONS:
            SECTIONS[name](stats, merged)
        else:
            raise SystemExit(f"unknown section '{name}'")
        i += 1


if __name__ == "__main__":
    main()
