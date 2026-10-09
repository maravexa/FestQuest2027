## GraveyardMenusController — the conjure / recycle / graveyard-view menu layer of
## CardBattleController. Owns the modal card-pick overlay (a ConjureSelectMenu plus its
## click-catcher) that serves six roles: Conjure Minion (RAISE_DEAD → board), Recycle / Re-use
## (RECYCLE / REUSE → hand), Necromancy and Grave Robbing's two-pile multi-picks, the read-only graveyard
## inspector, and the sandbox resurrect viewer.
## The menu nodes are Controls living in CardBattleController's tree; this class only builds and
## manages them.
class_name GraveyardMenusController
extends RefCounted

var _bc: CardBattleController

# Conjure Minion / Recycle select menu (overlay) — lets the player pick which graveyard card to
# raise (RAISE_DEAD → board) or recycle (RECYCLE / REUSE → hand). The same modal is reused for both.
var _conjure_menu: Control = null
var _conjure_bg_catcher: ColorRect = null
var _conjure_source_is_player: bool = true  # which graveyard the pending conjure/recycle draws from
var _graveyard_action_is_recycle: bool = false  # true while the open menu is a RECYCLE / REUSE pick
var _graveyard_action_is_conjure: bool = false
## Viewer-only: definition tiles do not carry identity in their signal, so retain the exact stable
## IDs offered when the action modal opened. A later snapshot may remove that instance; it must not
## silently retarget another copy of the same definition.
var _viewer_action_ids_by_def: Dictionary = {}
var _graveyard_action_is_restless: bool = false  # paid self-respawn pick from the local graveyard
var _recycle_include_special: bool = false  # REUSE pulls SPECIAL too; plain RECYCLE is GEAR-only
## >= 0 while the open menu is a SPECIAL's own graveyard pick (Regrowth or Grave Robbing): the
## hand index of the special being cast. -1 otherwise.
var _special_pick_hand_index: int = -1
var _special_pick_card_id: StringName = &""
## Grave Robbing stages concrete instances without moving them. The cast resolves atomically once
## the post-cast hand capacity is filled or no unselected GEAR remains in either pile.
var _grave_rob_choices: Array[TCGCardInstance] = []
var _grave_rob_capacity: int = 0
## Necromancy stages Common Minions from either pile until every open front-row slot has a body (or
## the eligible graveyards run dry). Like Grave Robbing, nothing moves until the final atomic cast.
var _necromancy_choices: Array[TCGCardInstance] = []
var _necromancy_capacity: int = 0
## A deliberate VIEW-mode card tap owns the detail panel until the menu closes or another card is
## tapped. Touch releases can emit mouse_exited immediately, so hover cleanup must not erase it.
var _graveyard_preview_pinned: bool = false

## Draw order for the modal graveyard / conjure viewer. Above the hand panel (10) and the Deck /
## Player info popups (BattleInfoPopups.POPUP_Z_INDEX, 20), below the hover card preview (100) —
## which is what renders this menu's own card hovers and so has to float over it.
const MENU_Z_INDEX: int = 30


func _init(bc: CardBattleController) -> void:
	_bc = bc

## Builds the Conjure Minion select overlay (a modal card-pick menu) plus its click-catcher.
## Both start hidden; the card grid inside the menu is built lazily on first open.
func setup_conjure_menu() -> void:
	_conjure_bg_catcher = ColorRect.new()
	_conjure_bg_catcher.color = Color(0, 0, 0, 0.4)
	_conjure_bg_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_conjure_bg_catcher.visible = false
	_conjure_bg_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	# Clicking outside the menu is treated as "Back" — the attack is preserved.
	_conjure_bg_catcher.gui_input.connect(_on_conjure_bg_catcher_input)
	# Above the hand panel (z 10), which is anchored across the bottom of the screen: at the default
	# z the dimmer stopped at the top of the hand and the menu's lowest row was painted away by it.
	_conjure_bg_catcher.z_index = MENU_Z_INDEX
	_bc.add_child(_conjure_bg_catcher)

	_conjure_menu = ConjureSelectMenu.new()
	_conjure_menu.visible = false
	_conjure_menu.creature_chosen.connect(_on_conjure_card_chosen)
	_conjure_menu.back_pressed.connect(close_conjure_menu)
	_conjure_menu.graveyard_source_changed.connect(_on_multi_grave_source_changed)
	_conjure_menu.resurrect_requested.connect(_bc._sandbox.on_sandbox_resurrect)
	# Route the menu's card hovers through the battle's full-viewport _card_preview (the same
	# proven overlay the board uses) instead of a preview nested inside the centered menu, so the
	# floating detail panel is positioned in viewport space and never clipped off-screen.
	_conjure_menu.card_hovered.connect(_on_conjure_card_hovered)
	_conjure_menu.card_hover_exited.connect(_on_conjure_card_hover_exited)
	_conjure_menu.card_preview_requested.connect(_on_graveyard_card_preview_requested)
	_conjure_menu.z_index = MENU_Z_INDEX + 1
	_bc.add_child(_conjure_menu)

## True while the modal graveyard / conjure viewer is up (it blocks hotkeys behind it).
func is_menu_open() -> bool:
	return _conjure_bg_catcher != null and _conjure_bg_catcher.visible

## Which side's board the sandbox resurrect flow respawns onto (the graveyard that was opened).
func resurrect_side_is_player() -> bool:
	return _conjure_source_is_player

func _on_conjure_card_hovered(card_instance: TCGCardInstance, hand_card: HandCard) -> void:
	if _bc._card_preview != null:
		_bc._card_preview.queue_preview(card_instance, hand_card.global_position, true)

func _on_conjure_card_hover_exited() -> void:
	if not _graveyard_preview_pinned and _bc._card_preview != null:
		_bc._card_preview.hide_preview()

## Touch has no durable hover, so a short press in the read-only graveyard view pins the same full-
## viewport detail panel immediately. Use the live graveyard instance when possible so its final
## combat state and attached gear are preserved; the definition fallback is defensive.
func _on_graveyard_card_preview_requested(card_def: CardDefinition) -> void:
	if _bc._card_preview == null or card_def == null:
		return
	var preview_card: TCGCardInstance = null
	var board: TCGBoardState = _active_board()
	if board != null:
		for card: TCGCardInstance in board.get_graveyard(_conjure_source_is_player):
			if card.definition.id == card_def.id:
				preview_card = card
				break
	if preview_card == null:
		preview_card = TCGCardInstance.create_from_definition(card_def, _conjure_source_is_player)
	_graveyard_preview_pinned = true
	_bc._card_preview.show_card_floating(preview_card, _bc.get_global_mouse_position())

## Graveyard click. If a RAISE_DEAD attacker is selected in combat, "attacking" either graveyard
## (the player's own or the opponent's) opens the Conjure Minion select menu for whichever
## graveyard was clicked. Otherwise it opens the same popup in read-only VIEW mode so the player
## can inspect that graveyard's contents at any time.
func on_graveyard_clicked(is_player: bool) -> void:
	# Sandbox: Ctrl+Click either graveyard opens the enriched viewer — pick a card, then resurrect it
	# as Undead (Necromancy) or Living (Regrowth) back onto that graveyard's side of the board.
	if _bc._sandbox.sandbox_mode and Input.is_key_pressed(KEY_CTRL):
		_bc._sandbox.show_sandbox_graveyard_menu(is_player)
		return
	if _bc.is_viewer:
		var viewer_attacker: TCGCardInstance = _bc._viewer.find_creature_by_net_id(true, _bc._v_attacker_inst)
		if not _bc.is_spectator and _bc._v_your_turn \
				and _bc._v_phase == Constants.TurnPhase.PLAY \
				and _bc._v_sel == CardBattleController.ViewerSel.ATTACKER \
				and viewer_attacker != null and viewer_attacker.can_attack():
			var viewer_board: TCGBoardState = _active_board()
			if viewer_attacker.has_intrinsic_keyword(&"RAISE_DEAD") \
					and GraveyardResolver.graveyard_has_conjurable_creature(viewer_board, is_player, _bc._v_spawn_points) \
					and GraveyardResolver.can_place_conjured_creature(viewer_board, true, is_player, _bc._v_spawn_points):
				_open_conjure_select_menu(is_player)
				return
			if AttackerCapabilities.attacker_has_recycle(viewer_attacker) \
					and GraveyardResolver.graveyard_has_recyclable_card(viewer_board, is_player, false) \
					and GraveyardResolver.can_receive_recycled_card(viewer_board, true):
				_open_recycle_select_menu(is_player)
				return
		if not _bc.is_spectator and _bc._v_your_turn \
				and _bc._v_phase == Constants.TurnPhase.PLAY and is_player:
			var viewer_board: TCGBoardState = _active_board()
			if GraveyardResolver.can_respawn_restless_bones(
					viewer_board, true, _bc._v_spawn_points):
				_open_restless_bones_menu(true, _bc._v_spawn_points)
				return
		_open_graveyard_view_menu(is_player)
		return
	if (_bc.interaction_state == CardBattleController.InteractionState.COMBAT_ATTACKER_SELECTED
			and _bc.selected_attacker != null
			and _bc.selected_attacker.has_intrinsic_keyword(&"RAISE_DEAD")
			and _bc.selected_attacker.can_attack()
			and _bc.match_manager != null and _bc.match_manager.board_state != null
			and GraveyardResolver.graveyard_has_conjurable_creature(_bc.match_manager.board_state, is_player, _bc.match_manager.active_spawn_points)):
		# Board full — there's nowhere to place a raised minion. Gracefully abort so the click
		# doesn't waste the attack; the player can still switch and attack normally.
		if not GraveyardResolver.can_place_conjured_creature(_bc.match_manager.board_state, true, is_player, _bc.match_manager.active_spawn_points):
			_bc._combat_log.add_event("Minion row is full — %s can't Conjure right now" % _bc._cname(_bc.selected_attacker), "warning", "warn")
			return
		_open_conjure_select_menu(is_player)
		return
	# Recycle / Re-use: a RECYCLE / REUSE attacker "attacks" the clicked graveyard to return one of
	# its recyclable cards to hand. Opens the recycle pick menu for whichever graveyard was clicked.
	if (_bc.interaction_state == CardBattleController.InteractionState.COMBAT_ATTACKER_SELECTED
			and _bc.selected_attacker != null
			and _bc._attacker_has_recycle(_bc.selected_attacker)
			and _bc.selected_attacker.can_attack()
			and _bc.match_manager != null and _bc.match_manager.board_state != null
			and GraveyardResolver.graveyard_has_recyclable_card(_bc.match_manager.board_state, is_player, false)):
		# Hand full — there's nowhere to put a returned card. Gracefully abort so the click doesn't
		# waste the attack; the player can still switch and attack normally.
		if not GraveyardResolver.can_receive_recycled_card(_bc.match_manager.board_state, true):
			_bc._combat_log.add_event("Hand is full — %s can't Recycle right now" % _bc._cname(_bc.selected_attacker), "warning", "warn")
			return
		_open_recycle_select_menu(is_player)
		return
	# With no graveyard-attacking creature selected, the active player's own pile exposes its dead
	# Restless Skeletons as paid PLAY actions. Opponent piles and unaffordable/full-row states remain
	# ordinary read-only inspection.
	if is_player and _bc.match_manager != null \
			and _bc.match_manager.is_player_turn \
			and _bc.match_manager.current_phase == Constants.TurnPhase.PLAY \
			and GraveyardResolver.can_respawn_restless_bones(
				_bc.match_manager.board_state, true, _bc.match_manager.active_spawn_points):
		_bc._cancel_current_selection()
		_open_restless_bones_menu(true, _bc.match_manager.active_spawn_points)
		return
	# Not a conjure attack — open the clicked graveyard in read-only VIEW mode so the player can
	# inspect what's been destroyed (clicking cards there does nothing). Cancel any pending
	# selection first, matching the old deck/graveyard click behaviour.
	_bc._cancel_current_selection()
	_open_graveyard_view_menu(is_player)

## Opens the modal Conjure Minion menu, populated with only the minions in the clicked graveyard.
func _open_conjure_select_menu(source_is_player: bool) -> void:
	_conjure_source_is_player = source_is_player
	_graveyard_action_is_recycle = false
	_graveyard_action_is_conjure = true
	_viewer_action_ids_by_def.clear()
	var minion_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in _active_board().get_graveyard(source_is_player):
		if card.definition.card_class == Constants.CardClass.MINION:
			minion_defs.append(card.definition)
			_remember_viewer_action_id(card)
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_graveyard(minion_defs, source_is_player)

## Opens the graveyard picker for a SPECIAL. Regrowth lists creatures in the local graveyard and
## resolves after one choice. Necromancy and Grave Robbing list eligible cards from either pile
## behind source tabs and stage choices until their destination capacity is filled.
func open_special_pick_menu(hand_index: int) -> bool:
	var board: TCGBoardState = _active_board()
	var hand: Array[TCGCardInstance] = _active_hand()
	if board == null or hand_index < 0 or hand_index >= hand.size():
		return false
	var special: TCGCardInstance = hand[hand_index]
	if special.definition.id == &"sl_special_necromancy":
		var open_slots: int = 0
		for occupant: Variant in board.get_front_row(true):
			if occupant == null:
				open_slots += 1
		var eligible_total: int = _necromancy_remaining_count(board)
		if open_slots <= 0 or eligible_total <= 0:
			return false
		_necromancy_capacity = mini(open_slots, eligible_total)
		_necromancy_choices.clear()
		_special_pick_hand_index = hand_index
		_special_pick_card_id = special.definition.id
		_conjure_source_is_player = _necromancy_defs(board, true).size() > 0
		_graveyard_action_is_recycle = false
		_conjure_bg_catcher.visible = true
		_refresh_necromancy_menu()
		return true
	if special.definition.id == &"sl_special_grave_robbing":
		var gear_total: int = _grave_rob_remaining_count(board)
		if gear_total <= 0:
			return false
		_grave_rob_capacity = board.max_hand_size - (hand.size() - 1)
		if _grave_rob_capacity <= 0:
			return false
		_grave_rob_choices.clear()
		_special_pick_hand_index = hand_index
		_special_pick_card_id = special.definition.id
		_conjure_source_is_player = _grave_rob_defs(board, true).size() > 0
		_graveyard_action_is_recycle = false
		_conjure_bg_catcher.visible = true
		_refresh_grave_rob_menu()
		return true

	var creature_defs: Array[CardDefinition] = []
	_viewer_action_ids_by_def.clear()
	for card: TCGCardInstance in board.get_graveyard(true):
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.MINION or cc == Constants.CardClass.ICON:
			creature_defs.append(card.definition)
			_remember_viewer_action_id(card)
	if creature_defs.is_empty():
		return false
	_conjure_source_is_player = true
	_graveyard_action_is_recycle = false
	_special_pick_hand_index = hand_index
	_special_pick_card_id = special.definition.id
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_graveyard(creature_defs, true)
	return true

func _active_board() -> TCGBoardState:
	if _bc.match_manager != null:
		return _bc.match_manager.board_state
	if _bc.is_viewer and _bc._game_board != null:
		return _bc._game_board.board_state
	return null

func _active_hand() -> Array[TCGCardInstance]:
	if _bc.match_manager != null and _bc.match_manager.board_state != null:
		return _bc.match_manager.board_state.get_hand(true)
	if _bc.is_viewer:
		return _bc._viewer_hand_cards
	return [] as Array[TCGCardInstance]

func _grave_rob_defs(board: TCGBoardState, source_is_player: bool) -> Array[CardDefinition]:
	var defs: Array[CardDefinition] = []
	for card: TCGCardInstance in board.get_graveyard(source_is_player):
		if card.definition.card_class == Constants.CardClass.GEAR and not _grave_rob_choices.has(card):
			defs.append(card.definition)
	return defs

func _grave_rob_remaining_count(board: TCGBoardState) -> int:
	return _grave_rob_defs(board, true).size() + _grave_rob_defs(board, false).size()

func _necromancy_defs(board: TCGBoardState, source_is_player: bool) -> Array[CardDefinition]:
	var defs: Array[CardDefinition] = []
	for card: TCGCardInstance in board.get_graveyard(source_is_player):
		if card.definition.card_class == Constants.CardClass.MINION \
				and card.definition.rarity == Constants.Rarity.COMMON \
				and not _necromancy_choices.has(card):
			defs.append(card.definition)
	return defs

func _necromancy_remaining_count(board: TCGBoardState) -> int:
	return _necromancy_defs(board, true).size() + _necromancy_defs(board, false).size()

func _refresh_necromancy_menu() -> void:
	var board: TCGBoardState = _active_board()
	if board == null:
		close_conjure_menu()
		return
	if _necromancy_defs(board, _conjure_source_is_player).is_empty() \
			and not _necromancy_defs(board, not _conjure_source_is_player).is_empty():
		_conjure_source_is_player = not _conjure_source_is_player
	_conjure_menu.open_for_necromancy(
		_necromancy_defs(board, _conjure_source_is_player),
		_conjure_source_is_player,
		_necromancy_choices.size(),
		_necromancy_capacity
	)

func _refresh_grave_rob_menu() -> void:
	var board: TCGBoardState = _active_board()
	if board == null:
		close_conjure_menu()
		return
	# When the active pile runs dry, carry the player to the other one automatically. The tabs stay
	# available throughout, so mixed picks can be made in either order.
	if _grave_rob_defs(board, _conjure_source_is_player).is_empty() \
			and not _grave_rob_defs(board, not _conjure_source_is_player).is_empty():
		_conjure_source_is_player = not _conjure_source_is_player
	_conjure_menu.open_for_grave_robbing(
		_grave_rob_defs(board, _conjure_source_is_player),
		_conjure_source_is_player,
		_grave_rob_choices.size(),
		mini(_grave_rob_capacity, _grave_rob_choices.size() + _grave_rob_remaining_count(board))
	)

func _on_multi_grave_source_changed(source_is_player: bool) -> void:
	_conjure_source_is_player = source_is_player
	if _special_pick_card_id == &"sl_special_grave_robbing":
		_refresh_grave_rob_menu()
	elif _special_pick_card_id == &"sl_special_necromancy":
		_refresh_necromancy_menu()

## Opens the modal graveyard menu in RECYCLE mode, populated with only the recyclable cards in the
## clicked graveyard (GEAR for RECYCLE; GEAR + SPECIAL for the stronger REUSE).
func _open_recycle_select_menu(source_is_player: bool) -> void:
	_conjure_source_is_player = source_is_player
	_graveyard_action_is_recycle = true
	_graveyard_action_is_conjure = false
	_viewer_action_ids_by_def.clear()
	_recycle_include_special = false  # RECYCLE is GEAR only (REUSE retired)
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in _active_board().get_graveyard(source_is_player):
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.GEAR or (_recycle_include_special and cc == Constants.CardClass.SPECIAL):
			card_defs.append(card.definition)
			_remember_viewer_action_id(card)
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_recycle(card_defs, source_is_player, _recycle_include_special)

func _open_restless_bones_menu(source_is_player: bool, spawn_points: int) -> void:
	var board: TCGBoardState = _active_board()
	if board == null:
		return
	_conjure_source_is_player = source_is_player
	_graveyard_action_is_recycle = false
	_graveyard_action_is_restless = true
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in GraveyardResolver.restless_bones_candidates(
			board, source_is_player, spawn_points):
		card_defs.append(card.definition)
	if card_defs.is_empty():
		return
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_restless_bones(card_defs)

## Opens the graveyard popup in read-only VIEW mode, showing every card in the clicked graveyard.
## Tapping a card opens its detail preview but never changes match state. Does nothing if the
## graveyard is empty.
func _open_graveyard_view_menu(is_player: bool) -> void:
	var board: TCGBoardState = _active_board()
	if board == null:
		return
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in board.get_graveyard(is_player):
		card_defs.append(card.definition)
	if card_defs.is_empty():
		return
	_conjure_source_is_player = is_player
	_graveyard_action_is_recycle = false
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_view(card_defs, is_player)

## Opens the enriched sandbox graveyard viewer (Necromancy / Regrowth resurrect buttons) for the
## given side's graveyard cards. Called by BattleSandboxController; the side is remembered so the
## resurrect lands on the right half of the board (see resurrect_side_is_player).
func open_sandbox_menu(card_defs: Array[CardDefinition], is_player: bool) -> void:
	_conjure_source_is_player = is_player
	_graveyard_action_is_recycle = false
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_sandbox(card_defs, is_player)

func close_conjure_menu() -> void:
	_conjure_bg_catcher.visible = false
	_special_pick_hand_index = -1
	_special_pick_card_id = &""
	_grave_rob_choices.clear()
	_grave_rob_capacity = 0
	_necromancy_choices.clear()
	_necromancy_capacity = 0
	_graveyard_action_is_restless = false
	_graveyard_action_is_conjure = false
	_graveyard_action_is_recycle = false
	_viewer_action_ids_by_def.clear()
	_graveyard_preview_pinned = false
	if _bc._card_preview != null:
		_bc._card_preview.hide_preview()
	if _conjure_menu != null:
		_conjure_menu.visible = false

## Clicking outside the menu panel is "Back" — close without spending Michael's attack.
func _on_conjure_bg_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _conjure_menu == null or not _conjure_menu.get_global_rect().has_point(event.global_position):
			close_conjure_menu()
			_bc.accept_event()

## The player picked a graveyard card. Resolve a conjure (raise a minion) or a recycle (return a
## card to hand) with that exact instance, depending on which mode the menu was opened in.
func _on_conjure_card_chosen(card_def: CardDefinition) -> void:
	if _graveyard_action_is_restless:
		var board: TCGBoardState = _active_board()
		if board == null:
			return
		var budget: int = _bc._v_spawn_points if _bc.is_viewer \
			else _bc.match_manager.active_spawn_points
		var to_respawn: TCGCardInstance = _find_restless_bones_instance(
			board, _conjure_source_is_player, card_def, budget)
		if to_respawn == null:
			return
		close_conjure_menu()
		if _bc.is_viewer:
			_bc._viewer.submit({"type": "restless_bones", "grave_inst": to_respawn.net_id})
		elif _bc.match_manager.request_restless_bones(to_respawn):
			_bc._refresh_after_action()
		return
	if _special_pick_card_id == &"sl_special_necromancy":
		var board: TCGBoardState = _active_board()
		if board == null:
			return
		var minion: TCGCardInstance = _find_necromancy_instance(
			board, _conjure_source_is_player, card_def, _necromancy_choices)
		if minion == null:
			_refresh_necromancy_menu()
			return
		_necromancy_choices.append(minion)
		if _necromancy_choices.size() >= _necromancy_capacity \
				or _necromancy_remaining_count(board) <= 0:
			_finish_necromancy()
		else:
			_refresh_necromancy_menu()
		return
	if _special_pick_card_id == &"sl_special_grave_robbing":
		var board: TCGBoardState = _active_board()
		if board == null:
			return
		var gear: TCGCardInstance = _find_graveyard_gear_instance(
			board, _conjure_source_is_player, card_def, _grave_rob_choices)
		if gear == null:
			_refresh_grave_rob_menu()
			return
		_grave_rob_choices.append(gear)
		if _grave_rob_choices.size() >= _grave_rob_capacity or _grave_rob_remaining_count(board) <= 0:
			_finish_grave_robbing()
		else:
			_refresh_grave_rob_menu()
		return
	# A special's own graveyard pick (Regrowth): the chosen creature resolves the pending cast.
	# Captured before close_conjure_menu() resets the index.
	var special_hand_index: int = _special_pick_hand_index
	if special_hand_index >= 0:
		var to_raise: TCGCardInstance = _find_graveyard_creature_instance(true, card_def)
		if to_raise == null:
			return  # graveyard changed out from under us — card still selected, nothing spent
		if _bc.is_viewer and (special_hand_index >= _bc._viewer_hand_cards.size() \
				or _bc._viewer_hand_cards[special_hand_index].definition.id != &"tf_special_regrowth"):
			close_conjure_menu()
			return
		close_conjure_menu()
		if _bc.is_viewer:
			_bc._viewer.submit({
				"type": "special", "hand_index": special_hand_index, "target_inst": -1,
				"special_inst": _bc._viewer_hand_cards[special_hand_index].net_id,
				"regrowth_inst": to_raise.net_id,
			})
			return
		if _bc.match_manager.request_play_special(special_hand_index, null, to_raise):
			_bc._cancel_current_selection()
			_bc._refresh_after_action()
		else:
			_bc._combat_log.add_event("Cannot play that special", "warning", "warn")
			_bc._cancel_current_selection()
		return
	if _graveyard_action_is_recycle:
		var to_recycle: TCGCardInstance = _find_graveyard_card_instance(_conjure_source_is_player, card_def, _recycle_include_special)
		if to_recycle == null:
			return  # graveyard changed out from under us — keep selection, no turn spent
		close_conjure_menu()
		_execute_player_recycle(_conjure_source_is_player, to_recycle)
		return
	var chosen: TCGCardInstance = _find_graveyard_minion_instance(_conjure_source_is_player, card_def)
	if chosen == null:
		return  # graveyard changed out from under us — keep selection, no turn spent
	close_conjure_menu()
	_execute_player_conjure(_conjure_source_is_player, chosen)

func _finish_necromancy() -> void:
	var hand_index: int = _special_pick_hand_index
	var choices: Array[TCGCardInstance] = _necromancy_choices.duplicate()
	close_conjure_menu()
	if choices.is_empty():
		return
	if _bc.is_viewer:
		var ids: Array[int] = []
		for choice: TCGCardInstance in choices:
			ids.append(choice.net_id)
		_bc._viewer.submit({
			"type": "special", "hand_index": hand_index, "target_inst": -1,
			"necromancy_insts": ids,
		})
		return
	if _bc.match_manager.request_play_special(hand_index, null, choices):
		_bc._cancel_current_selection()
		_bc._refresh_after_action()
	else:
		_bc._combat_log.add_event("Cannot play Necromancy", "warning", "warn")
		_bc._cancel_current_selection()

func _finish_grave_robbing() -> void:
	var hand_index: int = _special_pick_hand_index
	var choices: Array[TCGCardInstance] = _grave_rob_choices.duplicate()
	close_conjure_menu()
	if choices.is_empty():
		return
	if _bc.is_viewer:
		var ids: Array[int] = []
		for choice: TCGCardInstance in choices:
			ids.append(choice.net_id)
		_bc._viewer.submit({
			"type": "special", "hand_index": hand_index, "target_inst": -1,
			"grave_rob_insts": ids,
		})
		return
	if _bc.match_manager.request_play_special(hand_index, null, choices):
		_bc._cancel_current_selection()
		_bc._refresh_after_action()
	else:
		_bc._combat_log.add_event("Cannot play that special", "warning", "warn")
		_bc._cancel_current_selection()

## Maps a chosen CardDefinition back to a concrete CREATURE instance (Minion or Icon) still in the
## graveyard — the wider eligibility Regrowth's pick uses (a raise can bring back an Icon; the
## RAISE_DEAD conjure below stays Minion-only).
func _find_graveyard_creature_instance(source_is_player: bool, card_def: CardDefinition) -> TCGCardInstance:
	for card: TCGCardInstance in _active_board().get_graveyard(source_is_player):
		if card.definition.id != card_def.id:
			continue
		var cc: Constants.CardClass = card.definition.card_class
		if (cc == Constants.CardClass.MINION or cc == Constants.CardClass.ICON) \
				and _viewer_candidate_matches(card, card_def):
			return card
	return null

## Maps a chosen CardDefinition back to a concrete minion instance still in the graveyard.
func _find_graveyard_minion_instance(source_is_player: bool, card_def: CardDefinition) -> TCGCardInstance:
	for card: TCGCardInstance in _active_board().get_graveyard(source_is_player):
		if card.definition.id == card_def.id and card.definition.card_class == Constants.CardClass.MINION \
				and _viewer_candidate_matches(card, card_def):
			return card
	return null

## Maps a chosen CardDefinition back to a concrete recyclable card instance still in the graveyard.
## include_special widens eligibility from GEAR-only (RECYCLE) to GEAR + SPECIAL (REUSE).
func _find_graveyard_card_instance(source_is_player: bool, card_def: CardDefinition, include_special: bool) -> TCGCardInstance:
	for card: TCGCardInstance in _active_board().get_graveyard(source_is_player):
		if card.definition.id != card_def.id:
			continue
		var cc: Constants.CardClass = card.definition.card_class
		if (cc == Constants.CardClass.GEAR or (include_special and cc == Constants.CardClass.SPECIAL)) \
				and _viewer_candidate_matches(card, card_def):
			return card
	return null

func _remember_viewer_action_id(card: TCGCardInstance) -> void:
	if not _bc.is_viewer or card == null or card.definition == null:
		return
	var ids: Array = _viewer_action_ids_by_def.get(card.definition.id, [])
	ids.append(card.net_id)
	_viewer_action_ids_by_def[card.definition.id] = ids

func _viewer_candidate_matches(card: TCGCardInstance, card_def: CardDefinition) -> bool:
	if not _bc.is_viewer:
		return true
	var ids: Array = _viewer_action_ids_by_def.get(card_def.id, [])
	return not ids.is_empty() and card.net_id == int(ids[0])

## A newer authoritative snapshot invalidates an open action picker. Read-only and Special pickers
## keep their established behavior; only an actor-bound conjure/recycle choice is cancelled.
func cancel_viewer_graveyard_action_on_snapshot() -> void:
	if _bc.is_viewer and (_graveyard_action_is_conjure or _graveyard_action_is_recycle \
			or _special_pick_card_id == &"tf_special_regrowth"):
		close_conjure_menu()
		_viewer_action_ids_by_def.clear()

static func _find_graveyard_gear_instance(
	board: TCGBoardState,
	source_is_player: bool,
	card_def: CardDefinition,
	excluded: Array[TCGCardInstance]
) -> TCGCardInstance:
	for card: TCGCardInstance in board.get_graveyard(source_is_player):
		if card.definition.id == card_def.id \
				and card.definition.card_class == Constants.CardClass.GEAR \
				and not excluded.has(card):
			return card
	return null

static func _find_necromancy_instance(
	board: TCGBoardState,
	source_is_player: bool,
	card_def: CardDefinition,
	excluded: Array[TCGCardInstance]
) -> TCGCardInstance:
	for card: TCGCardInstance in board.get_graveyard(source_is_player):
		if card.definition.id == card_def.id \
				and card.definition.card_class == Constants.CardClass.MINION \
				and card.definition.rarity == Constants.Rarity.COMMON \
				and not excluded.has(card):
			return card
	return null

static func _find_restless_bones_instance(
	board: TCGBoardState,
	source_is_player: bool,
	card_def: CardDefinition,
	sp_budget: int
) -> TCGCardInstance:
	for card: TCGCardInstance in board.get_graveyard(source_is_player):
		if card.definition.id == card_def.id \
				and GraveyardResolver.can_respawn_restless_bones(
					board, source_is_player, sp_budget, card):
			return card
	return null

## Executes a Conjure Minion "graveyard attack" with the selected attacker, raising the chosen
## minion from the clicked graveyard (source_is_player), then resumes combat exactly like a
## normal attack (re-select if it can still act, otherwise advance).
func _execute_player_conjure(source_is_player: bool, chosen: TCGCardInstance) -> void:
	if _bc.is_viewer:
		_bc._viewer.submit_graveyard_action("conjure_minion", source_is_player, chosen.net_id)
		return
	var attacker: TCGCardInstance = _bc.selected_attacker
	if attacker == null:
		return
	var attack_stance: Constants.Stance = attacker.stance
	if not _bc.match_manager.request_conjure_minion(attacker, attack_stance, source_is_player, chosen):
		return  # nothing was raised — keep the current selection
	_bc.resume_after_graveyard_action(attacker)

## Executes a Recycle / Re-use "graveyard attack" with the selected attacker, returning the chosen
## card from the clicked graveyard (source_is_player) to the player's hand, then resumes combat
## exactly like a normal attack (re-select if it can still act, otherwise advance).
func _execute_player_recycle(source_is_player: bool, chosen: TCGCardInstance) -> void:
	if _bc.is_viewer:
		_bc._viewer.submit_graveyard_action("recycle_gear", source_is_player, chosen.net_id)
		return
	var attacker: TCGCardInstance = _bc.selected_attacker
	if attacker == null:
		return
	var attack_stance: Constants.Stance = attacker.stance
	if not _bc.match_manager.request_recycle_gear(attacker, attack_stance, source_is_player, chosen):
		return  # nothing was recycled — keep the current selection
	_bc.resume_after_graveyard_action(attacker)
