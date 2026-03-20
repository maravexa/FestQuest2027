## CardBattleController — test battle UI for Icons TCG quickplay.
## Wires UI elements to TCGMatchManager signals and player input.
## This is a functional test UI — no art, plain text, basic buttons.
class_name CardBattleController
extends Control

signal match_finished(result: String)

var match_manager: TCGMatchManager = null
var _selected_hand_index: int = -1
var _selected_card: TCGCardInstance = null
var _combat_attacker: TCGCardInstance = null
var _combat_targets: Array[TCGCardInstance] = []
var _ai_action_delay: float = 0.3

# ---------------------------------------------------------------------------
# UI references (set in _ready from node paths)
# ---------------------------------------------------------------------------

# Top section — opponent
@onready var _opp_hp_label: Label = %OppHPLabel
@onready var _opp_back_row: HBoxContainer = %OppBackRow
@onready var _opp_front_row: HBoxContainer = %OppFrontRow

# Middle section — game info
@onready var _turn_label: Label = %TurnLabel
@onready var _phase_label: Label = %PhaseLabel
@onready var _spawn_label: Label = %SpawnLabel
@onready var _battle_log: RichTextLabel = %BattleLog

# Bottom section — player
@onready var _player_front_row: HBoxContainer = %PlayerFrontRow
@onready var _player_back_row: HBoxContainer = %PlayerBackRow
@onready var _player_hp_label: Label = %PlayerHPLabel
@onready var _hand_container: HBoxContainer = %HandContainer

# Action panel
@onready var _action_panel: VBoxContainer = %ActionPanel
@onready var _play_actions: VBoxContainer = %PlayActions
@onready var _combat_actions: VBoxContainer = %CombatActions
@onready var _slot_selector: HBoxContainer = %SlotSelector
@onready var _target_selector: VBoxContainer = %TargetSelector
@onready var _stance_attack_btn: Button = %StanceAttackBtn
@onready var _stance_defense_btn: Button = %StanceDefenseBtn
@onready var _attack_btn: Button = %AttackBtn
@onready var _skip_combat_btn: Button = %SkipCombatBtn
@onready var _end_play_btn: Button = %EndPlayBtn
@onready var _spawn_btn: Button = %SpawnBtn
@onready var _equip_btn: Button = %EquipBtn
@onready var _special_btn: Button = %SpecialBtn
@onready var _attacker_label: Label = %AttackerLabel

# Result overlay
@onready var _result_overlay: PanelContainer = %ResultOverlay
@onready var _result_label: Label = %ResultLabel
@onready var _return_btn: Button = %ReturnBtn

var _chosen_stance: Constants.Stance = Constants.Stance.ATTACK
var _log_lines: Array[String] = []
const MAX_LOG_LINES: int = 15

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func setup_match(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	opponent_ai: AIPersonality,
	p_season_filter: Array
) -> void:
	match_manager = TCGMatchManager.new()
	add_child(match_manager)
	_connect_signals()
	match_manager.ai_action_delay = _ai_action_delay
	match_manager.setup_match(player_deck, opponent_deck, opponent_ai, p_season_filter)
	# Defer start to allow UI to initialize.
	call_deferred("_start_match")

func _start_match() -> void:
	match_manager.start_match()

func _ready() -> void:
	_result_overlay.visible = false
	_play_actions.visible = false
	_combat_actions.visible = false
	_slot_selector.visible = false
	_target_selector.visible = false

	_end_play_btn.pressed.connect(_on_end_play_pressed)
	_spawn_btn.pressed.connect(_on_spawn_pressed)
	_equip_btn.pressed.connect(_on_equip_pressed)
	_special_btn.pressed.connect(_on_special_pressed)
	_attack_btn.pressed.connect(_on_attack_pressed)
	_skip_combat_btn.pressed.connect(_on_skip_combat_pressed)
	_stance_attack_btn.pressed.connect(func() -> void: _chosen_stance = Constants.Stance.ATTACK; _update_stance_display())
	_stance_defense_btn.pressed.connect(func() -> void: _chosen_stance = Constants.Stance.DEFENSE; _update_stance_display())
	_return_btn.pressed.connect(_on_return_pressed)

# ---------------------------------------------------------------------------
# Signal connections
# ---------------------------------------------------------------------------

func _connect_signals() -> void:
	match_manager.phase_changed.connect(_on_phase_changed)
	match_manager.match_started.connect(_on_match_started)
	match_manager.match_ended.connect(_on_match_ended)
	match_manager.turn_started.connect(_on_turn_started)
	match_manager.player_play_phase_started.connect(_on_player_play_started)
	match_manager.player_combat_action_needed.connect(_on_player_combat_needed)
	match_manager.creature_spawned.connect(_on_creature_spawned)
	match_manager.creature_killed.connect(_on_creature_killed)
	match_manager.creature_state_changed.connect(_on_creature_state_changed)
	match_manager.attack_resolved.connect(_on_attack_resolved)
	match_manager.momentum_chain.connect(_on_momentum_chain)
	match_manager.element_stack_applied.connect(_on_element_stack_applied)
	match_manager.burn_tick.connect(_on_burn_tick)
	match_manager.poison_tick.connect(_on_poison_tick)
	match_manager.sanguine_drain.connect(_on_sanguine_drain)
	match_manager.deckout_damage.connect(_on_deckout_damage)
	match_manager.shield_reset.connect(_on_shield_reset)
	match_manager.gear_equipped.connect(_on_gear_equipped)
	match_manager.special_played.connect(_on_special_played)

# ---------------------------------------------------------------------------
# Signal handlers
# ---------------------------------------------------------------------------

func _on_match_started() -> void:
	_add_log("Match started!")
	_refresh_all()

func _on_match_ended(result: String) -> void:
	_add_log("Match ended: %s" % result.to_upper())
	_result_label.text = "Victory!" if result == "victory" else "Defeat!"
	_result_overlay.visible = true
	_play_actions.visible = false
	_combat_actions.visible = false

func _on_turn_started(turn_num: int, is_player: bool) -> void:
	var side: String = "Your Turn" if is_player else "Opponent's Turn"
	_add_log("--- Turn %d: %s ---" % [turn_num, side])
	_refresh_all()

func _on_phase_changed(phase: Constants.TurnPhase) -> void:
	var phase_names: Array[String] = ["DRAW", "PLAY", "COMBAT", "END"]
	var name: String = phase_names[phase] if phase < phase_names.size() else "UNKNOWN"
	_phase_label.text = "Phase: %s" % name

	_play_actions.visible = false
	_combat_actions.visible = false
	_slot_selector.visible = false
	_target_selector.visible = false

	if not match_manager.is_player_turn:
		# AI turn — we'll see actions via signals
		pass

func _on_player_play_started(spawn_points: int) -> void:
	_spawn_label.text = "Spawn Points: %d/%d" % [spawn_points, Constants.SPAWN_POINTS_PER_TURN]
	_play_actions.visible = true
	_combat_actions.visible = false
	_slot_selector.visible = false
	_target_selector.visible = false
	_selected_hand_index = -1
	_selected_card = null
	_refresh_all()

func _on_player_combat_needed(creature: TCGCardInstance, valid_targets: Array[TCGCardInstance]) -> void:
	_combat_attacker = creature
	_combat_targets = valid_targets
	_play_actions.visible = false
	_combat_actions.visible = true
	_slot_selector.visible = false
	_chosen_stance = Constants.Stance.ATTACK
	_update_stance_display()
	_attacker_label.text = "Attacker: %s (ATK:%d HP:%d)" % [
		creature.definition.card_name, creature.get_effective_attack(), creature.current_hp
	]
	_build_target_buttons()
	_refresh_all()

func _on_creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int) -> void:
	var side: String = "You" if card.owner_is_player else "Opponent"
	var row_name: String = "front" if row == Constants.BoardRow.FRONT else "back"
	_add_log("%s spawned %s in %s row slot %d" % [side, card.definition.card_name, row_name, slot + 1])
	_refresh_all()

func _on_creature_killed(card: TCGCardInstance) -> void:
	_add_log("%s destroyed!" % card.definition.card_name)
	_refresh_all()

func _on_creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState) -> void:
	var state_names: Array[String] = ["Sleeping", "Awakening", "Active"]
	var name: String = state_names[new_state] if new_state < state_names.size() else "Unknown"
	_add_log("%s is now %s" % [card.definition.card_name, name])

func _on_attack_resolved(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary) -> void:
	var dmg: int = result.get("hp_lost", 0)
	var shield_abs: int = result.get("shield_absorbed", 0)
	var msg: String = "%s attacks %s for %d damage" % [
		attacker.definition.card_name, target.definition.card_name, dmg
	]
	if shield_abs > 0:
		msg += " (%d absorbed by shield)" % shield_abs
	if result.get("killed", false):
		msg += " — KILLED!"
	_add_log(msg)
	_refresh_all()

func _on_momentum_chain(attacker: TCGCardInstance, chain_results: Array[Dictionary]) -> void:
	for cr: Dictionary in chain_results:
		var t: TCGCardInstance = cr.get("target")
		if t != null:
			_add_log("Momentum chain: %s hits %s!" % [attacker.definition.card_name, t.definition.card_name])

func _on_element_stack_applied(target: TCGCardInstance, element: Constants.ElementType, new_count: int) -> void:
	var elem_names: Array[String] = ["Fire", "Storm", "Frost", "Poison", "Magic", "Physical", "Heal", "Sanguine", "Hex", "Skewer"]
	var name: String = elem_names[element] if element < elem_names.size() else "Unknown"
	_add_log("%s: %s stacks now %d" % [target.definition.card_name, name, new_count])

func _on_burn_tick(creature: TCGCardInstance, stacks: int, _result: Dictionary) -> void:
	_add_log("%s takes %d burn damage" % [creature.definition.card_name, stacks])
	_refresh_all()

func _on_poison_tick(creature: TCGCardInstance, stacks: int, _result: Dictionary) -> void:
	_add_log("%s takes %d poison (true) damage" % [creature.definition.card_name, stacks])
	_refresh_all()

func _on_sanguine_drain(creature: TCGCardInstance, stacks: int) -> void:
	_add_log("%s drained %d max HP by Sanguine" % [creature.definition.card_name, stacks])

func _on_deckout_damage(is_player: bool, damage: int) -> void:
	var who: String = "You" if is_player else "Opponent"
	_add_log("%s takes %d deckout damage!" % [who, damage])
	_refresh_all()

func _on_shield_reset(_card: TCGCardInstance, _shield_value: int) -> void:
	pass  # Bulk refresh handles this

func _on_gear_equipped(creature: TCGCardInstance, gear: TCGCardInstance) -> void:
	_add_log("%s equipped %s" % [creature.definition.card_name, gear.definition.card_name])
	_refresh_all()

func _on_special_played(card: TCGCardInstance, _result: Dictionary) -> void:
	_add_log("Special played: %s" % card.definition.card_name)
	_refresh_all()

# ---------------------------------------------------------------------------
# Player input handlers
# ---------------------------------------------------------------------------

func _on_hand_card_pressed(index: int) -> void:
	var hand: Array[TCGCardInstance] = match_manager.board_state.get_hand(true)
	if index < 0 or index >= hand.size():
		return
	_selected_hand_index = index
	_selected_card = hand[index]

	# Show relevant sub-actions based on card class.
	_slot_selector.visible = false
	_target_selector.visible = false
	_spawn_btn.visible = false
	_equip_btn.visible = false
	_special_btn.visible = false

	match _selected_card.definition.card_class:
		Constants.CardClass.ICON:
			_spawn_btn.visible = true
			_build_slot_buttons(Constants.BoardRow.BACK, TCGBoardState.BACK_ROW_SIZE)
		Constants.CardClass.MINION:
			_spawn_btn.visible = true
			_build_slot_buttons(Constants.BoardRow.FRONT, TCGBoardState.FRONT_ROW_SIZE)
		Constants.CardClass.GEAR:
			_equip_btn.visible = true
			_build_creature_target_buttons()
		Constants.CardClass.SPECIAL:
			_special_btn.visible = true

func _on_slot_selected(row: Constants.BoardRow, slot: int) -> void:
	if _selected_hand_index < 0 or _selected_card == null:
		return
	var success: bool = match_manager.request_spawn(_selected_hand_index, row, slot)
	if success:
		_spawn_label.text = "Spawn Points: %d/%d" % [match_manager.active_spawn_points, Constants.SPAWN_POINTS_PER_TURN]
		_selected_hand_index = -1
		_selected_card = null
		_slot_selector.visible = false
		_refresh_hand()
		_refresh_all()
	else:
		_add_log("Cannot spawn there.")

func _on_spawn_pressed() -> void:
	# Slot selector should already be visible; this confirms the intent.
	_slot_selector.visible = true

func _on_equip_pressed() -> void:
	_target_selector.visible = true

func _on_special_pressed() -> void:
	if _selected_hand_index < 0:
		return
	var success: bool = match_manager.request_play_special(_selected_hand_index, null)
	if success:
		_selected_hand_index = -1
		_selected_card = null
		_refresh_hand()
		_refresh_all()
	else:
		_add_log("Cannot play that special.")

func _on_equip_target_selected(target: TCGCardInstance) -> void:
	if _selected_hand_index < 0:
		return
	var success: bool = match_manager.request_equip_gear(_selected_hand_index, target)
	if success:
		_selected_hand_index = -1
		_selected_card = null
		_target_selector.visible = false
		_refresh_hand()
		_refresh_all()
	else:
		_add_log("Cannot equip there.")

func _on_end_play_pressed() -> void:
	_play_actions.visible = false
	_slot_selector.visible = false
	_target_selector.visible = false
	match_manager.request_end_play_phase()

func _on_attack_pressed() -> void:
	if _combat_attacker == null:
		return
	# Find selected target from target selector buttons.
	var target: TCGCardInstance = _get_selected_combat_target()
	if target == null and not _combat_targets.is_empty():
		target = _combat_targets[0]
	if target == null:
		_add_log("No valid target.")
		return
	_combat_actions.visible = false
	match_manager.request_attack(_combat_attacker, _chosen_stance, target)

func _on_skip_combat_pressed() -> void:
	_combat_actions.visible = false
	match_manager.request_skip_combat()

func _on_return_pressed() -> void:
	var result: String = "victory" if match_manager.match_state == TCGMatchManager.MatchState.VICTORY else "defeat"
	match_finished.emit(result)

# ---------------------------------------------------------------------------
# Combat target tracking
# ---------------------------------------------------------------------------

var _selected_combat_target_index: int = 0

func _get_selected_combat_target() -> TCGCardInstance:
	if _selected_combat_target_index >= 0 and _selected_combat_target_index < _combat_targets.size():
		return _combat_targets[_selected_combat_target_index]
	return null

# ---------------------------------------------------------------------------
# UI building helpers
# ---------------------------------------------------------------------------

func _build_slot_buttons(row: Constants.BoardRow, size: int) -> void:
	for child: Node in _slot_selector.get_children():
		child.queue_free()
	_slot_selector.visible = true
	for i: int in range(size):
		var btn: Button = Button.new()
		btn.text = "Slot %d" % (i + 1)
		btn.custom_minimum_size = Vector2(70, 30)
		var captured_row: Constants.BoardRow = row
		var captured_slot: int = i
		btn.pressed.connect(func() -> void: _on_slot_selected(captured_row, captured_slot))
		_slot_selector.add_child(btn)

func _build_creature_target_buttons() -> void:
	for child: Node in _target_selector.get_children():
		child.queue_free()
	_target_selector.visible = true
	var creatures: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
	for creature: TCGCardInstance in creatures:
		var btn: Button = Button.new()
		btn.text = "%s (HP:%d)" % [creature.definition.card_name, creature.current_hp]
		btn.custom_minimum_size = Vector2(150, 30)
		var captured: TCGCardInstance = creature
		btn.pressed.connect(func() -> void: _on_equip_target_selected(captured))
		_target_selector.add_child(btn)

func _build_target_buttons() -> void:
	for child: Node in _target_selector.get_children():
		child.queue_free()
	_target_selector.visible = true
	_selected_combat_target_index = 0
	for i: int in range(_combat_targets.size()):
		var t: TCGCardInstance = _combat_targets[i]
		var btn: Button = Button.new()
		btn.text = "%s (HP:%d ATK:%d)" % [t.definition.card_name, t.current_hp, t.get_effective_attack()]
		btn.custom_minimum_size = Vector2(180, 30)
		var captured_i: int = i
		btn.pressed.connect(func() -> void: _selected_combat_target_index = captured_i; _highlight_target_button(captured_i))
		btn.toggle_mode = true
		if i == 0:
			btn.button_pressed = true
		_target_selector.add_child(btn)

func _highlight_target_button(selected: int) -> void:
	var children: Array[Node] = _target_selector.get_children()
	for i: int in range(children.size()):
		if children[i] is Button:
			(children[i] as Button).button_pressed = (i == selected)

func _update_stance_display() -> void:
	_stance_attack_btn.button_pressed = (_chosen_stance == Constants.Stance.ATTACK)
	_stance_defense_btn.button_pressed = (_chosen_stance == Constants.Stance.DEFENSE)

# ---------------------------------------------------------------------------
# Full board refresh
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	var bs: TCGBoardState = match_manager.board_state

	# HP displays
	_player_hp_label.text = "Your HP: %d | Shield: %d" % [bs.player_hp, bs.player_shield]
	_opp_hp_label.text = "Opponent HP: %d | Shield: %d" % [bs.opponent_hp, bs.opponent_shield]

	# Turn/phase display
	var side: String = "Your Turn" if match_manager.is_player_turn else "Opponent's Turn"
	_turn_label.text = "Turn %d — %s" % [match_manager.current_turn, side]
	_spawn_label.text = "Spawn Points: %d/%d" % [match_manager.active_spawn_points, Constants.SPAWN_POINTS_PER_TURN]

	# Board rows
	_refresh_row(_opp_front_row, bs.opponent_front_row)
	_refresh_row(_opp_back_row, bs.opponent_back_row)
	_refresh_row(_player_front_row, bs.player_front_row)
	_refresh_row(_player_back_row, bs.player_back_row)

	# Hand
	_refresh_hand()

func _refresh_row(container: HBoxContainer, row: Array) -> void:
	var labels: Array[Node] = container.get_children()
	for i: int in range(row.size()):
		if i >= labels.size():
			break
		var lbl: Label = labels[i] as Label
		if lbl == null:
			continue
		var card: TCGCardInstance = row[i] as TCGCardInstance
		if card == null:
			lbl.text = "[Empty]"
		else:
			var state_names: Array[String] = ["Sleep", "Awaken", "Active"]
			var state_str: String = state_names[card.creature_state] if card.creature_state < state_names.size() else "?"
			lbl.text = "%s\nHP:%d/%d ATK:%d\nShd:%d %s" % [
				card.definition.card_name, card.current_hp, card.max_hp,
				card.get_effective_attack(), card.get_effective_shield(), state_str
			]

func _refresh_hand() -> void:
	for child: Node in _hand_container.get_children():
		child.queue_free()
	if match_manager == null or match_manager.board_state == null:
		return
	var hand: Array[TCGCardInstance] = match_manager.board_state.get_hand(true)
	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		var btn: Button = Button.new()
		var class_names: Array[String] = ["Icon", "Minion", "Gear", "Special"]
		var cls: String = class_names[card.definition.card_class] if card.definition.card_class < class_names.size() else "?"
		var cost_str: String = ""
		if card.definition.card_class == Constants.CardClass.ICON or card.definition.card_class == Constants.CardClass.MINION:
			cost_str = " [%d]" % card.get_spawn_cost()
		btn.text = "%s\n%s%s" % [card.definition.card_name, cls, cost_str]
		btn.custom_minimum_size = Vector2(100, 50)
		var captured_i: int = i
		btn.pressed.connect(func() -> void: _on_hand_card_pressed(captured_i))
		_hand_container.add_child(btn)

# ---------------------------------------------------------------------------
# Battle log
# ---------------------------------------------------------------------------

func _add_log(msg: String) -> void:
	_log_lines.append(msg)
	if _log_lines.size() > MAX_LOG_LINES:
		_log_lines = _log_lines.slice(_log_lines.size() - MAX_LOG_LINES)
	_battle_log.text = "\n".join(_log_lines)
	# Auto-scroll to bottom
	_battle_log.scroll_to_line(_battle_log.get_line_count() - 1)
