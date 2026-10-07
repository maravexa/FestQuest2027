#!/usr/bin/env python3
"""Import the pinned Original card/deck data without changing gameplay values."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

REVISION = "1a86d6f81e020d781ad7c203cede320cced1ca64"
ELEMENTS = ["Chroma", "Entropy", "Death", "Gravity", "Earth", "Life", "Fire", "Water", "Light", "Air", "Time", "Darkness", "Aether"]
KINDS = ["weapon", "shield", "permanent", "spell", "creature"]


def parse_cost(value: str, element: int) -> tuple[int, int]:
    if ":" in value:
        amount, cost_element = value.split(":", 1)
        return int(amount), int(cost_element)
    amount = int(value)
    return amount, element if amount else 0


def parse_card(line: str, flag_names: set[str]) -> dict:
    fields = line.split("|")
    if len(fields) != 10:
        raise ValueError(f"Expected ten fields: {line}")
    code, name, element, kind, rarity, cost_raw, attack, hp, skills_raw, status_raw = fields
    code, element, kind = int(code), int(element), int(kind)
    cost, cost_element = parse_cost(cost_raw, element)
    flags, status, skills = [], {}, []
    for item in filter(None, status_raw.split("+")):
        if item in flag_names:
            flags.append(item)
        else:
            key, _, value = item.partition("=")
            status[key] = int(value or "1")
    cast_cost = cast_element = 0
    description = []
    for group in filter(None, skills_raw.split("+")):
        activation = False
        if "=" in group:
            trigger, raw_skills = group.split("=", 1)
            if re.fullmatch(r"-?\d+(?::\d+)?", trigger):
                cast_cost, cast_element = parse_cost(trigger, element)
                trigger, activation = "cast", True
        else:
            trigger, raw_skills = ("cast" if kind == 3 else "ownattack"), group
        entries = []
        for skill in raw_skills.split(","):
            parts = skill.split()
            entries.append({"id": parts[0], "args": [int(v) if re.fullmatch(r"-?\d+", v) else v for v in parts[1:]], "raw": skill})
        event = {"event": trigger, "skills": entries, "raw": group}
        if activation:
            event.update(cost=cast_cost, cost_element=cast_element)
        skills.append(event)
        heading = f"Activate ({cast_cost} {ELEMENTS[cast_element]})" if activation else trigger
        description.append(f"{heading}: {raw_skills}")
    if flags:
        description.append("Traits: " + ", ".join(flags))
    if status:
        description.append("Status: " + ", ".join(f"{key} {value}" for key, value in status.items()))
    return {
        "id": f"etg_v_{code}", "code": code, "name": name, "element": element,
        "type": kind, "kind": "pillar" if "pillar" in flags else KINDS[kind],
        "rarity": int(rarity), "upgraded": (code - 1000) % 4000 > 1999,
        "cost": cost, "cost_element": cost_element, "cost_raw": cost_raw,
        "attack": int(attack or "0"), "hp": int(hp or "0"), "block": int(hp or "0") if kind == 1 else 0,
        "cast_cost": cast_cost, "cast_element": cast_element,
        "skills": skills, "skills_raw": skills_raw, "flags": flags, "status": status,
        "status_raw": status_raw, "passive": {"flags": flags, "status": status},
        "token": "token" in flags, "description": "\n".join(description),
        "skill_text": "\n".join(description), "raw": line, "set": "Original",
    }


def decode_deck(encoded: str, valid_codes: set[int]) -> dict:
    if len(encoded) % 5:
        raise ValueError("Deck encoding must consist of five-character groups")
    codes, marks = [], []
    for offset in range(0, len(encoded), 5):
        count = int(encoded[offset:offset + 2], 32)
        code = int(encoded[offset + 2:offset + 5], 32)
        if 9010 <= code <= 9022:
            marks.extend([code - 9010] * count)
        else:
            codes.extend([code] * count)
    missing = sorted(set(codes) - valid_codes)
    return {"encoded": encoded, "codes": codes, "cards": [f"etg_v_{c}" for c in codes],
            "mark": marks[0] if len(marks) == 1 else -1, "missing_codes": missing,
            "valid": not missing and len(marks) == 1 and len(codes) >= 7}


def imported_data(upstream: Path) -> tuple[dict, dict, bytes]:
    csv_path = upstream / "src/vanilla/cards.csv"
    decks_path = upstream / "src/vanilla/Decks.json"
    flags = set(re.findall(r"pub const (\w+): u64 =", (upstream / "src/rs/src/game.rs").read_text()))
    cards = [parse_card(line, flags) for line in csv_path.read_text().splitlines() if line]
    if len(cards) != 478 or len({c["code"] for c in cards}) != 478:
        raise ValueError("Pinned Original catalogue must contain 478 unique cards")
    codes = {c["code"] for c in cards}
    decks = []
    for group, rows in json.loads(decks_path.read_text()).items():
        for index, (name, encoded) in enumerate(rows):
            decks.append({"id": f"etg_deck_{group}_{index}", "name": name, "group": group,
                          "source": "src/vanilla/Decks.json", **decode_deck(encoded, codes)})
    starters_source = (upstream / "src/rs/server/src/starters.rs").read_text().split("pub const ORIGINAL_STARTERS", 1)[1]
    pairs = re.findall(r'\(\s*"([0-9a-v]+)",\s*"([0-9a-v]+)",\s*\)', starters_source)
    if len(pairs) != 12:
        raise ValueError("Expected twelve original starter pool/deck pairs")
    starters = []
    for element, (pool, encoded) in enumerate(pairs, 1):
        entry = {"id": f"etg_starter_{element}", "name": f"{ELEMENTS[element]} Starter", "group": "starter",
                 "source": "src/rs/server/src/starters.rs#ORIGINAL_STARTERS", "pool_encoded": pool,
                 **decode_deck(encoded, codes)}
        if entry["mark"] != element or not entry["valid"]:
            raise ValueError(f"Invalid original starter for element {element}")
        starters.append(entry)
    bundle = {"version": 1, "revision": REVISION, "set": "Original", "cards": cards, "decks": starters + decks}
    original_sources = [csv_path, decks_path, upstream / "src/rs/server/src/starters.rs", upstream / "src/rs/src/game.rs", upstream / "src/rs/build.rs"]
    manifest = {"repository": "https://github.com/serprex/openEtG", "revision": REVISION,
                "set": "Original", "card_count": len(cards), "named_deck_count": len(decks), "starter_count": len(starters),
                "maximum_printed_cost": max(c["cost"] for c in cards),
                "source_sha256": {str(p.relative_to(upstream)): hashlib.sha256(p.read_bytes()).hexdigest() for p in original_sources},
                "unavailable_decks": [{"id": d["id"], "name": d["name"], "missing_codes": d["missing_codes"]} for d in decks if not d["valid"]]}
    return bundle, manifest, json.dumps(starters, ensure_ascii=False, indent=2).encode() + b"\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("upstream", type=Path, help="Checkout at the recorded upstream revision")
    parser.add_argument("--check", action="store_true", help="Verify checked-in content is reproducible")
    args = parser.parse_args()
    head = subprocess.check_output(["git", "-C", str(args.upstream), "rev-parse", "HEAD"], text=True).strip()
    if head != REVISION:
        parser.error(f"Expected {REVISION}; checkout is {head}")
    bundle, manifest, starters = imported_data(args.upstream)
    files = {"cards.csv": (args.upstream / "src/vanilla/cards.csv").read_bytes(),
             "Decks.json": (args.upstream / "src/vanilla/Decks.json").read_bytes(),
             "starters.json": starters,
             "catalog.json": json.dumps(bundle, ensure_ascii=False, indent=2).encode() + b"\n",
             "manifest.json": json.dumps(manifest, ensure_ascii=False, indent=2).encode() + b"\n"}
    destination = Path(__file__).resolve().parents[1] / "data/vanilla"
    destination.mkdir(parents=True, exist_ok=True)
    for name, data in files.items():
        path = destination / name
        if args.check:
            if not path.exists() or path.read_bytes() != data:
                raise SystemExit(f"Import differs: {path}")
        else:
            path.write_bytes(data)
    print(f"Original import: {len(bundle['cards'])} cards, {manifest['named_deck_count']} named decks, 12 starters; Akebono retains unavailable code3042")


if __name__ == "__main__":
    main()
