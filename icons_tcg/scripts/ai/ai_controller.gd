## AIController — main AI entry point for the Icons TCG engine.
## Reads an AIPersonality resource and delegates to sub-systems.
## Two decision points per turn — decide_play_phase (spawning, gear, specials) and then
## decide_combat_action (the swings) — but BOTH run inside the PLAY phase. There is no separate
## COMBAT phase: the 0.5 one-phase turn is DRAW → PLAY → END, and TCGMatchManager reaches the
## combat pass from _run_ai_play_phase, not from a phase boundary.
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

## Parsed per-seat feature switchboard (see AIFeatures). All-on in every shipped path; the balance
## simulator sets it per seat through AIPersonality.ai_features for asymmetric A/B sweeps.
var features: AIFeatures = AIFeatures.all_on()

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
	features = AIFeatures.parse(personality.ai_features)
	opponent_estimator = AIOpponentEstimator.new()
	rng = RandomNumberGenerator.new()
	# Derive a stream per seat without consuming engine or process-global randomness.
	var match_seed: int = p_match_seed if p_match_seed != 0 else board_state.match_rng.seed
	rng.seed = match_seed * 2 + int(p_side)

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
		current_mode, personality.difficulty_tier, side, rng, features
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

	var conversion: Dictionary = _turn_undead_action(attacker, valid_targets)
	if not conversion.is_empty():
		return conversion
	var stance: Constants.Stance = _choose_stance(attacker)
	var target: TCGCardInstance = _choose_target(attacker, valid_targets, stance)

	return {"stance": stance, "target": target}

## Compare conversion against a normal attack without committing a stance or consuming RNG.
## Deck + hand are pooled, as in AIThreatModel: this reads the unspent deck list, not draw order.
func _turn_undead_action(attacker: TCGCardInstance,
		targets: Array[TCGCardInstance]) -> Dictionary:
	if not features.turn_undead or board_state == null:
		return {}
	var conversion_stance: int = -1
	for candidate: int in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
		if attacker.has_printed_keyword_in_stance(&"TURN_UNDEAD", candidate):
			conversion_stance = candidate
	if conversion_stance < 0:
		return {}
	if AIBurrowPlanner.is_expendable(attacker, board_state, current_mode) \
			or (AIBurrowPlanner.can_release_burrow(attacker) and attacker.stance == Constants.Stance.ATTACK):
		return {}
	var original: Constants.Stance = attacker.stance
	attacker.stance = Constants.Stance.ATTACK
	var best_attack: float = 0.0
	for target: TCGCardInstance in targets:
		var hit: Dictionary = AIEvaluator.expected_damage(attacker, target, board_state)
		var value: float = float(mini(int(hit.damage), target.current_hp + target.current_shield))
		if hit.kills:
			value += 6.0
		if not target.is_undead() and int(hit.damage) > 0:
			value += float(attacker.get_lifesteal_amount())
		best_attack = maxf(best_attack, value * (1.0 - float(hit.dodge)))
	attacker.stance = conversion_stance
	var pick: TCGCardInstance = null
	var best_value: float = best_attack
	for target: TCGCardInstance in targets:
		if target.get_effective_living_type() != Constants.LivingType.LIVING:
			continue
		var hit: Dictionary = AIEvaluator.expected_damage(attacker, target, board_state)
		if hit.kills or int(hit.damage) <= 0:
			continue
		var value: float = float(hit.damage)
		# A dangerous converted source does less damage to resistance carriers, including Rachel.
		var resist: CardAbility = attacker.find_active_ability_with_keyword(&"RESIST_UNDEAD")
		if resist != null:
			value += float(target.get_attack_in_stance(Constants.Stance.ATTACK)) * resist.get_resist_fraction()
		value += _conversion_healing_value(target)
		# Conversion also benefits the enemy: remove damaging pips and deny future draining.
		value -= 0.5 * float(target.element_stacks.get(Constants.ElementType.POISON, 0)
			+ target.element_stacks.get(Constants.ElementType.SANGUINE, 0))
		value -= 1.0
		if conversion_stance == Constants.Stance.DEFENSE:
			value += float(maxi(0, attacker.get_shield_in_stance(Constants.Stance.DEFENSE)
				- attacker.get_shield_in_stance(Constants.Stance.ATTACK)))
		value *= 1.0 - float(hit.dodge)
		if value > best_value:
			best_value = value
			pick = target
	attacker.stance = original
	if pick == null:
		return {}
	return {"stance": conversion_stance, "target": pick}


## Heal-all spells become harmful to a converted ally. Use the strongest unspent heal rather
## than adding every copy together; opponents may hold the spell or use a different healer.
func _conversion_healing_value(target: TCGCardInstance) -> float:
	if target.has_keyword(&"HEAL_IMMUNE"):
		return 0.0
	var heal: float = 0.0
	for pile: Array in [board_state.get_deck(target.controller_is_player),
			board_state.get_hand(target.controller_is_player)]:
		for card: TCGCardInstance in pile:
			var profile: Dictionary = SpecialResolver.effect_profile(card.definition)
			if card.definition.special_target_type != Constants.SpecialTarget.ALL_ALLIES \
					and not profile.get("both_sides", false):
				continue
			var amount: float = float(target.max_hp) if profile.get("heal_to_full", false) \
				else float(profile.get("heal", 0))
			heal = maxf(heal, amount)
	for healer: TCGCardInstance in board_state.get_all_creatures(target.controller_is_player):
		for candidate: int in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
			if healer.get_element_for_stance(candidate) == Constants.ElementType.HEAL:
				heal = maxf(heal, 0.5 * float(healer.get_attack_in_stance(candidate)))
	# Denied healing plus 150% damage, discounted for the opponent's ability to avoid the cast.
	return heal * 2.5 * 0.5


## Called after the manager applies the chosen stance, before EACH swing. Null means HOLD,
## never attack face. Keep the personality's preferred target whenever its trade is acceptable;
## run the same targeting policy on safe alternatives so mixing cannot reintroduce a bad trade.
func counterplay_target(attacker: TCGCardInstance, targets: Array[TCGCardInstance],
		preferred: TCGCardInstance) -> TCGCardInstance:
	if not features.counterplay or AIEvaluator.acceptable_counter_trade(attacker, preferred, board_state):
		return preferred
	var safe: Array[TCGCardInstance] = []
	for candidate: TCGCardInstance in targets:
		if AIEvaluator.acceptable_counter_trade(attacker, candidate, board_state):
			safe.append(candidate)
	if safe.is_empty():
		return null
	return _choose_target(attacker, safe, attacker.stance)


## Chooses stance based on the active personality profile's stance rule.
##
## Two overrides run before the rule. A creature that surfaced from a UNTARGETABLE this activation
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

	var disable_target: TCGCardInstance = _find_disable_gear_target(attacker, targets, stance)
	if disable_target != null:
		return disable_target

	var dispel_target: TCGCardInstance = _find_dispel_target(attacker, targets, stance)
	if dispel_target != null:
		return dispel_target

	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(current_mode)
	var rule_pick: TCGCardInstance
	match profile.target_rule:
		AIPersonalityProfile.TargetRule.LOWEST_HP:
			# Target lowest HP for guaranteed kills
			rule_pick = _find_lowest_hp_target(targets)
		AIPersonalityProfile.TargetRule.EFFICIENT_TRADE:
			# Target for efficient trades — prefer wounded targets
			rule_pick = _find_most_efficient_target(attacker, targets)
		_:
			# Target highest threat
			rule_pick = _find_highest_threat_target(targets)
	# Move mixing (feature "mix"): among targets the rule scores as NEAR-EQUAL, pick one at random
	# from the seat's own RNG instead of always the leftmost-best. Combat targeting was fully
	# deterministic, which made every AI line predictable — but the band is tight (see
	# MIX_TARGET_BAND), so a genuinely better target is never traded away.
	if features.mix and targets.size() > 1:
		return _mix_target_pick(attacker, targets, profile.target_rule, rule_pick)
	return rule_pick

## DISABLE_GEAR is the scrapper economy's payoff: aim the connecting swing at the opponent whose
## equipped rig is most valuable instead of letting a generic HP/threat rule hit a naked body.
## Like DISPEL, the keyword must be active in the stance the AI actually chose.
func _find_disable_gear_target(
	attacker: TCGCardInstance,
	targets: Array[TCGCardInstance],
	stance: Constants.Stance
) -> TCGCardInstance:
	var ability: CardAbility = attacker.get_ability_for_stance(stance)
	if ability == null or ability.keyword != &"DISABLE_GEAR":
		return null
	var best: TCGCardInstance = null
	var best_value: float = 0.0
	for target: TCGCardInstance in targets:
		var value: float = 0.0
		for gear_value: Variant in [target.equipped_weapon, target.equipped_shield_gear,
				target.equipped_armor, target.equipped_amulet]:
			var gear: TCGCardInstance = gear_value as TCGCardInstance
			if gear == null:
				continue
			var gear_ability: CardAbility = gear.definition.get_gear_ability()
			value += 1.0 + float(gear.get_spawn_cost())
			if gear_ability != null:
				value += float(absi(gear_ability.damage_modifier) + absi(gear_ability.health_modifier)
					+ absi(gear_ability.shield_modifier) + absi(gear_ability.speed_modifier))
				if gear_ability.keyword != &"":
					value += 2.0
		if value > best_value:
			best_value = value
			best = target
	return best

## Score the rule's near-ties and pick uniformly among them. The per-target scores mirror the
## _find_* helpers above EXACTLY — this function must never invent a preference of its own, only
## blur the rule's own ranking inside MIX_TARGET_BAND of its best.
const MIX_TARGET_BAND: float = 1.0

func _mix_target_pick(
	attacker: TCGCardInstance,
	targets: Array[TCGCardInstance],
	rule: AIPersonalityProfile.TargetRule,
	rule_pick: TCGCardInstance
) -> TCGCardInstance:
	var scores: Array[float] = []
	var best_score: float = -INF
	for t: TCGCardInstance in targets:
		var s: float
		match rule:
			AIPersonalityProfile.TargetRule.LOWEST_HP:
				s = -float(t.current_hp + t.current_shield)
			AIPersonalityProfile.TargetRule.EFFICIENT_TRADE:
				s = _efficient_trade_score(attacker, t)
			_:
				s = AIEvaluator.calculate_threat_score(t)
		scores.append(s)
		best_score = maxf(best_score, s)
	var band: Array[TCGCardInstance] = []
	for i: int in range(targets.size()):
		if scores[i] >= best_score - MIX_TARGET_BAND:
			band.append(targets[i])
	if band.size() <= 1:
		return rule_pick
	return band[rng.randi() % band.size()]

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

## The EFFICIENT_TRADE score for one target. SINGLE SOURCE OF TRUTH: _find_most_efficient_target
## ranks by it and _mix_target_pick blurs that same ranking, so the two can no longer disagree —
## previously each carried its own copy of the formula and the mirror held only by convention.
##
## Feature-gated (`preview_targeting`, default off). Switched off this is the original arithmetic
## exactly, down to the constants and the order of operations, so no code path and no RNG draw
## differs — the contract every AIFeatures flag is held to.
##
## Switched on, "can I kill it" is answered by what the swing would actually land (see
## AIEvaluator.expected_damage) rather than by raw attack vs raw effective HP, and both branches are
## weighted by the odds of connecting: a target that dodges four swings in five is worth a fifth of
## the same body standing still. Nothing is rolled here — the dodge chance is used as a weight.
func _efficient_trade_score(attacker: TCGCardInstance, t: TCGCardInstance) -> float:
	if not features.preview_targeting:
		if attacker.get_effective_attack() >= t.current_hp + t.current_shield:
			return 10.0 + float(t.get_effective_attack())
		return float(attacker.get_effective_attack()) - float(t.current_shield) * 0.5

	var expected: Dictionary = AIEvaluator.expected_damage(attacker, t, board_state)
	var connects: float = 1.0 - float(expected["dodge"])
	if bool(expected["kills"]):
		return (10.0 + float(t.get_effective_attack())) * connects
	return float(int(expected["damage"])) * connects - float(t.current_shield) * 0.5

func _find_most_efficient_target(attacker: TCGCardInstance, targets: Array[TCGCardInstance]) -> TCGCardInstance:
	var best: TCGCardInstance = targets[0]
	var best_score: float = -999.0
	for t: TCGCardInstance in targets:
		var score: float = _efficient_trade_score(attacker, t)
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
