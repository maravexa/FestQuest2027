## tower_defense_constants.gd — Tower-defense (IconsTD) tuning constants.
## Imported by the Constants facade autoload and re-exported as Constants.TD_*.
## Never import this directly; access everything through the Constants autoload
## (e.g. Constants.TD_RANGE_SPELL_CELLS, Constants.TD_COST_BY_RARITY).
##
## These are the IconsTD balance knobs, gathered in one place so a balance pass or a
## mod can find them without hunting through TDTower / TDEngine / TDEnemy. Tower behaviour
## still DERIVES from each card's CardDefinition; these only tune the card→tower translation
## and the simulation cadence.
extends RefCounted

const _Core = preload("res://autoloads/constants/core_enums.gd")

# --- Tower range (grid cells), by the attack ability's AttackType --------------------------
## Melee towers reach short, ranged towers reach far, spell towers reach the farthest.
const RANGE_MELEE_CELLS: float = 2.0
const RANGE_RANGED_CELLS: float = 3.5
const RANGE_SPELL_CELLS: float = 5.0

# --- Fire cadence --------------------------------------------------------------------------
## Base fire cooldown (seconds) at card speed 1, before the per-type and speed adjustments.
const BASE_COOLDOWN: float = 1.3
## Per-type cadence multipliers: short-range melee swings fastest, spells slowest.
const COOLDOWN_MULT: Dictionary = {
	_Core.AttackType.MELEE: 0.8,
	_Core.AttackType.RANGED: 1.0,
	_Core.AttackType.SPELL: 1.3,
}

# --- Splash --------------------------------------------------------------------------------
## Secondary splash targets take this fraction of the primary hit's damage.
const SPLASH_FRACTION: float = 0.5
## SPELL-type attacks gain this inherent AoE radius (cells) when the card defines no splash_radius.
const SPELL_INHERENT_SPLASH_CELLS: int = 1

# --- Ward → slow bubble --------------------------------------------------------------------
## Bubble radius in cells = SLOW_RADIUS_BASE_CELLS + scaled shield_modifier (clamped to MAX).
const SLOW_RADIUS_BASE_CELLS: float = 1.5
const SLOW_RADIUS_PER_SHIELD: float = 0.15
const SLOW_RADIUS_MAX_CELLS: float = 4.0
## Fallback slow strength derived from shield_modifier when resist_percent is unset.
const SLOW_PCT_PER_SHIELD: float = 0.05
const SLOW_PCT_MAX: float = 0.6

# --- Economy -------------------------------------------------------------------------------
## Placement cost in Essence (the in-match currency), by card rarity.
const COST_BY_RARITY: Dictionary = {
	_Core.Rarity.COMMON: 2,
	_Core.Rarity.ODD: 3,
	_Core.Rarity.RARE: 4,
	_Core.Rarity.EXOTIC: 5,
}
## Default cost used when a card has no rarity entry (and the no-card fallback).
const COST_FALLBACK: int = 3
## Essence granted per creep killed (wave-completion bonuses come from the wave's reward).
const KILL_ESSENCE: int = 1

# --- Sim timing ----------------------------------------------------------------------------
## How often (seconds) damage-over-time / freeze / shock ticks resolve (the card game's END phase).
## (Tower hit tracers are drawn by the shared Icons & Minions AttackArrowsOverlay, which owns its own
## flash lifetime — see TDField — so the engine no longer renders timed projectiles.)
const TICK_INTERVAL: float = 1.0
