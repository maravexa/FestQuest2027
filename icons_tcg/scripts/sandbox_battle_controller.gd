## SandboxBattleController — extends CardBattleController with debug tools.
## Ctrl+Left-click opens debug menus. AI toggle lets player control both sides.
## All quickplay behavior is inherited; sandbox only adds debug overlays.
extends "res://icons_tcg/scripts/card_battle_controller.gd"
class_name SandboxBattleController

# ---------------------------------------------------------------------------
# Sandbox state
# ---------------------------------------------------------------------------

var ai_enabled: bool = true
var debug_menu_open: bool = false

var _debug_spawn_menu: Control = null
var _debug_creature_editor: Control = null
var _ai_toggle_button: Button = null
var _bg_catcher: ColorRect = null

# ---------------------------------------------------------------------------
# Setup — adds debug UI on top of normal quickplay layout
# ---------------------------------------------------------------------------

func _ready() -> void:
	super._ready()
	_setup_ai_toggle()
	_setup_bg_catcher()
	_setup_debug_spawn_menu()
	_setup_debug_creature_editor()

func _setup_ai_toggle() -> void:
	_ai_toggle_button = Button.new()
	_ai_toggle_button.text = "AI: ON"
	_ai_toggle_button.toggle_mode = true
	_ai_toggle_button.button_pressed = true
	_ai_toggle_button.custom_minimum_size = Vector2(80, 0)
	_ai_toggle_button.toggled.connect(_on_ai_toggled)
	# Insert after hand toggle (index 0) in the bottom bar's hbox
	var hbox: HBoxContainer = _bottom_bar.get_child(0) as HBoxContainer
	if hbox != null:
		hbox.add_child(_ai_toggle_button)
		hbox.move_child(_ai_toggle_button, 1)

func _setup_debug_spawn_menu() -> void:
	_debug_spawn_menu = _DebugSpawnMenu.new()
	_debug_spawn_menu.visible = false
	_debug_spawn_menu.creature_spawn_requested.connect(_on_debug_spawn_requested)
	_debug_spawn_menu.closed.connect(_close_debug_menus)
	add_child(_debug_spawn_menu)

func _setup_debug_creature_editor() -> void:
	_debug_creature_editor = _DebugCreatureEditor.new()
	_debug_creature_editor.visible = false
	_debug_creature_editor.creature_edited.connect(_on_creature_edited)
	_debug_creature_editor.creature_destroyed.connect(_on_creature_destroyed)
	_debug_creature_editor.closed.connect(_close_debug_menus)
	add_child(_debug_creature_editor)

func _setup_bg_catcher() -> void:
	_bg_catcher = ColorRect.new()
	_bg_catcher.color = Color(0, 0, 0, 0.3)
	_bg_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_catcher.visible = false
	_bg_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_bg_catcher.gui_input.connect(_on_bg_catcher_input)
	add_child(_bg_catcher)

# ---------------------------------------------------------------------------
# Ctrl+Click interception
# ---------------------------------------------------------------------------

func _on_board_slot_clicked(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if Input.is_key_pressed(KEY_CTRL):
		_open_debug_menu_for_slot(slot_index, is_front_row, is_player)
		return
	super._on_board_slot_clicked(slot_index, is_front_row, is_player)

func _open_debug_menu_for_slot(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
	if creature == null:
		_show_debug_spawn_menu(slot_index, is_front_row, is_player)
	else:
		_show_debug_creature_editor(creature)

func _show_debug_spawn_menu(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	debug_menu_open = true
	_bg_catcher.visible = true
	_debug_spawn_menu.open_for_slot(slot_index, is_front_row, is_player)

func _show_debug_creature_editor(creature: TCGCardInstance) -> void:
	debug_menu_open = true
	_bg_catcher.visible = true
	_debug_creature_editor.open_for_creature(creature)

func _on_bg_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var popup: Control = null
		if _debug_spawn_menu.visible:
			popup = _debug_spawn_menu
		elif _debug_creature_editor.visible:
			popup = _debug_creature_editor
		if popup == null or not popup.get_global_rect().has_point(event.global_position):
			_close_debug_menus()
			accept_event()

func _close_debug_menus() -> void:
	debug_menu_open = false
	_bg_catcher.visible = false
	_debug_spawn_menu.visible = false
	_debug_creature_editor.visible = false

# ---------------------------------------------------------------------------
# Debug spawn handling
# ---------------------------------------------------------------------------

func _on_debug_spawn_requested(card_def: CardDefinition, slot: int, is_front: bool, is_player: bool) -> void:
	var instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, is_player)
	instance.creature_state = Constants.CreatureState.ACTIVE
	instance.turns_until_active = 0

	var row: Constants.BoardRow = Constants.BoardRow.FRONT if is_front else Constants.BoardRow.BACK
	var placed: bool = match_manager.board_state.place_creature(instance, row, slot, is_player)
	if not placed:
		_combat_log.add_event("DEBUG: Cannot spawn there — slot occupied or invalid", "warning")
		return

	_game_board.refresh_full_board()
	_combat_log.add_event("DEBUG: Spawned %s at %s row slot %d" % [
		card_def.card_name, "front" if is_front else "back", slot], "warning")
	_close_debug_menus()

# ---------------------------------------------------------------------------
# Debug creature editor handling
# ---------------------------------------------------------------------------

func _on_creature_edited() -> void:
	_game_board.refresh_full_board()
	_close_debug_menus()

func _on_creature_destroyed(creature: TCGCardInstance) -> void:
	match_manager.board_state.move_to_graveyard(creature)
	_game_board.refresh_full_board()
	_combat_log.add_event("DEBUG: Destroyed %s" % creature.definition.card_name, "warning")
	_close_debug_menus()

# ---------------------------------------------------------------------------
# AI toggle
# ---------------------------------------------------------------------------

func _on_ai_toggled(enabled: bool) -> void:
	ai_enabled = enabled
	_ai_toggle_button.text = "AI: ON" if enabled else "AI: OFF"
	_combat_log.add_event("DEBUG: AI %s" % ("enabled" if enabled else "disabled"), "warning")

# ---------------------------------------------------------------------------
# Inner class: Debug Spawn Menu
# ---------------------------------------------------------------------------

class _DebugSpawnMenu extends PanelContainer:
	signal creature_spawn_requested(card_def: CardDefinition, slot: int, is_front: bool, is_player: bool)
	signal closed

	var _target_slot: int = -1
	var _target_is_front: bool = true
	var _target_is_player: bool = true
	var _current_filter: int = -1  # -1 = all guilds
	var _card_list: VBoxContainer = null
	var _scroll: ScrollContainer = null
	var _tab_bar: HBoxContainer = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_debug_style()
		_build_layout()

	func _apply_debug_style() -> void:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.133, 0.133, 0.133, 0.9)
		style.border_color = Color(0.8, 0.6, 0.0, 0.8)
		style.border_width_left = 2
		style.border_width_right = 2
		style.border_width_top = 2
		style.border_width_bottom = 2
		style.corner_radius_top_left = 6
		style.corner_radius_top_right = 6
		style.corner_radius_bottom_left = 6
		style.corner_radius_bottom_right = 6
		style.content_margin_top = 10
		style.content_margin_bottom = 10
		style.content_margin_left = 12
		style.content_margin_right = 12
		add_theme_stylebox_override("panel", style)

	func _build_layout() -> void:
		set_anchors_preset(Control.PRESET_CENTER)
		# Size will be set at open time based on viewport

		var vbox := VBoxContainer.new()
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vbox.add_theme_constant_override("separation", 6)
		add_child(vbox)

		# Title
		var title := Label.new()
		title.text = "Debug Spawn Menu"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 14)
		title.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0))
		vbox.add_child(title)

		# Guild filter tabs
		_tab_bar = HBoxContainer.new()
		_tab_bar.add_theme_constant_override("separation", 4)
		vbox.add_child(_tab_bar)
		_setup_guild_tabs()

		# Scrollable card list
		_scroll = ScrollContainer.new()
		_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		vbox.add_child(_scroll)

		_card_list = VBoxContainer.new()
		_card_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_card_list.add_theme_constant_override("separation", 4)
		_scroll.add_child(_card_list)

		# Close button
		var close_btn := Button.new()
		close_btn.text = "Close"
		close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		close_btn.pressed.connect(func() -> void: closed.emit())
		vbox.add_child(close_btn)

	func _setup_guild_tabs() -> void:
		# Clear existing
		for child: Node in _tab_bar.get_children():
			child.queue_free()

		var all_tab := Button.new()
		all_tab.text = "All"
		all_tab.add_theme_font_size_override("font_size", 11)
		all_tab.pressed.connect(func() -> void: _set_filter(-1))
		_tab_bar.add_child(all_tab)

		for guild: int in Constants.GuildFaction.values():
			var tab := Button.new()
			tab.text = Constants.GUILD_DISPLAY_NAMES.get(guild, "?")
			tab.add_theme_font_size_override("font_size", 11)
			var guild_color: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
			tab.add_theme_color_override("font_color", guild_color)
			var captured_guild: int = guild
			tab.pressed.connect(func() -> void: _set_filter(captured_guild))
			_tab_bar.add_child(tab)

	func _set_filter(guild: int) -> void:
		_current_filter = guild
		_populate_card_list()

	func open_for_slot(slot_index: int, is_front_row: bool, is_player: bool) -> void:
		_target_slot = slot_index
		_target_is_front = is_front_row
		_target_is_player = is_player
		_current_filter = -1

		# Size: 60% width, 70% height of viewport, centered
		var vp_size: Vector2 = get_viewport_rect().size
		custom_minimum_size = Vector2(vp_size.x * 0.6, vp_size.y * 0.7)
		size = custom_minimum_size
		position = (vp_size - size) * 0.5

		_populate_card_list()
		visible = true

	func _populate_card_list() -> void:
		for child: Node in _card_list.get_children():
			child.queue_free()

		var all_cards: Array[CardDefinition] = CardDatabase.get_all_cards()
		if _current_filter >= 0:
			var filtered: Array[CardDefinition] = []
			for c: CardDefinition in all_cards:
				if c.faction == _current_filter:
					filtered.append(c)
			all_cards = filtered

		# Sort by card_class
		all_cards.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool:
			return a.card_class < b.card_class)

		var current_class: int = -1
		var flow: HFlowContainer = null
		for card_def: CardDefinition in all_cards:
			if card_def.card_class != current_class:
				current_class = card_def.card_class
				_add_section_header(Constants.CardClass.keys()[current_class])
				flow = HFlowContainer.new()
				flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				flow.add_theme_constant_override("h_separation", 4)
				flow.add_theme_constant_override("v_separation", 4)
				_card_list.add_child(flow)
			_add_card_button(card_def, flow)

	func _add_section_header(text: String) -> void:
		var label := Label.new()
		label.text = text
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		_card_list.add_child(label)

	func _add_card_button(card_def: CardDefinition, container: HFlowContainer) -> void:
		var button := Button.new()
		button.text = card_def.card_name
		button.add_theme_font_size_override("font_size", 11)
		button.custom_minimum_size = Vector2(120, 28)
		var guild_color: Color = Constants.GUILD_FILL_COLORS.get(card_def.faction, Color.GRAY)
		button.add_theme_color_override("font_color", guild_color)
		button.pressed.connect(func() -> void: _on_card_selected(card_def))
		container.add_child(button)

	func _on_card_selected(card_def: CardDefinition) -> void:
		creature_spawn_requested.emit(card_def, _target_slot, _target_is_front, _target_is_player)

# ---------------------------------------------------------------------------
# Inner class: Debug Creature Editor
# ---------------------------------------------------------------------------

class _DebugCreatureEditor extends PanelContainer:
	signal creature_edited
	signal creature_destroyed(creature: TCGCardInstance)
	signal closed

	var _target_creature: TCGCardInstance = null

	var _title_label: Label = null
	var _hp_input: SpinBox = null
	var _max_hp_input: SpinBox = null
	var _attack_input: SpinBox = null
	var _defense_input: SpinBox = null
	var _speed_input: SpinBox = null
	var _shield_input: SpinBox = null
	var _stance_dropdown: OptionButton = null
	var _state_dropdown: OptionButton = null
	var _living_type_dropdown: OptionButton = null
	var _stunned_check: CheckBox = null
	var _frozen_check: CheckBox = null
	var _element_inputs: Dictionary = {}  # ElementType -> SpinBox

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_debug_style()
		_build_layout()

	func _apply_debug_style() -> void:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.133, 0.133, 0.133, 0.9)
		style.border_color = Color(0.8, 0.6, 0.0, 0.8)
		style.border_width_left = 2
		style.border_width_right = 2
		style.border_width_top = 2
		style.border_width_bottom = 2
		style.corner_radius_top_left = 6
		style.corner_radius_top_right = 6
		style.corner_radius_bottom_left = 6
		style.corner_radius_bottom_right = 6
		style.content_margin_top = 10
		style.content_margin_bottom = 10
		style.content_margin_left = 12
		style.content_margin_right = 12
		add_theme_stylebox_override("panel", style)

	func _build_layout() -> void:
		set_anchors_preset(Control.PRESET_CENTER)
		custom_minimum_size = Vector2(360, 480)

		var vbox := VBoxContainer.new()
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_theme_constant_override("separation", 6)
		add_child(vbox)

		# Title
		_title_label = Label.new()
		_title_label.text = "Debug Creature Editor"
		_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_label.add_theme_font_size_override("font_size", 14)
		_title_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0))
		vbox.add_child(_title_label)

		# Stats section
		var stats_label := Label.new()
		stats_label.text = "Stats"
		stats_label.add_theme_font_size_override("font_size", 12)
		stats_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		vbox.add_child(stats_label)

		var stats_grid := GridContainer.new()
		stats_grid.columns = 4
		stats_grid.add_theme_constant_override("h_separation", 8)
		stats_grid.add_theme_constant_override("v_separation", 4)
		vbox.add_child(stats_grid)

		_hp_input = _add_stat_row(stats_grid, "HP:")
		_max_hp_input = _add_stat_row(stats_grid, "Max HP:")
		_attack_input = _add_stat_row(stats_grid, "Attack:")
		_defense_input = _add_stat_row(stats_grid, "Defense:")
		_speed_input = _add_stat_row(stats_grid, "Speed:")
		_shield_input = _add_stat_row(stats_grid, "Shield:")

		# Dropdowns section
		var state_label := Label.new()
		state_label.text = "State"
		state_label.add_theme_font_size_override("font_size", 12)
		state_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		vbox.add_child(state_label)

		var drop_grid := GridContainer.new()
		drop_grid.columns = 2
		drop_grid.add_theme_constant_override("h_separation", 8)
		drop_grid.add_theme_constant_override("v_separation", 4)
		vbox.add_child(drop_grid)

		# Stance dropdown
		var stance_lbl := Label.new()
		stance_lbl.text = "Stance:"
		stance_lbl.add_theme_font_size_override("font_size", 11)
		stance_lbl.add_theme_color_override("font_color", Color.WHITE)
		drop_grid.add_child(stance_lbl)
		_stance_dropdown = OptionButton.new()
		_stance_dropdown.add_item("ATTACK", 0)
		_stance_dropdown.add_item("DEFENSE", 1)
		_stance_dropdown.add_theme_font_size_override("font_size", 11)
		drop_grid.add_child(_stance_dropdown)

		# State dropdown
		var st_lbl := Label.new()
		st_lbl.text = "State:"
		st_lbl.add_theme_font_size_override("font_size", 11)
		st_lbl.add_theme_color_override("font_color", Color.WHITE)
		drop_grid.add_child(st_lbl)
		_state_dropdown = OptionButton.new()
		_state_dropdown.add_item("SLEEPING", 0)
		_state_dropdown.add_item("AWAKENING", 1)
		_state_dropdown.add_item("ACTIVE", 2)
		_state_dropdown.add_theme_font_size_override("font_size", 11)
		drop_grid.add_child(_state_dropdown)

		# Living type dropdown
		var lt_lbl := Label.new()
		lt_lbl.text = "Living Type:"
		lt_lbl.add_theme_font_size_override("font_size", 11)
		lt_lbl.add_theme_color_override("font_color", Color.WHITE)
		drop_grid.add_child(lt_lbl)
		_living_type_dropdown = OptionButton.new()
		_living_type_dropdown.add_item("LIVING", 0)
		_living_type_dropdown.add_item("UNDEAD", 1)
		_living_type_dropdown.add_item("MECH", 2)
		_living_type_dropdown.add_theme_font_size_override("font_size", 11)
		drop_grid.add_child(_living_type_dropdown)

		# Status checkboxes
		var status_hbox := HBoxContainer.new()
		status_hbox.add_theme_constant_override("separation", 12)
		vbox.add_child(status_hbox)

		_stunned_check = CheckBox.new()
		_stunned_check.text = "Stunned"
		_stunned_check.add_theme_font_size_override("font_size", 11)
		_stunned_check.add_theme_color_override("font_color", Color.WHITE)
		status_hbox.add_child(_stunned_check)

		_frozen_check = CheckBox.new()
		_frozen_check.text = "Frozen"
		_frozen_check.add_theme_font_size_override("font_size", 11)
		_frozen_check.add_theme_color_override("font_color", Color.WHITE)
		status_hbox.add_child(_frozen_check)

		# Element stacks section
		var elem_label := Label.new()
		elem_label.text = "Element Stacks"
		elem_label.add_theme_font_size_override("font_size", 12)
		elem_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		vbox.add_child(elem_label)

		var elem_grid := GridContainer.new()
		elem_grid.columns = 6  # 3 pairs of label+spinbox
		elem_grid.add_theme_constant_override("h_separation", 6)
		elem_grid.add_theme_constant_override("v_separation", 4)
		vbox.add_child(elem_grid)

		var elem_names: Array[String] = ["Fire", "Storm", "Frost", "Poison", "Hex", "Skewer"]
		for i: int in range(Constants.STACKING_ELEMENTS.size()):
			var element: Constants.ElementType = Constants.STACKING_ELEMENTS[i]
			var e_lbl := Label.new()
			e_lbl.text = elem_names[i] + ":"
			e_lbl.add_theme_font_size_override("font_size", 10)
			var e_color: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
			e_lbl.add_theme_color_override("font_color", e_color)
			elem_grid.add_child(e_lbl)

			var spin := SpinBox.new()
			spin.min_value = 0
			spin.max_value = 99
			spin.step = 1
			spin.custom_minimum_size = Vector2(60, 0)
			spin.add_theme_font_size_override("font_size", 10)
			elem_grid.add_child(spin)
			_element_inputs[element] = spin

		# Action buttons
		var btn_hbox := HBoxContainer.new()
		btn_hbox.add_theme_constant_override("separation", 8)
		btn_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		vbox.add_child(btn_hbox)

		var apply_btn := Button.new()
		apply_btn.text = "Apply"
		apply_btn.custom_minimum_size = Vector2(80, 32)
		apply_btn.pressed.connect(_on_apply_pressed)
		btn_hbox.add_child(apply_btn)

		var cancel_btn := Button.new()
		cancel_btn.text = "Cancel"
		cancel_btn.custom_minimum_size = Vector2(80, 32)
		cancel_btn.pressed.connect(func() -> void: closed.emit())
		btn_hbox.add_child(cancel_btn)

		var destroy_btn := Button.new()
		destroy_btn.text = "Destroy"
		destroy_btn.custom_minimum_size = Vector2(80, 32)
		destroy_btn.add_theme_color_override("font_color", Color(0.8, 0.2, 0.2))
		destroy_btn.pressed.connect(_on_destroy_pressed)
		btn_hbox.add_child(destroy_btn)

	func _add_stat_row(grid: GridContainer, label_text: String) -> SpinBox:
		var lbl := Label.new()
		lbl.text = label_text
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", Color.WHITE)
		grid.add_child(lbl)

		var spin := SpinBox.new()
		spin.min_value = -99
		spin.max_value = 999
		spin.step = 1
		spin.custom_minimum_size = Vector2(70, 0)
		spin.add_theme_font_size_override("font_size", 11)
		grid.add_child(spin)
		return spin

	func open_for_creature(creature: TCGCardInstance) -> void:
		_target_creature = creature
		_populate_fields()

		var vp_size: Vector2 = get_viewport_rect().size
		size = custom_minimum_size
		position = (vp_size - size) * 0.5

		visible = true

	func _populate_fields() -> void:
		var side: String = "Player" if _target_creature.controller_is_player else "Opponent"
		_title_label.text = "%s (%s)" % [_target_creature.definition.card_name, side]

		_hp_input.value = _target_creature.current_hp
		_max_hp_input.value = _target_creature.max_hp
		_attack_input.value = _target_creature.current_attack
		_defense_input.value = _target_creature.current_defense
		_speed_input.value = _target_creature.current_speed
		_shield_input.value = _target_creature.current_shield

		_stance_dropdown.selected = _target_creature.stance
		_state_dropdown.selected = _target_creature.creature_state
		_living_type_dropdown.selected = _target_creature.definition.living_type

		_stunned_check.button_pressed = _target_creature.is_stunned
		_frozen_check.button_pressed = _target_creature.is_frozen

		for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
			var spin: SpinBox = _element_inputs.get(element)
			if spin != null:
				spin.value = _target_creature.element_stacks.get(element, 0)

	func _on_apply_pressed() -> void:
		if _target_creature == null:
			return

		_target_creature.current_hp = int(_hp_input.value)
		_target_creature.max_hp = int(_max_hp_input.value)
		_target_creature.current_attack = int(_attack_input.value)
		_target_creature.current_defense = int(_defense_input.value)
		_target_creature.current_speed = int(_speed_input.value)
		_target_creature.current_shield = int(_shield_input.value)

		_target_creature.stance = _stance_dropdown.selected as Constants.Stance
		_target_creature.creature_state = _state_dropdown.selected as Constants.CreatureState
		if _state_dropdown.selected == Constants.CreatureState.ACTIVE:
			_target_creature.turns_until_active = 0
		elif _state_dropdown.selected == Constants.CreatureState.AWAKENING:
			_target_creature.turns_until_active = 1
		elif _state_dropdown.selected == Constants.CreatureState.SLEEPING:
			_target_creature.turns_until_active = 2

		_target_creature.is_stunned = _stunned_check.button_pressed
		_target_creature.is_frozen = _frozen_check.button_pressed

		for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
			var spin: SpinBox = _element_inputs.get(element)
			if spin != null:
				var val: int = int(spin.value)
				if val > 0:
					_target_creature.element_stacks[element] = val
				else:
					_target_creature.element_stacks.erase(element)

		creature_edited.emit()

	func _on_destroy_pressed() -> void:
		if _target_creature == null:
			return
		creature_destroyed.emit(_target_creature)
