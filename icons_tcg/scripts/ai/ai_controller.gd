## AIController — main AI entry point for the Icons TCG engine.
## Reads an AIPersonality resource and delegates to sub-systems.
## Two decision points per turn: PLAY phase and COMBAT phase.
class_name AIController
extends RefCounted

## The AI personality resource driving behavior.
var personality: AIPersonality = null

## Reference to the current match's board state.
var board_state: TCGBoardState = null

## Currently active personality mode (may differ from personality.mode after flip).
var current_mode: Constants.AIPersonalityMode = Constants.AIPersonalityMode.DEFENSIVE

## Tracks turns since last personality flip for cooldown.
var turns_since_flip: int = 0

## Running estimate of opponent's deck composition.
var opponent_estimator: AIOpponentEstimator = AIOpponentEstimator.new()

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Initializes the AI with a personality and board state reference.
func setup(ai_personality: AIPersonality, match_board_state: TCGBoardState) -> void:
	personality = ai_personality
	board_state = match_board_state
	current_mode = personality.mode
	turns_since_flip = 0
	opponent_estimator = AIOpponentEstimator.new()

# ---------------------------------------------------------------------------
# Mulligan
# ---------------------------------------------------------------------------

## Decides which cards to keep from the opening hand.
## Returns indices of cards to keep.
func decide_mulligan(hand: Array[TCGCardInstance]) -> Array[int]:
	return AIMulligan.evaluate_hand(hand, current_mode, personality.difficulty_tier)

# ---------------------------------------------------------------------------
# Personality flip check
# ---------------------------------------------------------------------------

func _check_personality_flip() -> void:
	var new_mode: Constants.AIPersonalityMode = AIPersonalityFSM.check_flip(
		personality, board_state, current_mode, turns_since_flip
	)
	if new_mode != current_mode:
		current_mode = new_mode
		turns_since_flip = 0
	turns_since_flip += 1

# ---------------------------------------------------------------------------
# Play phase decisions
# ---------------------------------------------------------------------------

## Returns an ordered list of play-phase actions for the AI to execute.
## Each entry: {type: String, card_index: int, target: TCGCardInstance,
##              row: Constants.BoardRow, slot: int}
## type is one of: "spawn", "equip", "consumable", "special"
func decide_play_phase(
	hand: Array[TCGCardInstance],
	spawn_points: int,
	specials_played: int,
	_match_board_state: TCGBoardState
) -> Array[Dictionary]:
	_check_personality_flip()
	return AIPlayScorer.score_play_actions(
		board_state, hand, spawn_points, specials_played,
		current_mode, personality.difficulty_tier
	)

# ---------------------------------------------------------------------------
# Combat phase decisions
# ---------------------------------------------------------------------------

## Returns {stance: Constants.Stance, target: TCGCardInstance} for a combat action.
func decide_combat_action(
	attacker: TCGCardInstance,
	valid_targets: Array[TCGCardInstance]
) -> Dictionary:
	if valid_targets.is_empty():
		return {"stance": Constants.Stance.ATTACK, "target": null}

	var stance: Constants.Stance = _choose_stance(attacker)
	var target: TCGCardInstance = _choose_target(attacker, valid_targets)

	return {"stance": stance, "target": target}

## Chooses stance based on personality mode and board state.
func _choose_stance(attacker: TCGCardInstance) -> Constants.Stance:
	match current_mode:
		Constants.AIPersonalityMode.ALL_IN:
			return Constants.Stance.ATTACK
		Constants.AIPersonalityMode.DEFENSIVE:
			# Defense unless 2:1 board advantage
			var own_count: int = board_state.get_creature_count(false)
			var opp_count: int = board_state.get_creature_count(true)
			if own_count >= opp_count * 2:
				return Constants.Stance.ATTACK
			return Constants.Stance.DEFENSE
		Constants.AIPersonalityMode.CONTROL:
			return Constants.Stance.ATTACK
		Constants.AIPersonalityMode.ATTRITION:
			# Stance by matchup — defense if attacker is weaker
			if attacker.current_attack < attacker.current_defense:
				return Constants.Stance.DEFENSE
			return Constants.Stance.ATTACK
		Constants.AIPersonalityMode.COUNTERSTEAL:
			return Constants.Stance.ATTACK
		_:
			return Constants.Stance.ATTACK

## Chooses target based on personality mode.
func _choose_target(
	attacker: TCGCardInstance,
	targets: Array[TCGCardInstance]
) -> TCGCardInstance:
	# Momentum awareness: prefer weakest front-row target to maximize chain value
	var has_momentum: bool = attacker.has_keyword(&"MOMENTUM")

	match current_mode:
		Constants.AIPersonalityMode.ALL_IN:
			# Target lowest HP for guaranteed kills
			return _find_lowest_hp_target(targets)
		Constants.AIPersonalityMode.DEFENSIVE:
			# Target highest threat
			return _find_highest_threat_target(targets)
		Constants.AIPersonalityMode.CONTROL:
			# Target highest threat
			return _find_highest_threat_target(targets)
		Constants.AIPersonalityMode.ATTRITION:
			# Target for efficient trades — prefer wounded targets
			return _find_most_efficient_target(attacker, targets)
		Constants.AIPersonalityMode.COUNTERSTEAL:
			# Target creature whose theft would hurt most (highest value enemy)
			return _find_highest_threat_target(targets)

	if has_momentum:
		return _find_lowest_hp_target(targets)
	return targets[0]

func _find_lowest_hp_target(targets: Array[TCGCardInstance]) -> TCGCardInstance:
	var best: TCGCardInstance = targets[0]
	for t: TCGCardInstance in targets:
		if t.current_hp < best.current_hp:
			best = t
	return best

func _find_highest_threat_target(targets: Array[TCGCardInstance]) -> TCGCardInstance:
	var best: TCGCardInstance = targets[0]
	var best_score: float = 0.0
	for t: TCGCardInstance in targets:
		var score: float = float(t.get_effective_attack()) * 2.0 + float(t.current_hp)
		if score > best_score:
			best_score = score
			best = t
	return best

func _find_most_efficient_target(attacker: TCGCardInstance, targets: Array[TCGCardInstance]) -> TCGCardInstance:
	var best: TCGCardInstance = targets[0]
	var best_score: float = -999.0
	for t: TCGCardInstance in targets:
		var can_kill: bool = attacker.get_effective_attack() >= t.current_hp + t.get_effective_shield()
		var score: float = 0.0
		if can_kill:
			score = 10.0 + float(t.get_effective_attack())
		else:
			score = float(attacker.get_effective_attack()) - float(t.get_effective_shield()) * 0.5
		if score > best_score:
			best_score = score
			best = t
	return best

# ---------------------------------------------------------------------------
# Legacy support — used by old match manager calls
# ---------------------------------------------------------------------------

## Legacy: single decide_play action (used if match manager calls this).
func decide_play() -> Dictionary:
	var hand: Array[TCGCardInstance] = board_state.get_hand(false)
	var actions: Array[Dictionary] = decide_play_phase(hand, 3, 0, board_state)
	if actions.is_empty():
		return {"action": "end_turn", "card": null, "target": null, "score": -1.0}
	var first: Dictionary = actions[0]
	if first.get("type", "") == "spawn":
		return {"action": "play_card", "card": first.get("card"), "target": null, "score": 1.0}
	return {"action": "end_turn", "card": null, "target": null, "score": -1.0}

## Records an opponent play for deck estimation (tier 3+ tracking).
func record_opponent_play(card: TCGCardInstance) -> void:
	opponent_estimator.record_play(card)
