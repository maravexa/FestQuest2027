## TCGMatchManager — the turn loop orchestrator for Icons TCG matches.
## 4-phase turn structure: DRAW → PLAY → COMBAT → END.
## Does NOT handle loot/unlocks — that's the caller's job.
class_name TCGMatchManager
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

signal phase_changed(phase: Constants.TurnPhase)
signal match_started
signal match_ended(result: String)
signal turn_started(turn_num: int, is_player: bool)

signal creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int)
signal creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState)
signal creature_killed(card: TCGCardInstance)
signal creature_stunned(card: TCGCardInstance)
signal creature_frozen(card: TCGCardInstance)

signal player_play_phase_started(spawn_points: int)
signal player_combat_action_needed(creature: TCGCardInstance, valid_targets: Array[TCGCardInstance])

signal attack_resolved(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary)
signal momentum_chain(attacker: TCGCardInstance, chain_results: Array[Dictionary])
signal element_stack_applied(target: TCGCardInstance, element: Constants.ElementType, new_count: int)

signal shield_reset(card: TCGCardInstance, shield_value: int)
signal gear_equipped(creature: TCGCardInstance, gear: TCGCardInstance)
signal special_played(card: TCGCardInstance, result: Dictionary)

signal burn_tick(creature: TCGCardInstance, stacks: int, result: Dictionary)
signal poison_tick(creature: TCGCardInstance, stacks: int, result: Dictionary)
signal sanguine_drain(creature: TCGCardInstance, stacks: int)
signal deckout_damage(is_player: bool, damage: int)

# ---------------------------------------------------------------------------
# Match state
# ---------------------------------------------------------------------------

enum MatchState {
	SETUP,
	MULLIGAN,
	IN_PROGRESS,
	VICTORY,
	DEFEAT,
}

var match_state: MatchState = MatchState.SETUP
var current_turn: int = 0
var is_player_turn: bool = true
var current_phase: Constants.TurnPhase = Constants.TurnPhase.DRAW

## Board state tracking all card positions, decks, HP.
var board_state: TCGBoardState = null

## AI controller for the opponent.
var ai_controller: AIController = AIController.new()

## Season filter for this match.
var season_filter: Array = []

## Per-turn resources.
var active_spawn_points: int = 0
var active_specials_played: int = 0  ## Max 1 per player per turn

## Opening hand size.
const OPENING_HAND_SIZE: int = 5
## Maximum turns before forced end.
const MAX_TURNS: int = 50

## Stun chance for PHYSICAL element hits (percentage).
const PHYSICAL_STUN_CHANCE: int = 10

# ---------------------------------------------------------------------------
# Waiting for player input
# ---------------------------------------------------------------------------

var _waiting_for_player_combat: bool = false
var _current_combat_creature: TCGCardInstance = null

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Initializes a match with the given configuration.
func setup_match(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	opponent_ai: AIPersonality,
	p_season_filter: Array
) -> void:
	match_state = MatchState.SETUP
	season_filter = p_season_filter
	current_turn = 0
	is_player_turn = true
	active_spawn_points = 0
	active_specials_played = 0

	board_state = TCGBoardState.new()

	# Create card instances and place into decks.
	var player_cards: Array[TCGCardInstance] = _create_card_instances(player_deck, true)
	var opponent_cards: Array[TCGCardInstance] = _create_card_instances(opponent_deck, false)

	player_cards.shuffle()
	opponent_cards.shuffle()

	for card: TCGCardInstance in player_cards:
		board_state.player_deck.append(card)
	for card: TCGCardInstance in opponent_cards:
		board_state.opponent_deck.append(card)

	ai_controller.setup(opponent_ai, board_state)

## Creates TCGCardInstance arrays from a DeckDefinition.
func _create_card_instances(deck: DeckDefinition, is_player: bool) -> Array[TCGCardInstance]:
	var instances: Array[TCGCardInstance] = []
	for card_id: StringName in deck.card_ids:
		var card_def: CardDefinition = CardDatabase.get_card(card_id)
		if card_def == null:
			push_warning("TCGMatchManager: card id '%s' not found in CardDatabase" % card_id)
			continue
		instances.append(TCGCardInstance.create_from_definition(card_def, is_player))
	return instances

# ---------------------------------------------------------------------------
# Match flow
# ---------------------------------------------------------------------------

## Starts the match: deals opening hands, runs mulligan, then begins turns.
func start_match() -> void:
	if match_state != MatchState.SETUP:
		push_warning("TCGMatchManager: start_match called in state %d" % match_state)
		return

	# Deal opening hands.
	board_state.draw_cards(true, OPENING_HAND_SIZE)
	board_state.draw_cards(false, OPENING_HAND_SIZE)

	# Mulligan phase.
	match_state = MatchState.MULLIGAN
	_run_mulligan()

	# Begin the match.
	match_state = MatchState.IN_PROGRESS
	match_started.emit()
	_begin_turn()

## Runs the mulligan phase. AI auto-mulligans; player auto-keeps for now.
func _run_mulligan() -> void:
	var ai_hand: Array[TCGCardInstance] = board_state.opponent_hand.duplicate()
	var ai_kept: Array[int] = ai_controller.decide_mulligan(ai_hand)
	_apply_mulligan(false, ai_hand, ai_kept)

## Applies mulligan: returns non-kept cards to deck and redraws.
func _apply_mulligan(is_player: bool, hand: Array[TCGCardInstance], kept_indices: Array[int]) -> void:
	var to_return: Array[TCGCardInstance] = []
	for i: int in range(hand.size()):
		if i not in kept_indices:
			to_return.append(hand[i])

	var target_hand: Array[TCGCardInstance] = board_state.get_hand(is_player)
	var deck: Array[TCGCardInstance] = board_state.get_deck(is_player)

	for card: TCGCardInstance in to_return:
		var idx: int = target_hand.find(card)
		if idx >= 0:
			target_hand.remove_at(idx)
		deck.append(card)

	deck.shuffle()
	board_state.draw_cards(is_player, to_return.size())

# ---------------------------------------------------------------------------
# Turn structure: DRAW → PLAY → COMBAT → END
# ---------------------------------------------------------------------------

func _begin_turn() -> void:
	if match_state != MatchState.IN_PROGRESS:
		return

	current_turn += 1
	if current_turn > MAX_TURNS:
		_end_match("defeat")
		return

	is_player_turn = (current_turn % 2 == 1)
	active_spawn_points = 0
	active_specials_played = 0
	turn_started.emit(current_turn, is_player_turn)

	_execute_draw_phase()

# ---------------------------------------------------------------------------
# DRAW phase — automatic, no player decisions
# ---------------------------------------------------------------------------

func _execute_draw_phase() -> void:
	current_phase = Constants.TurnPhase.DRAW
	phase_changed.emit(current_phase)

	# 1. Advance creature states
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		var prev_state: Constants.CreatureState = card.creature_state
		var new_state: Constants.CreatureState = card.advance_state()
		if new_state != prev_state:
			creature_state_changed.emit(card, new_state)

	# 2. Reset shields
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.reset_shields()
		shield_reset.emit(card, card.current_shield)

	# 3. Reset per-turn flags
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.reset_turn_flags()

	# 4. Process per-turn healing keywords
	_process_healing_keywords(is_player_turn)

	# 5. Draw cards
	if current_turn > 1:  # Skip draw on very first turn (opening hand suffices)
		var draw_result: Dictionary = board_state.draw_cards(is_player_turn, Constants.CARDS_DRAWN_PER_TURN)
		if draw_result["deckout_damage_taken"] > 0:
			deckout_damage.emit(is_player_turn, draw_result["deckout_damage_taken"])
			if _check_hp_death():
				return

	# 6. Refresh spawn points
	active_spawn_points = Constants.SPAWN_POINTS_PER_TURN

	# Auto-transition to PLAY phase
	_execute_play_phase()

## Processes per-turn healing keywords (FORAGER, FORAGE, SCAVENGER, MAX_HEAL).
func _process_healing_keywords(is_player: bool) -> void:
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		if card.creature_state == Constants.CreatureState.SLEEPING:
			continue

		# MAX_HEAL: if at full HP → increase max_hp. If below → heal to max.
		if card.has_keyword(&"MAX_HEAL"):
			if card.current_hp >= card.max_hp:
				card.max_hp += 1
				card.current_hp = card.max_hp
			else:
				card.current_hp = card.max_hp
			continue

		# Healing keywords — use HealResolver for type interaction
		var heal_amount: int = 0
		if card.has_keyword(&"FORAGER"):
			heal_amount = 2
		elif card.has_keyword(&"FORAGE"):
			heal_amount = 1
		elif card.has_keyword(&"SCAVENGER"):
			heal_amount = 1

		if heal_amount > 0:
			var effective: int = HealResolver.resolve_heal(heal_amount, card.definition.living_type)
			if effective > 0:
				card.current_hp = mini(card.current_hp + effective, card.max_hp)
			elif effective < 0:
				card.take_true_damage(-effective)

# ---------------------------------------------------------------------------
# PLAY phase — player/AI freely takes actions
# ---------------------------------------------------------------------------

func _execute_play_phase() -> void:
	current_phase = Constants.TurnPhase.PLAY
	phase_changed.emit(current_phase)

	if is_player_turn:
		player_play_phase_started.emit(active_spawn_points)
	else:
		_run_ai_play_phase()

## Player request: spawn a creature from hand.
func request_spawn(hand_index: int, row: Constants.BoardRow, slot: int) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if match_state != MatchState.IN_PROGRESS:
		return false

	var hand: Array[TCGCardInstance] = board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return false

	var card: TCGCardInstance = hand[hand_index]
	var cost: int = card.get_spawn_cost()
	if cost > active_spawn_points:
		return false

	# Validate card class is spawnable
	if card.definition.card_class != Constants.CardClass.ICON and card.definition.card_class != Constants.CardClass.MINION:
		return false

	# Icons → back row, Minions → front row (enforce default placement)
	var target_row: Constants.BoardRow = row
	if card.definition.card_class == Constants.CardClass.ICON:
		target_row = Constants.BoardRow.BACK
	elif card.definition.card_class == Constants.CardClass.MINION:
		target_row = Constants.BoardRow.FRONT

	if not board_state.place_creature(card, target_row, slot, true):
		return false

	hand.remove_at(hand_index)
	active_spawn_points -= cost
	creature_spawned.emit(card, target_row, slot)
	ai_controller.record_opponent_play(card)
	return true

## Player request: equip gear from hand onto a creature.
func request_equip_gear(hand_index: int, target_creature: TCGCardInstance) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if match_state != MatchState.IN_PROGRESS:
		return false

	var hand: Array[TCGCardInstance] = board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return false

	var gear_card: TCGCardInstance = hand[hand_index]
	if gear_card.definition.card_class != Constants.CardClass.GEAR:
		return false

	if not target_creature.equip_gear(gear_card):
		return false

	hand.remove_at(hand_index)
	gear_equipped.emit(target_creature, gear_card)
	return true

## Player request: use a consumable from hand on a creature.
func request_use_consumable(hand_index: int, target_creature: TCGCardInstance) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if match_state != MatchState.IN_PROGRESS:
		return false

	var hand: Array[TCGCardInstance] = board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return false

	var consumable_card: TCGCardInstance = hand[hand_index]
	if consumable_card.definition.card_class != Constants.CardClass.GEAR:
		return false

	if not target_creature.use_consumable(consumable_card):
		return false

	hand.remove_at(hand_index)
	board_state.move_to_graveyard(consumable_card)
	return true

## Player request: play a special card.
func request_play_special(hand_index: int, _target: Variant) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if match_state != MatchState.IN_PROGRESS:
		return false
	if active_specials_played >= 1:
		return false

	var hand: Array[TCGCardInstance] = board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return false

	var special_card: TCGCardInstance = hand[hand_index]
	if special_card.definition.card_class != Constants.CardClass.SPECIAL:
		return false

	hand.remove_at(hand_index)
	active_specials_played += 1
	board_state.move_to_graveyard(special_card)
	special_played.emit(special_card, {})
	return true

## Player request: end the play phase and advance to combat.
func request_end_play_phase() -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return
	_execute_combat_phase()

## AI executes its play phase.
func _run_ai_play_phase() -> void:
	var max_actions: int = 20
	var actions_taken: int = 0

	while actions_taken < max_actions:
		var decision: Dictionary = ai_controller.decide_play()
		var action: String = decision.get("action", "end_turn")

		match action:
			"play_card":
				var card: TCGCardInstance = decision.get("card")
				if card == null:
					break
				var cost: int = card.get_spawn_cost()
				if cost > active_spawn_points:
					break
				# Determine row and slot
				var target_row: Constants.BoardRow = Constants.BoardRow.FRONT
				if card.definition.card_class == Constants.CardClass.ICON:
					target_row = Constants.BoardRow.BACK
				var slot: int = board_state.get_first_empty_slot(false, target_row)
				if slot < 0:
					break
				var hand: Array[TCGCardInstance] = board_state.get_hand(false)
				var idx: int = hand.find(card)
				if idx < 0:
					break
				if board_state.place_creature(card, target_row, slot, false):
					hand.remove_at(idx)
					active_spawn_points -= cost
					creature_spawned.emit(card, target_row, slot)
					actions_taken += 1
				else:
					break
			_:
				break

	_execute_combat_phase()

# ---------------------------------------------------------------------------
# COMBAT phase — creatures attack in slot order
# ---------------------------------------------------------------------------

func _execute_combat_phase() -> void:
	current_phase = Constants.TurnPhase.COMBAT
	phase_changed.emit(current_phase)

	# 1. Prepare all current player's creatures for combat
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.prepare_for_combat()

	# 2. Get attackers in slot order: front row L→R, then back row L→R
	var attackers: Array[TCGCardInstance] = _get_ordered_attackers(is_player_turn)

	if is_player_turn:
		_run_player_combat(attackers)
	else:
		_run_ai_combat(attackers)

## Returns attackers in slot order: front row left→right, then back row left→right.
func _get_ordered_attackers(is_player: bool) -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	var front: Array = board_state.get_front_row(is_player)
	for card in front:
		if card != null:
			result.append(card)
	var back: Array = board_state.get_back_row(is_player)
	for card in back:
		if card != null:
			result.append(card)
	return result

## Runs player combat — emits signals for each creature needing input.
func _run_player_combat(attackers: Array[TCGCardInstance]) -> void:
	for attacker: TCGCardInstance in attackers:
		while attacker.can_attack():
			var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, true)
			if targets.is_empty():
				# No creatures to target — damage goes to opponent HP
				_resolve_direct_player_damage(attacker, false)
				attacker.combat_turns_remaining -= 1
				if _check_hp_death():
					return
				continue

			# Wait for player to choose stance + target
			_waiting_for_player_combat = true
			_current_combat_creature = attacker
			player_combat_action_needed.emit(attacker, targets)
			return  # Wait for request_attack() callback

	# All attackers done
	_execute_end_phase()

## Player request: attack with the current combat creature.
func request_attack(attacker: TCGCardInstance, chosen_stance: Constants.Stance, target: TCGCardInstance) -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.COMBAT:
		return
	if not _waiting_for_player_combat or attacker != _current_combat_creature:
		return

	_waiting_for_player_combat = false
	_current_combat_creature = null

	attacker.switch_stance(chosen_stance)
	_resolve_attack(attacker, target)
	attacker.combat_turns_remaining -= 1
	_cleanup_dead_creatures()
	if _check_hp_death():
		return

	# Continue combat with remaining attackers
	var attackers: Array[TCGCardInstance] = _get_ordered_attackers(true)
	# Find where we left off and continue
	_continue_player_combat(attackers, attacker)

## Player request: skip remaining combat actions.
func request_skip_combat() -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.COMBAT:
		return
	_waiting_for_player_combat = false
	_current_combat_creature = null
	_execute_end_phase()

## Continues player combat from after a resolved attack.
func _continue_player_combat(attackers: Array[TCGCardInstance], last_attacker: TCGCardInstance) -> void:
	# If last attacker still has turns, offer it again
	if last_attacker.can_attack() and last_attacker.is_alive():
		var targets: Array[TCGCardInstance] = board_state.get_valid_targets(last_attacker, true)
		if targets.is_empty():
			_resolve_direct_player_damage(last_attacker, false)
			last_attacker.combat_turns_remaining -= 1
			if _check_hp_death():
				return
		else:
			_waiting_for_player_combat = true
			_current_combat_creature = last_attacker
			player_combat_action_needed.emit(last_attacker, targets)
			return

	# Move to next attackers
	var found_last: bool = false
	for attacker: TCGCardInstance in attackers:
		if attacker == last_attacker:
			found_last = true
			continue
		if not found_last:
			continue
		while attacker.can_attack():
			var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, true)
			if targets.is_empty():
				_resolve_direct_player_damage(attacker, false)
				attacker.combat_turns_remaining -= 1
				if _check_hp_death():
					return
				continue

			_waiting_for_player_combat = true
			_current_combat_creature = attacker
			player_combat_action_needed.emit(attacker, targets)
			return

	_execute_end_phase()

## Runs AI combat — fully automated.
func _run_ai_combat(attackers: Array[TCGCardInstance]) -> void:
	for attacker: TCGCardInstance in attackers:
		while attacker.can_attack():
			var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, false)
			if targets.is_empty():
				_resolve_direct_player_damage(attacker, true)
				attacker.combat_turns_remaining -= 1
				if _check_hp_death():
					return
				continue

			# AI picks stance and target
			attacker.switch_stance(Constants.Stance.ATTACK)
			var target: TCGCardInstance = targets[0]
			_resolve_attack(attacker, target)
			attacker.combat_turns_remaining -= 1
			_cleanup_dead_creatures()
			if _check_hp_death():
				return

	_execute_end_phase()

# ---------------------------------------------------------------------------
# Attack resolution
# ---------------------------------------------------------------------------

## Resolves a single attack from attacker to target.
func _resolve_attack(attacker: TCGCardInstance, target: TCGCardInstance) -> void:
	var effective_attack: int = attacker.get_effective_attack()
	var attack_element: Constants.ElementType = attacker.definition.get_attack_element()

	var damage_result: Dictionary = target.take_damage(effective_attack)
	attack_resolved.emit(attacker, target, damage_result)

	# Elemental proc
	if attacker.definition.attack_ability != null:
		var chance: int = attacker.definition.attack_ability.elemental_chance
		if chance > 0 and randi() % 100 < chance:
			if attack_element in Constants.STACKING_ELEMENTS:
				target.apply_element_stack(attack_element, 1)
				var new_count: int = target.element_stacks.get(attack_element, 0)
				element_stack_applied.emit(target, attack_element, new_count)

	# Physical stun chance
	if attack_element == Constants.ElementType.PHYSICAL:
		if randi() % 100 < PHYSICAL_STUN_CHANCE:
			target.is_stunned = true
			creature_stunned.emit(target)

	# Momentum chain on kill with overkill
	if damage_result["killed"] and attacker.has_keyword(&"MOMENTUM") and damage_result["overkill"] > 0:
		_resolve_momentum_chain(attacker, target, damage_result["overkill"])

## Resolves direct damage to player HP when no creatures to target.
func _resolve_direct_player_damage(attacker: TCGCardInstance, target_is_player: bool) -> void:
	var effective_attack: int = attacker.get_effective_attack()
	board_state.damage_player(target_is_player, effective_attack)

## Resolves momentum chain overkill damage.
func _resolve_momentum_chain(attacker: TCGCardInstance, killed_target: TCGCardInstance, overkill: int) -> void:
	var chain_results: Array[Dictionary] = []
	var remaining_damage: int = overkill
	var target_is_player: bool = not attacker.controller_is_player

	# Find the killed target's position to determine chain order
	var killed_pos: Dictionary = board_state.find_card_position(killed_target)
	if killed_pos.is_empty():
		# Already removed, chain to player HP
		var dealt: int = board_state.damage_player(target_is_player, remaining_damage)
		chain_results.append({"target": null, "damage": dealt, "type": "player_hp"})
		momentum_chain.emit(attacker, chain_results)
		return

	# Chain order: front row slots RIGHT of killed, then back row nearest Icon, then player HP
	var front: Array = board_state.get_front_row(target_is_player)
	var back: Array = board_state.get_back_row(target_is_player)

	# 1. Front row — slots to the RIGHT of killed slot
	if killed_pos["row"] == Constants.BoardRow.FRONT:
		for i: int in range(killed_pos["slot"] + 1, front.size()):
			if remaining_damage <= 0:
				break
			var chain_target: TCGCardInstance = front[i]
			if chain_target == null or not chain_target.is_alive():
				continue
			var result: Dictionary = chain_target.take_damage(remaining_damage)
			chain_results.append({"target": chain_target, "damage": result["hp_lost"] + result["shield_absorbed"], "type": "creature"})
			remaining_damage = result["overkill"]
			if result["killed"]:
				_handle_creature_death(chain_target)

	# 2. Back row — nearest Icon by slot proximity
	if remaining_damage > 0:
		for i: int in range(back.size()):
			if remaining_damage <= 0:
				break
			var chain_target: TCGCardInstance = back[i]
			if chain_target == null or not chain_target.is_alive():
				continue
			var result: Dictionary = chain_target.take_damage(remaining_damage)
			chain_results.append({"target": chain_target, "damage": result["hp_lost"] + result["shield_absorbed"], "type": "creature"})
			remaining_damage = result["overkill"]
			if result["killed"]:
				_handle_creature_death(chain_target)

	# 3. Player HP — remaining overkill
	if remaining_damage > 0:
		var dealt: int = board_state.damage_player(target_is_player, remaining_damage)
		chain_results.append({"target": null, "damage": dealt, "type": "player_hp"})

	momentum_chain.emit(attacker, chain_results)

# ---------------------------------------------------------------------------
# END phase — automatic
# ---------------------------------------------------------------------------

func _execute_end_phase() -> void:
	current_phase = Constants.TurnPhase.END
	phase_changed.emit(current_phase)

	# Process ALL creatures on both sides
	var all_creatures: Array[TCGCardInstance] = []
	all_creatures.append_array(board_state.get_all_creatures(true))
	all_creatures.append_array(board_state.get_all_creatures(false))

	# 1. Element stack effects tick
	for card: TCGCardInstance in all_creatures:
		if not card.is_alive():
			continue
		_process_element_effects(card)

	# 2. Poison ticks (true damage)
	for card: TCGCardInstance in all_creatures:
		if not card.is_alive():
			continue
		var poison_stacks: int = card.element_stacks.get(Constants.ElementType.POISON, 0)
		if poison_stacks > 0:
			var result: Dictionary = card.take_true_damage(poison_stacks)
			poison_tick.emit(card, poison_stacks, result)

	# 3. Decay all element stacks
	for card: TCGCardInstance in all_creatures:
		card.decay_element_stacks()

	# 4. Tick buffs
	for card: TCGCardInstance in all_creatures:
		card.tick_buffs()

	# 5. Clear stun/frost on current player's creatures
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.is_stunned = false
		card.is_frozen = false

	# Cleanup dead
	_cleanup_dead_creatures()

	# 6. Check win condition
	if _check_hp_death():
		return

	# 7. Pass turn
	is_player_turn = not is_player_turn
	_begin_turn()

## Processes element stack effects for a single creature.
func _process_element_effects(card: TCGCardInstance) -> void:
	# FIRE: burn damage = stack count
	var fire_stacks: int = card.element_stacks.get(Constants.ElementType.FIRE, 0)
	if fire_stacks > 0:
		var result: Dictionary = card.take_damage(fire_stacks)
		burn_tick.emit(card, fire_stacks, result)

	# SANGUINE: drain max_hp by stack count, clamp current_hp
	var sang_stacks: int = card.element_stacks.get(Constants.ElementType.SANGUINE, 0)
	if sang_stacks > 0:
		card.max_hp = maxi(1, card.max_hp - sang_stacks)
		card.current_hp = mini(card.current_hp, card.max_hp)
		sanguine_drain.emit(card, sang_stacks)

	# FROST: if stacks >= 3 → freeze creature
	var frost_stacks: int = card.element_stacks.get(Constants.ElementType.FROST, 0)
	if frost_stacks >= 3:
		card.is_frozen = true
		creature_frozen.emit(card)

	# STORM: shock chance = stacks * 15% → stun
	var storm_stacks: int = card.element_stacks.get(Constants.ElementType.STORM, 0)
	if storm_stacks > 0:
		var shock_chance: int = storm_stacks * 15
		if randi() % 100 < shock_chance:
			card.is_stunned = true
			creature_stunned.emit(card)

	# HEX and SKEWER are passive — handled in get_effective_attack/get_effective_shield

# ---------------------------------------------------------------------------
# Death and cleanup
# ---------------------------------------------------------------------------

func _handle_creature_death(card: TCGCardInstance) -> void:
	board_state.move_to_graveyard(card)
	creature_killed.emit(card)

func _cleanup_dead_creatures() -> void:
	for is_player: bool in [true, false]:
		for card: TCGCardInstance in board_state.get_all_creatures(is_player):
			if not card.is_alive():
				_handle_creature_death(card)

# ---------------------------------------------------------------------------
# Win/loss checks
# ---------------------------------------------------------------------------

## Checks if either player's HP <= 0. Returns true if match ended.
func _check_hp_death() -> bool:
	if board_state.player_hp <= 0 and board_state.opponent_hp <= 0:
		_end_match("defeat")
		return true
	elif board_state.opponent_hp <= 0:
		_end_match("victory")
		return true
	elif board_state.player_hp <= 0:
		_end_match("defeat")
		return true
	return false

func _end_match(result: String) -> void:
	match result:
		"victory":
			match_state = MatchState.VICTORY
		_:
			match_state = MatchState.DEFEAT
	match_ended.emit(result)
