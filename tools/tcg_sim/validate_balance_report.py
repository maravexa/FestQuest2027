#!/usr/bin/env python3
"""Check that the rendered HTML is bound to every core analyzed entity."""
import argparse
import json
import re
from pathlib import Path


def chartable_subsections(value):
    """Count nested objects that contain at least one non-zero numeric leaf of their own."""
    direct = any(isinstance(item, (int, float)) and not isinstance(item, bool) and item != 0
                 for item in value.values())
    return int(direct) + sum(chartable_subsections(item) for item in value.values()
                             if isinstance(item, dict))


def validate_deck_distribution(bins, decks, label):
    if not bins or any(right["start"] != left["end"]
                       for left, right in zip(bins, bins[1:])) \
            or any(bucket["end"] <= bucket["start"] for bucket in bins):
        raise SystemExit(f"validate_balance_report: {label} distribution has invalid adaptive bins")
    members = [deck["name"] for bucket in bins for deck in bucket["decks"]]
    expected = [deck["name"] for deck in decks]
    if sorted(members) != sorted(expected) or sum(bucket["count"] for bucket in bins) != len(decks):
        raise SystemExit(f"validate_balance_report: {label} distribution does not contain every deck exactly once")


def validate_chart_orientations(sections, label):
    for section in sections:
        for chart in section.get("charts", []):
            title = chart.get("title", "").lower()
            if "keyword" in title and chart.get("type") != "bar":
                raise SystemExit(f"validate_balance_report: {label} keyword chart is not horizontal")
            if "survival vs" in title and chart.get("type") != "line":
                raise SystemExit(f"validate_balance_report: {label} survival curve is not a line chart")
            if "element" in title and "share" not in title and chart.get("type") == "histogram":
                raise SystemExit(f"validate_balance_report: {label} nominal elements are misrepresented as a histogram")
            if chart.get("type") == "donut" and len(chart.get("rows", [])) < 2:
                raise SystemExit(f"validate_balance_report: {label} contains a meaningless one-slice donut")


def validate_counterplay(rows, decks, guilds, label):
    if not rows or any(not 0 <= row.get("value", -1) <= 100 or row.get("games", 0) <= 0
                       for row in rows):
        raise SystemExit(f"validate_balance_report: {label} counterplay matrix has invalid cells")
    known_decks = {deck["name"] for deck in decks}
    known_guilds = {guild["name"] for guild in guilds}
    if any(row.get("deck") not in known_decks or row.get("group") not in known_guilds
           or row.get("opponent_guild") not in known_guilds for row in rows):
        raise SystemExit(f"validate_balance_report: {label} counterplay matrix has unknown entities")


def validate_matchup_detail(report, directory):
    detail = report.get("matchup_detail")
    if detail is None:
        return  # Older generated reports remain readable.
    from urllib.parse import parse_qs, urlsplit
    page = (directory / "matchup.html").read_text(encoding="utf-8")
    embedded = re.search(r'<script id="matchup-data" type="application/json">(.*?)</script>', page, re.S)
    if not embedded or json.loads(embedded.group(1)) != detail:
        raise SystemExit("validate_balance_report: matchup page does not embed canonical comparison data")
    for hook in ('id="deck-a"', 'id="deck-b"', 'id="swap"', "hashchange", 'aria-live="polite"', "enhanceFullscreen"):
        if hook not in page:
            raise SystemExit(f"validate_balance_report: matchup page missing {hook}")
    if detail.get('schema_version', 1) >= 2:
        for hook in ('paired-bars', 'scaling-plot', 'turn-cursor', 'card-grid', 'data-card=', 'card-search'):
            if hook not in page:
                raise SystemExit(f"validate_balance_report: missing matchup chart/roster hook {hook}")
        for deck in detail['decks']:
            source = report['deck_pages'][deck['slug']]['deck']
            if sum(c['count'] for c in deck['roster']) != source['size']:
                raise SystemExit('validate_balance_report: incomplete comparison roster')
            for card in deck['roster']:
                if card.get('art') and not (directory / card['art']).is_file():
                    raise SystemExit(f"validate_balance_report: missing comparison art {card['art']}")
        if detail.get('trajectories'):
            n = len(detail['decks'])
            if len(detail['trajectories']) != n * (n + 1) // 2:
                raise SystemExit('validate_balance_report: incomplete canonical pair trajectories')
    if len(detail["pairs"]) != len(report["matchup_rows"]):
        raise SystemExit("validate_balance_report: matchup detail coverage differs from report")
    for row in report["matchup_rows"]:
        url = urlsplit(row.get("matchup_page", ""))
        query = parse_qs(url.fragment)
        if url.path != "matchup.html" or set(query) != {"a", "b"}:
            raise SystemExit("validate_balance_report: invalid matchup link")
        a, b = query["a"][0], query["b"][0]
        p = detail["pairs"][a + ":" + b]
        if detail.get('trajectories'):
            curves = detail['trajectories'].get(p.get('scaling_key'))
            if not curves or not all(k in curves for k in ('board_dmg', 'board_shd', 'board_hp', 'samples')):
                raise SystemExit('validate_balance_report: missing core pair scaling metrics')
            for side in ('a', 'b'):
                coverage = curves['samples'][side]
                if not coverage or coverage[0][1] != p['a']['games']:
                    raise SystemExit('validate_balance_report: pair samples differ from game population')
                if any(point[3] > p['a']['games'] or point[3] < 1
                       for metric in curves.values() for point in metric[side]):
                    raise SystemExit('validate_balance_report: invalid pair metric sample count')
        for key in ("wins", "games", "decided", "timeouts"):
            if p["a"][key] != row[key]:
                raise SystemExit(f"validate_balance_report: mismatch in matchup {key}")
        if p["a"]["wins"] + p["b"]["wins"] != p["a"]["decided"]:
            raise SystemExit("validate_balance_report: matchup wins do not reconcile")
        if a != b and p["a"] != detail["pairs"][b + ":" + a]["b"]:
            raise SystemExit("validate_balance_report: reversed matchup outcomes differ")
        if p["endings"] is not None and sum(r["total"] for r in p["endings"]) != p["a"]["games"]:
            raise SystemExit("validate_balance_report: ending counts do not reconcile")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--html", required=True)
    args = ap.parse_args()
    data = json.load(open(args.data, encoding="utf-8"))
    expected = data["report"]["entity_counts"]
    html = Path(args.html).read_text(encoding="utf-8")
    if not html.lstrip().lower().startswith("<!doctype html>"):
        raise SystemExit("validate_balance_report: report is not an HTML5 document")
    for hook in ('class="topbar"', 'id="report-main"', 'id="page-tree"',
                 'aria-label="Report views"', 'aria-label="On this page"',
                 'prefers-reduced-motion', 'class="skip-link"', 'enhanceFullscreen',
                 'section-fullscreen', 'interval-chart', 'heatmap', '--fs-font: clamp',
                 '.fullscreen-capable:fullscreen .donut',
                 '.fullscreen-capable:fullscreen .card-grid',
                 '.fullscreen-capable:fullscreen .stat-pair'):
        if hook not in html:
            raise SystemExit(f"validate_balance_report: missing modern UI/accessibility hook {hook}")
    if "__REPORT_UI_CSS__" in html:
        raise SystemExit("validate_balance_report: shared UI CSS was not inlined")
    # The standalone page embeds the exact canonical JSON because file:// pages cannot reliably
    # fetch a sibling JSON file.  Checking this prevents presentation from quietly using stale
    # data even though data.json was regenerated.
    embedded = re.search(r'<script id="balance-data" type="application/json">(.*?)</script>', html, re.S)
    if not embedded:
        raise SystemExit("validate_balance_report: embedded structured data missing")
    actual_data = json.loads(embedded.group(1).replace("<\\/", "</"))
    if actual_data != data:
        raise SystemExit("validate_balance_report: index.html does not embed the canonical data.json")
    match = re.search(r'id="rendered-counts"[^>]*data-decks="(\d+)"[^>]*data-guilds="(\d+)"[^>]*data-matchups="(\d+)"[^>]*data-cards="(\d+)"', html)
    if not match:
        raise SystemExit("validate_balance_report: rendered count marker missing")
    actual = dict(zip(("decks", "guilds", "matchup_records", "cards"), map(int, match.groups())))
    if actual != expected:
        raise SystemExit(f"validate_balance_report: rendered {actual}, analyzed {expected}")
    report = data["report"]
    validate_matchup_detail(report, Path(args.html).parent)
    if report.get("schema_version", 0) < 3:
        raise SystemExit("validate_balance_report: report schema predates turn telemetry")
    if data.get("turn_telemetry") and not report.get("turn_bands"):
        raise SystemExit("validate_balance_report: populated global turn telemetry rendered no series")
    validate_deck_distribution(report["summary"]["deck_distribution"], report["deck_rows"], "standard")
    if report["palettes"]["factions"].get("Shadow Legion") != "#05070a":
        raise SystemExit("validate_balance_report: Shadow Legion palette is not the black inverted scheme")
    if any(not row.get("shadow") for row in report["deck_rows"] if row.get("guild") == "Shadow Legion"):
        raise SystemExit("validate_balance_report: a Shadow Legion deck lacks the contrast marker")
    if len(report.get("guild_matchup_rows", [])) != expected["guilds"] ** 2:
        raise SystemExit("validate_balance_report: incomplete standard guild heatmap data")
    validate_counterplay(report.get("deck_guild_counterplay", []), report["deck_rows"],
                         report["guild_bands"], "standard")
    if sum(row["value"] for row in report.get("matchup_distribution", [])) != expected["matchup_records"]:
        raise SystemExit("validate_balance_report: standard matchup histogram does not include every record")
    for binding in ("R.guild_bands", "R.deck_rows", "R.matchup_rows", "R.flow_rows",
                    "R.deck_guild_counterplay", "type:'counterplay'", "counterplay-matrix",
                    "R.turn_bands", "R.stat_sections", "R.anomalies", "R.recommendations",
                    "Final lead gained", "final_lead_before_turn_10"):
        if binding not in html:
            raise SystemExit(f"validate_balance_report: report is missing its {binding} renderer")
    xl = data["report"].get("xl")
    if xl:
        validate_deck_distribution(xl["distribution"], xl["decks"], "XL")
        for variant in xl["variants"]:
            members = [deck for deck in xl["decks"] if deck["variant"] == variant["key"]]
            validate_deck_distribution(variant["win_distribution"], members,
                                       f"XL {variant['name']}")
        validate_chart_orientations(xl.get("stat_sections", []), "XL global statistics")
        if len(xl.get("guild_matchups", [])) != xl["entity_counts"]["guilds"] ** 2:
            raise SystemExit("validate_balance_report: incomplete XL guild heatmap data")
        validate_counterplay(xl.get("deck_guild_counterplay", []), xl["decks"], xl["guilds"], "XL")
        if sum(row["value"] for row in xl.get("matchup_distribution", [])) != xl["entity_counts"]["matchup_records"]:
            raise SystemExit("validate_balance_report: XL matchup histogram does not include every record")
        if xl["meta"]["decks"] != len(xl["decks"]):
            raise SystemExit("validate_balance_report: XL summary deck count does not match its deck rows")
        analyzed_xl = {"decks": len(xl["decks"]), "guilds": len(xl["guilds"]),
                       "matchup_records": len(xl["matchups"]), "variants": len(xl["variants"])}
        if analyzed_xl != xl["entity_counts"]:
            raise SystemExit(f"validate_balance_report: XL analyzed rows {analyzed_xl} do not match entity counts {xl['entity_counts']}")
        xl_marker = re.search(r'data-xl-decks="(\d+)" data-xl-guilds="(\d+)" data-xl-matchups="(\d+)" data-xl-variants="(\d+)"', html)
        if not xl_marker:
            raise SystemExit("validate_balance_report: rendered XL count marker missing")
        rendered_xl = dict(zip(("decks", "guilds", "matchup_records", "variants"), map(int, xl_marker.groups())))
        if rendered_xl != xl["entity_counts"]:
            raise SystemExit(f"validate_balance_report: rendered XL {rendered_xl}, analyzed {xl['entity_counts']}")
        for deck in xl["decks"]:
            if deck["mixed"] and ("linear-gradient" not in deck["background"]
                                  or " in oklab" not in deck["background"]):
                raise SystemExit(f"validate_balance_report: mixed deck lacks a blended gradient: {deck['name']}")
        static_shell = html.split('<script id="balance-data"', 1)[0]
        required_xl = ('href="#xl" data-tab="xl"', 'href="#xl-guilds" data-tab="xl-guilds"',
                       'href="#xl-decks" data-tab="xl-decks"',
                       'href="#xl-matchups" data-tab="xl-matchups"',
                       'href="#xl-statistics" data-tab="xl-statistics"',
                       "Open full XL permutation analysis", "X.guilds", "X.variants",
                       "X.extreme_cells", "X.decks", "X.matchups", "X.stat_sections", "X.turn_bands",
                       "xl-guild-table", "xl-deck-table", "xl-match-table", "xl-flow-table")
        if not xl.get("guilds") or not xl.get("variants") \
                or 'href="#xl" data-tab="xl"' not in static_shell \
                or any(binding not in html for binding in required_xl):
            raise SystemExit("validate_balance_report: incomplete XL summary rendering")
    deck_dir = Path(args.html).parent / "decks"
    pages = sorted(deck_dir.glob("*.html"))
    if len(pages) != expected["decks"]:
        raise SystemExit(f"validate_balance_report: rendered {len(pages)} deck pages, analyzed {expected['decks']}")
    for slug, page_data in data["report"]["deck_pages"].items():
        page = deck_dir / f"{slug}.html"
        detail = page.read_text(encoding="utf-8") if page.exists() else ""
        deck_name = page_data["deck"]["name"]
        if data.get("deck_turn_telemetry", {}).get(deck_name) and not page_data.get("turn_bands"):
            raise SystemExit(
                f"validate_balance_report: populated turn telemetry rendered no series in {page}"
            )
        roster_count = sum(card["count"] for card in page_data["deck"]["roster"])
        marker = f'data-deck="{slug}" data-roster-cards="{roster_count}" data-matchups="{len(page_data["matchups"])}"'
        if marker not in detail:
            raise SystemExit(f"validate_balance_report: incomplete deck page {page}")
        embedded_deck = re.search(r'<script id="deck-data" type="application/json">(.*?)</script>', detail, re.S)
        if not embedded_deck or json.loads(embedded_deck.group(1).replace("<\\/", "</")) != page_data:
            raise SystemExit(f"validate_balance_report: stale structured data in {page}")
        for card in page_data["deck"]["roster"]:
            if card.get("art") and not (deck_dir / card["art"]).resolve().is_file():
                raise SystemExit(f"validate_balance_report: missing local card art {card['art']}")
        if not page_data.get("stat_sections") or any(not section.get("charts") for section in page_data["stat_sections"]):
            raise SystemExit(f"validate_balance_report: incomplete paired statistics in {page}")
        if any(len(section["charts"]) != chartable_subsections(section["data"])
               for section in page_data["stat_sections"]):
            raise SystemExit(f"validate_balance_report: a deck statistical subsection is missing its chart in {page}")
        validate_chart_orientations(page_data["stat_sections"], str(page))
        if any(any(not chart.get("rows") or chart.get("type") not in ("bar", "histogram", "stacked", "donut", "metric", "line")
                   for chart in section["charts"]) for section in page_data["stat_sections"]):
            raise SystemExit(f"validate_balance_report: invalid chart declaration in {page}")
        for card in page_data["deck"]["roster"]:
            abilities = card.get("display_abilities", [])
            if card["cls"] in ("GEAR", "SPECIAL") and not abilities:
                raise SystemExit(f"validate_balance_report: missing {card['cls']} ability section for {card['name']}")
            for ability in abilities:
                if ability.get("slot") in ("ATTACK", "DEFENSE") \
                        and (not ability.get("element_name") or not ability.get("element_color")):
                    raise SystemExit(f"validate_balance_report: missing element presentation for {card['name']}")
        for required in ('class="nav"', 'class="topbar"', 'id="page-tree"', 'class="report-section"',
                         'id="statistics"', 'id="cards-section"', 'id="filters"',
                         'ability-section', 'element-chip', 'modifier-chip'):
            if required not in detail:
                raise SystemExit(f"validate_balance_report: missing deck navigation/filter hook {required}")
        if detail.find('id="cards-section"') > detail.find('id="statistics"') \
                or 'id="cards-section" open' not in detail:
            raise SystemExit(f"validate_balance_report: card grid must precede statistics and open by default in {page}")
        if "active==='unique'&&c.unique" not in detail:
            raise SystemExit(f"validate_balance_report: missing unique-card filter in {page}")
        composition = page_data.get("charts", {}).get("composition", [])
        if len(composition) > 1 and len({row["color"] for row in composition}) < 2:
            raise SystemExit(f"validate_balance_report: card composition palette is indistinguishable in {page}")
    guild_dir = Path(args.html).parent / "guilds"
    guild_pages = sorted(guild_dir.glob("*.html"))
    if len(guild_pages) != expected["guilds"]:
        raise SystemExit(f"validate_balance_report: rendered {len(guild_pages)} guild pages, analyzed {expected['guilds']}")
    for slug, page_data in data["report"]["guild_pages"].items():
        page = guild_dir / f"{slug}.html"
        detail = page.read_text(encoding="utf-8") if page.exists() else ""
        marker = f'data-guild="{slug}" data-decks="{len(page_data["decks"])}" data-matchups="{len(page_data["matchups"])}"'
        if marker not in detail:
            raise SystemExit(f"validate_balance_report: incomplete guild page {page}")
        embedded_guild = re.search(r'<script id="guild-data" type="application/json">(.*?)</script>', detail, re.S)
        if not embedded_guild or json.loads(embedded_guild.group(1).replace("<\\/", "</")) != page_data:
            raise SystemExit(f"validate_balance_report: stale structured data in {page}")
        if not page_data.get("stat_sections") or any(not section.get("charts") for section in page_data["stat_sections"]):
            raise SystemExit(f"validate_balance_report: incomplete guild statistics in {page}")
        if any(len(section["charts"]) != chartable_subsections(section["data"])
               for section in page_data["stat_sections"]):
            raise SystemExit(f"validate_balance_report: a guild statistical subsection is missing its chart in {page}")
        validate_chart_orientations(page_data["stat_sections"], str(page))
        if any(hook not in detail for hook in ('class="nav"', 'class="topbar"', 'id="page-tree"',
                                               'class="report-section"')):
            raise SystemExit(f"validate_balance_report: missing guild navigation in {page}")
    if xl:
        xl_deck_dir = Path(args.html).parent / "xl" / "decks"
        xl_deck_pages = sorted(xl_deck_dir.glob("*.html"))
        if len(xl_deck_pages) != xl["entity_counts"]["decks"]:
            raise SystemExit(f"validate_balance_report: rendered {len(xl_deck_pages)} XL deck pages, analyzed {xl['entity_counts']['decks']}")
        for slug, page_data in xl["deck_pages"].items():
            page = xl_deck_dir / f"{slug}.html"
            detail = page.read_text(encoding="utf-8") if page.exists() else ""
            roster_count = sum(card["count"] for card in page_data["deck"]["roster"])
            marker = f'data-deck="{slug}" data-roster-cards="{roster_count}" data-matchups="{len(page_data["matchups"])}"'
            if marker not in detail:
                raise SystemExit(f"validate_balance_report: incomplete XL deck page {page}")
            embedded_deck = re.search(r'<script id="deck-data" type="application/json">(.*?)</script>', detail, re.S)
            if not embedded_deck or json.loads(embedded_deck.group(1).replace("<\\/", "</")) != page_data:
                raise SystemExit(f"validate_balance_report: stale structured XL deck data in {page}")
            # Generated S25 XL decks are 80 cards. The explicitly imported Redfang Armada
            # Standard decks participate in XL_AllSeasons unchanged, so preserve and validate
            # their source roster size instead of imposing the generated-XL invariant.
            if page_data["deck"].get("variant") != "redfang_armada" and roster_count != 80:
                raise SystemExit(f"validate_balance_report: XL deck roster is not 80 cards in {page}")
            if len(page_data["matchups"]) != xl["entity_counts"]["decks"]:
                raise SystemExit(f"validate_balance_report: XL deck does not contain the full opponent matrix in {page}")
            for card in page_data["deck"]["roster"]:
                if card.get("art") and not (xl_deck_dir / card["art"]).resolve().is_file():
                    raise SystemExit(f"validate_balance_report: missing local XL card art {card['art']}")
            if not page_data.get("stat_sections") or any(not section.get("charts") for section in page_data["stat_sections"]):
                raise SystemExit(f"validate_balance_report: incomplete XL paired statistics in {page}")
            if any(len(section["charts"]) != chartable_subsections(section["data"])
                   for section in page_data["stat_sections"]):
                raise SystemExit(f"validate_balance_report: XL statistical subsection is missing a chart in {page}")
            validate_chart_orientations(page_data["stat_sections"], str(page))
            for required in ('class="nav"', 'class="topbar"', 'id="page-tree"', 'class="report-section"',
                             'id="statistics"', 'id="cards-section"', 'id="filters"',
                             'active===\'unique\'&&c.unique'):
                if required not in detail:
                    raise SystemExit(f"validate_balance_report: missing XL deck hook {required} in {page}")
            composition = page_data.get("charts", {}).get("composition", [])
            if len(composition) > 1 and len({row["color"] for row in composition}) < 2:
                raise SystemExit(f"validate_balance_report: XL card composition palette is indistinguishable in {page}")
        xl_guild_dir = Path(args.html).parent / "xl" / "guilds"
        xl_guild_pages = sorted(xl_guild_dir.glob("*.html"))
        if len(xl_guild_pages) != xl["entity_counts"]["guilds"]:
            raise SystemExit(f"validate_balance_report: rendered {len(xl_guild_pages)} XL guild pages, analyzed {xl['entity_counts']['guilds']}")
        for slug, page_data in xl["guild_pages"].items():
            page = xl_guild_dir / f"{slug}.html"
            detail = page.read_text(encoding="utf-8") if page.exists() else ""
            marker = f'data-guild="{slug}" data-decks="{len(page_data["decks"])}" data-matchups="{len(page_data["matchups"])}"'
            if marker not in detail:
                raise SystemExit(f"validate_balance_report: incomplete XL guild page {page}")
            if len(page_data["matchups"]) != xl["entity_counts"]["guilds"]:
                raise SystemExit(f"validate_balance_report: XL guild does not contain the full guild matrix in {page}")
            embedded_guild = re.search(r'<script id="guild-data" type="application/json">(.*?)</script>', detail, re.S)
            if not embedded_guild or json.loads(embedded_guild.group(1).replace("<\\/", "</")) != page_data:
                raise SystemExit(f"validate_balance_report: stale structured XL guild data in {page}")
            if not page_data.get("stat_sections") or any(not section.get("charts") for section in page_data["stat_sections"]):
                raise SystemExit(f"validate_balance_report: incomplete XL guild statistics in {page}")
            validate_chart_orientations(page_data["stat_sections"], str(page))
            if any(hook not in detail for hook in ('class="topbar"', 'id="page-tree"', 'class="report-section"')):
                raise SystemExit(f"validate_balance_report: missing XL guild navigation/disclosure in {page}")
    print("validated rendered entity counts: " + ", ".join(f"{k}={v}" for k, v in actual.items()))
    print(f"validated deck detail pages: {len(pages)}")
    print(f"validated guild detail pages: {len(guild_pages)}")
    if xl:
        print("validated XL entity counts: " + ", ".join(f"{k}={v}" for k, v in rendered_xl.items()))
        print(f"validated XL deck detail pages: {len(xl_deck_pages)}")
        print(f"validated XL guild detail pages: {len(xl_guild_pages)}")


if __name__ == "__main__":
    main()
