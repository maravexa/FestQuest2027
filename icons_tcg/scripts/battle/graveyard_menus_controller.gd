## GraveyardMenusController — the conjure / recycle / graveyard-view menu layer of
## CardBattleController. Owns the modal card-pick overlay (a ConjureSelectMenu plus its
## click-catcher) that serves four roles: Conjure Minion (GRAVE_ROB → board), Recycle / Re-use
## (RECYCLE / REUSE → hand), the read-only graveyard inspector, and the sandbox resurrect viewer.
## The menu nodes are Controls living in CardBattleController's tree; this class only builds and
## manages them.
class_name GraveyardMenusController
extends RefCounted

var _bc: CardBattleController

# Conjure Minion / Recycle select menu (overlay) — lets the player pick which graveyard card to
# raise (GRAVE_ROB → board) or recycle (RECYCLE / REUSE → hand). The same modal is reused for both.
var _conjure_menu: Control = null
var _conjure_bg_catcher: ColorRect = null
var _conjure_source_is_player: bool = true  # which graveyard the pending conjure/recycle draws from
var _graveyard_action_is_recycle: bool = false  # true while the open menu is a RECYCLE / REUSE pick
var _recycle_include_special: bool = false  # REUSE pulls SPECIAL too; plain RECYCLE is GEAR-only
## >= 0 while the open menu is a SPECIAL's own graveyard pick (Regrowth): the hand index of the
## special being cast; the chosen creature resolves the cast as its aux choice. -1 otherwise.
var _special_pick_hand_index: int = -1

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
	_conjure_menu.resurrect_requested.connect(_bc._sandbox.on_sandbox_resurrect)
	# Route the menu's card hovers through the battle's full-viewport _card_preview (the same
	# proven overlay the board uses) instead of a preview nested inside the centered menu, so the
	# floating detail panel is positioned in viewport space and never clipped off-screen.
	_conjure_menu.card_hovered.connect(_on_conjure_card_hovered)
	_conjure_menu.card_hover_exited.connect(_on_conjure_card_hover_exited)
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
	if _bc._card_preview != null:
		_bc._card_preview.hide_preview()

## Graveyard click. If a GRAVE_ROB attacker is selected in combat, "attacking" either graveyard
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
		return
	if (_bc.interaction_state == CardBattleController.InteractionState.COMBAT_ATTACKER_SELECTED
			and _bc.selected_attacker != null
			and _bc.selected_attacker.has_intrinsic_keyword(&"GRAVE_ROB")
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
			and GraveyardResolver.graveyard_has_recyclable_card(_bc.match_manager.board_state, is_player, _bc.selected_attacker.has_intrinsic_keyword(&"REUSE"))):
		# Hand full — there's nowhere to put a returned card. Gracefully abort so the click doesn't
		# waste the attack; the player can still switch and attack normally.
		if not GraveyardResolver.can_receive_recycled_card(_bc.match_manager.board_state, true):
			_bc._combat_log.add_event("Hand is full — %s can't Recycle right now" % _bc._cname(_bc.selected_attacker), "warning", "warn")
			return
		_open_recycle_select_menu(is_player)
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
	var minion_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in _bc.match_manager.board_state.get_graveyard(source_is_player):
		if card.definition.card_class == Constants.CardClass.MINION:
			minion_defs.append(card.definition)
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_graveyard(minion_defs, source_is_player)

## Opens the graveyard picker for a SPECIAL that chooses its own graveyard creature (Regrowth,
## 0.5.10): lists every creature in the PLAYER's graveyard; the pick casts the selected hand card
## with that exact instance as the resolver's aux choice. Returns false (nothing opens) on an
## empty-of-creatures graveyard so the caller can tell the player instead of showing a bare menu.
func open_special_pick_menu(hand_index: int) -> bool:
	var creature_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in _bc.match_manager.board_state.get_graveyard(true):
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.MINION or cc == Constants.CardClass.ICON:
			creature_defs.append(card.definition)
	if creature_defs.is_empty():
		return false
	_conjure_source_is_player = true
	_graveyard_action_is_recycle = false
	_special_pick_hand_index = hand_index
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_graveyard(creature_defs, true)
	return true

## Opens the modal graveyard menu in RECYCLE mode, populated with only the recyclable cards in the
## clicked graveyard (GEAR for RECYCLE; GEAR + SPECIAL for the stronger REUSE).
func _open_recycle_select_menu(source_is_player: bool) -> void:
	_conjure_source_is_player = source_is_player
	_graveyard_action_is_recycle = true
	_recycle_include_special = _bc.selected_attacker.has_intrinsic_keyword(&"REUSE")
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in _bc.match_manager.board_state.get_graveyard(source_is_player):
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.GEAR or (_recycle_include_special and cc == Constants.CardClass.SPECIAL):
			card_defs.append(card.definition)
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_recycle(card_defs, source_is_player, _recycle_include_special)

## Opens the graveyard popup in read-only VIEW mode, showing every card in the clicked graveyard.
## Clicking a card does nothing here — it's purely an inspection view. Does nothing if the
## graveyard is empty.
func _open_graveyard_view_menu(is_player: bool) -> void:
	if _bc.match_manager == null or _bc.match_manager.board_state == null:
		return
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in _bc.match_manager.board_state.get_graveyard(is_player):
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
	# A special's own graveyard pick (Regrowth): the chosen creature resolves the pending cast.
	# Captured before close_conjure_menu() resets the index.
	var special_hand_index: int = _special_pick_hand_index
	close_conjure_menu()
	if special_hand_index >= 0:
		var to_raise: TCGCardInstance = _find_graveyard_creature_instance(true, card_def)
		if to_raise == null:
			return  # graveyard changed out from under us — card still selected, nothing spent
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
		_execute_player_recycle(_conjure_source_is_player, to_recycle)
		return
	var chosen: TCGCardInstance = _find_graveyard_minion_instance(_conjure_source_is_player, card_def)
	if chosen == null:
		return  # graveyard changed out from under us — keep selection, no turn spent
	_execute_player_conjure(_conjure_source_is_player, chosen)

## Maps a chosen CardDefinition back to a concrete CREATURE instance (Minion or Icon) still in the
## graveyard — the wider eligibility Regrowth's pick uses (a raise can bring back an Icon; the
## GRAVE_ROB conjure below stays Minion-only).
func _find_graveyard_creature_instance(source_is_player: bool, card_def: CardDefinition) -> TCGCardInstance:
	for card: TCGCardInstance in _bc.match_manager.board_state.get_graveyard(source_is_player):
		if card.definition.id != card_def.id:
			continue
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.MINION or cc == Constants.CardClass.ICON:
			return card
	return null

## Maps a chosen CardDefinition back to a concrete minion instance still in the graveyard.
func _find_graveyard_minion_instance(source_is_player: bool, card_def: CardDefinition) -> TCGCardInstance:
	for card: TCGCardInstance in _bc.match_manager.board_state.get_graveyard(source_is_player):
		if card.definition.id == card_def.id and card.definition.card_class == Constants.CardClass.MINION:
			return card
	return null

## Maps a chosen CardDefinition back to a concrete recyclable card instance still in the graveyard.
## include_special widens eligibility from GEAR-only (RECYCLE) to GEAR + SPECIAL (REUSE).
func _find_graveyard_card_instance(source_is_player: bool, card_def: CardDefinition, include_special: bool) -> TCGCardInstance:
	for card: TCGCardInstance in _bc.match_manager.board_state.get_graveyard(source_is_player):
		if card.definition.id != card_def.id:
			continue
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.GEAR or (include_special and cc == Constants.CardClass.SPECIAL):
			return card
	return null

## Executes a Conjure Minion "graveyard attack" with the selected attacker, raising the chosen
## minion from the clicked graveyard (source_is_player), then resumes combat exactly like a
## normal attack (re-select if it can still act, otherwise advance).
func _execute_player_conjure(source_is_player: bool, chosen: TCGCardInstance) -> void:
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
	var attacker: TCGCardInstance = _bc.selected_attacker
	if attacker == null:
		return
	var attack_stance: Constants.Stance = attacker.stance
	if not _bc.match_manager.request_recycle_gear(attacker, attack_stance, source_is_player, chosen):
		return  # nothing was recycled — keep the current selection
	_bc.resume_after_graveyard_action(attacker)
