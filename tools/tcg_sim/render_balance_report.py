#!/usr/bin/env python3
"""Render the self-contained local HTML shell from canonical balance data.json."""
import argparse
import json
from pathlib import Path


def prune_stale_pages(directory, expected_slugs):
    """Remove generated detail pages that are no longer present in report data."""
    expected = {f"{slug}.html" for slug in expected_slugs}
    for page in directory.glob("*.html"):
        if page.name not in expected:
            page.unlink()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--template", required=True)
    ap.add_argument("--deck-template", required=True)
    ap.add_argument("--guild-template", required=True)
    ap.add_argument("--ui-css", help="shared CSS inlined into every generated HTML page")
    ap.add_argument("--ui-js", help="shared interaction/chart JavaScript inlined into every page")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    data = json.load(open(args.data, encoding="utf-8"))
    ui_css_path = Path(args.ui_css) if args.ui_css else Path(args.template).with_name("report_ui.css")
    ui_js_path = Path(args.ui_js) if args.ui_js else Path(args.template).with_name("report_ui.js")
    ui_css = ui_css_path.read_text(encoding="utf-8")
    ui_js = ui_js_path.read_text(encoding="utf-8")
    template = open(args.template, encoding="utf-8").read()
    if "__BALANCE_DATA__" not in template:
        raise SystemExit("balance report template has no __BALANCE_DATA__ placeholder")
    blob = json.dumps(data, separators=(",", ":")).replace("</", "<\\/")
    counts = data["report"]["entity_counts"]
    rendered_counts = (f'data-decks="{counts["decks"]}" data-guilds="{counts["guilds"]}" '
                       f'data-matchups="{counts["matchup_records"]}" data-cards="{counts["cards"]}"')
    if data["report"].get("xl"):
        xl_counts = data["report"]["xl"]["entity_counts"]
        rendered_counts += (f' data-xl-decks="{xl_counts["decks"]}" data-xl-guilds="{xl_counts["guilds"]}"'
                            f' data-xl-matchups="{xl_counts["matchup_records"]}"'
                            f' data-xl-variants="{xl_counts["variants"]}"')
    output = template.replace("__BALANCE_DATA__", blob).replace("__REPORT_COUNTS__", rendered_counts)
    output = output.replace("__REPORT_UI_CSS__", ui_css)
    output = output.replace("</head>", f"<script>{ui_js}</script></head>", 1)
    open(args.out, "w", encoding="utf-8").write(output)
    if data["report"].get("matchup_detail"):
        matchup_template = Path(__file__).with_name("matchup_balance_detail_template.html").read_text(encoding="utf-8")
        matchup_blob = json.dumps(data["report"]["matchup_detail"], separators=(",", ":")).replace("</", "<\\/")
        detail = matchup_template.replace("__MATCHUP_DATA__", matchup_blob)
        detail = detail.replace("__MATCHUP_CSS__", Path(__file__).with_name("matchup_report_ui.css").read_text(encoding="utf-8"))
        detail = detail.replace("__MATCHUP_JS__", Path(__file__).with_name("matchup_report_ui.js").read_text(encoding="utf-8"))
        detail = detail.replace("__REPORT_UI_CSS__", ui_css)
        detail = detail.replace("</head>", f"<script>{ui_js}</script></head>", 1)
        Path(args.out).with_name("matchup.html").write_text(detail, encoding="utf-8")
    deck_template = open(args.deck_template, encoding="utf-8").read()
    deck_dir = Path(args.out).parent / "decks"
    deck_dir.mkdir(parents=True, exist_ok=True)
    prune_stale_pages(deck_dir, data["report"]["deck_pages"])
    for slug, deck_data in data["report"]["deck_pages"].items():
        deck_blob = json.dumps(deck_data, separators=(",", ":")).replace("</", "<\\/")
        roster_count = sum(card["count"] for card in deck_data["deck"]["roster"])
        detail = deck_template.replace("__DECK_DATA__", deck_blob).replace("__ROOT_PREFIX__", "../")
        detail = detail.replace("__REPORT_UI_CSS__", ui_css)
        detail = detail.replace("</head>", f"<script>{ui_js}</script></head>", 1)
        detail = detail.replace("__DECK_SLUG__", slug).replace("__ROSTER_COUNT__", str(roster_count))
        detail = detail.replace("__MATCHUP_COUNT__", str(len(deck_data["matchups"])))
        (deck_dir / f"{slug}.html").write_text(detail, encoding="utf-8")
    guild_template = open(args.guild_template, encoding="utf-8").read()
    guild_dir = Path(args.out).parent / "guilds"
    guild_dir.mkdir(parents=True, exist_ok=True)
    prune_stale_pages(guild_dir, data["report"]["guild_pages"])
    for slug, guild_data in data["report"]["guild_pages"].items():
        guild_blob = json.dumps(guild_data, separators=(",", ":")).replace("</", "<\\/")
        detail = guild_template.replace("__GUILD_DATA__", guild_blob).replace("__ROOT_PREFIX__", "../")
        detail = detail.replace("__REPORT_UI_CSS__", ui_css)
        detail = detail.replace("</head>", f"<script>{ui_js}</script></head>", 1)
        detail = detail.replace("__GUILD_SLUG__", slug).replace("__DECK_COUNT__", str(len(guild_data["decks"])))
        detail = detail.replace("__MATCHUP_COUNT__", str(len(guild_data["matchups"])))
        (guild_dir / f"{slug}.html").write_text(detail, encoding="utf-8")
    xl = data["report"].get("xl")
    xl_deck_count = xl_guild_count = 0
    if xl:
        xl_deck_dir = Path(args.out).parent / "xl" / "decks"
        xl_deck_dir.mkdir(parents=True, exist_ok=True)
        prune_stale_pages(xl_deck_dir, xl["deck_pages"])
        for slug, deck_data in xl["deck_pages"].items():
            deck_blob = json.dumps(deck_data, separators=(",", ":")).replace("</", "<\\/")
            roster_count = sum(card["count"] for card in deck_data["deck"]["roster"])
            detail = deck_template.replace("__DECK_DATA__", deck_blob).replace("__ROOT_PREFIX__", "../../")
            detail = detail.replace("__REPORT_UI_CSS__", ui_css)
            detail = detail.replace("</head>", f"<script>{ui_js}</script></head>", 1)
            detail = detail.replace("__DECK_SLUG__", slug).replace("__ROSTER_COUNT__", str(roster_count))
            detail = detail.replace("__MATCHUP_COUNT__", str(len(deck_data["matchups"])))
            (xl_deck_dir / f"{slug}.html").write_text(detail, encoding="utf-8")
        xl_guild_dir = Path(args.out).parent / "xl" / "guilds"
        xl_guild_dir.mkdir(parents=True, exist_ok=True)
        prune_stale_pages(xl_guild_dir, xl["guild_pages"])
        for slug, guild_data in xl["guild_pages"].items():
            guild_blob = json.dumps(guild_data, separators=(",", ":")).replace("</", "<\\/")
            detail = guild_template.replace("__GUILD_DATA__", guild_blob).replace("__ROOT_PREFIX__", "../../")
            detail = detail.replace("__REPORT_UI_CSS__", ui_css)
            detail = detail.replace("</head>", f"<script>{ui_js}</script></head>", 1)
            detail = detail.replace("__GUILD_SLUG__", slug).replace("__DECK_COUNT__", str(len(guild_data["decks"])))
            detail = detail.replace("__MATCHUP_COUNT__", str(len(guild_data["matchups"])))
            (xl_guild_dir / f"{slug}.html").write_text(detail, encoding="utf-8")
        xl_deck_count, xl_guild_count = len(xl["deck_pages"]), len(xl["guild_pages"])
    print(f"rendered {args.out}, {len(data['report']['deck_pages'])} standard deck pages, "
          f"{len(data['report']['guild_pages'])} standard guild pages, {xl_deck_count} XL deck pages, "
          f"and {xl_guild_count} XL guild pages")


if __name__ == "__main__":
    main()
