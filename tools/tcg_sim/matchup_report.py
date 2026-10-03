"""Analyze Standard pair details without changing the report's historical deck baseline.

CLI enriches an existing data.json; the normal builder calls enrich_report directly.
Neither path launches simulations or reads current card/deck resources.
"""
import argparse
import json
import copy
import math
import posixpath
from pathlib import Path
from urllib.parse import urlencode

from merge_results import CONFIG_KEYS, accumulate, load_shards, wilson

ELEMENT_NAMES = dict(enumerate(("Fire", "Storm", "Frost", "Poison", "Magic", "Physical",
                                "Heal", "Sanguine", "Hex", "Shred")))


def scaling_series(a, b):
    """Combine raw moments before averaging. Store an unordered pair only once.

    Points are [absolute turn, mean, population SD, sample count]. Sparse keyword
    omissions are recorded zeroes when the side's turn sample exists.
    """
    mirror = a['player_index'] == a['opponent_index']
    parts = [(a, False)] if mirror else [(a, False), (b, True)]
    if not all('pair_turn_telemetry' in p for p, _ in parts):
        return None
    combined = {'a': {}, 'b': {}}
    for p, reverse in parts:
        for side, seat in [('a', 'p2' if reverse else 'p1'), ('b', 'p1' if reverse else 'p2')]:
            accumulate(combined[side], p['pair_turn_telemetry'][seat])
    paths = set()
    def leaves(node, prefix=''):
        if isinstance(node, dict) and {'n', 'sum', 'sum_sq'} <= node.keys():
            return {prefix: node}
        found = {}
        if isinstance(node, dict):
            for k, child in node.items():
                found.update(leaves(child, f'{prefix}.{k}' if prefix else k))
        return found
    flat = {}
    for side, turns in combined.items():
        flat[side] = {}
        for turn, values in turns.items():
            flat[side][int(turn)] = (values.get('survivors', 0), leaves(values))
            paths.update(flat[side][int(turn)][1])
    output = {}
    for path in sorted(paths):
        sparse = path.startswith(('keyword_carriers_active.', 'keywords_fired_cumulative.'))
        series = {}
        for side in ('a', 'b'):
            points = []
            for turn, (survivors, metrics) in sorted(flat[side].items()):
                leaf = metrics.get(path)
                if leaf is None and not sparse:
                    continue
                n = survivors if sparse else leaf['n']
                if n <= 0:
                    continue
                mean = (leaf['sum'] if leaf else 0) / n
                variance = max(0, (leaf['sum_sq'] if leaf else 0) / n - mean * mean)
                points.append([turn, round(mean, 3), round(math.sqrt(variance), 3), int(n)])
            series[side] = points
        output[path] = series
    output['samples'] = {side: [[turn, int(n), 0, int(n)] for turn, (n, _) in sorted(flat[side].items())]
                         for side in ('a', 'b')}
    return output


def outcome(wins, losses, timeouts):
    decided = wins + losses
    return {"wins": wins, "losses": losses, "timeouts": timeouts,
            "games": decided + timeouts, "decided": decided,
            "win": 100 * wins / decided if decided else None,
            "ci": [100 * v for v in wilson(wins, decided)] if decided else None}


def metric(total, samples, scale=1):
    return {"total": total, "samples": samples,
            "value": scale * total / samples if total is not None and samples else None}


def aggregate(parts, block, key, denominator="games", scale=1):
    """Missing fields invalidate a metric, rather than becoming measured zeroes."""
    values = [p if block is None else p.get(block, {}) for p, _ in parts]
    if not all(key in v for v in values):
        return metric(None, 0)
    if denominator == "games":
        samples = sum(p["games"] for p, _ in parts)
    else:
        if not all(denominator in v for v in values):
            return metric(None, 0)
        samples = sum(v[denominator] for v in values)
    return metric(sum(v[key] for v in values), samples, scale)


# Explicit seat mappings: never mechanically flip arbitrary telemetry keys.
SIDE_METRICS = [
    ("Damage dealt", "player_damage_dealt", "opponent_damage_dealt"),
    ("Face damage dealt", "player_face_damage_dealt", "opponent_face_damage_dealt"),
    ("Healing", "player_healing", "opponent_healing"),
    ("Damage prevented by resistance", "player_damage_resisted", "opponent_damage_resisted"),
    ("Deck-out damage received", "player_deckout_damage_taken", "opponent_deckout_damage_taken"),
    ("Creatures spawned", "player_creatures_spawned", "opponent_creatures_spawned"),
    ("Specials played", "player_specials_used", "opponent_specials_used"),
    ("SP spent", "player_sp_spent", "opponent_sp_spent"),
    ("Paid draws", "player_paid_draws", "opponent_paid_draws"),
    ("Dodges", "dodges_self", "dodges_enemy"),
    ("Stuns received (turns lost)", "stuns_self", "stuns_enemy"),
    ("Gear stolen", "steals_self", "steals_enemy"),
]


def side_metric(parts, keys, denominator=None, block="stats_totals", scale=1):
    total = samples = 0
    for p, side in parts:
        values = p.get(block, {})
        key = keys[side]
        if key not in values or denominator and denominator[side] not in values:
            return metric(None, 0)
        total += values[key]
        samples += values[denominator[side]] if denominator else p["games"]
    return metric(total, samples, scale)


def pair_detail(a, b):
    """Orient ordered rows to A/B. For mirrors A=P1, B=P2, counted once."""
    mirror = a["player_index"] == a["opponent_index"]
    left = [(a, 0)] if mirror else [(a, 0), (b, 1)]
    right = [(p, 1 - side) for p, side in left]
    wins = sum(p["player_wins" if side == 0 else "opponent_wins"] for p, side in left)
    losses = sum(p["opponent_wins" if side == 0 else "player_wins"] for p, side in left)
    timeouts = sum(p["timeouts"] for p, _ in left)
    result = {"mirror": mirror, "a": outcome(wins, losses, timeouts),
              "b": outcome(losses, wins, timeouts)}
    games = result["a"]["games"]
    result["mean_turns"] = sum(p["mean_turns"] * p["games"] for p, _ in left) / games if games else None
    hp = []
    for parts in (left, right):
        keys = ("mean_player_hp", "mean_opponent_hp")
        hp.append(sum(p[keys[s]] * p["games"] for p, s in parts) / games
                  if games and all(keys[s] in p for p, s in parts) else None)
    result["hp"] = hp
    result["hp_margin"] = hp[0] - hp[1] if None not in hp else None
    result["seats"] = [dict(label="A as P1" if not mirror else "P1", **outcome(a["player_wins"], a["opponent_wins"], a["timeouts"]))]
    if not mirror:
        result["seats"].append(dict(label="A as P2", **outcome(b["opponent_wins"], b["player_wins"], b["timeouts"])))
    result["combat"] = [{"label": label, "unit": "per game", "a": side_metric(left, keys),
                         "b": side_metric(right, keys)} for label, *keys in SIDE_METRICS]
    bank_keys = ("player_sp_banked_at_turn_end", "opponent_sp_banked_at_turn_end")
    bank_n = ("player_turn_ends_recorded", "opponent_turn_ends_recorded")
    result["combat"].append({"label": "SP banked at completed turn end", "unit": "per recorded turn end",
                             "a": side_metric(left, bank_keys, bank_n), "b": side_metric(right, bank_keys, bank_n)})
    result["breakdowns"] = []
    for label, keys, block in [
        ("Keyword fires", ("p1", "p2"), "keyword_fires"),
        ("Damage by element", ("player_damage_by_element", "opponent_damage_by_element"), "stats_totals"),
        ("Gear equipped", ("gear_equipped_by_subclass", "opponent_gear_equipped_by_subclass"), "stats_totals"),
    ]:
        sides = []
        for parts in (left, right):
            if not all(keys[s] in p.get(block, {}) for p, s in parts):
                sides.append(None)
                continue
            totals = {}
            for p, s in parts:
                for key, value in p[block][keys[s]].items():
                    totals[key] = totals.get(key, 0) + value
            sides.append(totals)
        categories = sorted(set(sides[0] or {}) | set(sides[1] or {}))
        result["breakdowns"].append({"label": label, "available": any(s is not None for s in sides),
            "rows": [{"label": ELEMENT_NAMES.get(int(key), key) if label == "Damage by element" and str(key).isdigit() else key,
                      "unit": "per game",
                      **{name: metric(values.get(key, 0), games) if values is not None else metric(None, 0)
                         for name, values in zip(("a", "b"), sides)}} for key in categories]})
    result["flow"] = []
    for label, suffix, scale in [("Volley turns", "volley_turns_sum", 1),
                                  ("Kills on volley turns", "volley_kills", 1),
                                  ("Wipe volleys", "wipe_volleys", 1),
                                  ("Attack occupancy", "atk_occupancy_sum", 100)]:
        keys = ("p1_" + suffix, "p2_" + suffix)
        result["flow"].append({"label": label, "unit": "% (mean per decided game)" if scale == 100 else "per decided game",
            "a": side_metric(left, keys, ("n", "n"), "flow", scale),
            "b": side_metric(right, keys, ("n", "n"), "flow", scale)})
    # Winning-side denominators are stored explicitly in flow, not in all-game totals.
    for parts, name in [(left, "a"), (right, "b")]:
        count = won = 0
        for p, s in parts:
            f = p.get("flow", {})
            if not all(k in f for k in ("n", "p1_wins", "comebacks_w1", "comebacks_w2")):
                count = None
                break
            count += f["comebacks_w1" if s == 0 else "comebacks_w2"]
            won += f["p1_wins"] if s == 0 else f["n"] - f["p1_wins"]
        result.setdefault("comebacks", {})[name] = metric(count, won if count is not None else 0, 100)
    result["flow"].append({"label": "Comeback wins", "unit": "% of this side's wins", **result.pop("comebacks")})
    result["texture"] = [{"label": label, "unit": unit,
                           **aggregate(left, "flow", key, denominator, scale)}
        for label, key, denominator, scale, unit in [
            ("Final lead gained", "final_lead_turn_sum", "n", 1, "turn"),
            ("Final lead before turn 10", "final_lead_before_turn_10", "n", 100, "% of decided games"),
            ("Lead changes", "lead_changes_sum", "n", 1, "per decided game"),
            ("Comeback games", "comebacks", "n", 100, "% of decided games"),
            ("First blood", "first_blood_turn_sum", "first_blood_n", 1, "turn, games with a kill"),
        ]]
    endings = {}
    first = {"wins": 0, "losses": 0, "timeouts": 0}
    ending_ok = first_ok = True
    for p, _ in left:
        stats = p.get("stats_totals", {})
        ending_ok &= "end_causes" in stats
        for key, value in stats.get("end_causes", {}).items():
            endings[key] = endings.get(key, 0) + value
        moves = stats.get("first_move_outcomes", {})
        first_ok &= all(k in moves for k in ("first_mover_wins", "second_mover_wins", "timeouts"))
        for name, key in [("wins", "first_mover_wins"), ("losses", "second_mover_wins"), ("timeouts", "timeouts")]:
            first[name] += moves.get(key, 0)
    result["endings"] = [{"label": k, **metric(v, games, 100)} for k, v in sorted(endings.items())] if ending_ok else None
    result["first_mover"] = outcome(**first) if first_ok else None
    # Descriptive leads, not a causal ranking or statistical significance claim.
    result['signals'] = []
    probes = [
        ('Damage delivery', 'Face damage dealt', 'damage_dealt_cumulative', 'DMG',
         'Does face pressure appear before the board lead? Inspect damage multipliers, attack access, and efficient removal.'),
        ('Sustain', 'Healing', 'board_hp', 'HEAL',
         'Does HP grow while the opponent cannot convert damage into kills? Inspect healing triggers, multipliers, and maximum-HP growth.'),
        ('Damage mitigation', 'Damage prevented by resistance', 'board_shd', 'RESIST',
         'Is incoming damage being neutralized? Compare SHD timing and elemental coverage, then inspect resistance and shield sources.'),
        ('Resource conversion', 'SP spent', 'sp_banked', 'SP',
         'Does banked SP convert into a sudden board advantage? Inspect deployment costs, draw access, and burst turns.'),
    ]
    for category, label, key, search, question in probes:
        row = next(r for r in result['combat'] if r['label'] == label)
        av, bv = row['a']['value'], row['b']['value']
        if av is None or bv is None or max(av, bv) <= 0 or abs(av-bv) / max(av,bv) < .15:
            continue
        result['signals'].append(dict(category=category, label=label, a=av, b=bv,
                                      metric=key, search=search, unit=row['unit'], question=question))
    return result


def matchup_url(a, b):
    return "matchup.html#" + urlencode({"a": a, "b": b})


def enrich_report(data, merged, flow_dir=None):
    report = data["report"]
    by_name = {d["name"]: d for d in report["deck_rows"]}
    files = merged["meta"]["deck_files"]
    # Folder prefixes distinguish members of a multi-folder / multi-season sweep.
    by_file = {str(d["file"]).removesuffix(".tres"): d for d in report["deck_rows"]}
    if len(by_file) != len(files) or set(by_file) != set(files):
        raise ValueError("Matchup report deck files do not match the selected sweep")
    decks = [by_file[f] for f in files]
    if len({d["slug"] for d in decks}) != len(decks):
        raise ValueError("Matchup deck URL identities are not unique")
    pairs = {}
    if flow_dir:
        root = Path(flow_dir)
        pattern = str(root / "results" / "shard-*.json.gz")
        if not list((root / "results").glob("shard-*.json.gz")):
            pattern = str(root / "results_*.json")
        meta, rows = load_shards(pattern)
        if any(meta.get(k) != merged["meta"].get(k) for k in CONFIG_KEYS):
            raise ValueError("Matchup telemetry provenance does not match merged sweep")
        pairs = {(p["player_index"], p["opponent_index"]): p for p in rows}
        expected = {(i, j) for i in range(len(decks)) for j in range(len(decks))}
        if set(pairs) != expected or len(pairs) != len(rows):
            raise ValueError("Matchup telemetry has duplicate or missing ordered pairs")
        for (i, j), p in pairs.items():
            if (p["player_deck"], p["opponent_deck"]) != (decks[i]["name"], decks[j]["name"]):
                raise ValueError("Ordered-pair telemetry names disagree with sweep identities")
    details = {}
    trajectories = {}
    for key, m in merged["matchups"].items():
        i, j = map(int, key.split(":"))
        a, b = decks[i], decks[j]
        if (a["name"], b["name"]) != (m["deck"], m["opponent"]):
            raise ValueError("Matchup names disagree with sweep deck-file identities")
        if pairs:
            detail = pair_detail(pairs[i, j], pairs[j, i])
            scaling_key = decks[min(i, j)]["slug"] + ':' + decks[max(i, j)]["slug"]
            if i <= j:
                series = scaling_series(pairs[i, j], pairs[j, i])
                if series:
                    trajectories[scaling_key] = series
            detail['scaling_key'] = scaling_key
            detail['scaling_reversed'] = i > j
            for field in ("wins", "games", "decided", "timeouts"):
                if detail["a"][field] != m[field]:
                    raise ValueError(f"Matchup telemetry disagrees with merged {key}: {field}")
        else:
            detail = {"mirror": i == j, "a": outcome(m["wins"], m["decided"] - m["wins"], m["timeouts"]),
                      "b": outcome(m["decided"] - m["wins"], m["wins"], m["timeouts"]),
                      "mean_turns": m["mean_turns"], "hp": [m.get("mean_deck_hp"), m.get("mean_opponent_hp")],
                      "hp_margin": m.get("mean_hp_margin"), "seats": [], "combat": [], "flow": [],
                      "texture": [], "breakdowns": [], "endings": None, "first_mover": None}
            if i == j:  # merger averages the two mirror seats' HP; do not call that seat-specific.
                detail.update(hp=[None, None], hp_margin=None)
        details[a["slug"] + ":" + b["slug"]] = detail
    compact = [{k: d[k] for k in ("slug", "name", "guild", "color", "contrast", "shadow", "page", "win", "size", "unique_cards", "by_class")}
               for d in decks]
    for target, deck in zip(compact, decks):
        page = report['deck_pages'].get(deck['slug'], {})
        target['roster'] = copy.deepcopy(deck.get('roster', []))
        for card in target['roster']:
            if card.get('art'):
                card['art'] = posixpath.normpath(posixpath.join(posixpath.dirname(deck['page']), card['art']))
        target['costs'] = page.get('static', {}).get('tempo', {}).get('cost_histogram', {})
        target['deck_scaling'] = {m['metric']: [[p['turn'], p['mean'], p['sd'], p['n']]
                                 for p in m['sides'].get('deck', [])] for m in page.get('turn_bands', [])}
    stats_palette = next(iter(report['deck_pages'].values()), {}).get('palettes', {}).get('stats', {})
    report["matchup_detail"] = {"schema_version": 2, "decks": compact, "pairs": details,
        'trajectories': trajectories, 'point_fields': ['turn', 'mean', 'sd', 'n'],
        'palettes': {**report.get('palettes', {}), 'stats': stats_palette},
        "rich_telemetry": bool(pairs), "meta": {k: merged["meta"].get(k) for k in
            ("run_id", "manifest_id", "source_revision", "base_seed", "difficulty_tier", "tier_p1", "tier_p2",
             "features_p1", "features_p2", "telemetry_profile", "rules_path", "match_rules")}}
    def link(row):
        row["matchup_page"] = matchup_url(by_name[row["deck"]]["slug"], by_name[row["opponent"]]["slug"])
    for row in report["matchup_rows"]:
        link(row)
        detail = details[by_name[row["deck"]]["slug"] + ":" + by_name[row["opponent"]]["slug"]]
        for field in ("wins", "games", "decided", "timeouts"):
            if row[field] != detail["a"][field]:
                raise ValueError("Existing report does not match the selected merged sweep")
    for page in report["deck_pages"].values():
        for row in page["matchups"]:
            link(row)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--data", required=True)
    ap.add_argument("--merged", required=True)
    ap.add_argument("--flow-dir")
    args = ap.parse_args()
    path = Path(args.data)
    data = json.loads(path.read_text())
    enrich_report(data, json.loads(Path(args.merged).read_text()), args.flow_dir)
    path.write_text(json.dumps(data, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    main()
