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
## maximum, that damage erodes and that healing cannot put back (the same currency OVERHEAL_PER_TURN's growth
## and OVERSHIELD_ON_DEATH's bone armour are paid in). Read today by the REGENERATE upkeep; it is deliberately a
## property of the ABILITY rather than of the keyword, so one guild's forager can overflow while
## another's still tops up to full.
@export var overheals: bool = false

@export_group("Type")
@export var attack_type: Constants.AttackType = Constants.AttackType.MELEE
@export var element: Constants.ElementType = Constants.ElementType.PHYSICAL
@export var elemental_chance: int = 0  ## Each 100% guarantees a proc; the remainder rolls one extra.
@export var use_proc_standard: bool = true  ## Disable to use authored elemental_chance on creatures.
@export var elemental_chance_bonus: int = 0  ## Gear adds chance; elemental surge specials grant matching-element chance this turn.
@export var elemental_stack_immunity: bool = false  ## Blocks new elemental stacks, not direct damage.
@export var stack_count: int = 1  ## Number of element stacks applied when the proc lands (default 1)
## Elements this ability resists, used to NARROW a resist keyword's default element set. Today only
## ANTIDOTE reads it: left empty the keyword resists its default trio (Constants.ANTIDOTE_ELEMENTS —
## Fire / Poison / Frost); listing elements here restricts it to exactly those (the Mages Guild
## alchemists list POISON only). ANTIDOTE always grants Poison-damage immunity; this list scopes its
## other damage resistances and the covered stack immunities.
@export var elemental_resistances: Array[Constants.ElementType] = []

@export_group("Damage Footprint")
## Auto preserves the authored keyword; explicit shapes affect damage, not delivery/resistance type.
@export_enum("Auto", "Splash", "Sweep", "Fan") var damage_pattern: int = 0
@export_range(1, 8) var area_radius: int = 1
## Number of cells after the primary. Empty/identity cells consume distance and decay.
@export_range(0, 8) var sweep_distance: int = 2
@export_range(0, 99) var sweep_decay: int = 0
@export_range(1, 9, 2) var fan_width: int = 3

@export_group("VFX")
## The unified projectile SHAPE this ability fires (the element supplies the palette). Authored as an
## int matching ProjectileShape.Kind; 0 = Auto derives the shape from attack_type (SPELL→ball,
## RANGED→bolt, MELEE→burst). See shared/vfx/. Cosmetic only — never affects damage or economy.
@export_enum("Auto", "Ball", "Bolt", "Cone", "Beam", "Burst", "None") var projectile_shape: int = 0
## Size multiplier for this ability's projectile/impact VFX (1.0 = nominal). Cosmetic only.
@export var vfx_scale: float = 1.0
@export_enum("Static", "Forward", "Backward") var beam_flow: int = 0
@export_range(0, 600, 5) var beam_flow_velocity: float = 60.0
@export var beam_core_visible: bool = true
@export_enum("Orbit", "Twisted pair") var beam_orbit_pattern: int = 0
@export_range(0.25, 3.0, 0.25) var beam_density: float = 1.0

## Optional shared ParticlePreset id used for the projectile's travel path. Empty preserves the
## classic damage tracer; "__none__" explicitly hides it. Cosmetic only.
@export var tracer_particle_id: StringName = &""
## Optional shared ParticlePreset id burst at the target. Empty selects the element's standard
## impact; "__none__" explicitly suppresses it. Cosmetic only.
@export var impact_particle_id: StringName = &""
## Optional AudioMgr sound id for this ability's hit. Empty keeps the element sound; "__none__"
## makes it silent. Cosmetic only.
@export var sound_effect_id: StringName = &""

@export_group("Keyword Parameter")
## The keyword's single numeric argument — a whole-number percentage 0-100 for the chance / resist
## keywords (DODGE, STUN, PARRY, RESIST, RESIST_ALL, RESIST_MELEE, RESIST_RANGED,
## RESIST_SPELL, RESIST_UNDEAD, POISON_BLADES,
## SANGUINE_BLADES, SHIELD_BREAK) and a
## COUNT for the rest (CLEANSE tokens, REGENERATE HP, HEAL_ON_KILL HP, STUN_MELEE turns,
## OVERHEAL_PER_UNSPENT_TURN overheal, and authored aura stat points).
## -1 means "unset", which every accessor below resolves to that keyword's own default. Read it
## through the accessors, never inline, so the unit lives in exactly one place.
##
## The legacy float fields (dodge_chance / stun_chance / resist_percent, 0.0-1.0) are GONE: every
## shipped card was migrated to keyword_value in the 0.6.3 keyword audit, and ModLoader folds the
## old JSON keys into keyword_value at load so external mods keep working.
@export var keyword_value: int = -1

# ---------------------------------------------------------------------------
# Keyword-parameter accessors — the single source of truth for the parameter's unit.
# ---------------------------------------------------------------------------

## Dodge chance as a whole-number percentage (0-100). Unset reads as 0: an unparameterised DODGE
## never dodges, which is what the retired dodge_chance float defaulted to.
func get_dodge_pct() -> int:
	return maxi(keyword_value, 0)

## Stun chance as a whole-number percentage (0-100). Unset reads as 0.
func get_stun_pct() -> int:
	return maxi(keyword_value, 0)

## Resist reduction as a whole-number percentage (0-100). Unset reads as 0.
func get_resist_pct() -> int:
	return maxi(keyword_value, 0)

## The keyword parameter as a percentage for a keyword with NO legacy float field of its own —
## `fallback` is what an unset keyword_value means for that keyword. Used by the on-hit blade
## keywords, whose older carriers were authored before the parameter existed and read as 100%.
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
## it is why OVERHEAL_PER_UNSPENT_TURN's HP-per-turn and STUN_MELEE's turn count live here.
func get_keyword_count(fallback: int) -> int:
	return keyword_value if keyword_value >= 0 else fallback

## Resist reduction as a 0.0-1.0 fraction, for damage-multiplier math: dmg * (1.0 - get_resist_fraction()).
func get_resist_fraction() -> float:
	return float(get_resist_pct()) / 100.0

@export var cast_sound_id: StringName = &""
@export var spawn_sound_id: StringName = &""
