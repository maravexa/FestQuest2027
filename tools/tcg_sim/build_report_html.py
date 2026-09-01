#!/usr/bin/env python3
"""Inject a sweep's report_data.json into the balance-report page template.

The page carries NO hand-typed numbers: every figure renders from the injected blob, so
regenerating after a new sweep re-sources the whole document.

  python3 tools/tcg_sim/build_report_html.py \
      --template <src>.html --data tools/tcg_sim/out/r060_std/report_data.json \
      --xl tools/tcg_sim/out/r060_xl/xl_summary.json \
      --out <dest>.html
"""
import argparse, json, re
from html import escape as html_escape


def slim(d):
    """Drop what the page never reads. Rosters carry their own card fields already, so the
    separate `cards` index and the per-card ability blocks are pure weight in the artifact."""
    d.pop("cards", None)
    for deck in d.get("decks", {}).values():
        for row in deck.get("roster", []):
            row.pop("abilities", None)
            row.pop("subclass", None)
            row.pop("id", None)
            row.pop("def", None)
            row.pop("decks_using", None)
    return d


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--template", required=True)
    ap.add_argument("--data", required=True)
    ap.add_argument("--xl", default=None, help="optional XL summary block merged in as data.xl")
    ap.add_argument("--narrative", default=None,
                    help="json of authored prose (sub / notes / changes / findings) merged over the "
                         "measured blob. The numbers stay generated; only the words are hand-written.")
    ap.add_argument("--raw", action="store_true",
                    help="skip slim(). Required for build_tune_report_data.py output, which has a "
                         "different shape (no `cards` index, no per-deck rosters) that slim() would "
                         "walk straight past — harmless, but the flag says which pipeline this is.")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    data = json.load(open(args.data, encoding="utf-8"))
    if not args.raw:
        data = slim(data)
    if args.xl:
        data["xl"] = json.load(open(args.xl, encoding="utf-8"))
    if args.narrative:
        data.update(json.load(open(args.narrative, encoding="utf-8")))

    html = open(args.template, encoding="utf-8").read()
    if "__DATA__" not in html:
        raise SystemExit("template has no __DATA__ placeholder")
    # The page's <title> is the artifact's NAME in the browser tab and the gallery, and it is read
    # out of the file's head — not out of the injected blob, and not from anything script sets at
    # run time. So rewrite the tag here. Without this every round rendered from the same template
    # published under the previous round's name.
    if data.get("title"):
        html = re.sub(r"<title>.*?</title>", "<title>%s</title>" % html_escape(str(data["title"])),
                      html, count=1, flags=re.S)
    # separators= keeps the blob compact; </script> can never appear inside JSON-escaped text,
    # but escape the sequence anyway so a card name could never break out of the script tag.
    blob = json.dumps(data, separators=(",", ":")).replace("</", "<\\/")
    open(args.out, "w", encoding="utf-8").write(html.replace("__DATA__", blob))
    print(f"wrote {args.out}  ({len(html) + len(blob):,} bytes, data {len(blob):,})")


if __name__ == "__main__":
    main()
