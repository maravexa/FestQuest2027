## tower_defense_constants.gd — Tower-defense (IconsTD) tuning constants.
## Imported by the Constants facade autoload and re-exported as Constants.TD_*.
## Never import this directly; access everything through the Constants autoload
## (e.g. Constants.TD_RANGE_SPELL_CELLS, Constants.TD_TOWER_COST_BASE).
##
## These are the IconsTD balance knobs, gathered in one place so a balance pass or a
## mod can find them without hunting through TDTower / TDEngine / TDEnemy. Tower behaviour
## still DERIVES from each card's CardDefinition; these only tune the card→tower translation
## and the simulation cadence.
extends RefCounted

const _Core = preload("res://autoloads/constants/core_enums.gd")

# --- Tower range (grid cells), by the attack ability's AttackType --------------------------
## Melee towers reach short, ranged towers reach far, spell towers reach the farthest.
const RANGE_MULTIPLIER: float = 1.05
const RANGE_MELEE_CELLS: float = 2.0 * RANGE_MULTIPLIER
const RANGE_RANGED_CELLS: float = 3.5 * RANGE_MULTIPLIER
const RANGE_SPELL_CELLS: float = 5.0 * RANGE_MULTIPLIER
## Defense gives up coverage for interruption, execution or focused damage.
const DEFENSE_RANGE_MULT: float = 0.65
const STANCE_SWITCH_SECONDS: float = 2.0
const DEFENSE_DAMAGE_MULT: Dictionary = {
	_Core.AttackType.MELEE: 0.65,
	_Core.AttackType.RANGED: 0.85,
	_Core.AttackType.SPELL: 1.25,
}
const DEFENSE_COOLDOWN_LIMIT: float = 1.25
const MELEE_STUN_SECONDS_ATTACK: float = 0.25
const MELEE_STUN_SECONDS_DEFENSE: float = 0.60
const MELEE_STUN_RECOVERY_SECONDS: float = 0.40
const EXECUTION_HP_FRACTION: float = 0.35
const EXECUTION_DAMAGE_MULT: float = 1.5

# --- Tower leveling (per-tower XP progression, mirrors Empire Icon's unit levels) -----------
## Towers level 1→4 on the rarity ladder (Common→Exotic) by EARNING XP in the field — dealing damage
## and landing the killing blow — never by paying Essence. Each level above 1 multiplies the tower's
## per-hit damage by +DAMAGE_BONUS (so a level-4 tower deals +45%). The rarity-coloured XP bar (the
## shared RarityXPBar) surfaces it in the tower's info popup, and a level-up floats a tier-coloured note.
const TOWER_MAX_LEVEL: int = 4
## XP needed to advance FROM a (1-based) level. Past the cap there's no next level (treated as maxed).
const TOWER_XP_TO_NEXT: Dictionary = {
	1: 100,
	2: 250,
	3: 500,
}
## Per-hit damage bonus per tower level above 1 (additive fraction): +15% each, +45% at level 4.
const TOWER_LEVEL_DAMAGE_BONUS: float = 0.15
## XP a tower banks per point of damage it inflicts (1 XP per 10 damage, via a fractional accumulator).
const TOWER_XP_PER_DAMAGE: float = 0.1
## XP a tower banks for the killing blow on a creep (a "last hit").
const TOWER_XP_PER_KILL: int = 10

# --- Fire cadence --------------------------------------------------------------------------
## Base fire cooldown (seconds) at card speed 1, before the per-type and speed adjustments.
const BASE_COOLDOWN: float = 1.3
## Per-type cadence multipliers: short-range melee swings fastest, spells slowest.
const COOLDOWN_MULT: Dictionary = {
	_Core.AttackType.MELEE: 0.8,
	_Core.AttackType.RANGED: 1.0,
	_Core.AttackType.SPELL: 1.55,
}

# --- Splash --------------------------------------------------------------------------------
## Secondary splash targets take this fraction of the primary hit's damage.
const SPLASH_FRACTION: float = 0.5
## SPELL attacks have at least this radius, including cards with smaller authored splash.
## Two cells reaches adjacent wave-one creeps (1.87-cell centre spacing).
const SPELL_INHERENT_SPLASH_CELLS: int = 2

# --- Economy -------------------------------------------------------------------------------
## Essence (the in-match currency) a match starts with — equals TOWER_COST_BASE, so the opener is
## exactly one tower before the player earns more from kills / wave rewards. Authored per level as
## start_essence; this is the shared baseline every campaign map uses.
const START_ESSENCE: int = 100
## Escalating placement cost: the NEXT tower costs BASE + STEP × (towers already on the field), so the
## first tower is 100, the second 150, the third 200, … Each additional tower is pricier — that, with
## the tankier creeps, is the core balance lever. Selling a tower drops the field count, so the next
## placement is cheaper again. The price actually paid is banked on the tower (TDTower.paid_cost) for
## the sell refund + the info popup's Cost row.
const TOWER_COST_BASE: int = 100
const TOWER_COST_STEP: int = 50
## Specials unlock once per match on a separate cost ladder, then cast on cooldown.
const SPECIAL_UNLOCK_BASE: int = 100
const SPECIAL_UNLOCK_STEP: int = 50
const SPECIAL_COOLDOWN_SECONDS: Dictionary = {
	_Core.Rarity.ODD: 20.0, _Core.Rarity.RARE: 25.0, _Core.Rarity.EXOTIC: 30.0,
}
const EARLY_WAVE_BONUS_PER_CREEP: int = 2
const EARLY_WAVE_BONUS_CAP: int = 50
## Essence granted per creep KILLED, split by creep kind and scaling every KILL_ESSENCE_BLOCK_WAVES
## (10) waves (wave-completion bonuses come separately from the wave's reward — see TDLevelLibrary).
## A minion starts at MINION_KILL_ESSENCE_BASE (1) and an icon (boss creep) at ICON_KILL_ESSENCE_BASE
## (10); each 10-wave block steps the payout up — +MINION_KILL_ESSENCE_PER_BLOCK (1) for minions,
## +ICON_KILL_ESSENCE_PER_BLOCK (10) for icons. TDEngine._kill_essence applies it as
## base + per_block × (wave_number / 10) with a 1-based wave (wave 10 is the first step), so by wave 30
## a minion pays 4 and an icon 40.
const MINION_KILL_ESSENCE_BASE: int = 1
const MINION_KILL_ESSENCE_PER_BLOCK: int = 1
const ICON_KILL_ESSENCE_BASE: int = 10
const ICON_KILL_ESSENCE_PER_BLOCK: int = 10
const KILL_ESSENCE_BLOCK_WAVES: int = 10

# --- Damage triangle: per-stance control (stun) + crit -------------------------------------
## The attack ability's AttackType drives a stance-modulated special on every connecting hit. Both
## stances fire now (the stance reshapes the profile, not whether the tower shoots):
##   MELEE  → timed interruption with shared per-creep recovery. Mech never stun.
##   RANGED → CRIT chance: a crit multiplies the shot's damage by CRIT_DAMAGE_MULT. Stronger in
##            DEFENSE stance.
##   SPELL  → ATTACK splash / DEFENSE focused single-target damage.
## Ranged DEFENSE also executes wounded, shieldless primary targets. HEAL shots have neither
## triangle bonus nor execution; their existing healing magnitude and recipient rules apply.
const MELEE_STUN_CHANCE_ATTACK: float = 0.5
const MELEE_STUN_CHANCE_DEFENSE: float = 1.0
const RANGED_CRIT_CHANCE_ATTACK: float = 0.25
const RANGED_CRIT_CHANCE_DEFENSE: float = 0.5
## Critical hits multiply the shot's damage by this (1.5 = +50%).
const CRIT_DAMAGE_MULT: float = 1.5

# --- Sim timing ----------------------------------------------------------------------------
## How often (seconds) damage-over-time / freeze / shock ticks resolve (the card game's END phase).
## (Tower hit tracers are drawn by the shared Icons & Minions AttackArrowsOverlay, which owns its own
## flash lifetime — see TDField — so the engine no longer renders timed projectiles.)
const TICK_INTERVAL: float = 1.0
