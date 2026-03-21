## CardBattleController — interaction orchestrator for Quickplay matches.
## Composes shared UI components (GameBoardController, HandAreaController,
## CombatLogController, BottomBarController) and connects them to TCGMatchManager.
## Manages player interaction via a state machine.
class_name CardBattleController
extends Control

signal match_finished(result: String, action: String)

# ---------------------------------------------------------------------------
# Interaction state machine
# ---------------------------------------------------------------------------

enum InteractionState {
	WAITING,
	PLAY_IDLE,
	PLAY_CARD_SELECTED,
	PLAY_CHOOSING_SLOT,
	PLAY_CHOOSING_TARGET,
	COMBAT_IDLE,
	COMBAT_ATTACKER_SELECTED,
	COMBAT_CHOOSING_TARGET,
}

var interaction_state: InteractionState = InteractionState.WAITING
var selected_hand_index: int = -1
var _selected_card: TCGCardInstance = null
var selected_attacker: TCGCardInstance = null
var selected_stance: Constants.Stance = Constants.Stance.ATTACK
var _combat_targets: Array[TCGCardInstance] = []
var _combat_creature: TCGCardInstance = null

# ---------------------------------------------------------------------------
# Match config (stored for Play Again)
# ---------------------------------------------------------------------------

var _player_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
var _opponent_guild: Constants.GuildFaction = Constants.GuildFaction.SHADOW_LEGION
var _season_filter: Array = []

# ---------------------------------------------------------------------------
# Child components
# ---------------------------------------------------------------------------

var match_manager: TCGMatchManager = null
var _game_board: GameBoardController = null
var _hand_area: HandAreaController = null
var _combat_log: CombatLogController = null
var _bottom_bar: BottomBarController = null
var _post_game: PostGameController = null

# Hand panel (drop-up)
var _hand_panel: PanelContainer = null
var _hand_expanded: bool = false
const HAND_PANEL_HEIGHT: float = 150.0

# Stance selection UI
var _stance_panel: PanelContainer = null
var _stance_atk_btn: Button = null
var _stance_def_btn: Button = null
var _stance_confirm_btn: Button = null

const AI_ACTION_DELAY: float = 0.4

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func _ready() -> void:
	_build_layout()

func _build_layout() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0

	# Background
	var bg: PanelContainer = PanelContainer.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = Color("#1A1A2E")
	bg.add_theme_stylebox_override("panel", bg_style)
	add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_bottom", 4)
	add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 0)
	margin.add_child(vbox)

	# Combat log — top bar always visible, log panel expands downward pushing board
	_combat_log = CombatLogController.new()
	_combat_log.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_combat_log.exit_requested.connect(_on_exit_requested)
	vbox.add_child(_combat_log)

	# Game board — takes all remaining flexible space
	_game_board = GameBoardController.new()
	_game_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_game_board.board_slot_clicked.connect(_on_board_slot_clicked)
	_game_board.identity_clicked.connect(_on_identity_clicked)
	vbox.add_child(_game_board)

	# Hand panel — collapsed by default, slides up between board and bottom bar
	var hand_panel_style: StyleBoxFlat = StyleBoxFlat.new()
	hand_panel_style.bg_color = Color(0.12, 0.12, 0.2, 0.95)
	hand_panel_style.border_color = Color("#444466")
	hand_panel_style.border_width_top = 1
	_hand_panel = PanelContainer.new()
	_hand_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_hand_panel.custom_minimum_size = Vector2(0, 0)
	_hand_panel.visible = false
	_hand_panel.add_theme_stylebox_override("panel", hand_panel_style)
	vbox.add_child(_hand_panel)

	_hand_area = HandAreaController.new()
	_hand_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_area.hand_card_clicked.connect(_on_hand_card_clicked)
	_hand_panel.add_child(_hand_area)

	# Bottom bar — always visible, fixed min 36px
	_bottom_bar = BottomBarController.new()
	_bottom_bar.size_flags_vertical = Control.SIZE_SHRINK_END
	_bottom_bar.end_phase_pressed.connect(_on_end_phase_pressed)
	_bottom_bar.hand_toggle_pressed.connect(_toggle_hand)
	vbox.add_child(_bottom_bar)

	# Stance selection panel (overlay, hidden by default)
	_build_stance_panel()

	# Post-game overlay (hidden by default)
	_post_game = PostGameController.new()
	_post_game.visible = false
	_post_game.play_again_requested.connect(_on_play_again)
	_post_game.change_guild_requested.connect(_on_change_guild)
	_post_game.back_requested.connect(_on_back_to_menu)
	add_child(_post_game)

func _build_stance_panel() -> void:
	_stance_panel = PanelContainer.new()
	_stance_panel.visible = false
	_stance_panel.set_anchors_preset(Control.PRESET_CENTER)
	_stance_panel.anchor_left = 0.3
	_stance_panel.anchor_right = 0.7
	_stance_panel.anchor_top = 0.4
	_stance_panel.anchor_bottom = 0.6
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 0.95)
	style.set_border_width_all(2)
	style.border_color = Color("#444466")
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	_stance_panel.add_theme_stylebox_override("panel", style)
	add_child(_stance_panel)

	var sv: VBoxContainer = VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	_stance_panel.add_child(sv)

	var stance_title: Label = Label.new()
	stance_title.text = "Choose Stance"
	stance_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stance_title.add_theme_font_size_override("font_size", 14)
	stance_title.add_theme_color_override("font_color", Color.WHITE)
	sv.add_child(stance_title)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	sv.add_child(btn_row)

	_stance_atk_btn = Button.new()
	_stance_atk_btn.text = "Attack"
	_stance_atk_btn.toggle_mode = true
	_stance_atk_btn.button_pressed = true
	_stance_atk_btn.custom_minimum_size = Vector2(100, 32)
	_stance_atk_btn.pressed.connect(func() -> void:
		selected_stance = Constants.Stance.ATTACK
		_stance_atk_btn.button_pressed = true
		_stance_def_btn.button_pressed = false
	)
	btn_row.add_child(_stance_atk_btn)

	_stance_def_btn = Button.new()
	_stance_def_btn.text = "Defense"
	_stance_def_btn.toggle_mode = true
	_stance_def_btn.custom_minimum_size = Vector2(100, 32)
	_stance_def_btn.pressed.connect(func() -> void:
		selected_stance = Constants.Stance.DEFENSE
		_stance_atk_btn.button_pressed = false
		_stance_def_btn.button_pressed = true
	)
	btn_row.add_child(_stance_def_btn)

	_stance_confirm_btn = Button.new()
	_stance_confirm_btn.text = "Confirm & Select Target"
	_stance_confirm_btn.custom_minimum_size = Vector2(180, 32)
	_stance_confirm_btn.pressed.connect(_on_stance_confirmed)
	sv.add_child(_stance_confirm_btn)

# ---------------------------------------------------------------------------
# Match lifecycle
# ---------------------------------------------------------------------------

func setup_match(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	ai_personality: AIPersonality,
	p_season_filter: Array,
	player_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION,
	opponent_guild: Constants.GuildFaction = Constants.GuildFaction.SHADOW_LEGION
) -> void:
	_player_guild = player_guild
	_opponent_guild = opponent_guild
	_season_filter = p_season_filter

	match_manager = TCGMatchManager.new()
	add_child(match_manager)
	match_manager.ai_action_delay = AI_ACTION_DELAY

	_connect_signals()
	match_manager.setup_match(player_deck, opponent_deck, ai_personality, p_season_filter)
	_game_board.setup(match_manager.board_state, player_guild, opponent_guild)

	call_deferred("_start_match")

func _start_match() -> void:
	match_manager.start_match()

func _connect_signals() -> void:
	# Phase flow
	match_manager.phase_changed.connect(_on_phase_changed)
	match_manager.turn_started.connect(_on_turn_started)
	match_manager.match_started.connect(_on_match_started)
	match_manager.match_ended.connect(_on_match_ended)

	# Play phase
	match_manager.player_play_phase_started.connect(_on_play_phase_started)
	match_manager.creature_spawned.connect(_on_creature_spawned)
	match_manager.gear_equipped.connect(_on_gear_equipped)
	match_manager.special_played.connect(_on_special_played)

	# Combat phase
	match_manager.player_combat_action_needed.connect(_on_combat_action_needed)
	match_manager.attack_resolved.connect(_on_attack_resolved)
	match_manager.momentum_chain.connect(_on_momentum_chain)
	match_manager.creature_killed.connect(_on_creature_killed)
	match_manager.creature_stunned.connect(_on_creature_stunned)
	match_manager.creature_frozen.connect(_on_creature_frozen)

	# Elements
	match_manager.element_stack_applied.connect(_on_element_applied)
	match_manager.burn_tick.connect(_on_burn_tick)
	match_manager.poison_tick.connect(_on_poison_tick)
	match_manager.sanguine_drain.connect(_on_sanguine_drain)

	# Other
	match_manager.shield_reset.connect(_on_shield_reset)
	match_manager.deckout_damage.connect(_on_deckout)
	match_manager.creature_state_changed.connect(_on_creature_state_changed)

# ---------------------------------------------------------------------------
# Refresh helpers
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	_game_board.refresh_full_board()
	_bottom_bar.update_hand_count(match_manager.board_state.get_hand(true).size())

func _refresh_hand() -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	var phase: Constants.TurnPhase = match_manager.current_phase
	var sp: int = match_manager.active_spawn_points
	_hand_area.update_hand(match_manager.board_state.get_hand(true), phase, sp)
	_bottom_bar.update_hand_count(match_manager.board_state.get_hand(true).size())

func _deselect_all() -> void:
	selected_hand_index = -1
	_selected_card = null
	_hand_area.deselect_all()
	_game_board.clear_all_highlights()
	_stance_panel.visible = false
	if interaction_state in [InteractionState.PLAY_CARD_SELECTED,
			InteractionState.PLAY_CHOOSING_SLOT, InteractionState.PLAY_CHOOSING_TARGET]:
		interaction_state = InteractionState.PLAY_IDLE
	elif interaction_state in [InteractionState.COMBAT_ATTACKER_SELECTED,
			InteractionState.COMBAT_CHOOSING_TARGET]:
		interaction_state = InteractionState.COMBAT_IDLE

# ---------------------------------------------------------------------------
# Input handling (Escape to deselect)
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			_deselect_all()

# ---------------------------------------------------------------------------
# Match manager signal handlers
# ---------------------------------------------------------------------------

func _on_match_started() -> void:
	_combat_log.add_event("Match started!", "normal")
	_refresh_all()

func _on_match_ended(result: String) -> void:
	interaction_state = InteractionState.WAITING
	_combat_log.add_event("Match ended: %s" % result.to_upper(), "normal")
	_bottom_bar.set_end_phase_visible(false)
	_stance_panel.visible = false
	_refresh_all()

	# Show post-game results
	_post_game.show_results(
		result,
		_player_guild,
		_opponent_guild,
		match_manager.current_turn,
		match_manager.board_state,
		match_manager.match_stats
	)

func _on_turn_started(turn_num: int, is_player: bool) -> void:
	var side: String = "Your Turn" if is_player else "Opponent's Turn"
	_combat_log.add_event("--- Turn %d: %s ---" % [turn_num, side], "normal")
	if not is_player:
		interaction_state = InteractionState.WAITING
		_bottom_bar.set_end_phase_visible(false)
	_refresh_all()

func _on_phase_changed(phase: Constants.TurnPhase) -> void:
	_bottom_bar.update_phase(match_manager.current_turn, phase)
	if not match_manager.is_player_turn:
		_bottom_bar.set_end_phase_visible(false)
	if phase == Constants.TurnPhase.COMBAT and _hand_expanded:
		_toggle_hand()  # Auto-close hand when combat starts

func _on_play_phase_started(spawn_points: int) -> void:
	interaction_state = InteractionState.PLAY_IDLE
	_combat_log.add_event("Play phase — Spawn points: %d" % spawn_points, "normal")
	_refresh_hand()
	_bottom_bar.update_phase(match_manager.current_turn, Constants.TurnPhase.PLAY)
	_refresh_all()
	if not _hand_expanded:
		_toggle_hand()  # Auto-open hand so player can see their cards

func _on_creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int) -> void:
	var side: String = "You" if card.owner_is_player else "Opponent"
	var row_name: String = "front" if row == Constants.BoardRow.FRONT else "back"
	_combat_log.add_event("%s spawned %s in %s row slot %d" % [
		side, card.definition.card_name, row_name, slot + 1], "combat")
	_refresh_all()

func _on_gear_equipped(creature: TCGCardInstance, gear: TCGCardInstance) -> void:
	_combat_log.add_event("%s equipped %s" % [creature.definition.card_name, gear.definition.card_name], "combat")
	_refresh_all()

func _on_special_played(card: TCGCardInstance, _result: Dictionary) -> void:
	_combat_log.add_event("Special played: %s" % card.definition.card_name, "specials")
	_refresh_all()

func _on_combat_action_needed(creature: TCGCardInstance, valid_targets: Array[TCGCardInstance]) -> void:
	_combat_creature = creature
	_combat_targets = valid_targets
	interaction_state = InteractionState.COMBAT_IDLE

	# Highlight attackable creatures on player side
	_game_board.highlight_attackable_creatures(true)
	_bottom_bar.update_phase(match_manager.current_turn, Constants.TurnPhase.COMBAT)

	_combat_log.add_event("Combat — %s can attack (SPD:%d)" % [
		creature.definition.card_name, creature.combat_turns_remaining], "combat")

	# Auto-select the current combat creature
	_select_attacker(creature)

func _on_attack_resolved(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary) -> void:
	var dmg: int = result.get("hp_lost", 0)
	var shield_abs: int = result.get("shield_absorbed", 0)
	var msg: String = "%s attacks %s for %d damage" % [
		attacker.definition.card_name, target.definition.card_name, dmg]
	if shield_abs > 0:
		msg += " (%d absorbed)" % shield_abs
	if result.get("killed", false):
		msg += " — KILLED!"
	_combat_log.add_event(msg, "combat")
	_refresh_all()

func _on_momentum_chain(attacker: TCGCardInstance, chain_results: Array[Dictionary]) -> void:
	for cr: Dictionary in chain_results:
		var t: TCGCardInstance = cr.get("target")
		if t != null:
			_combat_log.add_event("Momentum: %s chains to %s!" % [
				attacker.definition.card_name, t.definition.card_name], "combat")
	_refresh_all()

func _on_creature_killed(card: TCGCardInstance) -> void:
	_combat_log.add_event("%s destroyed!" % card.definition.card_name, "combat")
	_refresh_all()

func _on_creature_stunned(card: TCGCardInstance) -> void:
	_combat_log.add_event("%s stunned!" % card.definition.card_name, "combat")
	_refresh_all()

func _on_creature_frozen(card: TCGCardInstance) -> void:
	_combat_log.add_event("%s frozen!" % card.definition.card_name, "elements")
	_refresh_all()

func _on_element_applied(target: TCGCardInstance, element: Constants.ElementType, new_count: int) -> void:
	var elem_names: Array[String] = ["Fire", "Storm", "Frost", "Poison", "Magic", "Physical", "Heal", "Sanguine", "Hex", "Skewer"]
	var elem_label: String = elem_names[element] if element < elem_names.size() else "Unknown"
	_combat_log.add_event("%s: %s stacks now %d" % [target.definition.card_name, elem_label, new_count], "elements")
	_refresh_all()

func _on_burn_tick(creature: TCGCardInstance, stacks: int, _result: Dictionary) -> void:
	_combat_log.add_event("%s burns for %d damage" % [creature.definition.card_name, stacks], "elements")
	_refresh_all()

func _on_poison_tick(creature: TCGCardInstance, stacks: int, _result: Dictionary) -> void:
	_combat_log.add_event("%s poisoned for %d true damage" % [creature.definition.card_name, stacks], "elements")
	_refresh_all()

func _on_sanguine_drain(creature: TCGCardInstance, stacks: int) -> void:
	_combat_log.add_event("%s drained %d max HP" % [creature.definition.card_name, stacks], "elements")

func _on_shield_reset(_card: TCGCardInstance, _shield_value: int) -> void:
	pass  # Bulk refresh handles this

func _on_deckout(is_player: bool, damage: int) -> void:
	var who: String = "You" if is_player else "Opponent"
	_combat_log.add_event("%s take %d deckout damage!" % [who, damage], "error")
	_refresh_all()

func _on_creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState) -> void:
	var state_names: Array[String] = ["Sleeping", "Awakening", "Active"]
	var state_label: String = state_names[new_state] if new_state < state_names.size() else "?"
	_combat_log.add_event("%s is now %s" % [card.definition.card_name, state_label], "normal")

# ---------------------------------------------------------------------------
# PLAY phase player interactions
# ---------------------------------------------------------------------------

func _on_hand_card_clicked(hand_index: int) -> void:
	if interaction_state != InteractionState.PLAY_IDLE and interaction_state != InteractionState.PLAY_CARD_SELECTED:
		return
	if match_manager == null or not match_manager.is_player_turn:
		return
	if match_manager.current_phase != Constants.TurnPhase.PLAY:
		return

	var hand: Array[TCGCardInstance] = match_manager.board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return

	_deselect_all()

	var card: TCGCardInstance = hand[hand_index]
	selected_hand_index = hand_index
	_selected_card = card
	_hand_area.select_card(hand_index)

	match card.definition.card_class:
		Constants.CardClass.ICON:
			var cost: int = card.get_spawn_cost()
			if cost > match_manager.active_spawn_points:
				_combat_log.add_event("Not enough spawn points (need %d, have %d)" % [
					cost, match_manager.active_spawn_points], "warning")
				_deselect_all()
				return
			# Highlight empty back row slots
			_highlight_empty_slots(Constants.BoardRow.BACK, true)
			interaction_state = InteractionState.PLAY_CHOOSING_SLOT

		Constants.CardClass.MINION:
			var cost: int = card.get_spawn_cost()
			if cost > match_manager.active_spawn_points:
				_combat_log.add_event("Not enough spawn points (need %d, have %d)" % [
					cost, match_manager.active_spawn_points], "warning")
				_deselect_all()
				return
			# Highlight empty front row slots
			_highlight_empty_slots(Constants.BoardRow.FRONT, true)
			interaction_state = InteractionState.PLAY_CHOOSING_SLOT

		Constants.CardClass.GEAR:
			# Highlight valid target creatures on player board
			_highlight_equip_targets(card)
			interaction_state = InteractionState.PLAY_CHOOSING_TARGET

		Constants.CardClass.SPECIAL:
			if match_manager.active_specials_played >= 1:
				_combat_log.add_event("Already played a Special this turn", "warning")
				_deselect_all()
				return
			# Untargeted special — play immediately
			var success: bool = match_manager.request_play_special(selected_hand_index, null)
			if success:
				_deselect_all()
				_refresh_hand()
			else:
				_combat_log.add_event("Cannot play that special", "warning")
				_deselect_all()

func _on_board_slot_clicked(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	match interaction_state:
		InteractionState.PLAY_CHOOSING_SLOT:
			_handle_spawn_slot_click(slot_index, is_front_row, is_player)
		InteractionState.PLAY_CHOOSING_TARGET:
			_handle_play_target_click(slot_index, is_front_row, is_player)
		InteractionState.COMBAT_CHOOSING_TARGET:
			_handle_combat_target_click(slot_index, is_front_row, is_player)
		InteractionState.COMBAT_IDLE:
			# Player clicking their own creature to select as attacker
			if is_player:
				_handle_attacker_click(slot_index, is_front_row)

func _handle_spawn_slot_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if not is_player:
		return
	if _selected_card == null:
		return

	var expected_front: bool = (_selected_card.definition.card_class == Constants.CardClass.MINION)
	if is_front_row != expected_front:
		return

	var row: Constants.BoardRow = Constants.BoardRow.FRONT if is_front_row else Constants.BoardRow.BACK
	var success: bool = match_manager.request_spawn(selected_hand_index, row, slot_index)
	if success:
		_deselect_all()
		_refresh_hand()
		_refresh_all()
	else:
		_combat_log.add_event("Cannot spawn there", "warning")

func _handle_play_target_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if not is_player:
		return
	if _selected_card == null:
		return

	var row: Array = match_manager.board_state.get_front_row(true) if is_front_row else match_manager.board_state.get_back_row(true)
	if slot_index < 0 or slot_index >= row.size():
		return
	var creature: TCGCardInstance = row[slot_index] as TCGCardInstance
	if creature == null:
		return

	if _selected_card.definition.card_class == Constants.CardClass.GEAR:
		var success: bool = match_manager.request_equip_gear(selected_hand_index, creature)
		if success:
			_deselect_all()
			_refresh_hand()
			_refresh_all()
		else:
			_combat_log.add_event("Cannot equip there", "warning")

func _highlight_empty_slots(row: Constants.BoardRow, p_is_player: bool) -> void:
	var slots: Array
	if row == Constants.BoardRow.FRONT:
		slots = match_manager.board_state.get_front_row(p_is_player)
	else:
		slots = match_manager.board_state.get_back_row(p_is_player)

	var visual_slots: Array[CardSlot]
	if row == Constants.BoardRow.FRONT:
		visual_slots = _game_board._player_front_slots if p_is_player else _game_board._opp_front_slots
	else:
		visual_slots = _game_board._player_back_slots if p_is_player else _game_board._opp_back_slots

	for i: int in range(slots.size()):
		if i < visual_slots.size() and slots[i] == null:
			visual_slots[i].set_highlight("valid_target")

func _highlight_equip_targets(_gear_card: TCGCardInstance) -> void:
	var creatures: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
	var valid: Array[TCGCardInstance] = []
	for c: TCGCardInstance in creatures:
		if c.gear_equipped_this_turn:
			continue
		valid.append(c)
	_game_board.highlight_valid_targets(valid, "valid_target")

# ---------------------------------------------------------------------------
# COMBAT phase player interactions
# ---------------------------------------------------------------------------

func _handle_attacker_click(slot_index: int, is_front_row: bool) -> void:
	# Check if the clicked slot has the combat creature
	var row: Array = match_manager.board_state.get_front_row(true) if is_front_row else match_manager.board_state.get_back_row(true)
	if slot_index < 0 or slot_index >= row.size():
		return
	var card: TCGCardInstance = row[slot_index] as TCGCardInstance
	if card == null or not card.can_attack():
		return
	if card != _combat_creature:
		return

	_select_attacker(card)

func _select_attacker(attacker: TCGCardInstance) -> void:
	selected_attacker = attacker
	selected_stance = Constants.Stance.ATTACK
	interaction_state = InteractionState.COMBAT_ATTACKER_SELECTED

	# Show stance selection panel
	_stance_panel.visible = true
	_stance_atk_btn.button_pressed = true
	_stance_def_btn.button_pressed = false

	# Highlight the attacker
	_game_board.clear_all_highlights()
	var slot_info: Dictionary = _game_board.get_slot_for_card(attacker)
	if not slot_info.is_empty():
		var slots: Array[CardSlot] = slot_info["slots"]
		var idx: int = slot_info["index"]
		if idx >= 0 and idx < slots.size():
			slots[idx].set_highlight("selected")

func _on_stance_confirmed() -> void:
	if selected_attacker == null:
		return

	_stance_panel.visible = false
	interaction_state = InteractionState.COMBAT_CHOOSING_TARGET

	# Get valid targets and highlight them
	var targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(selected_attacker, true)
	_combat_targets = targets

	if targets.is_empty():
		# No creatures — direct damage to opponent identity
		_combat_log.add_event("No enemy creatures — attack hits opponent directly", "combat")
		# Auto-resolve: the match manager already handles this via _run_player_combat
		# But if we got here via _on_combat_action_needed, the manager is waiting for request_attack
		# Direct attack doesn't apply here — the manager handles it automatically
		# Just let the manager continue
		return

	# Determine highlight type based on attack element
	var highlight: String = "valid_target"
	var atk_element: Constants.ElementType = selected_attacker.definition.get_attack_element()
	if atk_element == Constants.ElementType.HEAL:
		# Separate highlight: green for living, red for undead
		for target: TCGCardInstance in targets:
			var slot_info: Dictionary = _game_board.get_slot_for_card(target)
			if slot_info.is_empty():
				continue
			var slots: Array[CardSlot] = slot_info["slots"]
			var idx: int = slot_info["index"]
			if idx >= 0 and idx < slots.size():
				if target.definition.living_type == Constants.LivingType.UNDEAD:
					slots[idx].set_highlight("heal_undead")
				else:
					slots[idx].set_highlight("heal_living")
		return

	_game_board.highlight_valid_targets(targets, highlight)
	_combat_log.add_event("Select a target for %s" % selected_attacker.definition.card_name, "normal")

func _handle_combat_target_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if is_player:
		return  # Can't attack own creatures
	if selected_attacker == null:
		return

	var row: Array = match_manager.board_state.get_front_row(false) if is_front_row else match_manager.board_state.get_back_row(false)
	if slot_index < 0 or slot_index >= row.size():
		return
	var target: TCGCardInstance = row[slot_index] as TCGCardInstance
	if target == null:
		return
	if target not in _combat_targets:
		return

	# Execute the attack
	_game_board.clear_all_highlights()
	interaction_state = InteractionState.WAITING
	match_manager.request_attack(selected_attacker, selected_stance, target)

func _on_identity_clicked(_p_is_player: bool) -> void:
	# During combat target selection, clicking opponent identity = direct damage
	# But the match manager handles direct damage when no targets exist
	# This is a no-op for now since the manager auto-resolves direct damage
	pass

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_end_phase_pressed() -> void:
	match interaction_state:
		InteractionState.PLAY_IDLE, InteractionState.PLAY_CARD_SELECTED, \
		InteractionState.PLAY_CHOOSING_SLOT, InteractionState.PLAY_CHOOSING_TARGET:
			_deselect_all()
			interaction_state = InteractionState.WAITING
			match_manager.request_end_play_phase()
		InteractionState.COMBAT_IDLE, InteractionState.COMBAT_ATTACKER_SELECTED, \
		InteractionState.COMBAT_CHOOSING_TARGET:
			_deselect_all()
			_stance_panel.visible = false
			interaction_state = InteractionState.WAITING
			match_manager.request_skip_combat()

func _on_exit_requested() -> void:
	# Return to menu
	match_finished.emit("exit", "back")

func _toggle_hand() -> void:
	_hand_expanded = not _hand_expanded
	var tween: Tween = create_tween()
	if _hand_expanded:
		_hand_panel.visible = true
		tween.tween_property(_hand_panel, "custom_minimum_size:y", HAND_PANEL_HEIGHT, 0.2)
		_bottom_bar.update_hand_toggle_text(true)
	else:
		tween.tween_property(_hand_panel, "custom_minimum_size:y", 0.0, 0.2)
		tween.tween_callback(func() -> void: _hand_panel.visible = false)
		_bottom_bar.update_hand_toggle_text(false)

# ---------------------------------------------------------------------------
# Post-game actions
# ---------------------------------------------------------------------------

func _on_play_again() -> void:
	match_finished.emit("done", "play_again")

func _on_change_guild() -> void:
	match_finished.emit("done", "change_guild")

func _on_back_to_menu() -> void:
	match_finished.emit("done", "back")
