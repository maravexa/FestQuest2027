#!/usr/bin/env python3
"""Build the repo-local Icons TCG balance report from an already-merged sweep.

The analysis JSON is deliberately written before HTML is rendered.  The page embeds an exact
copy of that JSON so it remains usable through ``file://`` (where browsers commonly disallow a
JSON fetch), while ``data.json`` stays the inspectable, canonical analysis artifact.
"""
import argparse
import collections
import colorsys
import copy
import json
import math
import re
import subprocess
import sys
from pathlib import Path

from build_report_data import parse_deck
from matchup_report import enrich_report

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools" / "tcg_sim"
DEFAULT_OUT = ROOT / "reports" / "deck-balance" / "latest"

FACTION_COLORS = {
    "Imperial Legion": "#ff6666", "Mages Guild": "#6688ff", "Trashfighters": "#66dd66",
    "Bards College": "#bb66ff", "Gourmet Guild": "#ffbb44", "Shadow Legion": "#05070a", "Redfang Armada": "#8b1828",
    "Crescent Academy": "#6677cc", "Painted Sirens": "#e86b94",
    "Motley Flotilla": "#bd65cc", "ScrapHaulers": "#89945c",
    "Gilded Galley": "#d6aa44", "Black Banner": "#5f6875",
}
RARITY_COLORS = {"COMMON": "#835220", "ODD": "#7a7a7a", "RARE": "#a38a00", "EXOTIC": "#631ea3"}
ELEMENT_NAMES = {0: "Fire", 1: "Storm", 2: "Frost", 3: "Poison", 4: "Magic",
                 5: "Physical", 6: "Heal", 7: "Sanguine", 8: "Hex", 9: "Shred"}
ELEMENT_COLORS = {0: "#ff4d00", 1: "#ffe633", 2: "#80e6ff", 3: "#000000", 4: "#8822cc",
                  5: "#947a66", 6: "#4de64d", 7: "#80001a", 8: "#331ae6", 9: "#555555"}
STAT_COLORS = {"HP": "#22cc22", "DMG": "#e34848", "SHD": "#4488ff", "SPD": "#b05cff",
               "SP": "#e6b94a"}
GUILD_CODE_TO_NAME = {"il": "Imperial Legion", "mg": "Mages Guild", "tf": "Trashfighters",
                      "bc": "Bards College", "gg": "Gourmet Guild", "sl": "Shadow Legion",
                      "ra": "Redfang Armada"}
VARIANT_COLORS = {"pillarmax": "#47a3ff", "mono_duo": "#7f73e6", "mono_trio": "#ba67d5",
                  "duo": "#ef8d32", "rainbow": "#ffffff", "redfang_armada": "#8b1828"}
XL_DECK_DIRS = ("pillarmax", "mono_duo", "mono_trio", "duo", "rainbow")


def pct(value):
    return round(100 * value, 1)


def slugify(value):
    return re.sub(r"[^a-z0-9]+", "-", value.lower()).strip("-")


def contrast(hex_color):
    rgb = [int(hex_color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    linear = [channel / 12.92 if channel <= 0.04045 else ((channel + 0.055) / 1.055) ** 2.4
              for channel in rgb]
    luminance = sum(channel * weight for channel, weight in zip(linear, (0.2126, 0.7152, 0.0722)))
    return "#ffffff" if 1.05 / (luminance + 0.05) >= 4.5 else "#10151d"


def offset_palette(base_colors, count):
    """Return distinguishable shades that retain the supplied faction identities."""
    if not base_colors:
        base_colors = ["#718096"]
    offsets = ((0.0, 0.0, 0.0), (0.035, 0.07, 0.02), (-0.035, -0.035, 0.06),
               (0.07, 0.11, -0.04), (-0.07, -0.08, 0.08), (0.11, 0.04, 0.04))
    result = []
    for index in range(count):
        base = base_colors[index % len(base_colors)]
        rgb = tuple(int(base[pos:pos + 2], 16) / 255 for pos in (1, 3, 5))
        hue, lightness, saturation = colorsys.rgb_to_hls(*rgb)
        hue_shift, light_shift, saturation_shift = offsets[(index // len(base_colors)) % len(offsets)]
        if saturation < 0.1:
            # Shadow Legion is deliberately achromatic: separate categories with grayscale
            # lightness offsets rather than accidentally introducing a colored hue.
            hue_shift, saturation_shift = 0.0, -saturation
        red, green, blue = colorsys.hls_to_rgb((hue + hue_shift) % 1,
            min(0.82, max(0.24, lightness + light_shift)),
            min(0.92, max(0.35, saturation + saturation_shift)))
        result.append("#" + "".join(f"{round(channel * 255):02x}" for channel in (red, green, blue)))
    return result


def art_path(card_id, prefix="../../../../"):
    season = "s26" if card_id.startswith("s26_") else "s25"
    filename = card_id.removeprefix(season + "_") + ".png"
    source = ROOT / "assets" / "card_art" / season / filename
    return prefix + "assets/card_art/" + season + "/" + filename if source.exists() else None


def deck_scheme(guild_names, rainbow=False):
    colors = [FACTION_COLORS[name] for name in guild_names if name in FACTION_COLORS]
    if rainbow:
        colors = list(FACTION_COLORS.values())
    if len(colors) == 1:
        background = colors[0]
        text = contrast(colors[0])
    elif colors:
        # A single stop per faction allows the browser to interpolate continuously instead of
        # drawing the previous hard 50/50 seams. Oklab avoids the muddy midpoint of sRGB blends.
        stops = ",".join(f"{color} {index * 100 / max(1, len(colors) - 1):.1f}%"
                         for index, color in enumerate(colors))
        background = f"linear-gradient(110deg in oklab,{stops})"
        text = "#ffffff"
    else:
        background, text = "#596273", "#ffffff"
    return {"colors": colors, "color": colors[0] if colors else "#596273",
            "background": background, "contrast": text, "mixed": len(colors) > 1,
            "shadow": "Shadow Legion" in guild_names}


def decorate_card(card, art_prefix):
    """Attach presentation-only color/art/rules fields to an analyzed card record."""
    card = copy.deepcopy(card)
    card["rarity_color"] = RARITY_COLORS.get(card.get("rarity"), "#bbbbbb")
    card["art"] = art_path(card.get("id", ""), art_prefix)
    relevant = [ability for ability in card.get("abilities", [])
                if card.get("cls") not in ("GEAR", "SPECIAL")
                or ability.get("slot") == card.get("cls")]
    display_abilities = []
    for ability in relevant:
        modifier_bits = []
        for label, key in (("HP", "health_modifier"), ("DMG", "damage_modifier"),
                           ("SHD", "shield_modifier"), ("SPD", "speed_modifier")):
            if ability.get(key):
                modifier_bits.append({"label": label, "value": ability[key],
                                      "color": STAT_COLORS[label]})
        decorated = copy.deepcopy(ability)
        decorated["modifiers"] = modifier_bits
        chance = max(0, ability.get("proc_chance", 0))
        stacks = max(1, ability.get("stack_count", 1))
        decorated["proc_pips"] = ([100] * (chance // 100) + ([chance % 100] if chance % 100 else [])) * stacks

        decorated["element_name"] = ELEMENT_NAMES.get(ability.get("element"), "Unknown")
        decorated["element_color"] = ELEMENT_COLORS.get(ability.get("element"), "#ffffff")
        display_abilities.append(decorated)
    card["display_abilities"] = display_abilities
    return card


def colored_histogram(histogram):
    return [{"element": ELEMENT_NAMES.get(int(key), str(key)),
             "color": ELEMENT_COLORS.get(int(key), "#888888"), "value": value}
            for key, value in histogram.items() if value]


def chart_rows(values, colors, labels=None):
    labels = labels or {}
    return [{"label": labels.get(key, str(key).replace("_", " ").title()), "value": value,
             "color": colors.get(key, "#888888")}
            for key, value in values.items() if isinstance(value, (int, float)) and value]


def add_numeric_tree(target, source):
    for key, value in source.items():
        if isinstance(value, dict):
            add_numeric_tree(target.setdefault(key, {}), value)
        elif isinstance(value, (int, float)):
            target[key] = target.get(key, 0) + value


def _percentile(histogram, fraction):
    values = sorted((float(value), int(count)) for value, count in histogram.items())
    total = sum(count for _, count in values)
    if not total:
        return 0
    rank = fraction * (total - 1)
    seen = 0
    for value, count in values:
        if seen + count > rank:
            return round(value, 2)
        seen += count
    return round(values[-1][0], 2)


def turn_band_series(side_telemetry):
    """Turn-indexed series from simulator moment leaves, with bands when histograms exist."""
    metrics = collections.defaultdict(dict)

    def visit(value, path, turn, side, survivors):
        if isinstance(value, dict) and {"n", "sum", "sum_sq"} <= set(value):
            observed_n = int(value["n"])
            sparse_keyword = bool(path and path[0] in
                                  ("keyword_carriers_active", "keywords_fired_cumulative"))
            n = survivors if sparse_keyword else observed_n
            if not n:
                return
            mean = value["sum"] / n
            variance = max(0, value["sum_sq"] / n - mean * mean)
            histogram = dict(value.get("hist", {}))
            has_percentiles = bool(histogram)
            if has_percentiles and sparse_keyword and observed_n < n:
                histogram["0"] = histogram.get("0", 0) + n - observed_n
            p10 = _percentile(histogram, .10) if has_percentiles else round(mean, 2)
            p50 = _percentile(histogram, .50) if has_percentiles else round(mean, 2)
            p90 = _percentile(histogram, .90) if has_percentiles else round(mean, 2)
            metrics[".".join(path)][side, turn] = {
                "turn": turn, "n": n, "mean": round(mean, 2), "sd": round(variance ** .5, 2),
                "p10": p10, "p50": p50, "p90": p90,
                "has_percentiles": has_percentiles,
            }
            return
        if isinstance(value, dict):
            for key, child in value.items():
                visit(child, [*path, str(key)], turn, side, survivors)

    for side, turns in side_telemetry.items():
        for turn, values in turns.items():
            if isinstance(values, dict):
                visit(values, [], int(turn), side, int(values.get("survivors", 0)))
    out = []
    for metric, points in sorted(metrics.items()):
        if not any(point["mean"] or point["p90"] for point in points.values()):
            continue
        parts = metric.split(".")
        if len(parts) > 1 and parts[-1].isdigit():
            parts[-1] = ELEMENT_NAMES.get(int(parts[-1]), parts[-1])
        label = " · ".join(part.replace("_", " ").title() for part in parts)
        out.append({"metric": metric, "label": label,
                    "sides": {side: [point for (point_side, _), point in
                                     sorted(points.items(), key=lambda item: item[0][1])
                                     if point_side == side]
                              for side in side_telemetry}})
    return out


def subsection_charts(data, faction_color):
    """Make one chart for every object with numeric leaves, including nested subsections."""
    charts = []
    sources = []

    def visit(value, path):
        numeric = [(key, item) for key, item in value.items()
                   if isinstance(item, (int, float)) and not isinstance(item, bool)]
        if numeric:
            sources.append((" · ".join(path) if path else "summary metrics", numeric))
        for key, item in value.items():
            if isinstance(item, dict):
                visit(item, [*path, key])

    visit(data, [])
    for name, numeric in sources:
        raw = [(str(label), value) for label, value in numeric if value != 0]
        if not raw:
            continue
        lname = name.lower()
        if "survival vs" in lname or "survival_vs" in lname:
            kind = "line"
        elif "keyword" in lname:
            kind = "bar"
        elif "share by element" in lname:
            kind = "stacked"
        elif "element" in lname or "damage" in lname:
            # Elements are nominal categories, despite several source fields retaining the
            # historical ``*_histogram`` name. Their bars must not imply a continuous axis.
            kind = "bar"
        elif "histogram" in lname or "cost" in lname:
            kind = "histogram"
        elif ("composition" in lname or "rarity" in lname or "attack types" in lname
              or "living" in lname or "slain by class" in lname or "slain by rarity" in lname
              or "resurrected by class" in lname or "resurrected by rarity" in lname):
            # Donuts are reserved for small, meaningful part-to-whole sets. A one-slice donut
            # communicates nothing, while larger sets are easier to compare as ranked bars.
            kind = "donut" if 1 < len(raw) <= 5 and max(value for _, value in raw) / sum(value for _, value in raw) >= 0.4 else "bar"
        elif name == "summary metrics" or any(token in lname for token in
                ("all cards", "icons", "minions", "tempo", "hit size", "offense profile",
                 "defense profile", "gear", "specials", "exposure")):
            kind = "metric"
        else:
            kind = "bar"
        rows = []
        palette = offset_palette([faction_color], len(raw)) if faction_color.startswith("#") else [faction_color] * len(raw)
        for index, (label, value) in enumerate(raw):
            tail = label
            color = faction_color
            if "rarity" in lname:
                color = RARITY_COLORS.get(tail.upper(), faction_color)
            elif any(word in lname for word in ("element", "damage by element")):
                try:
                    color = ELEMENT_COLORS.get(int(tail), faction_color)
                except ValueError:
                    color = faction_color
            else:
                lowered = label.lower()
                color = (STAT_COLORS["HP"] if "hp" in lowered or "heal" in lowered else
                         STAT_COLORS["DMG"] if "damage" in lowered or "attack" in lowered else
                         STAT_COLORS["SHD"] if "shield" in lowered or "defense" in lowered else
                         STAT_COLORS["SPD"] if "speed" in lowered else palette[index])
            rows.append({"label": label.replace("_", " ").title(), "value": value, "color": color})
        if kind == "histogram":
            rows = _rebucket_histogram_rows(rows)
        if kind == "line":
            rows.sort(key=lambda row: float(row["label"]) if row["label"].replace(".", "", 1).isdigit() else row["label"])
        elif kind == "bar":
            rows.sort(key=lambda row: row["value"], reverse=True)
        charts.append({"title": name.replace("_", " ").title(), "type": kind, "rows": rows})
    return charts


def detailed_stat_sections(static, empirical, faction_color):
    """Shared verbose-analysis model used by standard and XL detail pages."""
    sections = [
        {"title": "Core creature statistics", "data": {"all cards": static.get("stats_all", {}),
         "icons": static.get("stats_icons", {}), "minions": static.get("stats_minions", {})}},
        {"title": "Composition and rarity", "data": {"composition": static.get("composition", {}),
         "rarity mix": static.get("rarity_mix", {}), "copy histogram": static.get("copy_histogram", {})}},
        {"title": "Tempo and attack types", "data": {"tempo": static.get("tempo", {}),
         "attack types": static.get("attack_types", {}), "hit size": static.get("hit_size", {})}},
        {"title": "Offense and elements", "data": {"offense profile": static.get("offense_profile", {}),
         "elements": static.get("elements", {})}},
        {"title": "Defense and exposure", "data": {"defense profile": static.get("defense_profile", {}),
         "exposure": static.get("exposure", {}), "living vector": static.get("living_vector", {})}},
        {"title": "Keywords and packages", "data": {"keywords": static.get("keywords", {}),
         "keyword tech": static.get("keyword_tech", {}), "gear": static.get("gear_package", {}),
         "specials": static.get("specials_package", {})}},
        {"title": "Empirical combat telemetry", "data": empirical},
    ]
    for section in sections:
        section["charts"] = subsection_charts(section["data"], faction_color)
    return [section for section in sections if section["charts"]]


def detail_charts(static, faction_color, faction_colors=None):
    elements = static.get("elements", {})
    faction_colors = offset_palette(faction_colors or [faction_color],
                                    max(1, len(static.get("composition", {}))))
    return {
        "rarity": [{"label": name.title(), "value": static.get("rarity_mix", {}).get(name.lower(), 0),
                    "color": color} for name, color in RARITY_COLORS.items()],
        "composition": [{"label": name.title(), "value": value,
                         "color": faction_colors[index % len(faction_colors)]}
                        for index, (name, value) in enumerate(static.get("composition", {}).items())],
        "attack_elements": colored_histogram(elements.get("attack_histogram", {})),
        "defense_elements": colored_histogram(elements.get("defense_histogram", {})),
        "damage_elements": colored_histogram(static.get("offense_profile", {}).get("damage_by_element", {})),
    }


def _adaptive_bin_bounds(values, target_bins=None):
    """Choose human-friendly bounds that focus a chart on its observed numeric range."""
    if not values:
        return 0, 1, 1
    span = max(values) - min(values)
    target_bins = target_bins or min(14, max(5, round(math.sqrt(len(values)) * 1.5)))
    raw_width = max(span / target_bins, 0.1)
    magnitude = 10 ** math.floor(math.log10(raw_width))
    width = next(step * magnitude for step in (1, 2, 5, 10)
                 if step * magnitude >= raw_width)
    # Win rates are reported to tenths, but sub-point bins make labels noisy and fragile.
    width = max(1, width)
    lower = math.floor(min(values) / width) * width
    upper = math.ceil(max(values) / width) * width
    if upper <= lower:
        upper = lower + width
    return lower, upper, width


def _range_label(value):
    return f"{value:g}"


def _rebucket_histogram_rows(rows):
    """Combine dense numeric histogram points into adaptive, equal-width ranges."""
    try:
        points = [(float(row["label"]), row) for row in rows]
    except (TypeError, ValueError):
        return rows
    points.sort(key=lambda item: item[0])
    lower, upper, width = _adaptive_bin_bounds([point for point, _ in points])
    if width <= 1:
        return [row for _, row in points]
    count = max(1, round((upper - lower) / width))
    rebinned = []
    for index in range(count):
        start = lower + index * width
        end = start + width
        members = [row for point, row in points if start <= point < end
                   or index == count - 1 and point == end]
        rebinned.append({"label": f"{_range_label(start)}–{_range_label(end)}",
                         "value": sum(row["value"] for row in members),
                         "color": members[0]["color"] if members else rows[0]["color"]})
    return rebinned


def adaptive_win_distribution(rows):
    """Serialize readable, range-aware bins while retaining exact deck memberships."""
    if not rows:
        return []
    lower, upper, width = _adaptive_bin_bounds([row["win"] for row in rows])
    count = max(1, round((upper - lower) / width))
    bins = []
    for index in range(count):
        start = lower + index * width
        end = start + width
        decks = [{"name": row["name"], "page": row["page"], "guild": row.get("guild", row.get("guild_label", "")),
                  "background": row.get("background", row.get("color", "#888888")),
                  "shadow": row.get("shadow", False)}
                 for row in rows if start <= row["win"] < end
                 or index == count - 1 and row["win"] == end]
        bins.append({"label": f"{_range_label(start)}–{_range_label(end)}", "start": start,
                     "end": end, "width": width,
                     "count": len(decks), "decks": decks})
    return bins


def binned_matchup_distribution(rows):
    """Analyze matchups in readable equal-width intervals over the observed range."""
    if not rows:
        return []
    lower, upper, width = _adaptive_bin_bounds([row["win"] for row in rows], target_bins=12)
    count = max(1, round((upper - lower) / width))
    bins = []
    for index in range(count):
        low = lower + index * width
        high = low + width
        bucket = [row for row in rows if low <= row["win"] < high
                  or index == count - 1 and row["win"] == high]
        bins.append({"label": f"{_range_label(low)}–{_range_label(high)}%", "value": len(bucket),
                     "mean_turns": round(sum(row["mean_turns"] for row in bucket)
                                         / max(1, len(bucket)), 2),
                     "color": "#ef7c83" if high <= 50 else "#58c59a"})
    return bins


def deck_guild_counterplay(matchups, decks, guilds):
    """Aggregate each deck's results by opponent guild for a clustered counterplay matrix."""
    deck_by_name = {deck["name"]: deck for deck in decks}
    guild_by_name = {guild["name"]: guild for guild in guilds}
    totals = collections.defaultdict(lambda: [0.0, 0])
    for matchup in matchups:
        deck = deck_by_name[matchup["deck"]]
        opponent = deck_by_name[matchup["opponent"]]
        deck_guilds = deck.get("guild_names") or [deck.get("guild")]
        opponent_guilds = opponent.get("guild_names") or [opponent.get("guild")]
        decided = matchup.get("decided", matchup.get("games", 0))
        wins = matchup.get("wins", matchup["win"] * decided / 100)
        for deck_guild in filter(None, deck_guilds):
            for opponent_guild in filter(None, opponent_guilds):
                target = totals[(deck_guild, deck["name"], opponent_guild)]
                target[0] += wins
                target[1] += decided

    rows = []
    guild_order = [name for name in FACTION_COLORS if name in guild_by_name]
    decks_by_guild = collections.defaultdict(list)
    for deck in decks:
        for guild_name in deck.get("guild_names") or [deck.get("guild")]:
            if guild_name:
                decks_by_guild[guild_name].append(deck)
    for guild_name in guild_order:
        guild = guild_by_name[guild_name]
        for deck in sorted(decks_by_guild[guild_name], key=lambda item: item["name"]):
            for opponent_name in guild_order:
                wins, decided = totals[(guild_name, deck["name"], opponent_name)]
                if not decided:
                    continue
                opponent_guild = guild_by_name[opponent_name]
                rows.append({"group": guild_name, "group_color": guild["color"],
                             "group_contrast": guild["contrast"], "group_shadow": guild["shadow"],
                             "deck": deck["name"], "deck_page": deck["page"],
                             "opponent_guild": opponent_name,
                             "opponent_page": opponent_guild["page"],
                             "opponent_color": opponent_guild["color"],
                             "opponent_contrast": opponent_guild["contrast"],
                             "opponent_shadow": opponent_guild["shadow"],
                             "value": round(100 * wins / decided, 1), "games": decided,
                             "label": f"{deck['name']} vs {opponent_name}"})
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--merged", required=True, help="seat-combined output from merge_results.py")
    ap.add_argument("--flow-dir", help="directory containing the matching results_*.json shards")
    ap.add_argument("--vs", help="same-seed prior merged sweep for deterministic attribution")
    ap.add_argument("--stats", default=str(TOOLS / "out" / "deck_stats.json"),
                    help="static output from deck_stats.gd used by verbose deck pages")
    ap.add_argument("--xl-summary", help="optional summary.json from xl/analyze_xl.py; does not run a sweep")
    ap.add_argument("--xl-stats", help="static deck_stats.json for the XL deck union")
    ap.add_argument("--out-dir", default=str(DEFAULT_OUT))
    args = ap.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    data_path = out_dir / "data.json"
    command = [sys.executable, str(TOOLS / "build_report_data.py"),
               "--merged", args.merged, "--out", str(data_path)]
    if args.flow_dir:
        command += ["--flow-dir", args.flow_dir]
    if args.vs:
        command += ["--vs", args.vs]
    subprocess.run(command, check=True, cwd=ROOT)

    data = json.loads(data_path.read_text(encoding="utf-8"))
    merged = json.loads(Path(args.merged).read_text(encoding="utf-8"))
    keyword_analysis = {}
    if args.flow_dir:
        keyword_path = Path(args.flow_dir) / "keyword_analysis.json"
        if keyword_path.exists():
            keyword_analysis = json.loads(keyword_path.read_text(encoding="utf-8"))
    if not Path(args.stats).exists():
        raise SystemExit(f"missing static deck analysis {args.stats}; run deck_stats.gd first")
    static_blob = json.loads(Path(args.stats).read_text(encoding="utf-8"))
    static_by_name = {row["deck_name"]: row for row in static_blob.get("decks", [])}
    sim_by_name = {row["deck"]: row for row in merged["decks"]}
    deck_rows = sorted(data["decks"].values(), key=lambda row: row.get("win", 0), reverse=True)
    for row in deck_rows:
        row["color"] = FACTION_COLORS.get(row.get("guild"), "#888888")
        row["background"] = row["color"]
        row["shadow"] = row.get("guild") == "Shadow Legion"
        row["contrast"] = contrast(row["color"])
        row["slug"] = slugify(row["name"].removeprefix("EXOTIC - "))
        row["page"] = f"decks/{row['slug']}.html"
        row["roster"] = [decorate_card(card, "../../../../") for card in row.get("roster", [])]
    missing_static = [row["name"] for row in deck_rows if row["name"] not in static_by_name]
    if missing_static:
        raise SystemExit(f"static deck analysis does not match sweep; missing: {missing_static}")
    deck_identity = {row["name"]: row for row in deck_rows}
    guild_rows = []
    for name, row in sorted(data["guilds"].items(), key=lambda item: item[1]["win"], reverse=True):
        lo, hi = row["ci"]
        guild_rows.append({"name": name, **row,
                           "color": FACTION_COLORS.get(name, "#888888"),
                           "contrast": contrast(FACTION_COLORS.get(name, "#888888")),
                           "shadow": name == "Shadow Legion",
                           "slug": slugify(name), "page": f"guilds/{slugify(name)}.html",
                           "band": "strong" if lo > 50 else "weak" if hi < 50 else "competitive"})
    guild_identity = {row["name"]: row for row in guild_rows}
    for row in deck_rows:
        row["guild_page"] = guild_identity[row["guild"]]["page"]
        guild_link = guild_identity[row["guild"]]
        row["guild_links"] = [{"name": row["guild"], "page": row["guild_page"],
                               "color": guild_link["color"], "background": guild_link["color"],
                               "contrast": guild_link["contrast"], "shadow": guild_link["shadow"]}]
    matchup_rows = []
    for key, row in merged["matchups"].items():
        deck = deck_identity[row["deck"]]
        opponent = deck_identity[row["opponent"]]
        matchup_rows.append({"id": key, "deck": row["deck"], "opponent": row["opponent"],
                             "deck_color": deck["color"], "deck_contrast": deck["contrast"],
                             "opponent_color": opponent["color"], "opponent_contrast": opponent["contrast"],
                             "deck_background": deck["background"],
                             "opponent_background": opponent["background"],
                             "deck_shadow": deck["shadow"], "opponent_shadow": opponent["shadow"],
                             "opponent_page": opponent["page"],
                             "win": pct(row["win_rate"]), "ci": [pct(row["ci_low"]), pct(row["ci_high"])],
                             "wins": row["wins"],
                             "games": row["games"], "decided": row["decided"],
                             "timeouts": row["timeouts"], "mean_turns": round(row["mean_turns"], 1),
                             "mean_hp_margin": round(row.get("mean_hp_margin", 0), 1),
                             "polarized": row["polarized"], "mirror": row["deck"] == row["opponent"]})
    matchup_rows.sort(key=lambda row: abs(row["win"] - 50), reverse=True)
    unusual_decks = [row for row in deck_rows if row["ci"][0] > 50 or row["ci"][1] < 50]
    recommendations = []
    for row in unusual_decks[:3]:
        direction = "above" if row["win"] > 50 else "below"
        recommendations.append({"deck": row["name"], "priority": "high",
                                "text": f"Audit {row['name']} ({row['win']:.1f}%, 95% CI {row['ci'][0]:.1f}–{row['ci'][1]:.1f}); its interval is wholly {direction} 50%. Start with its unique-card roster and polarized matchups."})
    if not recommendations:
        recommendations.append({"priority": "monitor", "text": "No deck interval excludes 50%; retain the current set and increase the sample only if a specific matchup remains concerning."})
    bins = adaptive_win_distribution(deck_rows)
    flow_rows = []
    for row in deck_rows:
        flow = data.get("flow", {}).get(row["name"], {})
        if flow.get("n", 0):
            flow_row = {"deck": row["name"], "samples": flow["n"],
                              "attack_occupancy": round(100 * flow.get("atk_occ", 0) / flow["n"], 1),
                              "volley_turns_per_game": round(flow.get("volley", 0) / flow["n"], 2),
                              "volley_kills_per_game": round(flow.get("volley_kills", 0) / flow["n"], 3),
                              "wipe_volleys_per_game": round(flow.get("wipe_volleys", 0) / flow["n"], 4),
                              "max_specials_mean": round(flow.get("max_specials", 0) / flow["n"], 3),
                              "lead_changes_mean": round(flow.get("lead_changes", 0) / flow["n"], 3),
                              "final_lead_turn_mean": round(flow.get("final_lead_turn", 0) / flow["n"], 3)}
            if "final_lead_before_turn_10" in flow:
                flow_row["final_lead_before_turn_10"] = round(
                    100 * flow["final_lead_before_turn_10"] / flow["n"], 2)
            flow_rows.append(flow_row)
    deck_pages = {}
    for row in deck_rows:
        static = static_by_name.get(row["name"], {})
        sim = sim_by_name.get(row["name"], {})
        stat_sections = detailed_stat_sections(static, sim.get("player_seat_stats", {}), row["color"])
        deck_pages[row["slug"]] = {
            "slug": row["slug"], "deck": row, "static": static,
            "simulation": sim.get("player_seat_stats", {}),
            "turn_bands": turn_band_series({"deck": data.get("deck_turn_telemetry", {}).get(row["name"], {})}),
            "matchups": [cell for cell in matchup_rows if cell["deck"] == row["name"]],
            "stat_sections": stat_sections,
            "palettes": {"stats": STAT_COLORS, "rarities": RARITY_COLORS},
            "charts": detail_charts(static, row["color"]),
        }
    guild_pages = {}
    faction_matchup_rows = []
    for guild in guild_rows:
        members = [row for row in deck_rows if row["guild"] == guild["name"]]
        aggregate = {}
        for deck in members:
            static = static_by_name[deck["name"]]
            add_numeric_tree(aggregate, static)
        faction_matchups = []
        for opponent in guild_rows:
            cell = merged.get("faction_matrix", {}).get(f"{guild['name']}|{opponent['name']}")
            if cell:
                matchup = {"guild": opponent["name"], "page": opponent["page"],
                                         "color": opponent["color"], "contrast": opponent["contrast"],
                                         "shadow": opponent["shadow"],
                                         "win": pct(cell["win_rate"]),
                                         "ci": [pct(cell["ci_low"]), pct(cell["ci_high"])],
                                         "decided": cell["decided"]}
                faction_matchups.append(matchup)
                faction_matchup_rows.append({**matchup, "guild": guild["name"],
                                              "opponent": opponent["name"]})
        guild_pages[guild["slug"]] = {"guild": guild, "decks": members,
            "matchups": faction_matchups, "aggregate": aggregate,
            "stat_sections": [{"title": key.replace("_", " ").title(), "data": {key: value},
                               "charts": subsection_charts({key: value}, guild["color"])}
                              for key, value in aggregate.items() if isinstance(value, dict)
                              and subsection_charts({key: value}, guild["color"])],
            "charts": {**detail_charts(aggregate, guild["color"]),
                "decks": [{"label": deck["name"].removeprefix("EXOTIC - "), "value": deck["win"],
                           "color": deck["color"], "background": deck["background"],
                           "shadow": deck["shadow"], "ci": deck["ci"], "page": deck["page"]}
                          for deck in members]}}
    xl = None
    if args.xl_summary:
        raw_xl = json.loads(Path(args.xl_summary).read_text(encoding="utf-8"))
        xl_stats_path = Path(args.xl_stats) if args.xl_stats else Path(args.xl_summary).with_name("deck_stats.json")
        if not xl_stats_path.exists():
            raise SystemExit(f"missing XL static analysis {xl_stats_path}; run deck_stats.gd for the XL deck union")
        xl_static_blob = json.loads(xl_stats_path.read_text(encoding="utf-8"))
        xl_static = {row["file"].removesuffix(".tres"): row for row in xl_static_blob.get("decks", [])}
        source_decks = {}
        for family in XL_DECK_DIRS:
            for path in sorted((ROOT / "shared" / "data" / "decks" / "xl" / family).glob("*.tres")):
                parsed = parse_deck(path)
                source_decks[f"{family}/{path.stem}"] = parsed
        expected_keys = {row["deck"] for row in raw_xl["deck_rows"]}
        if any(key.startswith("redfang_armada/") for key in expected_keys):
            for path in sorted((ROOT / "shared" / "data" / "decks" / "s26" / "exotic" / "redfang_armada").glob("*.tres")):
                source_decks[f"redfang_armada/{path.stem}"] = parse_deck(path)
        if expected_keys != set(source_decks) or expected_keys != set(xl_static):
            raise SystemExit("XL sweep, source decks, and static analysis do not describe the same deck set")

        usage = collections.Counter()
        for source in source_decks.values():
            usage.update(set(source["cards"]))
        variant_labels = {"pillarmax": "Pillar Maximum", "mono_duo": "Mono Duo",
                          "mono_trio": "Mono Trio", "duo": "Duo Guild", "rainbow": "Rainbow",
                          "redfang_armada": "Redfang Armada"}
        xl_decks = []
        for analyzed in raw_xl["deck_rows"]:
            key = analyzed["deck"]
            source = source_decks[key]
            guild_names = [GUILD_CODE_TO_NAME[code] for code in analyzed["guilds"]]
            scheme = deck_scheme(guild_names, analyzed["variant"] == "rainbow")
            counts = collections.Counter(source["cards"])
            roster = []
            for card_id, count in counts.items():
                base = data.get("cards", {}).get(card_id, {"id": card_id, "name": card_id,
                    "rarity": "?", "cls": "?", "guild": "?", "subclass": "", "hp": 0,
                    "atk": 0, "def": 0, "speed": 0, "keywords": [], "abilities": []})
                card = decorate_card(base, "../../../../../")
                card.update({"count": count, "decks_using": usage[card_id], "unique": usage[card_id] == 1})
                roster.append(card)
            class_order = {"ICON": 0, "MINION": 1, "GEAR": 2, "SPECIAL": 3}
            roster.sort(key=lambda card: (class_order.get(card["cls"], 9), -card["count"], card["name"]))
            slug = slugify(key)
            xl_decks.append({**analyzed, **scheme, "key": key,
                "name": source["name"] or key, "variant_label": variant_labels[analyzed["variant"]],
                "guild_names": guild_names, "guild_label": " × ".join(guild_names) if guild_names else "Rainbow",
                "win": analyzed["wr"], "ci": [analyzed["lo"], analyzed["hi"]],
                "size": sum(counts.values()), "roster": roster, "slug": slug,
                "page": f"xl/decks/{slug}.html",
                "guild_links": [{"name": name, "page": f"xl/guilds/{slugify(name)}.html",
                    "color": FACTION_COLORS[name], "background": FACTION_COLORS[name],
                    "contrast": contrast(FACTION_COLORS[name]), "shadow": name == "Shadow Legion"}
                    for name in guild_names]})
        xl_decks.sort(key=lambda row: -row["win"])
        xl_identity = {row["key"]: row for row in xl_decks}

        xl_matchups = []
        for source in raw_xl["matchup_rows"]:
            left, right = xl_identity[source["deck"]], xl_identity[source["opponent"]]
            xl_matchups.append({**source, "deck_key": source["deck"], "opponent_key": source["opponent"],
                "deck": left["name"], "opponent": right["name"],
                "deck_page": left["page"], "opponent_page": right["page"],
                "deck_background": left["background"], "opponent_background": right["background"],
                "deck_contrast": left["contrast"], "opponent_contrast": right["contrast"],
                "deck_shadow": left["shadow"], "opponent_shadow": right["shadow"],
                "win": source["wr"], "ci": [source["lo"], source["hi"]],
                "polarized": source["lo"] > 50 or source["hi"] < 50})
        xl_matchups.sort(key=lambda row: abs(row["win"] - 50), reverse=True)

        for deck in xl_decks:
            deck["best"] = [xl_identity[deck["best"][0]]["name"], deck["best"][1]]
            deck["worst"] = [xl_identity[deck["worst"][0]]["name"], deck["worst"][1]]
        xl_matchups_by_key = collections.defaultdict(list)
        for cell in xl_matchups:
            xl_matchups_by_key[cell["deck_key"]].append(cell)
        xl_deck_pages = {}
        for deck in xl_decks:
            static = xl_static[deck["key"]]
            empirical = raw_xl.get("deck_telemetry", {}).get(deck["key"], {})
            xl_deck_pages[deck["slug"]] = {"slug": deck["slug"], "deck": deck, "static": static,
                "simulation": empirical, "flow": raw_xl.get("deck_flow", {}).get(deck["key"], {}),
                "turn_bands": turn_band_series({"deck": raw_xl.get("deck_turn_telemetry", {}).get(deck["key"], {})}),
                "matchups": xl_matchups_by_key[deck["key"]],
                "stat_sections": detailed_stat_sections(static, empirical, deck["color"]),
                "palettes": {"stats": STAT_COLORS, "rarities": RARITY_COLORS},
                "charts": detail_charts(static, deck["color"], deck["colors"])}

        xl_guilds = []
        for source in sorted(raw_xl["guild_rows"], key=lambda row: -row["win"]):
            color = FACTION_COLORS[source["name"]]
            lo, hi = source["ci"]
            xl_guilds.append({**source, "color": color, "background": color, "contrast": contrast(color),
                "shadow": source["name"] == "Shadow Legion",
                "slug": slugify(source["name"]), "page": f"xl/guilds/{slugify(source['name'])}.html",
                "band": "strong" if lo > 50 else "weak" if hi < 50 else "competitive"})
        xl_guild_identity = {row["name"]: row for row in xl_guilds}
        xl_guild_pages = {}
        xl_guild_matchups = []
        for guild in xl_guilds:
            members = [deck for deck in xl_decks if guild["name"] in deck["guild_names"]]
            aggregate = {}
            for deck in members:
                add_numeric_tree(aggregate, xl_static[deck["key"]])
            guild_matchups = []
            for cell in raw_xl["guild_matchups"]:
                if cell["guild"] != guild["name"]:
                    continue
                opponent = xl_guild_identity[cell["opponent"]]
                guild_matchups.append({"guild": opponent["name"], "page": opponent["page"],
                    "color": opponent["color"], "background": opponent["background"],
                    "contrast": opponent["contrast"], "shadow": opponent["shadow"],
                    "win": cell["win"], "ci": cell["ci"],
                    "decided": cell["games"]})
            xl_guild_matchups.extend({**cell, "guild": guild["name"], "opponent": cell["guild"]}
                                     for cell in guild_matchups)
            xl_guild_pages[guild["slug"]] = {"guild": guild, "decks": members,
                "matchups": guild_matchups, "aggregate": aggregate,
                "stat_sections": [{"title": key.replace("_", " ").title(), "data": {key: value},
                    "charts": subsection_charts({key: value}, guild["color"])}
                    for key, value in aggregate.items() if isinstance(value, dict)
                    and subsection_charts({key: value}, guild["color"])],
                "charts": {"decks": [{"label": deck["name"], "value": deck["win"],
                                        "color": deck["color"], "background": deck["background"],
                                        "shadow": deck["shadow"], "ci": deck["ci"],
                                        "page": deck["page"]}
                                       for deck in members],
                    **detail_charts(aggregate, guild["color"])}}

        variants = []
        for source in sorted(raw_xl["variant_rows"], key=lambda row: -row["win"]):
            key = source["name"]
            variant_decks = [deck for deck in xl_decks if deck["variant"] == key]
            background = (deck_scheme([], True)["background"] if key == "rainbow"
                          else VARIANT_COLORS.get(key, "#888888"))
            variants.append({**source, "key": key, "name": variant_labels[key], "color": VARIANT_COLORS[key],
                "background": background, "deck_count": len(variant_decks),
                "win_distribution": adaptive_win_distribution(variant_decks),
                "decks": [{"label": deck["name"], "value": deck["win"],
                            "color": deck["color"], "background": deck["background"],
                            "shadow": deck["shadow"]}
                           for deck in variant_decks]})
        distribution = adaptive_win_distribution(xl_decks)
        flow_rows_xl = []
        for deck in xl_decks:
            values = dict(raw_xl.get("deck_flow", {}).get(deck["key"], {}))
            if "final_lead_turn_mean" not in values and "decisive_turn_mean" in values:
                values["final_lead_turn_mean"] = values["decisive_turn_mean"]
            flow_rows_xl.append({"deck": deck["name"], "deck_key": deck["key"],
                                 "page": deck["page"], **values})
        matchup_distribution = binned_matchup_distribution(xl_matchups)
        global_sections = detailed_stat_sections({}, raw_xl.get("global_telemetry", {}), "#8d67c9")
        xl = {"source": str(Path(args.xl_summary)), "stats_source": str(xl_stats_path),
              "meta": {key: raw_xl[key] for key in ("sweep", "decks", "games", "timeouts", "mean_turns", "spread")},
              "entity_counts": {"decks": len(xl_decks), "guilds": len(xl_guilds),
                                "matchup_records": len(xl_matchups), "variants": len(variants)},
              "decks": xl_decks, "guilds": xl_guilds, "variants": variants,
              "matchups": xl_matchups, "guild_matchups": xl_guild_matchups,
              "deck_pages": xl_deck_pages, "guild_pages": xl_guild_pages,
              "flow_rows": flow_rows_xl, "telemetry_totals": raw_xl.get("global_telemetry", {}),
              "turn_bands": turn_band_series(raw_xl.get("turn_telemetry", {})),
              "stat_sections": global_sections, "distribution": distribution,
              "matchup_distribution": matchup_distribution,
              "deck_guild_counterplay": deck_guild_counterplay(xl_matchups, xl_decks, xl_guilds),
              "extreme_cells": [{**cell, "a_name": xl_identity[cell["a"]]["name"],
                                  "b_name": xl_identity[cell["b"]]["name"],
                                  "a_page": xl_identity[cell["a"]]["page"],
                                  "b_page": xl_identity[cell["b"]]["page"]}
                                 for cell in raw_xl["extreme_cells"]]}
    # Keep opponent-season denominators explicit: S26's benchmark against S25 should
    # not be diluted by its internal mirrors or hidden by an entity display filter.
    season_results = collections.defaultdict(lambda: {"wins": 0, "decided": 0})
    for match in merged["matchups"].values():
        if match["deck"] == match["opponent"]:
            continue
        for season in deck_identity[match["opponent"]].get("seasons", ["S25"]):
            totals = season_results[(match["deck"], season)]
            totals["wins"] += match["wins"]
            totals["decided"] += match["decided"]
    season_matchup_rows = [
        {"deck": name, "opponent_season": season, **totals,
         "win": pct(totals["wins"] / totals["decided"]) if totals["decided"] else None}
        for (name, season), totals in sorted(season_results.items())]
    data["report"] = {
        "title": "Deck balance audit — Standard All Seasons" if any("S26" in row.get("seasons", []) for row in deck_rows) else "Deck balance audit — S25", "schema_version": 3,
        "entity_counts": {"decks": len(deck_rows), "guilds": len(guild_rows),
                          "matchup_records": len(matchup_rows), "cards": len(data.get("cards", {}))},
        "summary": {"total_games": data["meta"]["games"], "seed": data["meta"].get("seed"),
                    "tier": data["meta"].get("tier"), "timeouts": merged["meta"].get("total_timeouts", 0),
                    "seat_win_rate": pct(merged["meta"].get("player_seat_win_rate", 0)),
                    "deck_distribution": bins},
        "guild_bands": guild_rows, "deck_rows": deck_rows, "matchup_rows": matchup_rows,
        "guild_matchup_rows": faction_matchup_rows,
        "season_matchup_rows": season_matchup_rows,
        "seasons": sorted({season for row in deck_rows for season in row.get("seasons", ["S25"])}),
        "deck_guild_counterplay": deck_guild_counterplay(matchup_rows, deck_rows, guild_rows),
        "matchup_distribution": binned_matchup_distribution(matchup_rows),
        "flow_rows": flow_rows, "telemetry_totals": data.get("stats_totals", {}),
        "keyword_rows": keyword_analysis.get("global_keywords", []),
        "keyword_caution": keyword_analysis.get("caution", ""),
        "turn_bands": turn_band_series(data.get("turn_telemetry", {})),
        "stat_sections": detailed_stat_sections({}, data.get("stats_totals", {}), "#77b6ff"),
        "palettes": {"factions": FACTION_COLORS, "rarities": RARITY_COLORS,
                     "elements": {ELEMENT_NAMES[key]: value for key, value in ELEMENT_COLORS.items()}},
        "deck_pages": deck_pages,
        "guild_pages": guild_pages,
        "xl": xl,
        "anomalies": {"decks": unusual_decks,
                      "matchups": [row for row in matchup_rows if row["polarized"] and not row["mirror"]][:30]},
        "recommendations": recommendations,
    }
    enrich_report(data, merged, args.flow_dir)
    # XL detail data is intentionally deep. Keep the canonical artifact below common repository
    # single-file limits without dropping any structure; presentation pages use the same compact
    # representation when embedding it for file:// compatibility.
    data_path.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
    subprocess.run([sys.executable, str(TOOLS / "render_balance_report.py"),
                    "--data", str(data_path), "--template", str(TOOLS / "balance_report_template.html"),
                    "--deck-template", str(TOOLS / "deck_balance_detail_template.html"),
                    "--guild-template", str(TOOLS / "guild_balance_detail_template.html"),
                    "--out", str(out_dir / "index.html")], check=True, cwd=ROOT)
    subprocess.run([sys.executable, str(TOOLS / "validate_balance_report.py"),
                    "--data", str(data_path), "--html", str(out_dir / "index.html")], check=True, cwd=ROOT)


if __name__ == "__main__":
    main()
