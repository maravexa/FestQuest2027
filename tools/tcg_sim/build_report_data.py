#!/usr/bin/env python3
"""Fold a merged sweep + its season-aware card/deck sources into ONE json the HTML balance report reads.

Everything the report shows is derived here rather than in the page, so the numbers in the
report and the numbers in the audit doc cannot drift: regenerate this, and both are re-sourced.

  python3 tools/tcg_sim/build_report_data.py \
      --merged tools/tcg_sim/out/r060_std/merged.json \
      --flow-dir tools/tcg_sim/out/r060_std \
      --out tools/tcg_sim/out/r060_std/report_data.json
"""
import argparse, collections, glob, gzip, json, os, re
from pathlib import Path

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CARD_DIRS = [os.path.join(ROOT, "shared/data/cards", season) for season in ("s25", "s26")]
DECK_DIR = os.path.join(ROOT, "shared/data/decks/exotic")

RARITY = {0: "COMMON", 1: "ODD", 2: "RARE", 3: "EXOTIC"}
CLASS = {0: "ICON", 1: "MINION", 2: "GEAR", 3: "SPECIAL"}
FACTION = {0: "Imperial Legion", 1: "Mages Guild", 2: "Trashfighters",
           3: "Bards College", 4: "Gourmet Guild", 5: "Shadow Legion", 6: "Redfang Armada", 7: "Crescent Academy",
           8: "Painted Sirens", 9: "Motley Flotilla", 10: "ScrapHaulers",
           11: "Gilded Galley", 12: "Black Banner"}


# Read the standard's values and element list from the runtime source used by this sweep.
_TCG_SOURCE = Path(ROOT, "autoloads/constants/tcg_constants.gd").read_text()
_CORE_SOURCE = Path(ROOT, "autoloads/constants/core_enums.gd").read_text()
_PROC_CHANCES = {name: int(value) for name, value in re.findall(
    r"const (PROC_CHANCE_\w+): int = (\d+)", _TCG_SOURCE)}
_ELEMENT_IDS = {name: int(value) for name, value in re.findall(
    r"(\w+)\s*=\s*(\d+)", _CORE_SOURCE.split("enum ElementType {", 1)[1].split("}", 1)[0])}
_PROC_ELEMENTS = {_ELEMENT_IDS[name] for name in re.findall(
    r"_Core\.ElementType\.(\w+)", re.search(r"const PROC_STANDARD_ELEMENTS:.*?= \[(.*?)\]", _TCG_SOURCE, re.S).group(1))}
_PROC_EXEMPT = set(re.findall(r'&"(\w+)"', re.search(
    r"const PROC_STANDARD_EXEMPT_KEYWORDS:.*?= \[(.*?)\]", _TCG_SOURCE, re.S).group(1)))


def _proc_chance(ability, card_class, rarity):
    if (ability["use_proc_standard"] and ability["element"] in _PROC_ELEMENTS
            and ability["keyword"] not in _PROC_EXEMPT and card_class in (0, 1)):
        name = "PROC_CHANCE_ICON" if card_class == 0 else (
            "PROC_CHANCE_MINION_COMMON" if rarity == 0 else "PROC_CHANCE_MINION_ODD")
        return _PROC_CHANCES[name]
    return ability["elemental_chance"]


def _field(section, name, default=None):
    m = re.search(r'^%s = (.+)$' % re.escape(name), section, re.M)
    return m.group(1) if m else default


def _text_field(section, name, default=""):
    """Read a quoted Godot string, including authored descriptions spanning several lines."""
    m = re.search(r'^%s = "(.*?)"$' % re.escape(name), section, re.M | re.S)
    return m.group(1).replace('\\n', '\n') if m else default


def parse_card(path):
    txt = open(path, encoding="utf-8").read()
    res = txt.split("\n[resource]\n", 1)[1] if "\n[resource]\n" in txt else txt
    cid = (_field(res, "id", '&"?"') or '&"?"').strip('&"')
    name = (_field(res, "card_name", '""') or '""').strip('"')
    rarity = int(_field(res, "rarity", "0"))
    cclass = int(_field(res, "card_class", "1"))
    faction = int(_field(res, "faction", "0"))
    subclass = (_field(res, "subclass", '""') or '""').strip('"')

    kw = re.search(r'^keywords = Array\[StringName\]\(\[(.*)\]\)$', res, re.M)
    printed = re.findall(r'&"([A-Z_!0-9]+)"', kw.group(1)) if kw else []
    ability_kw = sorted(set(re.findall(r'keyword = &"([A-Z_!0-9]+)"', txt)))

    # Ability blocks live in the sub_resources above [resource]. Follow the named slot references
    # instead of requiring ability_name: Specials commonly leave the name blank but carry their
    # entire rules text in description, and Gear splits its printed effect from its base stat block.
    ability_blocks = {}
    head = txt.split("\n[resource]\n", 1)[0]
    for match in re.finditer(r'\[sub_resource type="Resource" id="([^"]+)"\]\n(.*?)(?=\n+\[)', head + "\n[resource]", re.S):
        rid, blk = match.groups()
        if 'shared/types/card_ability.gd' not in blk and _field(blk, "ability_name", None) is None \
                and _field(blk, "description", None) is None:
            continue
        ability_blocks[rid] = {
            "name": _text_field(blk, "ability_name"),
            "desc": _text_field(blk, "description"),
            "keyword": (_field(blk, "keyword", '&""') or '&""').strip('&"'),
            "keyword_value": int(_field(blk, "keyword_value", "-1")),
            "damage_modifier": int(_field(blk, "damage_modifier", "0")),
            "shield_modifier": int(_field(blk, "shield_modifier", "0")),
            "speed_modifier": int(_field(blk, "speed_modifier", "0")),
            "health_modifier": int(_field(blk, "health_modifier", "0")),
            "element": int(_field(blk, "element", "5")),
            "elemental_chance": int(_field(blk, "elemental_chance", "0")),
            "use_proc_standard": _field(blk, "use_proc_standard", "true") == "true",
            "elemental_chance_bonus": int(_field(blk, "elemental_chance_bonus", "0")),
            "elemental_stack_immunity": _field(blk, "elemental_stack_immunity", "false") == "true",
            "stack_count": max(1, int(_field(blk, "stack_count", "1"))),
        }
    for ability in ability_blocks.values():
        if not ability["desc"] and ability["keyword"] == "OVERSHIELD_ON_KILL":
            value = ability["keyword_value"] if ability["keyword_value"] >= 0 else 2
            ability["desc"] = f"+{value} OverSHD per kill"
        ability["proc_chance"] = _proc_chance(ability, cclass, rarity)
    abilities = []
    for slot in ("attack", "defense", "passive", "gear", "special"):
        ref = re.search(rf'^{slot}_ability = SubResource\("([^"]+)"\)$', res, re.M)
        if ref and ref.group(1) in ability_blocks:
            abilities.append({"slot": slot.upper(), **ability_blocks[ref.group(1)]})
    return {
        "id": cid, "name": name, "rarity": RARITY.get(rarity, str(rarity)),
        "cls": CLASS.get(cclass, str(cclass)), "guild": FACTION.get(faction, str(faction)),
        "subclass": subclass,
        # CardDefinition's authored defaults are 1; non-creature cards explicitly serialize 0.
        "hp": int(_field(res, "hp", "1")), "atk": int(_field(res, "attack", "1")),
        "def": int(_field(res, "defense", "1")),
        "speed": int(_field(res, "speed", "1")),
        "keywords": sorted(set(printed + ability_kw)),
        "abilities": abilities,
    }


def parse_deck(path):
    txt = open(path, encoding="utf-8").read()
    res = txt.split("\n[resource]\n", 1)[1] if "\n[resource]\n" in txt else txt
    m = re.search(r'^card_ids = Array\[StringName\]\(\[(.*)\]\)$', res, re.M)
    ids = re.findall(r'&"([a-z0-9_]+)"', m.group(1)) if m else []
    return {
        "file": os.path.basename(path)[:-5],
        "name": (_field(res, "deck_name", '""') or '""').strip('"'),
        "cards": ids,
    }


def wilson(wins, n):
    if n == 0:
        return (0.0, 0.0)
    z, p = 1.96, wins / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * ((p * (1 - p) / n + z * z / (4 * n * n)) ** 0.5) / d
    return (100 * (c - h), 100 * (c + h))


def add_numeric_tree(target, source):
    """Merge nested simulator accumulators; every leaf is an additive count or moment."""
    for key, value in source.items():
        if isinstance(value, dict):
            add_numeric_tree(target.setdefault(key, {}), value)
        elif isinstance(value, (int, float)) and not isinstance(value, bool):
            target[key] = target.get(key, 0) + value


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--merged", required=True)
    ap.add_argument("--flow-dir", default=None)
    ap.add_argument("--vs", default=None,
                    help="a prior merged.json run at the SAME seed/tier — adds exact moved-cell "
                         "attribution (per-deck / per-guild deltas + the moved-cell census).")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    cards = {}
    for d in CARD_DIRS:
        for p in sorted(glob.glob(d + "/*/*.tres")):
            c = parse_card(p)
            cards[c["id"]] = c

    merged = json.load(open(args.merged, encoding="utf-8"))
    source_dirs = merged["meta"].get("deck_dir", "res://shared/data/decks/exotic/").split(",")
    decks = {}
    for directory in source_dirs:
        folder = Path(ROOT) / directory.removeprefix("res://")
        for path in sorted(folder.glob("*.tres")):
            deck = parse_deck(path)
            key = (folder.name + "/" if len(source_dirs) > 1 else "") + deck["file"]
            deck["file"] = key
            decks[key] = deck

    # merge_results has already folded both seat orders, so read its records rather than
    # re-deriving them: the report must agree with merge_results.py cell for cell.
    idx_name = {int(k): v for k, v in merged["deck_names"].items()}
    idx_file = {i: f for i, f in enumerate(merged["meta"]["deck_files"])}
    names = [idx_name[i] for i in sorted(idx_name)]

    matrix = {a: {} for a in names}
    for key, row in merged["matchups"].items():
        i, j = (int(x) for x in key.split(":"))
        matrix[idx_name[i]][idx_name[j]] = round(100 * row["win_rate"], 1)

    per_deck = {}
    for rec in merged["decks"]:
        per_deck[rec["deck"]] = {
            "win": round(100 * rec["win_rate"], 1),
            "games": rec["decided"],
            "ci": [round(100 * rec["ci_low"], 1), round(100 * rec["ci_high"], 1)],
            "mirror": round(100 * rec["mirror_win_rate"], 1),
            "mean_turns": round(rec["mean_turns"], 1),
            "best": [rec["best"][1], round(100 * rec["best"][0], 1)],
            "worst": [rec["worst"][1], round(100 * rec["worst"][0], 1)],
            "guild": rec["faction"],
        }

    name_for_file = {idx_file[i]: idx_name[i] for i in sorted(idx_name)}

    # ---- roster + uniqueness -------------------------------------------------
    # A card is "unique" to a deck when no other deck in the tier runs it. That is the
    # set a reseed can move without touching any other deck's measured result.
    usage = collections.Counter()
    for d in decks.values():
        for cid in set(d["cards"]):
            usage[cid] += 1

    deck_out = {}
    for key, d in decks.items():
        counts = collections.Counter(d["cards"])
        roster = []
        for cid, n in counts.items():
            c = cards.get(cid, {"id": cid, "name": cid, "rarity": "?", "cls": "?",
                                "guild": "?", "subclass": "", "hp": 0, "atk": 0, "def": 0,
                                "speed": 0,
                                "keywords": [], "abilities": []})
            roster.append({**c, "count": n, "decks_using": usage[cid],
                           "unique": usage[cid] == 1})
        roster.sort(key=lambda r: (["ICON", "MINION", "GEAR", "SPECIAL", "?"].index(r["cls"])
                                   if r["cls"] in ["ICON", "MINION", "GEAR", "SPECIAL", "?"] else 9,
                                   -r["count"], r["name"]))
        deck_out[key] = {
            "name": d["name"] or key, "file": key,
            "seasons": sorted({"S26" if cid.startswith("s26_") else "S25" for cid in d["cards"]}),
            "roster": roster,
            "unique_cards": sorted([r["name"] for r in roster if r["unique"]]),
            "size": sum(counts.values()),
            "by_class": dict(collections.Counter(
                r["cls"] for r in roster for _ in range(r["count"]))),
            "by_rarity": dict(collections.Counter(
                r["rarity"] for r in roster for _ in range(r["count"]))),
            **per_deck.get(name_for_file.get(key, ""), {}),
        }
        deck_out[key]["name"] = name_for_file.get(key, d["name"] or key)

    guilds_out = {f["faction"]: {"win": round(100 * f["win_rate"], 1),
                                 "games": f["decided"],
                                 "ci": [round(100 * f["ci_low"], 1),
                                        round(100 * f["ci_high"], 1)]}
                  for f in merged["factions"]}

    # ---- flow + destroyed-gear/steal telemetry ------------------------------
    flow, stats_tot = {}, {}
    turn_telemetry = {"p1": {}, "p2": {}}
    deck_turn_telemetry = collections.defaultdict(dict)
    if args.flow_dir:
        shard_paths = glob.glob(os.path.join(args.flow_dir, "results_*.json"))
        if not shard_paths:
            shard_paths = glob.glob(os.path.join(args.flow_dir, "results", "shard-*.json.gz"))
        for p in shard_paths:
            opener = gzip.open if p.endswith(".gz") else open
            with opener(p, "rt", encoding="utf-8") as handle:
                shard = json.load(handle)
            for row in shard.get("pairs", []):
                add_numeric_tree(stats_tot, row.get("stats_totals", {}))
                f = row.get("flow", {})
                for side, deck in ((1, row.get("player_deck")), (2, row.get("opponent_deck"))):
                    e = flow.setdefault(deck, collections.Counter())
                    e["n"] += f.get("n", 0)
                    e["atk_occ"] += f.get(f"p{side}_atk_occupancy_sum", 0)
                    e["volley"] += f.get(f"p{side}_volley_turns_sum", 0)
                    e["samples"] += f.get("samples_sum", 0)
                    e["volley_kills"] += f.get(f"p{side}_volley_kills", 0)
                    e["wipe_volleys"] += f.get(f"p{side}_wipe_volleys", 0)
                    e["max_specials"] += f.get(f"p{side}_max_specials_sum", 0)
                    e["lead_changes"] += f.get("lead_changes_sum", 0)
                    e["final_lead_turn"] += f.get("final_lead_turn_sum", f.get("decisive_idx_sum", 0))
                    if "final_lead_before_turn_10" in f:
                        e["final_lead_before_turn_10"] += f["final_lead_before_turn_10"]
                turns = row.get("turn_telemetry", {})
                add_numeric_tree(turn_telemetry["p1"], turns.get("p1", {}))
                add_numeric_tree(turn_telemetry["p2"], turns.get("p2", {}))
                add_numeric_tree(deck_turn_telemetry[row.get("player_deck")], turns.get("p1", {}))
                add_numeric_tree(deck_turn_telemetry[row.get("opponent_deck")], turns.get("p2", {}))
            # Current schema aggregates full histograms once per shard, and lighter moments by deck.
            # The row fallback above keeps pre-release probe files readable.
            shard_turns = shard.get("turn_telemetry", {})
            add_numeric_tree(turn_telemetry["p1"], shard_turns.get("p1", {}))
            add_numeric_tree(turn_telemetry["p2"], shard_turns.get("p2", {}))
            for deck_index, turns in shard.get("deck_turn_telemetry", {}).items():
                add_numeric_tree(deck_turn_telemetry[idx_name[int(deck_index)]], turns)

    # ---- attribution against a same-seed prior run ---------------------------
    # Determinism (README "Determinism & subsets") means an UNCHANGED cell is bit-identical
    # across runs, so a cell that differs was moved by the change, exactly. That makes this a
    # census rather than an estimate — no significance test is needed to say what moved.
    vs = None
    if args.vs:
        prior = json.load(open(args.vs, encoding="utf-8"))
        pdecks = {r["deck"]: r["win_rate"] for r in prior["decks"]}
        pfac = {f["faction"]: f["win_rate"] for f in prior["factions"]}
        pcell = {k: v["win_rate"] for k, v in prior["matchups"].items()}
        moved, involved, worst_cell = 0, collections.Counter(), (0.0, None, None)
        for k, row in merged["matchups"].items():
            if k not in pcell:
                continue
            d = 100 * (row["win_rate"] - pcell[k])
            if abs(d) > 1e-9:
                moved += 1
                i, j = (int(x) for x in k.split(":"))
                involved[idx_name[i]] += 1
                involved[idx_name[j]] += 1
                if abs(d) > abs(worst_cell[0]):
                    worst_cell = (round(d, 2), idx_name[i], idx_name[j])
        vs = {
            "label": os.path.relpath(args.vs, ROOT),
            "decks": {n: round(100 * (r["win_rate"] - pdecks[n]), 2)
                      for n, r in ((x["deck"], x) for x in merged["decks"]) if n in pdecks},
            "prior_decks": {n: round(100 * v, 1) for n, v in pdecks.items()},
            "guilds": {f["faction"]: round(100 * (f["win_rate"] - pfac[f["faction"]]), 2)
                       for f in merged["factions"] if f["faction"] in pfac},
            "moved_cells": moved, "total_cells": len(merged["matchups"]),
            "involved": involved.most_common(),
            "worst_cell": worst_cell,
        }

    json.dump({
        "vs": vs,
        "meta": {"merged": os.path.relpath(args.merged, ROOT),
                 # `matchups` stores each seat-combined off-diagonal result under both
                 # directed keys, while mirrors appear once. Re-summing it cannot recover
                 # the corpus size correctly; the merger already records the authoritative
                 # total before that presentation duplication.
                 "games": merged["meta"].get("total_games",
                                           sum(r["games"] for r in merged["matchups"].values()) // 2),
                 "seed": merged["meta"].get("base_seed"),
                 "tier": merged["meta"].get("difficulty_tier"),
                 "decks": len(deck_out)},
        "matrix": matrix, "decks": deck_out, "guilds": guilds_out,
        "cards": cards,
        "stats_totals": stats_tot,
        "flow": {k: dict(v) for k, v in flow.items()},
        "turn_telemetry": turn_telemetry,
        "deck_turn_telemetry": dict(deck_turn_telemetry),
    }, open(args.out, "w", encoding="utf-8"), indent=1)
    print(f"wrote {args.out}: {len(deck_out)} decks, {len(cards)} catalog cards, "
          f"{len(matrix)}x{len(matrix)} matrix")


if __name__ == "__main__":
    main()
