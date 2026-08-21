class_name CardAbility
extends Resource

## A structured ability on a card (attack, defense, or passive ability).

@export_group("Identity")
@export var ability_name: String
@export var description: String
@export var keyword: StringName  ## The primary keyword this ability uses

@export_group("Modifiers")
@export var damage_modifier: int = 0
@export var shield_modifier: int = 0
@export var speed_modifier: int = 0
@export var health_modifier: int = 0  ## Raises the creature's max HP while the active stance ability (or equipped gear) carries it
## Whether a per-turn heal from this ability OVERFLOWS into overheal instead of stopping at max HP.
##
## Off by default, so every already-authored healing ability keeps capping exactly as it did. Turned
## on, the surplus is granted through TCGCardInstance.add_overheal — body that sits above the printed
## maximum, that damage erodes and that healing cannot put back (the same currency AURA_FARM's growth
## and BONEHUNTER's bone armour are paid in). Read today by the FORAGE upkeep; it is deliberately a
## property of the ABILITY rather than of the keyword, so one guild's forager can overflow while
## another's still tops up to full.
@export var overheals: bool = false

@export_group("Type")
@export var attack_type: Constants.AttackType = Constants.AttackType.MELEE
@export var element: Constants.ElementType = Constants.ElementType.PHYSICAL
@export var elemental_chance: int = 0  ## Percentage chance to proc elemental effect (0-100)
@export var stack_count: int = 1  ## Number of element stacks applied when the proc lands (default 1)
## Elements this ability resists, used to NARROW a resist keyword's default element set. Today only
## ANTIDOTE reads it: left empty the keyword resists its default trio (Constants.ANTIDOTE_ELEMENTS —
## Fire / Poison / Frost); listing elements here restricts it to exactly those (the Mages Guild
## alchemists list POISON only). Resolved through TCGCardInstance.get_antidote_elements(), which both
## the damage reduction and the stack immunity read, so the two can never disagree.
@export var elemental_resistances: Array[Constants.ElementType] = []

@export_group("VFX")
## The unified projectile SHAPE this ability fires (the element supplies the palette). Authored as an
## int matching ProjectileShape.Kind; 0 = Auto derives the shape from attack_type (SPELL→ball,
## RANGED→bolt, MELEE→burst). See shared/vfx/. Cosmetic only — never affects damage or economy.
@export_enum("Auto", "Ball", "Bolt", "Cone", "Beam", "Burst", "None") var projectile_shape: int = 0
## Size multiplier for this ability's projectile/impact VFX (1.0 = nominal). Cosmetic only.
@export var vfx_scale: float = 1.0

@export_group("Keyword Parameter")
## The standardized single keyword argument — a whole-number percentage 0-100 for chance/resist
## keywords (DODGE, STUN, RESIST, RESIST_ALL, RESIST_MELEE). This is the canonical way to
## parameterize a keyword going forward; -1 means "unset", in which case the engine falls back to
## the legacy float fields below. Read it through the get_*_pct() / get_resist_fraction() helpers,
## never inline, so the unit lives in exactly one place.
@export var keyword_value: int = -1

## Legacy keyword-parameter floats (0.0-1.0). Kept so already-authored cards keep working; new
## cards/mods should set keyword_value (0-100) instead. The accessor methods below prefer
## keyword_value when it is set (>= 0) and fall back to these otherwise.
@export var resist_percent: float = 0.0  ## DEPRECATED — use keyword_value (0-100). RESIST reduction fraction (0.5 = 50%).
@export var stun_chance: float = 0.0  ## DEPRECATED — use keyword_value (0-100). STUN probability (0.5 = 50%).
@export var dodge_chance: float = 0.0  ## DEPRECATED — use keyword_value (0-100). DODGE probability (0.5 = 50%).

# ---------------------------------------------------------------------------
# Keyword-parameter accessors — the single source of truth for the parameter's unit.
# Each prefers the standardized keyword_value (0-100) and falls back to its legacy float field.
# ---------------------------------------------------------------------------

## Dodge chance as a whole-number percentage (0-100).
func get_dodge_pct() -> int:
	return keyword_value if keyword_value >= 0 else roundi(dodge_chance * 100.0)

## Stun chance as a whole-number percentage (0-100).
func get_stun_pct() -> int:
	return keyword_value if keyword_value >= 0 else roundi(stun_chance * 100.0)

## Resist reduction as a whole-number percentage (0-100).
func get_resist_pct() -> int:
	return keyword_value if keyword_value >= 0 else roundi(resist_percent * 100.0)

## The keyword parameter as a percentage for a keyword with NO legacy float field of its own —
## `fallback` is what an unset keyword_value means for that keyword. Used by POISON_BLADES, whose
## carriers were all authored before the parameter existed and must keep reading as 100%.
func get_keyword_pct(fallback: int) -> int:
	return keyword_value if keyword_value >= 0 else fallback

## Number of element-stack tokens a CLEANSE ability strips, defaulting to 1.
##
## A COUNT, not a percentage — the other accessors here happen to describe percentages because
## their keywords do; keyword_value is just "the keyword's single numeric argument".
##
## Before this existed the engine read CLEANSE's count from `damage_modifier`, which no CLEANSE
## card sets (Spellweaver Jess carries her 2 in `shield_modifier`, a stat field), so every Cleanse
## silently stripped 1 token while its card text promised more. Authoring the count here keeps it
## out of the stat fields, where a value would also change the creature's attack or shield.
func get_cleanse_count() -> int:
	return maxi(1, keyword_value) if keyword_value >= 0 else 1

## The keyword parameter as a COUNT — turns, HP per turn, stacks — with `fallback` standing in when
## the ability leaves keyword_value unset. The count-flavoured twin of get_keyword_pct(), which is
## identical arithmetic under a name that would lie at a count call site.
##
## Prefer this over reading a stat field (damage_modifier / shield_modifier) for a keyword's
## argument. A value parked in a stat field does not just parameterise the keyword — it also changes
## what the creature hits or blocks for. That is the bug get_cleanse_count() exists to document, and
## it is why TAKE_ROOT's HP-per-turn and STUN_MELEE's turn count live here.
func get_keyword_count(fallback: int) -> int:
	return keyword_value if keyword_value >= 0 else fallback

## Resist reduction as a 0.0-1.0 fraction, for damage-multiplier math: dmg * (1.0 - get_resist_fraction()).
func get_resist_fraction() -> float:
	return float(get_resist_pct()) / 100.0
