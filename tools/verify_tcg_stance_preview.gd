extends Node

## Exercise the local stance handler and mounted preview with Jason's implicit PHYSICAL ward.
## Run through tools/run_tcg_contract_checks.py to isolate settings and reject runtime errors.
var failures: int = 0

func check(condition: bool, label: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1

func _ready() -> void:
	await get_tree().process_frame
	var battle: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	add_child(battle)
	var manager := TCGMatchManager.new()
	battle.add_child(manager)
	battle.match_manager = manager
	manager.board_state = TCGBoardState.new()
	battle._game_board.board_state = manager.board_state
	manager.match_state = TCGMatchManager.MatchState.IN_PROGRESS
	manager.current_phase = Constants.TurnPhase.PLAY
	manager.is_player_turn = true
	var definition: CardDefinition = CardDatabase.get_card(&"il_beast_tamer_jason")
	var jason := TCGCardInstance.create_from_definition(definition, true)
	jason.creature_state = Constants.CreatureState.AWAKE
	jason.combat_turns_remaining = 1
	jason.switch_stance(Constants.Stance.ATTACK)
	jason.current_shield = definition.defense
	manager.board_state.get_back_row(true)[0] = jason
	battle._game_board.refresh_full_board()
	battle.interaction_state = CardBattleController.InteractionState.PLAY_IDLE

	verify_touch_previews(battle, jason)

	check(AbilityText.describe(definition.defense_ability) == "+50% PHYSICAL RESIST",
		"Heavy Armor text falls back to its own element")
	check(definition.defense_ability.elemental_resistances.is_empty(),
		"formatting preserves the authored empty resistance list")
	# Explicit coverage still wins over the ability's element, including multiple elements.
	var ward := CardAbility.new()
	ward.keyword = &"RESIST"
	ward.keyword_value = 50
	ward.elemental_resistances.assign([Constants.ElementType.FIRE, Constants.ElementType.FROST])
	check(AbilityText.describe(ward) == "+50% FIRE/FROST RESIST",
		"explicit resistance coverage remains intact")

	for stance: Constants.Stance in [Constants.Stance.DEFENSE, Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
		battle._on_board_slot_right_clicked(0, false, true)
		await get_tree().process_frame
		check(jason.stance == stance and not battle._is_processing_input,
			"stance switch completes and releases input (%s)" % Constants.Stance.keys()[stance])
		check(jason.current_shield == definition.defense + (definition.defense_ability.shield_modifier if stance == Constants.Stance.DEFENSE else 0),
			"stance applies Heavy Armor shield once")
		battle._card_preview.queue_preview(jason, Vector2(800, 400), false, manager.board_state, true, true)
		check(battle._card_preview.is_preview_visible(), "mounted stance preview completes")
		var effects := ActiveEffectCollector.collect(jason, manager.board_state, true)
		var armor_visible: bool = false
		for effect: Dictionary in effects:
			if effect.label == "Heavy Armor":
				armor_visible = true
		check(armor_visible == (stance == Constants.Stance.DEFENSE),
			"Heavy Armor appears only in its active stance")

	battle.queue_free()
	await get_tree().process_frame
	AudioMgr.stop_music(0.0)
	await get_tree().process_frame
	print("TCG STANCE PREVIEW: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func verify_touch_previews(battle: CardBattleController, jason: TCGCardInstance) -> void:
	var hover_slot: CardSlot = battle._game_board._player_back_slots[0]
	var held := InputEventScreenTouch.new()
	held.index = 12
	held.pressed = true
	held.position = hover_slot.size * 0.5
	hover_slot._on_gui_input(held)
	battle._card_preview._process(1.0)
	check(battle._card_preview.is_preview_visible(), "touch press opens the core board preview")
	var released := InputEventScreenTouch.new()
	released.index = 12
	released.position = Vector2(-20, -20)
	hover_slot._input(released)
	check(not battle._card_preview.is_preview_visible(), "release outside the core slot closes its preview")

	var hand := HandCard.new()
	add_child(hand)
	hand.setup(jason, 0)
	hand.hand_card_hovered.connect(func(_index: int) -> void: battle._card_preview.queue_preview(jason, Vector2(600, 400), true, null, true, true))
	hand.hand_card_hover_exited.connect(battle._card_preview.hide_preview)
	hand._on_gui_input(held)
	check(battle._card_preview.is_preview_visible(), "touch press opens the core hand preview")
	hand._input(released)
	check(not battle._card_preview.is_preview_visible(), "release outside the hand card closes its preview")
	hand.free()
