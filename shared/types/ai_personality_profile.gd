## AIPersonalityProfile — data-driven decision weights for one AI personality
## mode. Single source of truth for the per-mode tuning that was previously
## scattered across eight `match mode:` blocks in AIController, AIEvaluator,
## AIMulligan, and AIPlayScorer. Tune a personality here (or in a .tres
## override) instead of editing the decision code.
##
## The five canonical profiles are defined in the for_mode() registry below so
## behavior is locked in code; saving them as .tres instances later only
## requires assigning these same values in the editor.
class_name AIPersonalityProfile
extends Resource

## How the AI picks a stance each combat activation.
enum StanceRule {
	ALWAYS_ATTACK,            ## Always Constants.Stance.ATTACK.
	DEFENSE_UNLESS_DOMINANT,  ## DEFENSE until own creatures >= enemy * stance_dominance_factor.
	BY_MATCHUP,               ## DEFENSE when the attacker's attack < its defense.
}

## How the AI picks an attack target.
enum TargetRule {
	LOWEST_HP,        ## Finish wounded targets (kill confirmation).
	HIGHEST_THREAT,   ## Highest threat score (attack*2 + HP).
	EFFICIENT_TRADE,  ## Prefer kills, else minimize wasted damage into shields.
}

@export_group("Identity")
@export var mode: Constants.AIPersonalityMode = Constants.AIPersonalityMode.DEFENSIVE

@export_group("Combat")
@export var stance_rule: StanceRule = StanceRule.ALWAYS_ATTACK
## DEFENSE_UNLESS_DOMINANT only: attack when own count >= enemy count * factor.
@export var stance_dominance_factor: float = 2.0
@export var target_rule: TargetRule = TargetRule.HIGHEST_THREAT

@export_group("Card Value")
## evaluate_card_value bonus = attack*w + defense*w + hp*w + enemy_count*w
## (added on top of the mode-independent (atk+def+hp)/3 + speed base).
@export var value_attack_weight: float = 0.0
@export var value_defense_weight: float = 0.0
@export var value_hp_weight: float = 0.0
@export var value_enemy_count_weight: float = 0.0

@export_group("Mulligan")
## Mulligan base score = attack*w + defense*w + hp*w. The mode-independent
## spawn-cost and card-class adjustments stay in AIMulligan.
@export var mull_attack_weight: float = 1.0 / 3.0
@export var mull_defense_weight: float = 1.0 / 3.0
@export var mull_hp_weight: float = 1.0 / 3.0
## Extra mulligan adjustment for ICON-class cards (full-turn spawn cost).
@export var mull_icon_adjust: float = 0.0

@export_group("Spawn Scoring")
## Bonus when the spawn costs <= 1 point (cheap aggro opener).
@export var spawn_cheap_bonus: float = 0.0
## Bonus for spawning ICON-class cards.
@export var spawn_icon_bonus: float = 0.0
## Per-point bonus on the creature's current defense.
@export var spawn_defense_weight: float = 0.0
## Flat adjustment applied to every spawn (negative = hold resources).
@export var spawn_flat_adjust: float = 0.0

@export_group("Burrow / Surfacing")
## Flat score adjustment applied when AIBurrowPlanner decides whether to bring a burrowed
## creature up to fight. Positive = takes the risk more often, negative = stays underground.
@export var surface_bias: float = 0.0

@export_group("Gear Scoring")
## Flat adjustment for equipping gear on own creatures.
@export var gear_flat_adjust: float = 0.0
## Flat adjustment for offensive damage-over-time potions on enemies.
@export var potion_dot_adjust: float = 0.0

@export_group("Special Scoring")
## Flat adjustment for playing special cards.
@export var special_flat_adjust: float = 0.0
## Extra bonus when the enemy board has >= special_swarm_threshold creatures.
@export var special_swarm_bonus: float = 0.0
## 0 disables the swarm bonus.
@export var special_swarm_threshold: int = 0


static var _registry: Dictionary = {}


## Returns the canonical profile for a personality mode (cached).
static func for_mode(p_mode: Constants.AIPersonalityMode) -> AIPersonalityProfile:
	if _registry.is_empty():
		_build_registry()
	return _registry.get(p_mode, _registry[Constants.AIPersonalityMode.ATTRITION])


static func _build_registry() -> void:
	var all_in := AIPersonalityProfile.new()
	all_in.mode = Constants.AIPersonalityMode.ALL_IN
	all_in.stance_rule = StanceRule.ALWAYS_ATTACK
	all_in.target_rule = TargetRule.LOWEST_HP
	all_in.value_attack_weight = 1.5
	all_in.mull_attack_weight = 2.0
	all_in.mull_defense_weight = 0.0
	all_in.mull_hp_weight = -0.3
	all_in.mull_icon_adjust = -3.0
	all_in.spawn_cheap_bonus = 5.0
	all_in.surface_bias = 4.0  # Never leaves a body underground while it could be swinging
	all_in.gear_flat_adjust = -2.0
	all_in.potion_dot_adjust = -1.0
	all_in.special_flat_adjust = -1.0
	_registry[Constants.AIPersonalityMode.ALL_IN] = all_in

	var defensive := AIPersonalityProfile.new()
	defensive.mode = Constants.AIPersonalityMode.DEFENSIVE
	defensive.stance_rule = StanceRule.DEFENSE_UNLESS_DOMINANT
	defensive.stance_dominance_factor = 2.0
	defensive.target_rule = TargetRule.HIGHEST_THREAT
	defensive.value_defense_weight = 0.8
	defensive.value_hp_weight = 0.8
	defensive.mull_attack_weight = 0.0
	defensive.mull_defense_weight = 1.5
	defensive.mull_hp_weight = 1.5
	defensive.spawn_defense_weight = 0.5
	defensive.spawn_flat_adjust = -2.0
	defensive.surface_bias = -1.5  # Surfaces for a kill, otherwise stays in the shell
	defensive.gear_flat_adjust = 3.0
	defensive.special_flat_adjust = 1.0
	_registry[Constants.AIPersonalityMode.DEFENSIVE] = defensive

	var control := AIPersonalityProfile.new()
	control.mode = Constants.AIPersonalityMode.CONTROL
	control.stance_rule = StanceRule.ALWAYS_ATTACK
	control.target_rule = TargetRule.HIGHEST_THREAT
	control.value_defense_weight = 0.5
	control.mull_attack_weight = 1.0 / 3.0
	control.mull_defense_weight = 2.0 / 3.0
	control.mull_hp_weight = 1.0 / 3.0
	control.mull_icon_adjust = 2.0
	control.spawn_icon_bonus = 4.0
	control.surface_bias = 0.0  # Purely situational — the raw risk math decides
	control.potion_dot_adjust = 2.0
	control.special_flat_adjust = 3.0
	_registry[Constants.AIPersonalityMode.CONTROL] = control

	var attrition := AIPersonalityProfile.new()
	attrition.mode = Constants.AIPersonalityMode.ATTRITION
	attrition.stance_rule = StanceRule.BY_MATCHUP
	attrition.target_rule = TargetRule.EFFICIENT_TRADE
	attrition.value_hp_weight = 1.0
	attrition.mull_attack_weight = 1.0 / 3.0
	attrition.mull_defense_weight = 1.0 / 3.0
	attrition.mull_hp_weight = 1.0 / 3.0
	attrition.surface_bias = 1.0  # Happy to trade bodies, so it comes up for one
	attrition.potion_dot_adjust = 2.0
	_registry[Constants.AIPersonalityMode.ATTRITION] = attrition

	var countersteal := AIPersonalityProfile.new()
	countersteal.mode = Constants.AIPersonalityMode.COUNTERSTEAL
	countersteal.stance_rule = StanceRule.ALWAYS_ATTACK
	countersteal.target_rule = TargetRule.HIGHEST_THREAT
	countersteal.value_enemy_count_weight = 2.0
	countersteal.mull_attack_weight = -0.5
	countersteal.mull_defense_weight = 1.0
	countersteal.mull_hp_weight = 1.0
	countersteal.spawn_flat_adjust = -3.0
	countersteal.surface_bias = -1.0  # Would rather bank the body for a counter-swing
	countersteal.special_flat_adjust = 4.0
	countersteal.special_swarm_bonus = 3.0
	countersteal.special_swarm_threshold = 3
	_registry[Constants.AIPersonalityMode.COUNTERSTEAL] = countersteal
