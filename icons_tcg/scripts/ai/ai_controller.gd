## AIController — main AI entry point for the Icons TCG engine.
## Reads an AIPersonality resource and delegates to sub-systems.
## Two decision points per turn: PLAY phase and COMBAT phase.
class_name AIController
extends RefCounted

## The AI personality resource driving behavior.
var personality: AIPersonality = null

## Reference to the current match's board state.
var board_state: TCGBoardState = null

## Which seat this controller plays. `false` is the opponent seat — the only seat a single-player
## match runs an AI on, so it stays the default. `true` is the player seat, used when the match is
## driven by two AIs instead of a UI (the headless balance simulator, tools/tcg_sim/).
var side: bool = false

## Currently active personality mode (may differ from personality.mode after flip).
var current_mode: Constants.AIPersonalityMode = Constants.AIPersonalityMode.DEFENSIVE

## Tracks turns since last personality flip for cooldown.
var turns_since_flip: int = 0

## Running estimate of opponent's deck composition.
var opponent_estimator: AIOpponentEstimator = AIOpponentEstimator.new()

## This seat's own randomness. The scorers must NEVER touch the engine's global RNG: the play-phase
## plan is computed on a JobSystem worker thread (see TCGMatchManager._decide_ai_play) and the global
## generator is neither thread-safe nor the AI's to advance — TCGMatchManager.setup_match seeds it so
## the host's LAN match is reproducible from the shared config seed.
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Initializes the AI with a personality and board state reference. `p_side` names the seat this
## controller plays; it defaults to the opponent seat so every existing caller is unchanged.
## `p_match_seed` is the match seed TCGMatchManager was set up with (0 = unseeded single-player).
func setup(
	ai_personality: AIPersonality,
	match_board_state: TCGBoardState,
	p_side: bool = false,
	p_match_seed: int = 0
) -> void:
	personality = ai_personality
	board_state = match_board_state
	side = p_side
	current_mode = personality.mode
	turns_since_flip = 0
	opponent_estimator = AIOpponentEstimator.new()
	rng = RandomNumberGenerator.new()
	# A seeded match derives one stream per seat, so the two seats never share draws and an
	# AI-vs-AI replay is reproducible. Unseeded, the seat still draws its seed from the global
	# stream rather than randomizing: that keeps a caller which seeded the global RNG itself
	# (tools/tcg_sim wires its player seat up after setup_match) reproducible for free.
	rng.seed = (p_match_seed * 2 + int(p_side)) if p_match_seed != 0 else randi()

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
		current_mode, personality.difficulty_tier, side, rng
	)

# ---------------------------------------------------------------------------
# Burrow decisions
# ---------------------------------------------------------------------------

## True when a burrowed creature should come up and fight this combat phase. The match
## manager asks this before the creature's first swing — a burrowed creature reports
## can_attack() == false, so without an explicit surface decision it is never activated at
## all. See AIBurrowPlanner for the risk math.
func should_surface_from_burrow(attacker: TCGCardInstance) -> bool:
	return AIBurrowPlanner.should_surface(
		attacker, board_state, current_mode, personality.difficulty_tier, rng
	)

## True when a surfaced creature should spend its remaining combat sub-turns diving back
## under rather than swinging again (the safe attack-then-re-burrow pattern).
func should_reburrow(attacker: TCGCardInstance) -> bool:
	return AIBurrowPlanner.should_reburrow(attacker, board_state, current_mode)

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
	var target: TCGCardInstance = _choose_target(attacker, valid_targets, stance)

	return {"stance": stance, "target": target}

## Chooses stance based on the active personality profile's stance rule.
##
## Two overrides run before the rule. A creature that surfaced from a BURROW this activation
## must stay in ATTACK stance — sending it back to DEFENSE mid-activation would re-bury it
## while its attack still resolves, so it would swing from underground and hand back the
## untargetable shell for free. And an expendable creature (its row is full, a stronger card
## is stranded in hand behind it) stops playing for survival: shields no longer matter when
## the plan is to trade it away, so it swings in ATTACK stance for maximum damage.
func _choose_stance(attacker: TCGCardInstance) -> Constants.Stance:
	if AIBurrowPlanner.can_release_burrow(attacker) and attacker.stance == Constants.Stance.ATTACK:
		return Constants.Stance.ATTACK
	if AIBurrowPlanner.is_expendable(attacker, board_state, current_mode):
		return Constants.Stance.ATTACK

	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(current_mode)
	match profile.stance_rule:
		AIPersonalityProfile.StanceRule.DEFENSE_UNLESS_DOMINANT:
			# Defense unless the configured board advantage is reached (e.g. 2:1)
			var own_count: int = board_state.get_creature_count(attacker.controller_is_player)
			var opp_count: int = board_state.get_creature_count(not attacker.controller_is_player)
			if float(own_count) >= float(opp_count) * profile.stance_dominance_factor:
				return Constants.Stance.ATTACK
			return Constants.Stance.DEFENSE
		AIPersonalityProfile.StanceRule.BY_MATCHUP:
			# Stance by matchup — defense if attacker is weaker
			if attacker.current_attack < attacker.current_defense:
				return Constants.Stance.DEFENSE
			return Constants.Stance.ATTACK
		_:
			return Constants.Stance.ATTACK

## Chooses target based on the active personality profile's target rule.
## (MOMENTUM-aware targeting is a roadmap item: every profile resolves to a
## rule below, so keyword-driven target overrides slot in before this — DISPEL is the first.)
##
## An expendable creature — one the AI has already written off to free its board slot — always
## trades: it hunts the target it can actually kill rather than chipping the biggest threat,
## since the swing it is taking is likely its last.
func _choose_target(
	attacker: TCGCardInstance,
	targets: Array[TCGCardInstance],
	stance: Constants.Stance = Constants.Stance.ATTACK
) -> TCGCardInstance:
	if AIBurrowPlanner.is_expendable(attacker, board_state, current_mode):
		return _find_most_efficient_target(attacker, targets)

	var dispel_target: TCGCardInstance = _find_dispel_target(attacker, targets, stance)
	if dispel_target != null:
		return dispel_target

	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(current_mode)
	match profile.target_rule:
		AIPersonalityProfile.TargetRule.LOWEST_HP:
			# Target lowest HP for guaranteed kills
			return _find_lowest_hp_target(targets)
		AIPersonalityProfile.TargetRule.EFFICIENT_TRADE:
			# Target for efficient trades — prefer wounded targets
			return _find_most_efficient_target(attacker, targets)
		_:
			# Target highest threat
			return _find_highest_threat_target(targets)

## The target a DISPEL carrier should aim at, or null to fall through to the profile's own rule.
##
## DISPEL rides an ATTACK ability (TCGMatchManager reads it off `_active_ability`), so it fires only
## when this creature is actually swinging in ATTACK stance — which is why the chosen stance is
## passed in rather than assumed. A braced Enchanter dispels nothing, and overriding its target
## would cost damage for an effect that never resolves.
##
## Redirecting the swing is not free: the damage still lands wherever it is aimed, so the override
## only takes over when the reset is worth at least DISPEL_MIN_VALUE. Below that the ordinary rule
## keeps the swing pointed at whatever it was already going to kill.
##
## Before this existed the AI had NO DISPEL term of any kind — round 37 flagged that its whole
## effect "returns ~0 from a sweep no matter how strong it is", because an Enchanter swung at the
## highest-threat body rather than at the geared, overhealed one the reset was designed to unpick.
func _find_dispel_target(
	attacker: TCGCardInstance,
	targets: Array[TCGCardInstance],
	stance: Constants.Stance
) -> TCGCardInstance:
	if stance != Constants.Stance.ATTACK:
		return null
	var ability: CardAbility = attacker.get_ability_for_stance(Constants.Stance.ATTACK)
	if ability == null or ability.keyword != &"DISPEL":
		return null

	var best: TCGCardInstance = null
	var best_value: float = AIEvaluator.DISPEL_MIN_VALUE
	for t: TCGCardInstance in targets:
		var value: float = AIEvaluator.dispel_value(t)
		if value >= best_value:
			best_value = value
			best = t
	return best

## The wounded target this attacker is most likely to finish. Shields absorb damage BEFORE HP, so
## the comparison is on effective HP: a 2-HP body behind an 8-point shield is a 10-point kill, not a
## 2-point one, and picking it over an unshielded 4-HP body is how "kill confirmation" ends up
## confirming nothing. Mirrors the effective-HP test already used by _find_most_efficient_target.
func _find_lowest_hp_target(targets: Array[TCGCardInstance]) -> TCGCardInstance:
	var best: TCGCardInstance = targets[0]
	for t: TCGCardInstance in targets:
		if t.current_hp + t.current_shield < best.current_hp + best.current_shield:
			best = t
	return best

func _find_highest_threat_target(targets: Array[TCGCardInstance]) -> TCGCardInstance:
	var best: TCGCardInstance = targets[0]
	var best_score: float = 0.0
	for t: TCGCardInstance in targets:
		var score: float = AIEvaluator.calculate_threat_score(t)
		if score > best_score:
			best_score = score
			best = t
	return best

func _find_most_efficient_target(attacker: TCGCardInstance, targets: Array[TCGCardInstance]) -> TCGCardInstance:
	var best: TCGCardInstance = targets[0]
	var best_score: float = -999.0
	for t: TCGCardInstance in targets:
		var can_kill: bool = attacker.get_effective_attack() >= t.current_hp + t.current_shield
		var score: float = 0.0
		if can_kill:
			score = 10.0 + float(t.get_effective_attack())
		else:
			score = float(attacker.get_effective_attack()) - float(t.current_shield) * 0.5
		if score > best_score:
			best_score = score
			best = t
	return best

# ---------------------------------------------------------------------------
# Legacy support — used by old match manager calls
# ---------------------------------------------------------------------------

## Legacy: single decide_play action (used if match manager calls this).
func decide_play() -> Dictionary:
	var hand: Array[TCGCardInstance] = board_state.get_hand(side)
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
