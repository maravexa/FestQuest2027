#!/usr/bin/env python3
"""
migrate_decks.py — Python implementation of convert_decks.gd
Converts starter deck JSON files to Godot 4 format=3 .tres files.

Usage: python3 migrate_decks.py
"""

import json
import os
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
PROJECT_ROOT = Path(__file__).parent
DECKS_JSON_DIR = PROJECT_ROOT / "shared" / "migrate" / "decks"
OUTPUT_DIR = PROJECT_ROOT / "shared" / "data" / "decks" / "starter_decks"
CARDS_DIR = PROJECT_ROOT / "shared" / "data" / "cards" / "s25"

DECK_DEF_SCRIPT = "res://shared/types/deck_definition.gd"

# ---------------------------------------------------------------------------
# Deck mode sizes for validation
# ---------------------------------------------------------------------------
DECK_MODE_SIZES = {
    "STANDARD": 40,
    "XL": 80,
    "RAINBOW": 40,  # can be 40 or 80 — check minimum
    "TEST": 10,
}


def gd_string(s: str) -> str:
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'


def gd_stringname(s: str) -> str:
    return '&"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'


def load_deck_objects(path: Path) -> list:
    with open(path, 'r', encoding='utf-8') as f:
        data = json.load(f)
    if isinstance(data, list):
        return data
    elif isinstance(data, dict):
        return [data]
    print(f"  WARNING: Unexpected JSON structure in {path.name}")
    return []


def convert_deck_to_tres(data: dict, known_card_ids: set, warnings: list) -> tuple:
    """Returns (tres_content, filename) or (None, None) on error."""
    deck_name = data.get("name", "")
    if not deck_name:
        warnings.append("Deck entry missing 'name' field, skipping")
        return None, None

    raw_cards = data.get("cards", [])
    card_ids = [str(c) for c in raw_cards]

    # Validate card IDs exist
    for cid in card_ids:
        if cid not in known_card_ids:
            warnings.append(f"Card '{cid}' in '{deck_name}' not found in s25 cards")

    # Validate deck size
    mode_str = data.get("game_mode", "STANDARD")
    expected_size = DECK_MODE_SIZES.get(mode_str, 40)
    if len(card_ids) != expected_size:
        warnings.append(f"'{deck_name}': expected {expected_size} cards for {mode_str}, got {len(card_ids)}")

    # Build .tres content
    lines = []
    lines.append(f'[gd_resource type="Resource" script_class="DeckDefinition" load_steps=2 format=3]')
    lines.append('')
    lines.append(f'[ext_resource type="Script" path="{DECK_DEF_SCRIPT}" id="1_deckdef"]')
    lines.append('')
    lines.append('[resource]')
    lines.append('script = ExtResource("1_deckdef")')
    lines.append(f'deck_name = {gd_string(deck_name)}')

    if card_ids:
        sn_list = ", ".join(gd_stringname(cid) for cid in card_ids)
        lines.append(f'card_ids = Array[StringName]([{sn_list}])')
    else:
        lines.append('card_ids = Array[StringName]([])')

    lines.append('')

    # Generate filename: lowercase, spaces → underscores
    filename = deck_name.lower().replace(" ", "_") + ".tres"

    return '\n'.join(lines), filename


def main():
    print("=" * 60)
    print("FestQuest 2027 — Deck Migration (Python)")
    print("=" * 60)

    # Ensure output directory exists
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    print(f"Output directory: {OUTPUT_DIR}")

    # Load known card IDs from generated .tres files
    known_card_ids = {p.stem for p in CARDS_DIR.glob("*.tres")}
    print(f"Known card IDs in s25: {len(known_card_ids)}")

    # Collect deck JSON files
    json_files = sorted(DECKS_JSON_DIR.glob("*.json"))
    if not json_files:
        print("ERROR: No JSON files found in", DECKS_JSON_DIR)
        sys.exit(1)
    print(f"Deck JSON files found: {len(json_files)}")
    for f in json_files:
        print(f"  {f.name}")
    print()

    # Parse all deck data
    all_decks = []
    for path in json_files:
        decks = load_deck_objects(path)
        all_decks.extend(decks)

    print(f"Total decks found: {len(all_decks)}\n")

    processed = 0
    saved = 0
    warnings = []

    for data in all_decks:
        if not isinstance(data, dict):
            continue
        processed += 1

        tres_content, filename = convert_deck_to_tres(data, known_card_ids, warnings)
        if tres_content is None:
            continue

        out_path = OUTPUT_DIR / filename
        try:
            with open(out_path, 'w', encoding='utf-8') as f:
                f.write(tres_content)
            saved += 1
            card_count = len(data.get("cards", []))
            mode_str = data.get("game_mode", "STANDARD")
            print(f"  Saved: {filename} ({card_count} cards, {mode_str})")
        except Exception as e:
            warnings.append(f"Failed to write '{filename}': {e}")

    # Print summary
    print()
    print("=" * 60)
    print("Summary:")
    print(f"  Decks processed : {processed}")
    print(f"  Decks saved     : {saved}")
    print(f"  Output          : {OUTPUT_DIR}")

    if not warnings:
        print("\nAll decks converted cleanly — zero card-not-found warnings.")
    else:
        print(f"\nWarnings ({len(warnings)}):")
        for w in warnings:
            print(f"  [WARN] {w}")

    print("=" * 60)
    return saved, warnings


if __name__ == "__main__":
    saved, warnings = main()
    sys.exit(0 if not warnings else 1)
