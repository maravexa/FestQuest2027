#!/usr/bin/env python3
"""Audit or rewrite S25 Exotic/Tournament Minions as pure 10/10 pillars.

Only S25 Minion slots are touched. The script resolves those slots from the card resources and
refuses to rewrite a deck unless it finds exactly 20, which protects Icons, Gear, and Specials
from accidental redistribution. Order is deliberately ignored by the audit: the Deck Editor may
reorder a roster without changing its pillar composition.
"""

from __future__ import annotations

import argparse
import re
from collections import Counter
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
POOLS = ("exotic", "tournament")

# Deck identity -> canonical Constants.MINION_PILLARS pair. Each guild uses every pillar once.
DECK_PILLARS: dict[str, tuple[str, str]] = {
    "bards_college_bardic_flames": ("bc_firebreather", "bc_firedancer"),
    "bards_college_showstoppers": ("bc_jester", "bc_flowdancer"),
    "bards_college_magical_music": ("bc_common_bard", "bc_skydancer"),
    "gourmet_guild_scrumptious_sizzle": ("gg_griller_apprentice", "gg_pit_boss"),
    "gourmet_guild_iron_chef": ("gg_line_cook", "gg_sous_chef"),
    "gourmet_guild_foragers_table": ("gg_gourmet_forager", "gg_barkeep"),
    "imperial_legion_blades_for_hire": ("il_huntress", "il_sellsword"),
    "imperial_legion_fury_of_the_empress": ("il_vampire_hunter", "il_vampire_slayer"),
    "imperial_legion_legion_bulwark": ("il_legion_recruit", "il_royal_guard"),
    "mages_guild_elemental_storm": ("mg_novice_flame_mage", "mg_flame_elemental"),
    "mages_guild_arcane_academy": ("mg_novice_frost_mage", "mg_frost_elemental"),
    "mages_guild_alchemical_chaos": ("mg_novice_storm_mage", "mg_storm_elemental"),
    "shadow_legion_black_sails": ("sl_pirate_grunt", "sl_pirate_corsair"),
    "shadow_legion_dark_shadows": ("sl_minor_vampire", "sl_shadow_assassin"),
    "shadow_legion_death_and_taxes": ("sl_skeleton_warrior", "sl_giant_skeleton"),
    "trashfighters_feral_pack": ("tf_rotborn_possum", "tf_mama_trash_cat"),
    "trashfighters_trashfighters_fury": ("tf_scraphopper", "tf_armored_wolf"),
    "trashfighters_wild_growth": ("tf_deer_herd", "tf_trashcat_litter"),
}

PILLAR_MINIONS = {card_id for pair in DECK_PILLARS.values() for card_id in pair}
CARD_IDS_RE = re.compile(r'card_ids = Array\[StringName\]\(\[(.*?)\]\)', re.DOTALL)
CARD_ID_RE = re.compile(r'&"([a-z0-9_]+)"')
RESOURCE_ID_RE = re.compile(r'^id = &"([a-z0-9_]+)"', re.MULTILINE)
CARD_CLASS_RE = re.compile(r'^card_class = (\d+)', re.MULTILINE)


def s25_minion_ids() -> set[str]:
    """CardDefinition defaults card_class to MINION (1), so an omitted field is a Minion."""
    result: set[str] = set()
    for path in (ROOT / "shared" / "data" / "cards" / "s25").rglob("*.tres"):
        text = path.read_text(encoding="utf-8")
        card_id = RESOURCE_ID_RE.search(text)
        card_class = CARD_CLASS_RE.search(text)
        class_value = int(card_class.group(1)) if card_class is not None else 1
        if card_id is not None and class_value == 1:
            result.add(card_id.group(1))
    return result


S25_MINIONS = s25_minion_ids()


def roster(path: Path) -> tuple[str, list[str]]:
    text = path.read_text(encoding="utf-8")
    match = CARD_IDS_RE.search(text)
    if match is None:
        raise ValueError(f"{path}: card_ids array not found")
    return text, CARD_ID_RE.findall(match.group(1))


def expected_ids(ids: list[str], pair: tuple[str, str], path: Path) -> list[str]:
    minion_slots = [idx for idx, card_id in enumerate(ids) if card_id in S25_MINIONS]
    if len(ids) != 40 or len(minion_slots) != 20:
        raise ValueError(f"{path}: expected 40 cards / 20 S25 Minions, got {len(ids)} / {len(minion_slots)}")
    result = ids.copy()
    replacements = [pair[0]] * 10 + [pair[1]] * 10
    for idx, card_id in zip(minion_slots, replacements, strict=True):
        result[idx] = card_id
    return result


def render_ids(ids: list[str]) -> str:
    return ", ".join(f'&"{card_id}"' for card_id in ids)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true", help="rewrite drifted Minion slots")
    args = parser.parse_args()
    drifted: list[Path] = []
    for pool in POOLS:
        pool_dir = ROOT / "shared" / "data" / "decks" / pool
        actual = {path.stem for path in pool_dir.glob("*.tres")}
        if actual != set(DECK_PILLARS):
            raise ValueError(f"{pool_dir}: deck set differs from the 18 canonical S25 archetypes")
        for stem, pair in DECK_PILLARS.items():
            path = pool_dir / f"{stem}.tres"
            text, ids = roster(path)
            actual_minions = Counter(card_id for card_id in ids if card_id in S25_MINIONS)
            wanted_counts = Counter({pair[0]: 10, pair[1]: 10})
            wanted = expected_ids(ids, pair, path)
            if actual_minions != wanted_counts:
                drifted.append(path)
                if args.write:
                    rewritten = CARD_IDS_RE.sub(
                        f"card_ids = Array[StringName]([{render_ids(wanted)}])", text, count=1
                    )
                    path.write_text(rewritten, encoding="utf-8")

    verb = "rewrote" if args.write else "found"
    print(f"{verb} {len(drifted)} drifted deck resources")
    for path in drifted:
        print(path.relative_to(ROOT))
    if not args.write and drifted:
        return 1

    # Global coverage gate: all 18 Common and all 18 Odd pillar cards occur in each pool.
    for pool in POOLS:
        counts: Counter[str] = Counter()
        for stem in DECK_PILLARS:
            _, ids = roster(ROOT / "shared" / "data" / "decks" / pool / f"{stem}.tres")
            counts.update(card_id for card_id in ids if card_id in PILLAR_MINIONS)
        wrong = {card_id: counts[card_id] for card_id in PILLAR_MINIONS if counts[card_id] != 10}
        if wrong:
            raise ValueError(f"{pool}: pillar coverage is not exactly 10 copies each: {wrong}")
        print(f"PASS {pool}: 18 decks, 36 pillar Minions represented at 10 copies each")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
