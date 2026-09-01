#!/usr/bin/env python3
"""Inject a sweep's report_data.json into the balance-report page template.

The page carries NO hand-typed numbers: every figure renders from the injected blob, so
regenerating after a new sweep re-sources the whole document.

  python3 tools/tcg_sim/build_report_html.py \
      --template <src>.html --data tools/tcg_sim/out/r060_std/report_data.json \
      --xl tools/tcg_sim/out/r060_xl/xl_summary.json \
      --out <dest>.html
"""
import argparse, json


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
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    data = slim(json.load(open(args.data, encoding="utf-8")))
    if args.xl:
        data["xl"] = json.load(open(args.xl, encoding="utf-8"))

    html = open(args.template, encoding="utf-8").read()
    if "__DATA__" not in html:
        raise SystemExit("template has no __DATA__ placeholder")
    # separators= keeps the blob compact; </script> can never appear inside JSON-escaped text,
    # but escape the sequence anyway so a card name could never break out of the script tag.
    blob = json.dumps(data, separators=(",", ":")).replace("</", "<\\/")
    open(args.out, "w", encoding="utf-8").write(html.replace("__DATA__", blob))
    print(f"wrote {args.out}  ({len(html) + len(blob):,} bytes, data {len(blob):,})")


if __name__ == "__main__":
    main()
