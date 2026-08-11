#!/usr/bin/env python3
"""
migrate_cards.py — Python implementation of convert_cards.gd
Converts S25 card JSON files to Godot 4 format=3 .tres files.

Usage: python3 migrate_cards.py
"""

import json
import os
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# Enum values matching Constants.gd
# ---------------------------------------------------------------------------
GUILD_MAP = {
    "IMPERIAL_LEGION": 0,
    "MAGES_GUILD": 1,
    "TRASHFIGHTERS": 2,
    "BARDS_COLLEGE": 3,
    "GOURMET_GUILD": 4,
    "SHADOW_LEGION": 5,
}

RARITY_MAP = {
    "COMMON": 0,
    "ODD": 1,
    "RARE": 2,
    "EXOTIC": 3,
}

CLASS_MAP = {
    "ICON": 0,
    "MINION": 1,
    "GEAR": 2,
    "SPECIAL": 3,
}

LIFE_STATE_MAP = {
    "LIVING": 0,
    "UNDEAD": 1,
}

ELEMENT_MAP = {
    "FIRE": 0,
    "STORM": 1,
    "FROST": 2,
    "POISON": 3,
    "MAGIC": 4,
    "PHYSICAL": 5,
    "HEAL": 6,
    "SANGUINE": 7,
    "HEX": 8,
    "SKEWER": 9,
    "SPELL": 4,  # maps to MAGIC
}

ATTACK_TYPE_MAP = {
    "MELEE": 0,
    "RANGED": 1,
    "SPELL": 2,
}

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
PROJECT_ROOT = Path(__file__).parent
MIGRATE_DIR = PROJECT_ROOT / "shared" / "migrate"
OUTPUT_DIR = PROJECT_ROOT / "shared" / "data" / "cards" / "s25"

CARD_DEF_SCRIPT = "res://shared/types/card_definition.gd"
CARD_ABILITY_SCRIPT = "res://shared/types/card_ability.gd"


# ---------------------------------------------------------------------------
# String helpers
# ---------------------------------------------------------------------------
def gd_string(s: str) -> str:
    """Escape a string for .tres format."""
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'


def gd_stringname(s: str) -> str:
    """Format a StringName value for .tres format."""
    return '&"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'


# ---------------------------------------------------------------------------
# Ability conversion (mirrors _convert_ability in convert_cards.gd)
# ---------------------------------------------------------------------------
def convert_ability(json_ability: dict, card_id: str, warnings: list) -> dict:
    """Convert a JSON ability dict to a flat dict of CardAbility fields."""
    atype_str = str(json_ability.get("attack_type", "MELEE"))
    if atype_str not in ATTACK_TYPE_MAP:
        warnings.append(f"'{card_id}': unknown attack_type '{atype_str}', defaulting to MELEE")
    attack_type = ATTACK_TYPE_MAP.get(atype_str, 0)

    elem_str = str(json_ability.get("element", "PHYSICAL"))
    if elem_str not in ELEMENT_MAP:
        warnings.append(f"'{card_id}': unknown element '{elem_str}', defaulting to PHYSICAL")
    element = ELEMENT_MAP.get(elem_str, 5)

    elemental_chance = int(json_ability.get("elemental_chance", 0))

    resist_array = json_ability.get("elemental_resistances", [])
    resistances = []
    for r in resist_array:
        r_str = str(r)
        if r_str in ELEMENT_MAP:
            resistances.append(ELEMENT_MAP[r_str])
        else:
            warnings.append(f"'{card_id}': unknown elemental_resistance '{r_str}', skipped")

    return {
        "ability_name": str(json_ability.get("name", "")).strip(),
        "description": str(json_ability.get("description", "")).strip(),
        "keyword": str(json_ability.get("keyword", "")).strip(),
        "damage_modifier": int(json_ability.get("damage_modifier", 0)),
        "shield_modifier": int(json_ability.get("shield_modifier", 0)),
        "speed_modifier": int(json_ability.get("speed_modifier", 0)),
        "attack_type": attack_type,
        "element": element,
        "elemental_chance": elemental_chance,
        "elemental_resistances": resistances,
    }


# ---------------------------------------------------------------------------
# Gear effect conversion (mirrors _convert_gear_effect in convert_cards.gd)
# ---------------------------------------------------------------------------
def convert_gear_effect(effect: dict, card_data: dict) -> dict:
    """Convert a GEAR card's effect dict to CardAbility fields."""
    grants_kw = str(card_data.get("grants_keyword", "")).strip()
    grants_atype = str(card_data.get("grants_attack_type", "")).strip()
    grants_elem = str(card_data.get("grants_element", "")).strip()

    attack_type = ATTACK_TYPE_MAP.get(grants_atype, 0)
    element = ELEMENT_MAP.get(grants_elem, 5)

    stat_mods = card_data.get("stat_modifiers", {})
    damage_modifier = int(stat_mods.get("damage", 0))
    shield_modifier = int(stat_mods.get("shield", 0))

    return {
        "ability_name": str(effect.get("name", "")).strip(),
        "description": str(effect.get("description", "")).strip(),
        "keyword": grants_kw,
        "damage_modifier": damage_modifier,
        "shield_modifier": shield_modifier,
        "speed_modifier": 0,
        "attack_type": attack_type,
        "element": element,
        "elemental_chance": 0,
        "elemental_resistances": [],
    }


# ---------------------------------------------------------------------------
# .tres file generation
# ---------------------------------------------------------------------------
def ability_sub_resource_lines(ability: dict, sub_id: str) -> list:
    """Generate lines for a [sub_resource] section for a CardAbility."""
    lines = [f'[sub_resource type="Resource" id="{sub_id}"]']
    lines.append(f'script = ExtResource("2_ability")')
    lines.append(f'ability_name = {gd_string(ability["ability_name"])}')
    lines.append(f'description = {gd_string(ability["description"])}')
    lines.append(f'keyword = {gd_stringname(ability["keyword"])}')
    lines.append(f'damage_modifier = {ability["damage_modifier"]}')
    lines.append(f'shield_modifier = {ability["shield_modifier"]}')
    lines.append(f'speed_modifier = {ability["speed_modifier"]}')
    lines.append(f'attack_type = {ability["attack_type"]}')
    lines.append(f'element = {ability["element"]}')
    lines.append(f'elemental_chance = {ability["elemental_chance"]}')
    resistances = ability["elemental_resistances"]
    if resistances:
        resist_str = ", ".join(str(r) for r in resistances)
        lines.append(f'elemental_resistances = Array[int]([{resist_str}])')
    else:
        lines.append(f'elemental_resistances = Array[int]([])')
    return lines


def convert_card_to_tres(json_data: dict, warnings: list) -> str:
    """Convert a card JSON dict to a Godot 4 .tres file string."""
    card_id = str(json_data.get("id", "")).strip()
    card_class_str = str(json_data.get("card_class", "MINION"))
    is_gear = card_class_str == "GEAR"

    # --- Abilities ---
    attack_ability = None
    defense_ability = None
    passive_ability = None

    if is_gear:
        effect = json_data.get("effect", {})
        if effect and isinstance(effect, dict):
            attack_ability = convert_gear_effect(effect, json_data)
    else:
        atk = json_data.get("attack_ability")
        if atk and isinstance(atk, dict):
            attack_ability = convert_ability(atk, card_id, warnings)
        defn = json_data.get("defense_ability")
        if defn and isinstance(defn, dict):
            defense_ability = convert_ability(defn, card_id, warnings)
        cls = json_data.get("passive_ability")
        if cls and isinstance(cls, dict):
            passive_ability = convert_ability(cls, card_id, warnings)

    # Count sub_resources to determine load_steps
    abilities = [a for a in [attack_ability, defense_ability, passive_ability] if a is not None]
    has_ability_ext = len(abilities) > 0
    num_ext = 2 if has_ability_ext else 1
    num_sub = len(abilities)
    load_steps = num_ext + num_sub + 1

    # --- Identity ---
    rarity_str = str(json_data.get("rarity", "COMMON"))
    if rarity_str not in RARITY_MAP:
        warnings.append(f"'{card_id}': unknown rarity '{rarity_str}', defaulting to COMMON")
    rarity = RARITY_MAP.get(rarity_str, 0)

    if card_class_str not in CLASS_MAP:
        warnings.append(f"'{card_id}': unknown card_class '{card_class_str}', defaulting to MINION")
    card_class = CLASS_MAP.get(card_class_str, 1)

    subclass = str(json_data.get("subclass", "")).strip()

    guild_str = str(json_data.get("guild", ""))
    if guild_str not in GUILD_MAP:
        warnings.append(f"'{card_id}': unknown guild '{guild_str}', defaulting to IMPERIAL_LEGION")
    faction = GUILD_MAP.get(guild_str, 0)

    life_str = str(json_data.get("default_life_state", "LIVING"))
    if not is_gear:
        if life_str not in LIFE_STATE_MAP:
            warnings.append(f"'{card_id}': unknown default_life_state '{life_str}', defaulting to LIVING")
    living_type = LIFE_STATE_MAP.get(life_str, 0)

    # --- Stats ---
    if is_gear:
        stat_mods = json_data.get("stat_modifiers", {})
        hp = int(stat_mods.get("health", 0))
        attack = int(stat_mods.get("damage", 0))
        defense = int(stat_mods.get("shield", 0))
        speed = 0
    else:
        hp = int(json_data.get("base_health", 1))
        attack = int(json_data.get("base_damage", 1))
        defense = int(json_data.get("base_shield", 1))
        speed = int(json_data.get("base_speed", 1))

    # --- Keywords ---
    kw_array = json_data.get("keywords", [])
    keywords = [str(k) for k in kw_array] if kw_array else []

    # --- Collection metadata ---
    is_exotic = rarity == 3  # EXOTIC
    unlock_source = card_id if is_exotic else ""
    creature_tag = card_id

    # --- Flavor / reference ---
    flavor_text = str(json_data.get("flavor_text", "")).strip()
    original_csv_id = str(json_data.get("original_csv_id", "")).strip()

    # --- Build .tres content ---
    lines = []

    # Header
    lines.append(f'[gd_resource type="Resource" script_class="CardDefinition" load_steps={load_steps} format=3]')
    lines.append('')

    # External resources
    lines.append(f'[ext_resource type="Script" path="{CARD_DEF_SCRIPT}" id="1_carddef"]')
    if has_ability_ext:
        lines.append(f'[ext_resource type="Script" path="{CARD_ABILITY_SCRIPT}" id="2_ability"]')
    lines.append('')

    # Sub-resources (abilities)
    sub_ids = {}
    sub_counter = 1
    for slot, ability in [("attack", attack_ability), ("defense", defense_ability), ("class", passive_ability)]:
        if ability is not None:
            sub_id = f"CardAbility_{sub_counter}"
            sub_ids[slot] = sub_id
            sub_counter += 1
            lines.extend(ability_sub_resource_lines(ability, sub_id))
            lines.append('')

    # Main resource
    lines.append('[resource]')
    lines.append('script = ExtResource("1_carddef")')
    lines.append(f'id = {gd_stringname(card_id)}')
    lines.append(f'card_name = {gd_string(str(json_data.get("name", "")).strip())}')
    lines.append(f'season = 0')
    lines.append(f'rarity = {rarity}')
    lines.append(f'card_class = {card_class}')
    lines.append(f'subclass = {gd_string(subclass)}')
    lines.append(f'faction = {faction}')
    lines.append(f'living_type = {living_type}')
    lines.append(f'hp = {hp}')
    lines.append(f'attack = {attack}')
    lines.append(f'defense = {defense}')
    lines.append(f'speed = {speed}')

    if keywords:
        kw_str = ", ".join(gd_stringname(k) for k in keywords)
        lines.append(f'keywords = Array[StringName]([{kw_str}])')
    else:
        lines.append(f'keywords = Array[StringName]([])')

    # Abilities
    if attack_ability is not None:
        lines.append(f'attack_ability = SubResource("{sub_ids["attack"]}")')
    else:
        lines.append(f'attack_ability = null')

    if defense_ability is not None:
        lines.append(f'defense_ability = SubResource("{sub_ids["defense"]}")')
    else:
        lines.append(f'defense_ability = null')

    if passive_ability is not None:
        lines.append(f'passive_ability = SubResource("{sub_ids["class"]}")')
    else:
        lines.append(f'passive_ability = null')

    lines.append(f'unlock_source = {gd_stringname(unlock_source)}')
    lines.append(f'creature_tag = {gd_stringname(creature_tag)}')
    lines.append(f'art_battle = null')
    lines.append(f'art_thumbnail = null')
    lines.append(f'flavor_text = {gd_string(flavor_text)}')
    lines.append(f'original_csv_id = {gd_string(original_csv_id)}')
    lines.append('')

    return '\n'.join(lines)


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
def load_json_cards(path: Path) -> list:
    with open(path, 'r', encoding='utf-8') as f:
        data = json.load(f)
    if isinstance(data, list):
        return data
    elif isinstance(data, dict):
        return [data]
    print(f"  WARNING: Unexpected JSON structure in {path.name}")
    return []


def main():
    print("=" * 60)
    print("FestQuest 2027 — S25 Card Migration (Python)")
    print("=" * 60)

    # Ensure output directory exists
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    print(f"Output directory: {OUTPUT_DIR}")

    # Collect JSON files
    json_files = sorted(MIGRATE_DIR.glob("*.json"))
    if not json_files:
        print("ERROR: No JSON files found in", MIGRATE_DIR)
        sys.exit(1)
    print(f"JSON files found: {len(json_files)}")
    for f in json_files:
        print(f"  {f.name}")
    print()

    # Parse all cards
    all_cards = []
    for path in json_files:
        cards = load_json_cards(path)
        print(f"  {path.name} → {len(cards)} cards")
        all_cards.extend(cards)

    print(f"\nTotal cards loaded: {len(all_cards)}\n")

    # Convert and save
    processed = 0
    saved = 0
    warnings = []
    errors = []
    seen_ids = {}

    for card_data in all_cards:
        if not isinstance(card_data, dict):
            continue

        card_id = str(card_data.get("id", "")).strip()
        if not card_id:
            errors.append(f"Card with no id skipped (name: {card_data.get('name', '?')})")
            continue

        if card_id in seen_ids:
            warnings.append(f"'{card_id}': duplicate id — .tres will be overwritten")
        seen_ids[card_id] = True
        processed += 1

        try:
            tres_content = convert_card_to_tres(card_data, warnings)
        except Exception as e:
            errors.append(f"'{card_id}': conversion failed: {e}")
            continue

        out_path = OUTPUT_DIR / f"{card_id}.tres"
        try:
            with open(out_path, 'w', encoding='utf-8') as f:
                f.write(tres_content)
            saved += 1
        except Exception as e:
            errors.append(f"'{card_id}': write failed: {e}")

    # Print summary
    print("=" * 60)
    print("Summary:")
    print(f"  Cards processed : {processed}")
    print(f"  Cards saved     : {saved}")
    print(f"  Output          : {OUTPUT_DIR}")

    if not warnings and not errors:
        print("\nAll cards converted cleanly.")
    else:
        if warnings:
            print(f"\nWarnings ({len(warnings)}):")
            for w in warnings:
                print(f"  [WARN]  {w}")
        if errors:
            print(f"\nErrors ({len(errors)}):")
            for e in errors:
                print(f"  [ERROR] {e}")

    print("=" * 60)
    return saved, errors


if __name__ == "__main__":
    saved, errors = main()
    sys.exit(0 if not errors else 1)
