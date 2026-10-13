## Pre-match editor for the match-scoped Icons TCG rules resource.
class_name TCGMatchSettingsDialog
extends Control

signal rules_applied(rules: TCGMatchRules)
signal canceled
signal close_requested

var _rules: TCGMatchRules = null
var _fields: Dictionary = {}
var _bool_fields: Dictionary = {}
var _draw_mode: OptionButton = null
var _status: Label = null
var _allow_save_to_core: bool = false
var _dialog: StyledConfirmDialog = null
var _content: VBoxContainer = null

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(source: TCGMatchRules, allow_save_to_core: bool = false) -> void:
	_rules = (source if source != null else TCGMatchRules.standard()).validated_copy()
	_allow_save_to_core = allow_save_to_core
	_dialog = StyledConfirmDialog.new()
	add_child(_dialog)
	_dialog.setup("MATCH RULES", "Tune the rules applied equally to both seats.", "USE RULES", "CANCEL")
	_dialog.set_confirm_destructive(false)
	_dialog.confirmed.connect(_on_confirmed)
	_dialog.canceled.connect(func() -> void: canceled.emit())
	_build_ui()
	_dialog.set_custom_content(_content)
	_dialog.popup()


func _build_ui() -> void:
	_content = VBoxContainer.new()
	_content.custom_minimum_size = Vector2(680, 610)
	_content.add_theme_constant_override("separation", 10)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(680, 610)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content.add_child(scroll)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)

	var note := Label.new()
	note.text = "These rules apply equally to both seats. Matches have no turn limit. Failed draws cost %d player HP directly, bypassing shield. Percentages restore that share of a creature's maximum at its owner's upkeep; amounts round up." % Constants.DECKOUT_DAMAGE
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	column.add_child(grid)

	_add_label(grid, "Draw rule")
	_draw_mode = ThemedDropdown.make(&"tcg_menu")
	_draw_mode.add_item("Fixed cards per turn", TCGMatchRules.DrawMode.FIXED_PER_TURN)
	_draw_mode.add_item("Refill to hand limit", TCGMatchRules.DrawMode.REFILL_TO_HAND_LIMIT)
	_draw_mode.select(int(_rules.draw_mode))
	_draw_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(_draw_mode)

	_add_int_field(grid, &"cards_drawn_per_turn", "Cards drawn per turn", _rules.cards_drawn_per_turn, 0, 20)
	_add_int_field(grid, &"cards_per_paid_draw", "Cards per paid draw (0 disables)", _rules.cards_per_paid_draw, 0, 20)
	_add_int_field(grid, &"paid_draw_sp_cost", "First paid draw SP cost (+1 each draw)", _rules.paid_draw_sp_cost, 0, 99)
	_add_int_field(grid, &"max_hand_size", "Maximum hand size", _rules.max_hand_size, 1, 30)
	_add_int_field(grid, &"opening_hand_size", "Opening hand size", _rules.opening_hand_size, 0, 30)
	_add_int_field(grid, &"starting_player_hp", "Starting player HP", _rules.starting_player_hp, 1, 999)
	_add_int_field(grid, &"starting_player_shield", "Starting player SHD", _rules.starting_player_shield, 0, 999)
	_add_int_field(grid, &"spawn_points_per_turn", "SP gained per turn", _rules.spawn_points_per_turn, 0, 99)
	_add_bool_field(grid, &"icons_targetable_while_spawning", "Icons targetable while spawning",
		_rules.icons_targetable_while_spawning)
	_add_bool_field(grid, &"minions_targetable_while_spawning", "Minions targetable while spawning",
		_rules.minions_targetable_while_spawning)

	_add_percent_field(grid, &"attack_hp_regen_rate", "ATK stance HP regen", _rules.attack_hp_regen_rate)
	_add_percent_field(grid, &"defense_hp_regen_rate", "DEF stance HP regen", _rules.defense_hp_regen_rate)
	_add_percent_field(grid, &"attack_shield_regen_rate", "ATK stance SHD regen", _rules.attack_shield_regen_rate)
	_add_percent_field(grid, &"defense_shield_regen_rate", "DEF stance SHD regen", _rules.defense_shield_regen_rate)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color(0.72, 0.82, 0.72))
	column.add_child(_status)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 12)
	column.add_child(actions)
	var reset_btn := _make_action_button("RESET STANDARD")
	reset_btn.pressed.connect(func() -> void: _on_custom_action(&"reset"))
	actions.add_child(reset_btn)
	if _allow_save_to_core:
		var save_btn := _make_action_button("SAVE AS CORE DEFAULT")
		save_btn.pressed.connect(func() -> void: _on_custom_action(&"save_core"))
		actions.add_child(save_btn)

func _make_action_button(text_value: String) -> Button:
	var button := Button.new()
	button.text = text_value
	MenuStyle.style_menu_button(button, 16, 220, 40)
	return button


func _add_label(parent: GridContainer, text_value: String) -> void:
	var label := Label.new()
	label.text = text_value
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)


func _add_int_field(parent: GridContainer, key: StringName, label: String, value: int,
		minimum: int, maximum: int) -> void:
	_add_label(parent, label)
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = 1
	field.value = value
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(field)
	_fields[key] = field


func _add_percent_field(parent: GridContainer, key: StringName, label: String, rate: float) -> void:
	_add_label(parent, label)
	var field := SpinBox.new()
	field.min_value = 0
	field.max_value = 400
	field.step = 5
	field.suffix = "%"
	field.value = rate * 100.0
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(field)
	_fields[key] = field


func _add_bool_field(parent: GridContainer, key: StringName, label: String, value: bool) -> void:
	_add_label(parent, label)
	var field := CheckBox.new()
	field.text = "TARGETABLE"
	field.button_pressed = value
	field.tooltip_text = "Allow enemies to target this class before it wakes."
	parent.add_child(field)
	_bool_fields[key] = field


func _read_ui() -> TCGMatchRules:
	var edited := _rules.duplicate(true) as TCGMatchRules
	edited.draw_mode = _draw_mode.get_selected_id() as TCGMatchRules.DrawMode
	for key: StringName in _fields:
		var value: float = (_fields[key] as SpinBox).value
		if String(key).ends_with("_rate"):
			edited.set(key, value / 100.0)
		else:
			edited.set(key, int(value))
	for key: StringName in _bool_fields:
		edited.set(key, (_bool_fields[key] as CheckBox).button_pressed)
	return edited.validated_copy()


func _load_ui(source: TCGMatchRules) -> void:
	_rules = source.validated_copy()
	_draw_mode.select(int(_rules.draw_mode))
	for key: StringName in _fields:
		var value: float = float(_rules.get(key))
		(_fields[key] as SpinBox).value = value * 100.0 if String(key).ends_with("_rate") else value
	for key: StringName in _bool_fields:
		(_bool_fields[key] as CheckBox).button_pressed = bool(_rules.get(key))


func _on_confirmed() -> void:
	_rules = _read_ui()
	rules_applied.emit(_rules)
	queue_free()


func _on_custom_action(action: StringName) -> void:
	match action:
		&"reset":
			_load_ui(TCGMatchRules.standard())
			_status.text = "Restored the current core default."
		&"save_core":
			var edited := _read_ui()
			var err: int = ResourceSaver.save(edited, TCGMatchRules.CORE_DEFAULT_PATH)
			if err == OK:
				_rules = edited
				_status.text = "Saved as the core default for Campaign and new matches."
			else:
				_status.text = "Could not save the core default (error %d)." % err
				push_warning("Match Rules: save to core failed (error %d)" % err)
