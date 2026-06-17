## tower_defense_constants.gd — Tower-defense (IconsTD) tuning constants.
## Imported by the Constants facade autoload and re-exported as Constants.TD_*.
## Never import this directly; access everything through the Constants autoload
## (e.g. Constants.TD_RANGE_SPELL_CELLS, Constants.TD_TOWER_COST).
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

# --- Economy -------------------------------------------------------------------------------
## Flat placement cost in Essence (the in-match currency) for EVERY Icon, regardless of rarity.
## A match starts with exactly this much Essence (see each level's start_essence), so the player
## can deploy exactly one tower at the opening before earning more from kills / wave rewards.
const TOWER_COST: int = 10
## Essence granted per creep killed (wave-completion bonuses come from the wave's reward).
const KILL_ESSENCE: int = 1

# --- Damage triangle: per-stance control (stun) + crit -------------------------------------
## The attack ability's AttackType drives a stance-modulated special on every connecting hit. Both
## stances fire now (the stance reshapes the profile, not whether the tower shoots):
##   MELEE  → STUN chance: halts the creep until the next element tick. Status-immune creeps (Mech)
##            never stun. Stronger in DEFENSE stance so a melee tower locks the lane down.
##   RANGED → CRIT chance: a crit multiplies the shot's damage by CRIT_DAMAGE_MULT. Stronger in
##            DEFENSE stance.
##   SPELL  → no special modifier (it trades the control for the longest range + inherent splash).
## ATTACK keeps the attack ability's damage_modifier (more raw damage, weaker control); DEFENSE
## fires for base attack only (less damage, doubled control) — a genuine ATK↔DEF tradeoff.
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
