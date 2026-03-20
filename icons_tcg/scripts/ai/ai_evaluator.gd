## AIEvaluator — board state evaluation utilities used by the AI scorer.
class_name AIEvaluator
extends RefCounted

## Evaluates the overall board advantage for a given side.
## Positive = advantage, negative = disadvantage.
static func evaluate_board_advantage(board_state: TCGBoardState, is_player_perspective: bool) -> float:
	var own_attack: int = board_state.get_total_board_attack(is_player_perspective)
	var own_hp: int = board_state.get_total_board_hp(is_player_perspective)
	var own_count: int = board_state.get_board_count(is_player_perspective)
	var opp_attack: int = board_state.get_total_board_attack(not is_player_perspective)
	var opp_hp: int = board_state.get_total_board_hp(not is_player_perspective)
	var opp_count: int = board_state.get_board_count(not is_player_perspective)

	# Weighted sum: attack matters most, then HP, then count.
	var own_score: float = float(own_attack) * 2.0 + float(own_hp) * 1.0 + float(own_count) * 3.0
	var opp_score: float = float(opp_attack) * 2.0 + float(opp_hp) * 1.0 + float(opp_count) * 3.0
	return own_score - opp_score

## Evaluates a single card's value given the board state and personality mode.
static func evaluate_card_value(
	card: TCGCardInstance,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> float:
	var base: float = float(card.current_attack + card.current_defense + card.current_hp) / 3.0
	match mode:
		Constants.AIPersonalityMode.ALL_IN:
			# Prioritize high attack cards.
			base += float(card.current_attack) * 1.5
		Constants.AIPersonalityMode.DEFENSIVE:
			# Prioritize high HP and defense.
			base += float(card.current_defense + card.current_hp) * 0.8
		Constants.AIPersonalityMode.CONTROL:
			# Balanced but slightly favor defense.
			base += float(card.current_defense) * 0.5
		Constants.AIPersonalityMode.ATTRITION:
			# Favor survivability.
			base += float(card.current_hp) * 1.0
		Constants.AIPersonalityMode.COUNTERSTEAL:
			# Value enemy cards on board as steal targets.
			var enemy_count: int = board_state.get_board_count(not card.controller_is_player)
			base += float(enemy_count) * 2.0
	return base

## Evaluates the value of a heal effect given board compositions.
## Uses HealEffMatrix dot product for type-aware scoring.
static func evaluate_heal_value(
	card: TCGCardInstance,
	own_board_vec: Vector3,
	opponent_board_vec: Vector3
) -> float:
	var heal_row: Vector3 = Constants.HealEffMatrix["heal"]
	# Healing allies: positive contribution from Living, negative from Undead.
	var ally_value: float = TypeVectorMath.heal_effectiveness(heal_row, own_board_vec)
	# Offensive heal on enemies: Undead opponents take damage from heal.
	var enemy_value: float = -TypeVectorMath.heal_effectiveness(heal_row, opponent_board_vec)
	# Weight offensive heal use higher if there are enemy Undead.
	return ally_value + enemy_value * 1.5
