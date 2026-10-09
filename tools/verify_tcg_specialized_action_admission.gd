extends Node

const SEED := 829
var failures := 0


func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1


func card(id: StringName, side: bool) -> TCGCardInstance:
	return TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)


func empower_card(side: bool) -> TCGCardInstance:
	var definition: CardDefinition = CardDatabase.get_card(&"tf_deer_herd").duplicate(true)
	definition.id = &"test_empower_icon_compat"
	definition.card_name = "Compatibility Tutor"
	var ability := CardAbility.new()
	ability.ability_name = "Tutelage"
	ability.keyword = &"EMPOWER_ICON"
	ability.damage_modifier = 2
	ability.health_modifier = 1
	definition.attack_ability = ability
	return TCGCardInstance.create_from_definition(definition, side)


func launchable_card(side: bool) -> TCGCardInstance:
	var definition: CardDefinition = CardDatabase.get_card(&"il_legion_recruit").duplicate(true)
	definition.id = &"test_launchable_compat"
	definition.card_name = "Compatibility Payload"
	definition.keywords.append(&"LAUNCHABLE")
	return TCGCardInstance.create_from_definition(definition, side)


func manager() -> TCGMatchManager:
	var deck := DeckDefinition.new()
	for index: int in range(24):
		deck.card_ids.append(&"tf_scraphopper")
	var out := TCGMatchManager.new()
	out.setup_match(deck, deck, AIPersonality.new(), [], true, SEED, false)
	out.remote_player_one = true
	out.match_state = TCGMatchManager.MatchState.IN_PROGRESS
	out.current_phase = Constants.TurnPhase.PLAY
	out.awaiting_remote_play = true
	out._waiting_for_player_combat = true
	return out


func place_ready(game: TCGMatchManager, creature: TCGCardInstance, side: bool,
		slot: int = 0) -> void:
	var row: Constants.BoardRow = Constants.BoardRow.BACK \
		if creature.definition.card_class == Constants.CardClass.ICON else Constants.BoardRow.FRONT
	game.board_state.place_creature(creature, row, slot, side)
	creature.creature_state = Constants.CreatureState.AWAKE
	creature.prepare_for_combat()


func snapshot(game: TCGMatchManager, attacker: TCGCardInstance,
		target: TCGCardInstance = null) -> Array:
	return [game._state_revision, game.board_state.match_rng.state,
		game.board_state.player_graveyard.duplicate(), game.board_state.opponent_graveyard.duplicate(),
		game.board_state.get_front_row(true).duplicate(), game.board_state.get_front_row(false).duplicate(),
		game.board_state.get_back_row(true).duplicate(), game.board_state.get_back_row(false).duplicate(),
		attacker.stance, attacker.combat_turns_remaining, attacker.lost_turn_count,
		target.current_hp if target != null else -1,
		target.current_attack if target != null else -1,
		target.max_hp if target != null else -1,
		game._waiting_for_player_combat, game._current_combat_creature]


func _ready() -> void:
	await get_tree().process_frame
	for side: bool in [true, false]:
		var launch := manager()
		launch.is_player_turn = side
		var launcher := card(&"il_imperial_trebuchet", side)
		var payload := card(&"il_lucy_furr", side)
		var victim := card(&"tf_scraphopper", not side)
		place_ready(launch, launcher, side)
		place_ready(launch, payload, side, 1)
		place_ready(launch, victim, not side)
		victim.stance = Constants.Stance.ATTACK
		var events: Array[String] = []
		launch.attack_resolved.connect(func(_a: TCGCardInstance, _t: TCGCardInstance, _r: Dictionary) -> void: events.append("attack"))
		launch.creature_stunned.connect(func(_c: TCGCardInstance) -> void: events.append("recoil"))
		check("side %s remote Launcher commits exact identities" % side,
			launch.apply_remote_launcher(side, launcher, Constants.Stance.ATTACK, payload, victim)
			and launch.board_state.get_graveyard(side).has(payload)
			and victim.current_hp < victim.max_hp and launcher.lost_turn_count > 0
			and events == ["recoil", "attack", "recoil"] and launch._state_revision == 1)
		launch.free()

		var empower := manager()
		empower.is_player_turn = side
		var tutor := empower_card(side)
		var icon := card(&"il_empress_rachel", side)
		place_ready(empower, tutor, side)
		place_ready(empower, icon, side)
		var old_attack: int = icon.get_effective_attack()
		var old_hp: int = icon.get_effective_max_hp()
		var old_turns: int = tutor.combat_turns_remaining
		check("side %s remote EMPOWER_ICON compatibility action commits" % side,
			empower.apply_remote_empower_icon(side, tutor, Constants.Stance.ATTACK, icon)
			and icon.get_effective_attack() == old_attack + 2
			and icon.get_effective_max_hp() == old_hp + 1
			and tutor.combat_turns_remaining == old_turns - 1 and empower._state_revision == 1)
		empower.free()

	var local_launch := manager()
	local_launch.remote_player_one = false
	local_launch.remote_opponent = false
	var local_launcher := card(&"il_imperial_trebuchet", true)
	var local_sacrifice := card(&"il_legion_recruit", true)
	var local_victim := card(&"tf_scraphopper", false)
	place_ready(local_launch, local_launcher, true)
	place_ready(local_launch, local_sacrifice, true, 1)
	place_ready(local_launch, local_victim, false)
	local_victim.stance = Constants.Stance.ATTACK
	local_launch.request_launch_attack(local_launcher, Constants.Stance.ATTACK,
		local_sacrifice, local_victim)
	check("local Launcher uses shared commit and normal sacrifice death",
		local_launch.board_state.player_graveyard.has(local_sacrifice)
		and local_launch._state_revision == 1)
	local_launch.free()

	var local_empower := manager()
	local_empower.remote_player_one = false
	local_empower.remote_opponent = false
	var local_tutor := empower_card(true)
	var local_icon := card(&"il_empress_rachel", true)
	place_ready(local_empower, local_tutor, true)
	place_ready(local_empower, local_icon, true)
	var local_old_attack: int = local_icon.get_effective_attack()
	local_empower.request_attack(local_tutor, Constants.Stance.ATTACK, local_icon)
	check("local request_attack uses shared EMPOWER_ICON commit",
		local_icon.get_effective_attack() == local_old_attack + 2 and local_empower._state_revision == 1)
	local_empower.free()

	var ai := manager()
	ai.is_player_turn = false
	ai.ai_action_delay = 0.0
	var ai_launcher := card(&"il_imperial_trebuchet", false)
	var ai_payload := launchable_card(false)
	var ai_victim := card(&"tf_scraphopper", true)
	place_ready(ai, ai_launcher, false)
	place_ready(ai, ai_payload, false, 1)
	place_ready(ai, ai_victim, true)
	ai_victim.stance = Constants.Stance.ATTACK
	await ai._run_ai_combat([ai_launcher], false)
	check("production AI Launcher uses shared commit",
		ai_victim.current_hp < ai_victim.max_hp and ai_launcher.lost_turn_count > 0
		and ai.board_state.get_all_creatures(false).has(ai_payload) and ai._state_revision >= 1)
	ai.free()

	var rejected := manager()
	var rejected_launcher := card(&"il_imperial_trebuchet", true)
	var rejected_payload := card(&"il_lucy_furr", true)
	var rejected_victim := card(&"tf_scraphopper", false)
	place_ready(rejected, rejected_launcher, true)
	place_ready(rejected, rejected_payload, true, 1)
	place_ready(rejected, rejected_victim, false)
	rejected_victim.stance = Constants.Stance.ATTACK
	var before := snapshot(rejected, rejected_launcher, rejected_victim)
	check("Launcher invalid stance rejects without mutation",
		not rejected.apply_remote_launcher(true, rejected_launcher, -1 as Constants.Stance,
			rejected_payload, rejected_victim)
		and snapshot(rejected, rejected_launcher, rejected_victim) == before)
	rejected.current_phase = Constants.TurnPhase.END
	check("Launcher wrong phase rejects without mutation",
		not rejected.apply_remote_launcher(true, rejected_launcher, Constants.Stance.ATTACK,
			rejected_payload, rejected_victim)
		and snapshot(rejected, rejected_launcher, rejected_victim) == before)
	rejected.current_phase = Constants.TurnPhase.PLAY
	check("Launcher wrong authenticated side rejects without mutation",
		not rejected.apply_remote_launcher(false, rejected_launcher, Constants.Stance.ATTACK,
			rejected_payload, rejected_victim)
		and snapshot(rejected, rejected_launcher, rejected_victim) == before)
	var stale_payload := card(&"il_lucy_furr", true)
	check("Launcher stale sacrifice rejects without mutation",
		not rejected.apply_remote_launcher(true, rejected_launcher, Constants.Stance.ATTACK,
			stale_payload, rejected_victim)
		and snapshot(rejected, rejected_launcher, rejected_victim) == before)
	var friendly_target := card(&"tf_scraphopper", true)
	place_ready(rejected, friendly_target, true, 2)
	before = snapshot(rejected, rejected_launcher, rejected_victim)
	check("Launcher wrong-side target rejects without mutation",
		not rejected.apply_remote_launcher(true, rejected_launcher, Constants.Stance.ATTACK,
			rejected_payload, friendly_target)
		and snapshot(rejected, rejected_launcher, rejected_victim) == before)
	rejected_launcher.combat_turns_remaining = 0
	before = snapshot(rejected, rejected_launcher, rejected_victim)
	check("Launcher exhausted action budget rejects without mutation",
		not rejected.apply_remote_launcher(true, rejected_launcher, Constants.Stance.ATTACK,
			rejected_payload, rejected_victim)
		and snapshot(rejected, rejected_launcher, rejected_victim) == before)
	rejected_launcher.combat_turns_remaining = 1
	var non_launcher := card(&"il_legion_recruit", true)
	place_ready(rejected, non_launcher, true, 3)
	before = snapshot(rejected, rejected_launcher, rejected_victim)
	check("non-Launcher actor rejects without mutation",
		not rejected.apply_remote_launcher(true, non_launcher, Constants.Stance.ATTACK,
			rejected_payload, rejected_victim)
		and snapshot(rejected, rejected_launcher, rejected_victim) == before)
	rejected.match_state = TCGMatchManager.MatchState.VICTORY
	before = snapshot(rejected, rejected_launcher, rejected_victim)
	check("terminal manager rejects Launcher without mutation",
		not rejected.apply_remote_launcher(true, rejected_launcher, Constants.Stance.ATTACK,
			rejected_payload, rejected_victim)
		and snapshot(rejected, rejected_launcher, rejected_victim) == before)
	rejected.free()

	var local_rejected := manager()
	local_rejected.remote_player_one = false
	local_rejected.remote_opponent = false
	var local_rejected_launcher := card(&"il_imperial_trebuchet", true)
	var local_rejected_payload := card(&"il_legion_recruit", true)
	var local_rejected_target := card(&"tf_scraphopper", false)
	place_ready(local_rejected, local_rejected_launcher, true)
	place_ready(local_rejected, local_rejected_payload, true, 1)
	place_ready(local_rejected, local_rejected_target, false)
	local_rejected_target.stance = Constants.Stance.ATTACK
	local_rejected.current_phase = Constants.TurnPhase.END
	local_rejected._current_combat_creature = local_rejected_launcher
	var rejected_events: Array[String] = []
	local_rejected.attack_resolved.connect(func(_a: TCGCardInstance, _t: TCGCardInstance, _r: Dictionary) -> void: rejected_events.append("attack"))
	local_rejected.creature_killed.connect(func(_c: TCGCardInstance) -> void: rejected_events.append("death"))
	local_rejected.creature_stunned.connect(func(_c: TCGCardInstance) -> void: rejected_events.append("recoil"))
	var local_rejected_before := snapshot(
		local_rejected, local_rejected_launcher, local_rejected_target)
	local_rejected.request_launch_attack(local_rejected_launcher, Constants.Stance.ATTACK,
		local_rejected_payload, local_rejected_target)
	check("rejected local Launcher preserves driver state and emits no events",
		snapshot(local_rejected, local_rejected_launcher, local_rejected_target) == local_rejected_before
		and rejected_events.is_empty())
	local_rejected.free()

	var empower_rejected := manager()
	var rejected_tutor := empower_card(true)
	var rejected_icon := card(&"il_empress_rachel", true)
	place_ready(empower_rejected, rejected_tutor, true)
	place_ready(empower_rejected, rejected_icon, true)
	var empower_before := snapshot(empower_rejected, rejected_tutor, rejected_icon)
	check("EMPOWER_ICON requires ATTACK stance without mutation",
		not empower_rejected.apply_remote_empower_icon(true, rejected_tutor,
			Constants.Stance.DEFENSE, rejected_icon)
		and snapshot(empower_rejected, rejected_tutor, rejected_icon) == empower_before)
	empower_rejected.current_phase = Constants.TurnPhase.END
	check("EMPOWER_ICON wrong phase rejects without mutation",
		not empower_rejected.apply_remote_empower_icon(true, rejected_tutor,
			Constants.Stance.ATTACK, rejected_icon)
		and snapshot(empower_rejected, rejected_tutor, rejected_icon) == empower_before)
	empower_rejected.current_phase = Constants.TurnPhase.PLAY
	check("EMPOWER_ICON wrong authenticated side rejects without mutation",
		not empower_rejected.apply_remote_empower_icon(false, rejected_tutor,
			Constants.Stance.ATTACK, rejected_icon)
		and snapshot(empower_rejected, rejected_tutor, rejected_icon) == empower_before)
	var non_icon := card(&"tf_scraphopper", true)
	place_ready(empower_rejected, non_icon, true, 1)
	empower_before = snapshot(empower_rejected, rejected_tutor, rejected_icon)
	check("EMPOWER_ICON rejects non-Icon target without mutation",
		not empower_rejected.apply_remote_empower_icon(true, rejected_tutor,
			Constants.Stance.ATTACK, non_icon)
		and snapshot(empower_rejected, rejected_tutor, rejected_icon) == empower_before)
	var passive_scholar := card(&"s26_ca_fire_scholar", true)
	place_ready(empower_rejected, passive_scholar, true, 2)
	empower_before = snapshot(empower_rejected, rejected_tutor, rejected_icon)
	check("shipped passive AMPLIFY does not admit EMPOWER_ICON action",
		not empower_rejected.apply_remote_empower_icon(true, passive_scholar,
			Constants.Stance.ATTACK, rejected_icon)
		and snapshot(empower_rejected, rejected_tutor, rejected_icon) == empower_before)
	rejected_tutor.combat_turns_remaining = 0
	empower_before = snapshot(empower_rejected, rejected_tutor, rejected_icon)
	check("EMPOWER_ICON exhausted action budget rejects without mutation",
		not empower_rejected.apply_remote_empower_icon(true, rejected_tutor,
			Constants.Stance.ATTACK, rejected_icon)
		and snapshot(empower_rejected, rejected_tutor, rejected_icon) == empower_before)
	rejected_tutor.combat_turns_remaining = 1
	empower_rejected.match_state = TCGMatchManager.MatchState.VICTORY
	empower_before = snapshot(empower_rejected, rejected_tutor, rejected_icon)
	check("terminal manager rejects EMPOWER_ICON without mutation",
		not empower_rejected.apply_remote_empower_icon(true, rejected_tutor,
			Constants.Stance.ATTACK, rejected_icon)
		and snapshot(empower_rejected, rejected_tutor, rejected_icon) == empower_before)
	empower_rejected.free()

	var no_board := TCGMatchManager.new()
	check("EMPOWER_ICON no-board admission rejects safely",
		not no_board.validate_empower_icon(true, null, Constants.Stance.ATTACK, null).ok)
	no_board.free()

	print("TCG SPECIALIZED ACTION ADMISSION: %s (%d failures)" % [
		"PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
