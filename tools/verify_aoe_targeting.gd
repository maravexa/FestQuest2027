## verify_aoe_targeting.gd — headless checks for whole-side special targeting.
##
## The fix under test: a special whose effect covers a whole SIDE (ALL_ENEMIES / ALL_ALLIES /
## ALL_EITHER_SIDE) fires from a click ANYWHERE on an accepted side — empty squares, untargetable
## bodies and the bare board between squares — instead of only from a precise hit on a creature,
## which used to cancel the aim.
##
##   godot --headless tools/verify_aoe_targeting.tscn
extends Node

const T := Constants.SpecialTarget

var _failures: int = 0

## Sections that must run to completion. A GDScript runtime error aborts the enclosing function
## silently, so without this a section that died half-way would report as a clean pass.
const REQUIRED_SECTIONS: Array[String] = ["predicates", "card data", "board hit test", "live match"]
var _completed: Array[String] = []

func _ready() -> void:
	await get_tree().process_frame
	_check_predicates()
	_check_card_data()
	await _check_board_side_hit_test()
	await _check_live_match()
	for section: String in REQUIRED_SECTIONS:
		if section not in _completed:
			_failures += 1
			print("  FAIL section '%s' did not run to completion" % section)
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	AudioMgr.request_quit(1 if _failures > 0 else 0)

func _ok(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s%s" % [label, ("  <- " + detail) if detail != "" else ""])

func _check_predicates() -> void:
	print("\n-- accepts_side_click --")
	# ALL_ENEMIES: the enemy half is clickable anywhere, your own half is not.
	_ok("ALL_ENEMIES accepts the enemy side",
		SpecialResolver.accepts_side_click(T.ALL_ENEMIES, false))
	_ok("ALL_ENEMIES rejects your own side",
		not SpecialResolver.accepts_side_click(T.ALL_ENEMIES, true))
	_ok("ALL_ALLIES accepts your own side",
		SpecialResolver.accepts_side_click(T.ALL_ALLIES, true))
	_ok("ALL_ALLIES rejects the enemy side",
		not SpecialResolver.accepts_side_click(T.ALL_ALLIES, false))
	_ok("ALL_EITHER_SIDE accepts both halves",
		SpecialResolver.accepts_side_click(T.ALL_EITHER_SIDE, true)
			and SpecialResolver.accepts_side_click(T.ALL_EITHER_SIDE, false))
	# These are not whole-side effects. The controller separately permits SELF_PLAYER
	# confirmation on the friendly background, while ENEMY_PLAYER needs its identity square.
	for narrow: int in [T.SINGLE_ENEMY, T.SINGLE_ALLY, T.SINGLE_ANY, T.SPLASH_ENEMY,
			T.SPLASH_ALLY, T.SELF_PLAYER, T.ENEMY_PLAYER]:
		_ok("%s is not a whole-side effect" % T.keys()[narrow],
			not SpecialResolver.accepts_side_click(narrow, true)
				and not SpecialResolver.accepts_side_click(narrow, false))
	_ok("controller accepts SELF_PLAYER on the friendly side",
		CardBattleController.side_click_fires_special(T.SELF_PLAYER, true))
	_ok("controller rejects SELF_PLAYER on the enemy side",
		not CardBattleController.side_click_fires_special(T.SELF_PLAYER, false))
	_ok("controller requires the identity square for ENEMY_PLAYER",
		not CardBattleController.side_click_fires_special(T.ENEMY_PLAYER, true)
			and not CardBattleController.side_click_fires_special(T.ENEMY_PLAYER, false))
	_completed.append("predicates")

func _check_card_data() -> void:
	print("\n-- card data --")
	var volley: CardDefinition = CardDatabase.get_card(&"il_special_arrow_volley")
	_ok("Arrow Volley is a whole-side special", volley != null
		and SpecialResolver.is_whole_side(SpecialResolver.get_target_type(volley)),
		"target type %s" % (T.keys()[volley.special_target_type] if volley else "missing"))
	# How much of the pool this covers, so a regression that narrows it is visible as a number.
	var whole_side: int = 0
	var total: int = 0
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.card_class != Constants.CardClass.SPECIAL or card.season != Constants.Season.S25:
			continue
		total += 1
		if SpecialResolver.is_whole_side(SpecialResolver.get_target_type(card)):
			whole_side += 1
	_ok("most S25 specials are whole-side (%d of %d)" % [whole_side, total],
		whole_side > total / 2, "%d of %d" % [whole_side, total])
	_completed.append("card data")

func _check_board_side_hit_test() -> void:
	print("\n-- board side hit test --")
	var board: GameBoardController = GameBoardController.new()
	board.custom_minimum_size = Vector2(800, 600)
	board.size = Vector2(800, 600)
	add_child(board)
	await get_tree().process_frame
	await get_tree().process_frame
	_ok("a click on the top half reads as the opponent's side", not board._side_at(10.0))
	_ok("a click on the bottom half reads as the player's side",
		board._side_at(board.size.y - 10.0), "board height %.0f" % board.size.y)
	_completed.append("board hit test")
	board.queue_free()

## Drives a real match through the real controller: aim Arrow Volley, then click the places that
## used to cancel the cast and check it actually fired.
func _check_live_match() -> void:
	print("\n-- live match --")
	var battle: Control = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	battle.opening_presentation_overrides = {"spin_duration": 0.0, "result_duration": 0.0, "flip_count": 0}
	add_child(battle)
	var deck: DeckDefinition = load("res://shared/data/decks/exotic/imperial_legion_legion_bulwark.tres")
	var foe: DeckDefinition = load("res://shared/data/decks/exotic/shadow_legion_dark_shadows.tres")
	var personality: AIPersonality = AIPersonality.new()
	# This controller-input fixture does not run an AI turn: keep the opponent remote and
	# choose the local first turn before the deferred start, avoiding a racing AI plan.
	battle.setup_match(deck, foe, personality, [Constants.Season.S25],
		Constants.GuildFaction.IMPERIAL_LEGION, Constants.GuildFaction.SHADOW_LEGION,
		"cyber", &"", true, 271828)
	battle.match_manager.player_goes_first = true
	await get_tree().process_frame
	await get_tree().process_frame

	var mm: Node = battle.match_manager
	if mm == null:
		_ok("match manager came up", false)
		return

	# Put the board in a known state: the player to act in PLAY, one enemy creature standing, and
	# Arrow Volley in hand at a known index.
	mm.is_player_turn = true
	mm.current_phase = Constants.TurnPhase.PLAY
	mm.active_spawn_points = 4
	var minion: CardDefinition = CardDatabase.get_card(&"sl_pirate_grunt")
	var foe_inst: TCGCardInstance = TCGCardInstance.create_from_definition(minion, false)
	foe_inst.creature_state = Constants.CreatureState.AWAKE
	mm.board_state.get_front_row(false)[0] = foe_inst
	var volley: CardDefinition = CardDatabase.get_card(&"il_special_arrow_volley")
	var hand: Array = mm.board_state.get_hand(true)
	hand.clear()
	hand.append(TCGCardInstance.create_from_definition(volley, true))

	var enemy_hp_before: int = foe_inst.current_hp
	# Aim it, exactly as clicking the card in hand does.
	battle.selected_hand_index = 0
	battle._selected_card = hand[0]
	battle._special_target_type = SpecialResolver.get_target_type(volley)
	battle.interaction_state = battle.InteractionState.PLAY_CHOOSING_TARGET
	_ok("aiming a whole-side special at the enemy half is recognised",
		battle._is_aiming_side_click_at(false))
	_ok("the player's own half is not", not battle._is_aiming_side_click_at(true))

	# THE BUG: a click on the bare enemy board used to cancel the aim outright.
	battle._on_board_background_clicked(false)
	_ok("a bare-board click on the enemy side fires instead of cancelling",
		foe_inst.current_hp < enemy_hp_before,
		"hp %d -> %d, state %s" % [enemy_hp_before, foe_inst.current_hp,
			battle.InteractionState.keys()[battle.interaction_state]])
	_ok("the cast ended the aim", battle.interaction_state == battle.InteractionState.PLAY_IDLE,
		battle.InteractionState.keys()[battle.interaction_state])
	_ok("a successful side cast consumes the card and two SP", hand.is_empty() and mm.active_spawn_points == 2)

	# An EMPTY enemy square must fire it too (slot 3 is empty; only slot 0 is occupied).
	foe_inst.current_hp = foe_inst.max_hp
	var hp_before_empty: int = foe_inst.current_hp
	hand.clear()
	hand.append(TCGCardInstance.create_from_definition(volley, true))
	mm.active_spawn_points = 4
	battle.selected_hand_index = 0
	battle._selected_card = hand[0]
	battle._special_target_type = SpecialResolver.get_target_type(volley)
	battle.interaction_state = battle.InteractionState.PLAY_CHOOSING_TARGET
	battle._handle_play_target_click(3, true, false)
	_ok("an empty enemy square fires it", foe_inst.current_hp < hp_before_empty,
		"hp %d -> %d" % [hp_before_empty, foe_inst.current_hp])

	# The clicked square confirms the side, while the resolver still excludes protected bodies.
	# A second, targetable creature must take the damage even though its square was not clicked.
	mm.board_state.remove_from_board(foe_inst)
	var protected_definition: CardDefinition = minion.duplicate(true)
	protected_definition.hp = 20
	protected_definition.passive_ability = CardAbility.new()
	protected_definition.passive_ability.keyword = &"UNTARGETABLE"
	foe_inst = TCGCardInstance.create_from_definition(protected_definition, false)
	mm.board_state.place_creature(foe_inst, Constants.BoardRow.FRONT, 0, false)
	var visible_foe := TCGCardInstance.create_from_definition(minion, false)
	visible_foe.creature_state = Constants.CreatureState.AWAKE
	mm.board_state.place_creature(visible_foe, Constants.BoardRow.FRONT, 1, false)
	var visible_hp_before: int = visible_foe.current_hp
	_ok("protected occupant rejects individual enemy targeting", not foe_inst.is_targetable_by(true))
	hand.clear()
	hand.append(TCGCardInstance.create_from_definition(volley, true))
	mm.active_spawn_points = 4
	battle.selected_hand_index = 0
	battle._selected_card = hand[0]
	battle._special_target_type = SpecialResolver.get_target_type(volley)
	battle.interaction_state = battle.InteractionState.PLAY_CHOOSING_TARGET
	battle._handle_play_target_click(0, true, false)
	_ok("clicking an untargetable occupant fires the whole-side cast",
		hand.is_empty() and mm.active_spawn_points == 2
			and visible_foe.current_hp < visible_hp_before)
	_ok("whole-side cast still respects the clicked occupant's protection",
		foe_inst.current_hp == foe_inst.max_hp)
	mm.board_state.remove_from_board(visible_foe)

	# A wrong-side background click cancels selection without spending the card or its SP.
	foe_inst.current_hp = foe_inst.max_hp
	hand.clear()
	hand.append(TCGCardInstance.create_from_definition(volley, true))
	mm.active_spawn_points = 4
	battle.selected_hand_index = 0
	battle._selected_card = hand[0]
	battle._special_target_type = SpecialResolver.get_target_type(volley)
	battle.interaction_state = battle.InteractionState.PLAY_CHOOSING_TARGET
	battle._on_board_background_clicked(true)
	_ok("a click on the wrong side still cancels, as any miss does",
		battle.interaction_state == battle.InteractionState.PLAY_IDLE
			and foe_inst.current_hp == foe_inst.max_hp and hand.size() == 1
			and mm.active_spawn_points == 4,
		battle.InteractionState.keys()[battle.interaction_state])

	# An EMPTY side must not burn the card: the aim stays up.
	mm.board_state.get_front_row(false)[0] = null
	hand.clear()
	hand.append(TCGCardInstance.create_from_definition(volley, true))
	mm.active_spawn_points = 4
	battle.selected_hand_index = 0
	battle._selected_card = hand[0]
	battle._special_target_type = SpecialResolver.get_target_type(volley)
	battle.interaction_state = battle.InteractionState.PLAY_CHOOSING_TARGET
	battle._on_board_background_clicked(false)
	_ok("an empty enemy side leaves the aim up rather than wasting the card",
		battle.interaction_state == battle.InteractionState.PLAY_CHOOSING_TARGET
			and hand.size() == 1 and mm.active_spawn_points == 4,
		"%s, hand %d" % [battle.InteractionState.keys()[battle.interaction_state], hand.size()])
	_completed.append("live match")
	battle.queue_free()
	await get_tree().process_frame
