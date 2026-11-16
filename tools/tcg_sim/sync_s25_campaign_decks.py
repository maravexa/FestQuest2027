#!/usr/bin/env python3
"""Sync the S25 Campaign ladder from the hand-balanced Exotic decks.

Exotic is the authored source of truth. Tournament is an exact roster twin, while the three
learning tiers retain the Exotic deck's pillar and lower-rarity themes under fixed composition
budgets. Run without arguments as a drift check; pass --write to update deck resources.
"""

from __future__ import annotations

import argparse
import re
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

from reseed_exotic_pillars import DECK_PILLARS


ROOT = Path(__file__).resolve().parents[2]
CARD_ROOT = ROOT / "shared" / "data" / "cards" / "s25"
DECK_ROOT = ROOT / "shared" / "data" / "decks"
LOWER_TIERS = ("common", "odd", "rare")

ICON = 0
MINION = 1
GEAR = 2
SPECIAL = 3
COMMON = 0
ODD = 1
RARE = 2
EXOTIC = 3

CLASS_NAMES = {ICON: "Icons", MINION: "Minions", GEAR: "Gear", SPECIAL: "Specials"}
RARITY_NAMES = {COMMON: "COMMON", ODD: "ODD", RARE: "RARE", EXOTIC: "EXOTIC"}
COPY_CAPS = {COMMON: 5, ODD: 3, RARE: 1, EXOTIC: 1}
# The teaching ladder deliberately uses at most five copies of an Odd body before Exotic, even
# though the Standard format permits ten so Exotic can commit fully to one pillar.
LEARNING_MINION_COPY_CAPS = {COMMON: 10, ODD: 5, RARE: 1, EXOTIC: 1}

# Preserve full S25 catalogue coverage when the Exotic-first selection has enough cards to fill a
# bucket before reaching one of these lower-tier teaching pieces.
COVERAGE_PINS: dict[tuple[str, str, int, int], list[str]] = {
    ("common", "bards_college_showstoppers", ICON, RARE): ["bc_skydancer_ruby"],
    ("common", "bards_college_bardic_flames", ICON, RARE): ["bc_firedancer_angie"],
    ("common", "bards_college_bardic_flames", GEAR, ODD): ["bc_flaming_corset"],
    ("common", "trashfighters_feral_pack", GEAR, ODD): ["tf_broken_sword"],
    ("common", "trashfighters_trashfighters_fury", GEAR, ODD): ["tf_rusted_knives"],
}

# Icons are the cleanest difficulty lever: their one-copy limit avoids repetitive complexity, and
# shifting one slot between a Rare Icon and Odd Gear preserves the 20-body / 20-support structure.
# Values are measured exceptions to the three-Icon Common/Odd baseline.
ICON_COUNT_ADJUSTMENTS: dict[tuple[str, str], int] = {
    # Common leaders: expose one fewer premium body.
    ("common", "mages_guild_alchemical_chaos"): -1,
    ("common", "mages_guild_arcane_academy"): -1,
    ("common", "mages_guild_elemental_storm"): -1,
    ("common", "shadow_legion_dark_shadows"): -1,
    ("common", "shadow_legion_death_and_taxes"): -1,
    ("common", "trashfighters_feral_pack"): -1,
    ("common", "trashfighters_trashfighters_fury"): -1,
    # Common trailers: one additional Rare Icon, still below Exotic's five Icons.
    ("common", "bards_college_magical_music"): 1,
    ("common", "bards_college_showstoppers"): 1,
    ("common", "gourmet_guild_foragers_table"): 1,
    ("common", "gourmet_guild_iron_chef"): 1,
    ("common", "gourmet_guild_scrumptious_sizzle"): 1,
    ("common", "imperial_legion_blades_for_hire"): 1,
    ("common", "imperial_legion_fury_of_the_empress"): 1,
    ("common", "imperial_legion_legion_bulwark"): 1,
    # Odd repeats the lever only on measured leaders/trailers.
    ("odd", "mages_guild_arcane_academy"): -1,
    ("odd", "mages_guild_elemental_storm"): -1,
    ("odd", "shadow_legion_dark_shadows"): -1,
    ("odd", "shadow_legion_death_and_taxes"): -1,
    ("odd", "trashfighters_feral_pack"): -1,
    ("odd", "trashfighters_trashfighters_fury"): -1,
    ("odd", "bards_college_showstoppers"): 1,
    ("odd", "gourmet_guild_foragers_table"): 1,
    ("odd", "gourmet_guild_iron_chef"): 1,
    ("odd", "gourmet_guild_scrumptious_sizzle"): 1,
    ("odd", "imperial_legion_blades_for_hire"): 1,
    ("odd", "imperial_legion_fury_of_the_empress"): 1,
    ("odd", "imperial_legion_legion_bulwark"): 1,
    ("odd", "shadow_legion_black_sails"): 1,
}

# Weak packages receive a small number of the Exotic template's signature Icons earlier. The
# count rises with the ladder while total Icons remain below Exotic's five-card suite.
EXOTIC_ICON_COUNTS: dict[tuple[str, str], int] = {
    **{("odd", stem): 2 for stem in (
        "bards_college_showstoppers",
        "gourmet_guild_foragers_table",
        "gourmet_guild_iron_chef",
        "gourmet_guild_scrumptious_sizzle",
    )},
    **{("rare", stem): 1 for stem in (
        "bards_college_showstoppers",
        "shadow_legion_black_sails",
        "shadow_legion_dark_shadows",
    )},
}

# Odd gives its weakest teaching packages a second Rare Special, still below Rare's three.
ODD_RARE_SPECIAL_BONUS: set[str] = {
    "bards_college_showstoppers",
    "gourmet_guild_foragers_table",
    "gourmet_guild_iron_chef",
    "gourmet_guild_scrumptious_sizzle",
}

# Common uses one upgraded Special in the weak packages before Odd expands that lesson to two.
# The two deepest outliers need their template's signature Exotic payoff; the others use Rare.
COMMON_RARE_SPECIAL_BONUS: set[str] = {
    "gourmet_guild_foragers_table",
    "gourmet_guild_scrumptious_sizzle",
}
COMMON_EXOTIC_SPECIAL_BONUS: set[str] = {
    "bards_college_showstoppers",
    "gourmet_guild_iron_chef",
}

# Common stays predominantly Common, but the weakest guild/archetype packages introduce five
# copies of the signature Odd body one rung early. Their keywords are the same pillar lesson, not a
# second rules package.
COMMON_EARLY_ODD: set[str] = {
    "bards_college_showstoppers",
    "gourmet_guild_foragers_table",
    "gourmet_guild_iron_chef",
    "gourmet_guild_scrumptious_sizzle",
}

# Same-budget Rare Icon selections used to pull the two remaining individual outliers toward the
# settled Exotic field without changing their total Icon count or rarity mix.
BUCKET_OVERRIDES: dict[tuple[str, str, int, int], list[str]] = {
    ("common", "shadow_legion_dark_shadows", ICON, RARE): [
        "sl_assassin_elite_zia", "sl_bandit_chris",
    ],
    ("rare", "bards_college_showstoppers", ICON, RARE): [
        "bc_minstrel_austin", "bc_flowdancer_alexis",
    ],
    ("rare", "mages_guild_arcane_academy", ICON, RARE): [
        "mg_alchemist_alicia", "mg_fire_mage_mik", "mg_ice_mage_ram",
    ],
}

# Exact (class, rarity) budgets. The two Icons removed below Exotic become additional Gear slots;
# the twenty-card Minion chassis never changes size. Rare introduces one guild amulet; three guilds
# author that slot at Exotic rather than Rare, which budget_for() resolves without adding another.
TIER_BUDGETS: dict[str, dict[tuple[int, int], int]] = {
    "common": {
        (ICON, RARE): 3,
        (MINION, COMMON): 20,
        (GEAR, COMMON): 4,
        (GEAR, ODD): 5,
        (SPECIAL, ODD): 8,
    },
    "odd": {
        (ICON, RARE): 3,
        (MINION, COMMON): 15,
        (MINION, ODD): 5,
        (GEAR, COMMON): 4,
        (GEAR, ODD): 5,
        (SPECIAL, ODD): 7,
        (SPECIAL, RARE): 1,
    },
    "rare": {
        (ICON, RARE): 3,
        (ICON, EXOTIC): 1,
        (MINION, COMMON): 10,
        (MINION, ODD): 10,
        (GEAR, COMMON): 2,
        (GEAR, ODD): 5,
        (GEAR, RARE): 1,
        (SPECIAL, ODD): 5,
        (SPECIAL, RARE): 3,
    },
}


def budget_for(
    tier: str, stem: str, faction: int, cards: dict[str, Card]
) -> dict[tuple[int, int], int]:
    budget = TIER_BUDGETS[tier].copy()
    icon_adjustment = ICON_COUNT_ADJUSTMENTS.get((tier, stem), 0)
    if icon_adjustment:
        budget[(ICON, RARE)] += icon_adjustment
        budget[(GEAR, ODD)] -= icon_adjustment
    exotic_icons = EXOTIC_ICON_COUNTS.get((tier, stem), 0)
    if exotic_icons:
        budget[(ICON, RARE)] -= exotic_icons
        budget[(ICON, EXOTIC)] = budget.get((ICON, EXOTIC), 0) + exotic_icons
    if tier == "odd" and stem in ODD_RARE_SPECIAL_BONUS:
        budget[(SPECIAL, ODD)] -= 1
        budget[(SPECIAL, RARE)] += 1
    if tier == "common" and stem in COMMON_RARE_SPECIAL_BONUS:
        budget[(SPECIAL, ODD)] -= 1
        budget[(SPECIAL, RARE)] = 1
    if tier == "common" and stem in COMMON_EXOTIC_SPECIAL_BONUS:
        budget[(SPECIAL, ODD)] -= 1
        budget[(SPECIAL, EXOTIC)] = 1
    if tier == "common" and stem in COMMON_EARLY_ODD:
        budget[(MINION, COMMON)] = 15
        budget[(MINION, ODD)] = 5
    if tier != "rare":
        return budget
    has_rare_gear = any(
        card.faction == faction and card.card_class == GEAR and card.rarity == RARE
        for card in cards.values()
    )
    if not has_rare_gear:
        del budget[(GEAR, RARE)]
        budget[(GEAR, EXOTIC)] = 1
    return budget

CARD_IDS_RE = re.compile(r'card_ids = Array\[StringName\]\(\[(.*?)\]\)', re.DOTALL)
CARD_ID_RE = re.compile(r'&"([a-z0-9_]+)"')
DECK_NAME_RE = re.compile(r'^deck_name = "(.*?)"$', re.MULTILINE)
RESOURCE_ID_RE = re.compile(r'^id = &"([a-z0-9_]+)"', re.MULTILINE)
RARITY_RE = re.compile(r'^rarity = (\d+)', re.MULTILINE)
CARD_CLASS_RE = re.compile(r'^card_class = (\d+)', re.MULTILINE)
FACTION_RE = re.compile(r'^faction = (\d+)', re.MULTILINE)


@dataclass(frozen=True)
class Card:
    rarity: int
    card_class: int
    faction: int


@dataclass(frozen=True)
class Deck:
    text: str
    name: str
    ids: list[str]


def _number(pattern: re.Pattern[str], text: str, default: int) -> int:
    match = pattern.search(text)
    return int(match.group(1)) if match is not None else default


def load_cards() -> dict[str, Card]:
    cards: dict[str, Card] = {}
    for path in CARD_ROOT.rglob("*.tres"):
        text = path.read_text(encoding="utf-8")
        card_id = RESOURCE_ID_RE.search(text)
        if card_id is None:
            continue
        cards[card_id.group(1)] = Card(
            rarity=_number(RARITY_RE, text, COMMON),
            card_class=_number(CARD_CLASS_RE, text, MINION),
            faction=_number(FACTION_RE, text, 0),
        )
    return cards


def load_deck(path: Path) -> Deck:
    text = path.read_text(encoding="utf-8")
    name = DECK_NAME_RE.search(text)
    ids = CARD_IDS_RE.search(text)
    if name is None or ids is None:
        raise ValueError(f"{path}: missing deck_name or card_ids")
    return Deck(text, name.group(1), CARD_ID_RE.findall(ids.group(1)))


def unique_in_order(ids: list[str]) -> list[str]:
    return list(dict.fromkeys(ids))


def cards_in_bucket(ids: list[str], cards: dict[str, Card], card_class: int, rarity: int) -> list[str]:
    return [card_id for card_id in ids
            if cards[card_id].card_class == card_class and cards[card_id].rarity == rarity]


def fill_bucket(
    count: int,
    card_class: int,
    rarity: int,
    sources: list[list[str]],
    faction: int,
    cards: dict[str, Card],
    required: list[str] | None = None,
) -> list[str]:
    """Fill a bucket from Exotic first, then the tier's existing archetype choices.

    Exotic's authored counts are retained first. Lower-tier choices fill only the slots opened by
    higher-rarity cards, while cards that exceed the learning tier's budget are filtered out.
    """
    exotic_candidates = unique_in_order(cards_in_bucket(
        sources[0], cards, card_class, rarity
    ))
    lower_candidates = unique_in_order([
        card_id
        for source in sources[1:]
        for card_id in cards_in_bucket(source, cards, card_class, rarity)
    ])
    # Prefer a genuinely different teaching substitution before increasing a card that Exotic
    # already supplied. This also keeps repeated syncs from ratcheting an Exotic count upward.
    candidates = [card_id for card_id in lower_candidates if card_id not in exotic_candidates]
    candidates.extend(card_id for card_id in lower_candidates if card_id in exotic_candidates)
    candidates.extend(card_id for card_id in exotic_candidates if card_id not in lower_candidates)
    candidates.extend(sorted(
        card_id for card_id, card in cards.items()
        if card.faction == faction and card.card_class == card_class and card.rarity == rarity
        and card_id not in candidates
    ))
    cap = LEARNING_MINION_COPY_CAPS[rarity] if card_class == MINION else COPY_CAPS[rarity]
    source_counts = [Counter(source) for source in sources]
    result: list[str] = list(required or [])
    for card_id in result:
        card = cards[card_id]
        if card.faction != faction or card.card_class != card_class or card.rarity != rarity:
            raise ValueError(f"coverage pin {card_id} does not match its bucket")
    # Preserve the hand-balanced Exotic counts before considering any substitutions.
    exotic_counts = source_counts[0]
    for card_id in exotic_candidates:
        wanted = min(cap, exotic_counts[card_id])
        taken = min(max(0, wanted - result.count(card_id)), count - len(result))
        result.extend([card_id] * taken)
        if len(result) == count:
            return result
    # Fill the slots opened by high-rarity Exotic cards from the lower tiers' curated choices.
    for card_id in candidates:
        wanted = min(cap, max(1, max((source[card_id] for source in source_counts[1:]), default=0)))
        taken = min(max(0, wanted - result.count(card_id)), count - len(result))
        result.extend([card_id] * taken)
        if len(result) == count:
            return result
    raise ValueError(
        f"could not fill {count} {RARITY_NAMES[rarity]} {CLASS_NAMES[card_class]} "
        f"for faction {faction}"
    )


def secondary_minion(
    rarity: int,
    excluded: set[str],
    tier_order: tuple[str, ...],
    lower: dict[str, Deck],
    exotic: Deck,
    cards: dict[str, Card],
) -> str:
    sources = [lower[tier].ids for tier in tier_order] + [exotic.ids]
    for source in sources:
        for card_id in source:
            card = cards[card_id]
            if card.card_class == MINION and card.rarity == rarity and card_id not in excluded:
                return card_id
    raise ValueError(f"no secondary {RARITY_NAMES[rarity]} Minion outside {sorted(excluded)}")


def lower_minions(
    tier: str,
    stem: str,
    pair: tuple[str, str],
    lower: dict[str, Deck],
    exotic: Deck,
    cards: dict[str, Card],
) -> list[str]:
    common_id, odd_id = pair
    if cards[common_id].rarity != COMMON or cards[odd_id].rarity != ODD:
        raise ValueError(f"pillar {pair} is not a COMMON/ODD pair")
    other_common = secondary_minion(
        COMMON, {common_id}, ("common", "odd", "rare"), lower, exotic, cards
    )
    secondary_overrides = {
        ("common", "mages_guild_arcane_academy"): "mg_novice_storm_mage",
        ("common", "shadow_legion_dark_shadows"): "sl_pirate_grunt",
    }
    other_common = secondary_overrides.get((tier, stem), other_common)
    if tier == "common" and stem not in COMMON_EARLY_ODD:
        return [common_id] * 10 + [other_common] * 10
    if tier in ("common", "odd"):
        return [common_id] * 10 + [other_common] * 5 + [odd_id] * 5
    return [common_id] * 10 + [odd_id] * 10


def expected_lower(
    tier: str,
    stem: str,
    pair: tuple[str, str],
    lower: dict[str, Deck],
    exotic: Deck,
    cards: dict[str, Card],
) -> list[str]:
    faction = cards[exotic.ids[0]].faction
    # Exotic is always first: its surviving lower-rarity pieces define the template. The target
    # tier follows so deliberate beginner substitutions win over unrelated cards from other tiers.
    sources = [exotic.ids, lower[tier].ids]
    sources.extend(lower[other].ids for other in LOWER_TIERS if other != tier)
    result: list[str] = []
    budget = budget_for(tier, stem, faction, cards)
    for card_class in (ICON, GEAR, SPECIAL):
        for rarity in (COMMON, ODD, RARE, EXOTIC):
            count = budget.get((card_class, rarity), 0)
            if count:
                override = BUCKET_OVERRIDES.get((tier, stem, card_class, rarity))
                if override is not None:
                    if len(override) != count:
                        raise ValueError(
                            f"{tier}/{stem}: bucket override has {len(override)} cards, needs {count}"
                        )
                    result.extend(override)
                    continue
                required = COVERAGE_PINS.get((tier, stem, card_class, rarity))
                result.extend(fill_bucket(
                    count, card_class, rarity, sources, faction, cards, required
                ))
    result.extend(lower_minions(tier, stem, pair, lower, exotic, cards))
    return result


def render_ids(ids: list[str]) -> str:
    return ", ".join(f'&"{card_id}"' for card_id in ids)


def rewrite(deck: Deck, name: str, ids: list[str]) -> str:
    text = DECK_NAME_RE.sub(f'deck_name = "{name}"', deck.text, count=1)
    return CARD_IDS_RE.sub(
        f"card_ids = Array[StringName]([{render_ids(ids)}])", text, count=1
    )


def validate_expected(tier: str, ids: list[str], cards: dict[str, Card], path: Path) -> None:
    if len(ids) != 40:
        raise ValueError(f"{path}: expected 40 cards, got {len(ids)}")
    unknown = [card_id for card_id in ids if card_id not in cards]
    if unknown:
        raise ValueError(f"{path}: unknown cards: {unknown}")
    factions = {cards[card_id].faction for card_id in ids}
    if len(factions) != 1:
        raise ValueError(f"{path}: expected one faction, got {factions}")
    actual = Counter((cards[card_id].card_class, cards[card_id].rarity) for card_id in ids)
    faction = next(iter(factions))
    if actual != Counter(budget_for(tier, path.stem, faction, cards)):
        raise ValueError(f"{path}: budget mismatch: {actual}")
    for card_id, count in Counter(ids).items():
        card = cards[card_id]
        cap = LEARNING_MINION_COPY_CAPS[card.rarity] if card.card_class == MINION else COPY_CAPS[card.rarity]
        if tier == "rare" and card.card_class == MINION and card.rarity == ODD:
            cap = 10
        if count > cap:
            raise ValueError(f"{path}: {card_id} has {count} copies; cap is {cap}")


def sync_pass(cards: dict[str, Card], write: bool) -> tuple[list[Path], set[str]]:
    changed: list[Path] = []
    expected_used: set[str] = set()

    expected_stems = set(DECK_PILLARS)
    for tier in (*LOWER_TIERS, "exotic", "tournament"):
        actual = {path.stem for path in (DECK_ROOT / tier).glob("*.tres") if not path.stem.startswith("named_")}
        if actual != expected_stems:
            raise ValueError(f"{DECK_ROOT / tier}: deck set differs from the 18 S25 archetypes")

    for stem, pair in DECK_PILLARS.items():
        exotic_path = DECK_ROOT / "exotic" / f"{stem}.tres"
        exotic = load_deck(exotic_path)
        if len(exotic.ids) != 40:
            raise ValueError(f"{exotic_path}: expected 40 cards, got {len(exotic.ids)}")
        expected_used.update(exotic.ids)
        suffix = exotic.name.split(" - ", 1)[-1]
        lower = {
            tier: load_deck(DECK_ROOT / tier / f"{stem}.tres") for tier in LOWER_TIERS
        }

        for tier in LOWER_TIERS:
            path = DECK_ROOT / tier / f"{stem}.tres"
            ids = expected_lower(tier, stem, pair, lower, exotic, cards)
            validate_expected(tier, ids, cards, path)
            expected_used.update(ids)
            wanted = rewrite(lower[tier], f"{tier.upper()} - {suffix}", ids)
            if wanted != lower[tier].text:
                changed.append(path)
                if write:
                    path.write_text(wanted, encoding="utf-8")

        tournament_path = DECK_ROOT / "tournament" / f"{stem}.tres"
        tournament = load_deck(tournament_path)
        wanted = rewrite(tournament, f"TOURNAMENT - {suffix}", exotic.ids)
        if wanted != tournament.text:
            changed.append(tournament_path)
            if write:
                tournament_path.write_text(wanted, encoding="utf-8")

    missing = sorted(set(cards) - expected_used - {"giant_skeleton"})
    if missing:
        raise ValueError(f"S25 Campaign catalogue coverage is incomplete: {missing}")
    return changed, expected_used


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true", help="rewrite drifted deck resources")
    args = parser.parse_args()
    cards = load_cards()

    changed, expected_used = sync_pass(cards, args.write)
    all_changed = list(changed)
    # A rewritten tier is itself a fallback source for another tier. Resolve that dependency to a
    # fixed point inside one --write invocation, then prove the checked-in result is stable.
    if args.write:
        for _pass_index in range(7):
            changed, expected_used = sync_pass(cards, True)
            for path in changed:
                if path not in all_changed:
                    all_changed.append(path)
            if not changed:
                break
        else:
            raise RuntimeError("S25 Campaign deck sync did not converge after eight passes")
        changed = all_changed

    verb = "rewrote" if args.write else "found"
    print(f"{verb} {len(changed)} drifted S25 Campaign deck resources")
    for path in changed:
        print(path.relative_to(ROOT))
    if changed and not args.write:
        return 1
    print(
        f"PASS: Tournament rosters mirror Exotic; Common/Odd/Rare match learning-tier budgets; "
        f"catalogue coverage {len(expected_used)}/{len(cards)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
