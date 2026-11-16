## BattleSandboxController — the sandbox dev-mode layer of CardBattleController.
## Sandbox layers manual board tools on top of an ordinary match. It is off by default and can only
## be turned on with Dev Tools enabled, and never on a multiplayer client (a guest / spectator
## viewer). The "sandbox" dev command flips `sandbox_mode`; while it is on, Ctrl+Click on the board
## opens the debug menus: a creature slot spawns (empty → Icon/Minion picker) or edits the occupant;
## your deck adds any card to hand; either graveyard opens the enriched viewer (resurrect a card as
## Undead/Necromancy or Living/Regrowth onto that side); your identity square edits the play square
## (name, profile picture, current & max HP); the enemy identity toggles the AI. The debug menus are
## built lazily the first time sandbox is enabled so an ordinary match never pays their cost.
## Engaging sandbox neutralizes the match's rewards (see _suppress_rewards_for_sandbox) so the dev
## tool can't farm doubloons / stats.
## The debug menus are Control nodes living in CardBattleController's tree; this class only
## builds and manages them.
class_name BattleSandboxController
extends RefCounted

var _bc: CardBattleController

var sandbox_mode: bool = false
var ai_enabled: bool = true
var debug_menu_open: bool = false
## Set once sandbox is engaged in this match; rewards/stats stay suppressed even if it's toggled off.
var _sandbox_used: bool = false
var _debug_bg_catcher: ColorRect = null
var _debug_spawn_menu: Control = null
var _debug_creature_editor: Control = null
var _debug_hand_add_menu: Control = null
var _debug_player_editor: Control = null

func _init(bc: CardBattleController) -> void:
	_bc = bc

## Toggles sandbox mode for this match. Gated: Dev Tools must be on, and it is never allowed on a
## multiplayer client (a guest / spectator viewer) — the host runs a real match so it's fine there.
func toggle_sandbox_mode() -> void:
	if not DevTools.is_button_visible():
		_bc._combat_log.add_event("DEBUG: sandbox requires Dev Tools to be enabled (Mods → Dev Tools)", "warning", "debug")
		return
	if _bc.is_viewer:
		_bc._combat_log.add_event("DEBUG: sandbox is unavailable on a multiplayer client", "warning", "debug")
		return
	sandbox_mode = not sandbox_mode
	if sandbox_mode:
		_ensure_sandbox_menus()
		_suppress_rewards_for_sandbox()
		_bc._combat_log.add_event(
			"DEBUG: Sandbox ON — Ctrl+Click: a creature slot to spawn/edit, your deck to add to hand, "
			+ "a graveyard to resurrect, your face to edit the player square, the enemy face to toggle AI",
			"warning", "debug")
	else:
		close_debug_menus()
		_bc._combat_log.add_event("DEBUG: Sandbox OFF", "warning", "debug")

## Once sandbox is engaged, this match must not pay out or record stats (mirroring the old dedicated
## Sandbox mode) so the dev tool can't farm doubloons or pollute lifetime stats. The effect sticks
## for the rest of the match even if sandbox is later toggled back off.
func _suppress_rewards_for_sandbox() -> void:
	if _sandbox_used:
		return
	_sandbox_used = true
	_bc.reward_provider = Callable()
	_bc.is_campaign_mode = false
	_bc.tournament_active = false

## Draw order for the sandbox debug overlays. Matches the graveyard/conjure viewer's band: above the
## hand panel (10) and the info popups (20), below the hover card preview (100).
const MENU_Z_INDEX: int = 30

## Builds the debug overlays the first time sandbox is enabled (deferred so an ordinary match never
## pays the cost — the spawn / hand-add card browsers are themselves built lazily on first open).
func _ensure_sandbox_menus() -> void:
	if _debug_bg_catcher != null:
		return

	_debug_bg_catcher = ColorRect.new()
	_debug_bg_catcher.color = Color(0, 0, 0, 0.3)
	_debug_bg_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_debug_bg_catcher.visible = false
	_debug_bg_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_debug_bg_catcher.gui_input.connect(_on_debug_bg_catcher_input)
	# Above the hand panel (z 10), which is anchored across the bottom of the screen — at the default
	# z the dimmer stopped at the top of the hand and each menu lost its lowest rows behind the cards.
	_debug_bg_catcher.z_index = MENU_Z_INDEX
	_bc.add_child(_debug_bg_catcher)
	preload("res://shared/ui/overlay_host.gd").own(_debug_bg_catcher, false)

	_debug_spawn_menu = DebugSpawnMenu.new()
	_debug_spawn_menu.visible = false
	_debug_spawn_menu.creature_spawn_requested.connect(_on_debug_spawn_requested)
	_debug_spawn_menu.closed.connect(close_debug_menus)
	_debug_spawn_menu.z_index = MENU_Z_INDEX + 1
	_bc.add_child(_debug_spawn_menu)
	preload("res://shared/ui/overlay_host.gd").own(_debug_spawn_menu, true)

	_debug_creature_editor = DebugCreatureEditor.new()
	_debug_creature_editor.visible = false
	_debug_creature_editor.creature_edited.connect(_on_creature_edited)
	_debug_creature_editor.creature_destroyed.connect(_on_creature_destroyed)
	_debug_creature_editor.closed.connect(close_debug_menus)
	_debug_creature_editor.z_index = MENU_Z_INDEX + 1
	_bc.add_child(_debug_creature_editor)
	preload("res://shared/ui/overlay_host.gd").own(_debug_creature_editor, true)

	_debug_hand_add_menu = DebugHandAddMenu.new()
	_debug_hand_add_menu.visible = false
	_debug_hand_add_menu.card_to_hand_requested.connect(_on_debug_hand_add_requested)
	_debug_hand_add_menu.closed.connect(close_debug_menus)
	_debug_hand_add_menu.z_index = MENU_Z_INDEX + 1
	_bc.add_child(_debug_hand_add_menu)
	preload("res://shared/ui/overlay_host.gd").own(_debug_hand_add_menu, true)

	_debug_player_editor = DebugPlayerEditor.new()
	_debug_player_editor.visible = false
	_debug_player_editor.player_edited.connect(_on_player_edited)
	_debug_player_editor.profile_picture_chosen.connect(_on_player_profile_chosen)
	_debug_player_editor.closed.connect(close_debug_menus)
	_debug_player_editor.z_index = MENU_Z_INDEX + 1
	_bc.add_child(_debug_player_editor)
	preload("res://shared/ui/overlay_host.gd").own(_debug_player_editor, true)

func open_debug_menu_for_slot(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	var creature: TCGCardInstance = _bc._get_creature_at(slot_index, is_front_row, is_player)
	if creature == null:
		_show_debug_spawn_menu(slot_index, is_front_row, is_player)
	else:
		_show_debug_creature_editor(creature)

func _show_debug_spawn_menu(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	debug_menu_open = true
	_debug_bg_catcher.visible = true
	_debug_spawn_menu.open_for_slot(slot_index, is_front_row, is_player)

func _show_debug_creature_editor(creature: TCGCardInstance) -> void:
	debug_menu_open = true
	_debug_bg_catcher.visible = true
	_debug_creature_editor.open_for_creature(creature)

func show_debug_hand_add_menu() -> void:
	_ensure_sandbox_menus()
	debug_menu_open = true
	_debug_bg_catcher.visible = true
	_debug_hand_add_menu.open()

## Sandbox: edit the player's identity square (name, profile picture, current & max HP).
func show_debug_player_editor() -> void:
	_ensure_sandbox_menus()
	debug_menu_open = true
	_debug_bg_catcher.visible = true
	var current_name: String = _bc._game_board.get_side_name(true)
	var current_hp: int = _bc.match_manager.board_state.get_hp(true)
	var max_hp: int = _bc.match_manager.board_state.get_max_hp(true)
	_debug_player_editor.open_for_player(current_name, current_hp, max_hp)

## Sandbox: the enriched graveyard viewer. Lists every card in the clicked graveyard and adds
## the Necromancy / Regrowth resurrect buttons on top (which side it respawns to is remembered
## by the graveyard-menus controller).
func show_sandbox_graveyard_menu(is_player: bool) -> void:
	if _bc.match_manager == null or _bc.match_manager.board_state == null:
		return
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in _bc.match_manager.board_state.get_graveyard(is_player):
		card_defs.append(card.definition)
	_bc._graveyard_menus.open_sandbox_menu(card_defs, is_player)

func _on_debug_bg_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var popup: Control = null
		if _debug_spawn_menu.visible:
			popup = _debug_spawn_menu
		elif _debug_creature_editor.visible:
			popup = _debug_creature_editor
		elif _debug_hand_add_menu.visible:
			popup = _debug_hand_add_menu
		elif _debug_player_editor.visible:
			popup = _debug_player_editor
		if popup == null or not popup.get_global_rect().has_point(event.global_position):
			close_debug_menus()
			_bc.accept_event()

func close_debug_menus() -> void:
	debug_menu_open = false
	if _debug_bg_catcher != null:
		_debug_bg_catcher.visible = false
	if _debug_spawn_menu != null:
		_debug_spawn_menu.visible = false
	if _debug_creature_editor != null:
		_debug_creature_editor.visible = false
	if _debug_hand_add_menu != null:
		_debug_hand_add_menu.visible = false
	if _debug_player_editor != null:
		_debug_player_editor.visible = false

func _on_debug_spawn_requested(card_def: CardDefinition, slot: int, is_front: bool, is_player: bool) -> void:
	var instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, is_player)
	instance.creature_state = Constants.CreatureState.AWAKE
	instance.turns_until_active = 0

	var row: Constants.BoardRow = Constants.BoardRow.FRONT if is_front else Constants.BoardRow.BACK
	var placed: bool = _bc.match_manager.board_state.place_creature(instance, row, slot, is_player)
	if not placed:
		_bc._combat_log.add_event("DEBUG: Cannot spawn there — slot occupied or invalid", "warning", "debug")
		return

	_bc._game_board.refresh_full_board()
	_bc._combat_log.add_event("DEBUG: Spawned %s at %s row slot %d" % [
		_bc._cdef(card_def), "front" if is_front else "back", slot], "warning", "debug")
	close_debug_menus()

func _on_debug_hand_add_requested(card_def: CardDefinition) -> void:
	var instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
	_bc.match_manager.board_state.get_hand(true).append(instance)
	# refresh_full_board() repaints slots/identity/deck counts but NOT the hand — the hand is a
	# separate area. Without _refresh_hand() the card lands in the data but never shows on screen,
	# so the sandbox add appears to do nothing.
	_bc._refresh_hand()
	_bc._game_board.refresh_full_board()
	_bc._combat_log.add_event("DEBUG: Added %s to hand" % _bc._cdef(card_def), "warning", "debug")
	close_debug_menus()

## Sandbox player editor: apply the edited name and HP to the player's identity square.
## The profile picture is applied live as it's picked (see _on_player_profile_chosen), so the
## menu stays open while the player tweaks the rest. The Apply button closes the menu.
func _on_player_edited(new_name: String, current_hp: int, max_hp: int) -> void:
	max_hp = maxi(max_hp, 1)
	current_hp = clampi(current_hp, 0, max_hp)
	_bc.match_manager.board_state.set_max_hp(true, max_hp)
	_bc.match_manager.board_state.set_hp(true, current_hp)
	if new_name.strip_edges() != "":
		_bc._game_board.set_side_identity(true, new_name, &"")
	_bc._game_board.refresh_full_board()
	_bc._combat_log.add_event("DEBUG: Player square updated (%d/%d HP)" % [current_hp, max_hp], "warning", "debug")
	close_debug_menus()
	_bc.match_manager._check_hp_death()

## Sandbox player editor: a profile-picture card was picked — apply its art to the player square
## immediately, leaving the editor open for further tweaks.
func _on_player_profile_chosen(card_def: CardDefinition) -> void:
	_bc._game_board.set_side_identity(true, "", card_def.id)

## Sandbox: resurrect the chosen graveyard card back onto its graveyard's side of the board, as
## Undead (Necromancy) or Living (Regrowth). Removes the matching instance from that graveyard and
## spawns a fresh, awake copy in the first empty slot of the correct row (Icons → back, Minions →
## front). Gear / Specials can't be resurrected as creatures.
func on_sandbox_resurrect(card_def: CardDefinition, as_undead: bool) -> void:
	if _bc.match_manager == null or _bc.match_manager.board_state == null:
		return
	var board: TCGBoardState = _bc.match_manager.board_state
	var side_is_player: bool = _bc._graveyard_menus.resurrect_side_is_player()
	var cc: Constants.CardClass = card_def.card_class
	if cc != Constants.CardClass.ICON and cc != Constants.CardClass.MINION:
		_bc._combat_log.add_event("DEBUG: Only Icons and Minions can be resurrected", "warning", "debug")
		return
	var row: Constants.BoardRow = Constants.BoardRow.FRONT if cc == Constants.CardClass.MINION else Constants.BoardRow.BACK
	var slot: int = board.get_first_empty_slot(side_is_player, row)
	if slot < 0:
		_bc._combat_log.add_event("DEBUG: No empty %s slot to resurrect into" % ("front" if row == Constants.BoardRow.FRONT else "back"), "warning", "debug")
		return

	# Pull the matching instance out of that graveyard (defensive: skip if it's already gone).
	var graveyard: Array[TCGCardInstance] = board.get_graveyard(side_is_player)
	var found: int = -1
	for i: int in range(graveyard.size()):
		if graveyard[i].definition.id == card_def.id:
			found = i
			break
	if found >= 0:
		graveyard.remove_at(found)

	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, side_is_player)
	# Flag the override so is_undead() / get_effective_living_type() honor the raised state — without
	# this, both fall back to the definition's living type and a Living creature raised via Necromancy
	# stays Living.
	inst._living_type_overridden = true
	inst.current_living_type = Constants.LivingType.UNDEAD if as_undead else Constants.LivingType.LIVING
	inst.creature_state = Constants.CreatureState.AWAKE
	inst.turns_until_active = 0
	if not board.place_creature(inst, row, slot, side_is_player):
		_bc._combat_log.add_event("DEBUG: Couldn't place the resurrected creature", "warning", "debug")
		return

	var who: String = "your" if side_is_player else "the opponent's"
	var verb: String = "Necromancy (Undead)" if as_undead else "Regrowth (Living)"
	_bc._combat_log.add_event("DEBUG: %s — raised %s on %s side" % [verb, _bc._cdef(card_def), who], "warning", "debug")
	_bc._graveyard_menus.close_conjure_menu()
	_bc._game_board.refresh_full_board()

func _on_creature_edited() -> void:
	_bc._game_board.refresh_full_board()
	close_debug_menus()

func _on_creature_destroyed(creature: TCGCardInstance) -> void:
	_bc.match_manager.board_state.move_to_graveyard(creature)
	_bc._game_board.refresh_full_board()
	_bc._combat_log.add_event("DEBUG: Destroyed %s" % _bc._cname(creature), "warning", "debug")
	close_debug_menus()
