## AIEvaluator — board state evaluation utilities used by the AI scorer.
## Aware of creature state, element stacks, and front/back row structure.
class_name AIEvaluator
extends RefCounted

## Threat score shared by target selection, board evaluation, and special
## targeting: attack weighted double relative to remaining HP. Single source
## of truth — this formula was previously copy-pasted in three places.
##
## The HP term is EFFECTIVE hp (hp + shield): a shield is an absorbing buffer in front of HP, so a
## shielded body takes proportionally more damage to remove and is proportionally more of a problem.
## Reading raw HP here made every shield invisible to the three profiles that target by threat.
static func calculate_threat_score(
	creature: TCGCardInstance,
	attack_weight: float = 2.0,
	hp_weight: float = 1.0
) -> float:
	return float(creature.get_effective_attack()) * attack_weight \
		+ float(creature.current_hp + creature.current_shield) * hp_weight


## Evaluates the overall board advantage for a given side.
## Positive = advantage, negative = disadvantage.
## Accounts for creature state (sleeping creatures contribute less).
static func evaluate_board_advantage(board_state: TCGBoardState, is_player_perspective: bool) -> float:
	var own_score: float = _evaluate_side(board_state, is_player_perspective)
	var opp_score: float = _evaluate_side(board_state, not is_player_perspective)
	return own_score - opp_score

## Evaluates total value of one side's board.
static func _evaluate_side(board_state: TCGBoardState, is_player: bool) -> float:
	var total: float = 0.0
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		var card_score: float = calculate_threat_score(card)
		# Creature state modifiers
		match card.creature_state:
			Constants.CreatureState.PORTAL:
				card_score *= 0.3  # Portal — face-down, untargetable, not yet contributing
			Constants.CreatureState.SLEEPING:
				card_score *= 0.6  # Sleeping — face-up, can be targeted but can't attack
			Constants.CreatureState.AWAKE:
				card_score *= 1.0

		# Element stack awareness — heavily stacked creatures are near death
		var total_stacks: int = 0
		for element: Constants.ElementType in card.element_stacks:
			total_stacks += card.element_stacks[element]
		if total_stacks > 0:
			card_score -= float(total_stacks) * 1.5

		# Frozen/stunned creatures lose value
		if card.is_frozen or card.is_stunned:
			card_score *= 0.5

		total += card_score

	# HP advantage matters
	total += float(board_state.get_hp(is_player)) * 0.5
	total += float(board_state.get_creature_count(is_player)) * 3.0
	return total

## Evaluates a single card's value given the board state and personality mode.
## Considers summoning sickness and spawn cost. Per-mode weights come from
## the AIPersonalityProfile registry.
static func evaluate_card_value(
	card: TCGCardInstance,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> float:
	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(mode)
	var base: float = float(card.current_attack + card.current_defense + card.current_hp) / 3.0

	base += float(card.current_attack) * profile.value_attack_weight
	base += float(card.current_defense) * profile.value_defense_weight
	base += float(card.current_hp) * profile.value_hp_weight
	if profile.value_enemy_count_weight != 0.0:
		var enemy_count: int = board_state.get_board_count(not card.controller_is_player)
		base += float(enemy_count) * profile.value_enemy_count_weight

	# Speed contributes to combat turns
	base += float(card.current_speed) * 1.0

	return base

## Evaluates the value of a heal effect given board compositions.
## Uses HealEffMatrix dot product for type-aware scoring.
static func evaluate_heal_value(
	_card: TCGCardInstance,
	own_board_vec: Vector3,
	opponent_board_vec: Vector3
) -> float:
	var heal_row: Vector3 = Constants.HealEffMatrix["heal"]
	var ally_value: float = TypeVectorMath.heal_effectiveness(heal_row, own_board_vec)
	var enemy_value: float = -TypeVectorMath.heal_effectiveness(heal_row, opponent_board_vec)
	return ally_value + enemy_value * 1.5

## Evaluates priority of targeting a creature with high element stacks.
## Creatures with high burn/poison stacks will die to ticks — lower target priority.
static func evaluate_element_target_priority(target: TCGCardInstance) -> float:
	var burn: int = target.element_stacks.get(Constants.ElementType.FIRE, 0)
	# ROTBORN heals from poison rather than dying to it, so its poison pips aren't lethal ticks.
	var poison: int = 0 if target.transmutes_poison() else target.element_stacks.get(Constants.ElementType.POISON, 0)
	var _sanguine: int = target.element_stacks.get(Constants.ElementType.SANGUINE, 0)
	# If they'll die to ticks, deprioritize attacking them (save attacks for others)
	var tick_damage: int = burn + poison
	if tick_damage >= target.current_hp:
		return -5.0  # Will die to ticks, don't waste an attack
	return 0.0
