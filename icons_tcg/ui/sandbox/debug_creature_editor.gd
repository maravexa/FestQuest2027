## DebugCreatureEditor — sandbox popup for live-editing a creature already on the board: base
## stats, stance / state / living type, status flags, element stacks, stance-ability modifiers
## and keywords, and the passive-ability keyword. Apply writes everything back to the target
## TCGCardInstance (creature_edited); Destroy emits creature_destroyed for the controller to
## resolve.
class_name DebugCreatureEditor
extends PanelContainer

signal creature_edited
signal creature_destroyed(creature: TCGCardInstance)
signal closed

var _target_creature: TCGCardInstance = null

# Base stats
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

# Keywords display (read-only)
var _keywords_display: Label = null

# Stance ability modifiers
var _atk_hp_spin: SpinBox = null
var _atk_d_spin: SpinBox = null
var _atk_s_spin: SpinBox = null
var _atk_t_spin: SpinBox = null
var _def_hp_spin: SpinBox = null
var _def_d_spin: SpinBox = null
var _def_s_spin: SpinBox = null
var _def_t_spin: SpinBox = null

# Attack type dropdowns per stance
var _atk_type_dropdown: OptionButton = null
var _def_type_dropdown: OptionButton = null

# Keyword dropdowns and lists for stance abilities
var _atk_keyword_dropdown: OptionButton = null
var _def_keyword_dropdown: OptionButton = null
var _atk_keyword_list: Label = null
var _def_keyword_list: Label = null

# Passive ability
var _passive_keyword_dropdown: OptionButton = null

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_debug_style()
	_build_layout()

func _apply_debug_style() -> void:
	MenuStyle.apply_popup_panel(self)

func _build_layout() -> void:
	set_anchors_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(420, 0)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(vbox)

	# Title
	_title_label = Label.new()
	_title_label.text = "Debug Creature Editor"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 14)
	_title_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0))
	vbox.add_child(_title_label)

	_build_base_stats_section(vbox)
	_build_element_stacks_section(vbox)
	_build_keywords_display_section(vbox)
	_build_stance_abilities_section(vbox)
	_build_passive_ability_section(vbox)
	_build_button_row(vbox)

	_setup_keyword_dropdowns()

func _build_base_stats_section(vbox: VBoxContainer) -> void:
	var stats_label := Label.new()
	stats_label.text = "BASE STATS"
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

	var drop_grid := GridContainer.new()
	drop_grid.columns = 2
	drop_grid.add_theme_constant_override("h_separation", 8)
	drop_grid.add_theme_constant_override("v_separation", 4)
	vbox.add_child(drop_grid)

	var stance_lbl := Label.new()
	stance_lbl.text = "Stance:"
	stance_lbl.add_theme_font_size_override("font_size", 11)
	stance_lbl.add_theme_color_override("font_color", Color.WHITE)
	drop_grid.add_child(stance_lbl)
	_stance_dropdown = ThemedDropdown.make(&"tcg_menu")
	_stance_dropdown.add_item("ATTACK", 0)
	_stance_dropdown.add_item("DEFENSE", 1)
	_stance_dropdown.add_theme_font_size_override("font_size", 11)
	drop_grid.add_child(_stance_dropdown)

	var st_lbl := Label.new()
	st_lbl.text = "State:"
	st_lbl.add_theme_font_size_override("font_size", 11)
	st_lbl.add_theme_color_override("font_color", Color.WHITE)
	drop_grid.add_child(st_lbl)
	_state_dropdown = ThemedDropdown.make(&"tcg_menu")
	_state_dropdown.add_item("SLEEPING", 0)
	_state_dropdown.add_item("AWAKENING", 1)
	_state_dropdown.add_item("ACTIVE", 2)
	_state_dropdown.add_theme_font_size_override("font_size", 11)
	drop_grid.add_child(_state_dropdown)

	var lt_lbl := Label.new()
	lt_lbl.text = "Living Type:"
	lt_lbl.add_theme_font_size_override("font_size", 11)
	lt_lbl.add_theme_color_override("font_color", Color.WHITE)
	drop_grid.add_child(lt_lbl)
	_living_type_dropdown = ThemedDropdown.make(&"tcg_menu")
	_living_type_dropdown.add_item("LIVING", 0)
	_living_type_dropdown.add_item("UNDEAD", 1)
	_living_type_dropdown.add_item("MECH", 2)
	_living_type_dropdown.add_theme_font_size_override("font_size", 11)
	drop_grid.add_child(_living_type_dropdown)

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

func _build_element_stacks_section(vbox: VBoxContainer) -> void:
	var elem_label := Label.new()
	elem_label.text = "ELEMENT STACKS"
	elem_label.add_theme_font_size_override("font_size", 12)
	elem_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
	vbox.add_child(elem_label)

	var elem_grid := GridContainer.new()
	elem_grid.columns = 6  # 3 pairs of label+spinbox
	elem_grid.add_theme_constant_override("h_separation", 6)
	elem_grid.add_theme_constant_override("v_separation", 4)
	vbox.add_child(elem_grid)

	var elem_names: Array[String] = ["Fire", "Storm", "Frost", "Poison", "Hex", "Shred", "Sanguine"]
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

func _build_keywords_display_section(vbox: VBoxContainer) -> void:
	var hdr := Label.new()
	hdr.text = "KEYWORDS"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
	vbox.add_child(hdr)

	_keywords_display = Label.new()
	_keywords_display.text = "(none)"
	_keywords_display.add_theme_font_size_override("font_size", 11)
	_keywords_display.add_theme_color_override("font_color", Color.WHITE)
	_keywords_display.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_keywords_display)

func _build_stance_abilities_section(vbox: VBoxContainer) -> void:
	var hdr := Label.new()
	hdr.text = "STANCE ABILITIES"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
	vbox.add_child(hdr)

	# Column headers row
	var col_headers := HBoxContainer.new()
	col_headers.add_theme_constant_override("separation", 4)
	vbox.add_child(col_headers)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(80, 0)
	col_headers.add_child(spacer)

	var hp_hdr := Label.new()
	hp_hdr.text = "HP"
	hp_hdr.custom_minimum_size = Vector2(60, 0)
	hp_hdr.add_theme_font_size_override("font_size", 11)
	hp_hdr.add_theme_color_override("font_color", Constants.STAT_COLORS.hp)
	col_headers.add_child(hp_hdr)

	var d_hdr := Label.new()
	d_hdr.text = "D"
	d_hdr.custom_minimum_size = Vector2(60, 0)
	d_hdr.add_theme_font_size_override("font_size", 11)
	d_hdr.add_theme_color_override("font_color", Constants.STAT_COLORS.dmg)
	col_headers.add_child(d_hdr)

	var s_hdr := Label.new()
	s_hdr.text = "S"
	s_hdr.custom_minimum_size = Vector2(60, 0)
	s_hdr.add_theme_font_size_override("font_size", 11)
	s_hdr.add_theme_color_override("font_color", Constants.STAT_COLORS.shd)
	col_headers.add_child(s_hdr)

	var t_hdr := Label.new()
	t_hdr.text = "T"
	t_hdr.custom_minimum_size = Vector2(60, 0)
	t_hdr.add_theme_font_size_override("font_size", 11)
	t_hdr.add_theme_color_override("font_color", Constants.STAT_COLORS.spd)
	col_headers.add_child(t_hdr)

	var type_hdr := Label.new()
	type_hdr.text = "Type"
	type_hdr.custom_minimum_size = Vector2(80, 0)
	type_hdr.add_theme_font_size_override("font_size", 11)
	type_hdr.add_theme_color_override("font_color", Color("#AAAAAA"))
	col_headers.add_child(type_hdr)

	# Attack row
	var atk_row := HBoxContainer.new()
	atk_row.add_theme_constant_override("separation", 4)
	vbox.add_child(atk_row)

	var atk_lbl := Label.new()
	atk_lbl.text = "Attack:"
	atk_lbl.custom_minimum_size = Vector2(80, 0)
	atk_lbl.add_theme_font_size_override("font_size", 11)
	atk_lbl.add_theme_color_override("font_color", Color.WHITE)
	atk_row.add_child(atk_lbl)

	_atk_hp_spin = _create_modifier_spin()
	_atk_d_spin = _create_modifier_spin()
	_atk_s_spin = _create_modifier_spin()
	_atk_t_spin = _create_modifier_spin()
	atk_row.add_child(_atk_hp_spin)
	atk_row.add_child(_atk_d_spin)
	atk_row.add_child(_atk_s_spin)
	atk_row.add_child(_atk_t_spin)

	_atk_type_dropdown = ThemedDropdown.make(&"tcg_menu")
	_atk_type_dropdown.custom_minimum_size = Vector2(80, 0)
	_atk_type_dropdown.add_theme_font_size_override("font_size", 11)
	atk_row.add_child(_atk_type_dropdown)

	# Defense row
	var def_row := HBoxContainer.new()
	def_row.add_theme_constant_override("separation", 4)
	vbox.add_child(def_row)

	var def_lbl := Label.new()
	def_lbl.text = "Defense:"
	def_lbl.custom_minimum_size = Vector2(80, 0)
	def_lbl.add_theme_font_size_override("font_size", 11)
	def_lbl.add_theme_color_override("font_color", Color.WHITE)
	def_row.add_child(def_lbl)

	_def_hp_spin = _create_modifier_spin()
	_def_d_spin = _create_modifier_spin()
	_def_s_spin = _create_modifier_spin()
	_def_t_spin = _create_modifier_spin()
	def_row.add_child(_def_hp_spin)
	def_row.add_child(_def_d_spin)
	def_row.add_child(_def_s_spin)
	def_row.add_child(_def_t_spin)

	_def_type_dropdown = ThemedDropdown.make(&"tcg_menu")
	_def_type_dropdown.custom_minimum_size = Vector2(80, 0)
	_def_type_dropdown.add_theme_font_size_override("font_size", 11)
	def_row.add_child(_def_type_dropdown)

	# ATK keyword row
	var atk_kw_section := VBoxContainer.new()
	atk_kw_section.add_theme_constant_override("separation", 2)
	vbox.add_child(atk_kw_section)

	var atk_kw_row := HBoxContainer.new()
	atk_kw_row.add_theme_constant_override("separation", 4)
	atk_kw_section.add_child(atk_kw_row)

	var atk_kw_lbl := Label.new()
	atk_kw_lbl.text = "ATK Keywords:"
	atk_kw_lbl.add_theme_font_size_override("font_size", 11)
	atk_kw_lbl.add_theme_color_override("font_color", Color.WHITE)
	atk_kw_row.add_child(atk_kw_lbl)

	_atk_keyword_dropdown = ThemedDropdown.make(&"tcg_menu")
	_atk_keyword_dropdown.add_theme_font_size_override("font_size", 11)
	_atk_keyword_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atk_kw_row.add_child(_atk_keyword_dropdown)

	var atk_add_btn := Button.new()
	atk_add_btn.text = "+"
	atk_add_btn.custom_minimum_size = Vector2(28, 0)
	atk_add_btn.add_theme_font_size_override("font_size", 11)
	atk_add_btn.pressed.connect(_on_atk_keyword_add_pressed)
	atk_kw_row.add_child(atk_add_btn)

	var atk_rem_btn := Button.new()
	atk_rem_btn.text = "-"
	atk_rem_btn.custom_minimum_size = Vector2(28, 0)
	atk_rem_btn.add_theme_font_size_override("font_size", 11)
	atk_rem_btn.pressed.connect(_on_atk_keyword_remove_pressed)
	atk_kw_row.add_child(atk_rem_btn)

	_atk_keyword_list = Label.new()
	_atk_keyword_list.text = "(none)"
	_atk_keyword_list.add_theme_font_size_override("font_size", 11)
	_atk_keyword_list.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	atk_kw_section.add_child(_atk_keyword_list)

	# DEF keyword row
	var def_kw_section := VBoxContainer.new()
	def_kw_section.add_theme_constant_override("separation", 2)
	vbox.add_child(def_kw_section)

	var def_kw_row := HBoxContainer.new()
	def_kw_row.add_theme_constant_override("separation", 4)
	def_kw_section.add_child(def_kw_row)

	var def_kw_lbl := Label.new()
	def_kw_lbl.text = "DEF Keywords:"
	def_kw_lbl.add_theme_font_size_override("font_size", 11)
	def_kw_lbl.add_theme_color_override("font_color", Color.WHITE)
	def_kw_row.add_child(def_kw_lbl)

	_def_keyword_dropdown = ThemedDropdown.make(&"tcg_menu")
	_def_keyword_dropdown.add_theme_font_size_override("font_size", 11)
	_def_keyword_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	def_kw_row.add_child(_def_keyword_dropdown)

	var def_add_btn := Button.new()
	def_add_btn.text = "+"
	def_add_btn.custom_minimum_size = Vector2(28, 0)
	def_add_btn.add_theme_font_size_override("font_size", 11)
	def_add_btn.pressed.connect(_on_def_keyword_add_pressed)
	def_kw_row.add_child(def_add_btn)

	var def_rem_btn := Button.new()
	def_rem_btn.text = "-"
	def_rem_btn.custom_minimum_size = Vector2(28, 0)
	def_rem_btn.add_theme_font_size_override("font_size", 11)
	def_rem_btn.pressed.connect(_on_def_keyword_remove_pressed)
	def_kw_row.add_child(def_rem_btn)

	_def_keyword_list = Label.new()
	_def_keyword_list.text = "(none)"
	_def_keyword_list.add_theme_font_size_override("font_size", 11)
	_def_keyword_list.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	def_kw_section.add_child(_def_keyword_list)

func _build_passive_ability_section(vbox: VBoxContainer) -> void:
	var hdr := Label.new()
	hdr.text = "PASSIVE ABILITY"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
	vbox.add_child(hdr)

	var passive_row := HBoxContainer.new()
	passive_row.add_theme_constant_override("separation", 8)
	vbox.add_child(passive_row)

	var kw_lbl := Label.new()
	kw_lbl.text = "Keyword:"
	kw_lbl.add_theme_font_size_override("font_size", 11)
	kw_lbl.add_theme_color_override("font_color", Color.WHITE)
	passive_row.add_child(kw_lbl)

	_passive_keyword_dropdown = ThemedDropdown.make(&"tcg_menu")
	_passive_keyword_dropdown.add_theme_font_size_override("font_size", 11)
	_passive_keyword_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	passive_row.add_child(_passive_keyword_dropdown)

func _build_button_row(vbox: VBoxContainer) -> void:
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

func _create_modifier_spin() -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = -10
	spin.max_value = 20
	spin.step = 1
	spin.custom_minimum_size = Vector2(60, 0)
	spin.add_theme_font_size_override("font_size", 11)
	return spin

func _setup_keyword_dropdowns() -> void:
	for dropdown: OptionButton in [_atk_keyword_dropdown, _def_keyword_dropdown, _passive_keyword_dropdown]:
		dropdown.clear()
		dropdown.add_item("(none)", 0)
		for i: int in range(Constants.KEYWORDS.size()):
			dropdown.add_item(str(Constants.KEYWORDS[i]), i + 1)

	for dropdown: OptionButton in [_atk_type_dropdown, _def_type_dropdown]:
		dropdown.clear()
		dropdown.add_item("MELEE", Constants.AttackType.MELEE)
		dropdown.add_item("RANGED", Constants.AttackType.RANGED)
		dropdown.add_item("SPELL", Constants.AttackType.SPELL)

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
	var max_height: float = vp_size.y * 0.7
	size = Vector2(420, max_height)
	position = (vp_size - size) * 0.5

	visible = true

func _populate_fields() -> void:
	var side: String = "Player" if _target_creature.controller_is_player else "Opponent"
	var row_str: String = "Front Row" if _target_creature.board_row == Constants.BoardRow.FRONT else "Back Row"
	_title_label.text = "%s (%s, %s)" % [_target_creature.definition.card_name, side, row_str]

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

	_populate_keywords_display(_target_creature)
	_populate_stance_abilities(_target_creature)
	_populate_passive_ability(_target_creature)

func _populate_keywords_display(creature: TCGCardInstance) -> void:
	if creature.definition.keywords.size() > 0:
		var kw_strings: Array[String] = []
		for kw: StringName in creature.definition.keywords:
			kw_strings.append(str(kw))
		_keywords_display.text = ", ".join(kw_strings)
	else:
		_keywords_display.text = "(none)"

func _populate_stance_abilities(creature: TCGCardInstance) -> void:
	if creature.definition.attack_ability:
		_atk_hp_spin.value = 0
		_atk_d_spin.value = creature.definition.attack_ability.damage_modifier
		_atk_s_spin.value = creature.definition.attack_ability.shield_modifier
		_atk_t_spin.value = creature.definition.attack_ability.speed_modifier
		_atk_type_dropdown.selected = creature.definition.attack_ability.attack_type
		_update_keyword_list(_atk_keyword_list, creature.definition.attack_ability)
	else:
		for spin: SpinBox in [_atk_hp_spin, _atk_d_spin, _atk_s_spin, _atk_t_spin]:
			spin.value = 0
		_atk_type_dropdown.selected = Constants.AttackType.MELEE
		_atk_keyword_list.text = "(no attack ability)"

	if creature.definition.defense_ability:
		_def_hp_spin.value = 0
		_def_d_spin.value = creature.definition.defense_ability.damage_modifier
		_def_s_spin.value = creature.definition.defense_ability.shield_modifier
		_def_t_spin.value = creature.definition.defense_ability.speed_modifier
		_def_type_dropdown.selected = creature.definition.defense_ability.attack_type
		_update_keyword_list(_def_keyword_list, creature.definition.defense_ability)
	else:
		for spin: SpinBox in [_def_hp_spin, _def_d_spin, _def_s_spin, _def_t_spin]:
			spin.value = 0
		_def_type_dropdown.selected = Constants.AttackType.MELEE
		_def_keyword_list.text = "(no defense ability)"

func _populate_passive_ability(creature: TCGCardInstance) -> void:
	if creature.definition.passive_ability and creature.definition.passive_ability.keyword != &"":
		var kw: StringName = creature.definition.passive_ability.keyword
		for i: int in range(Constants.KEYWORDS.size()):
			if Constants.KEYWORDS[i] == kw:
				_passive_keyword_dropdown.selected = i + 1
				return
	_passive_keyword_dropdown.selected = 0

func _update_keyword_list(label: Label, ability: CardAbility) -> void:
	if ability.keyword == &"":
		label.text = "(none)"
	else:
		label.text = "• %s" % str(ability.keyword)

func _on_atk_keyword_add_pressed() -> void:
	var selected_idx: int = _atk_keyword_dropdown.selected
	if selected_idx <= 0:
		return
	var keyword: StringName = Constants.KEYWORDS[selected_idx - 1]
	if _target_creature.definition.attack_ability == null:
		_target_creature.definition.attack_ability = CardAbility.new()
	_target_creature.definition.attack_ability.keyword = keyword
	_update_keyword_list(_atk_keyword_list, _target_creature.definition.attack_ability)

func _on_atk_keyword_remove_pressed() -> void:
	if _target_creature.definition.attack_ability:
		_target_creature.definition.attack_ability.keyword = &""
		_update_keyword_list(_atk_keyword_list, _target_creature.definition.attack_ability)

func _on_def_keyword_add_pressed() -> void:
	var selected_idx: int = _def_keyword_dropdown.selected
	if selected_idx <= 0:
		return
	var keyword: StringName = Constants.KEYWORDS[selected_idx - 1]
	if _target_creature.definition.defense_ability == null:
		_target_creature.definition.defense_ability = CardAbility.new()
	_target_creature.definition.defense_ability.keyword = keyword
	_update_keyword_list(_def_keyword_list, _target_creature.definition.defense_ability)

func _on_def_keyword_remove_pressed() -> void:
	if _target_creature.definition.defense_ability:
		_target_creature.definition.defense_ability.keyword = &""
		_update_keyword_list(_def_keyword_list, _target_creature.definition.defense_ability)

func _on_apply_pressed() -> void:
	if _target_creature == null:
		return

	# Base stats
	_target_creature.current_hp = int(_hp_input.value)
	_target_creature.max_hp = int(_max_hp_input.value)
	_target_creature.current_attack = int(_attack_input.value)
	_target_creature.current_defense = int(_defense_input.value)
	_target_creature.current_speed = int(_speed_input.value)
	_target_creature.current_shield = int(_shield_input.value)

	_target_creature.stance = _stance_dropdown.selected as Constants.Stance
	_target_creature.creature_state = _state_dropdown.selected as Constants.CreatureState
	if _state_dropdown.selected == Constants.CreatureState.AWAKE:
		_target_creature.turns_until_active = 0
	elif _state_dropdown.selected == Constants.CreatureState.SLEEPING:
		_target_creature.turns_until_active = 1
	elif _state_dropdown.selected == Constants.CreatureState.PORTAL:
		_target_creature.turns_until_active = 2

	_target_creature.is_stunned = _stunned_check.button_pressed
	_target_creature.is_frozen = _frozen_check.button_pressed

	# Element stacks
	for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
		var spin: SpinBox = _element_inputs.get(element)
		if spin != null:
			var val: int = int(spin.value)
			if val > 0:
				_target_creature.element_stacks[element] = val
			else:
				_target_creature.element_stacks.erase(element)

	# Attack ability modifiers
	if _target_creature.definition.attack_ability == null and (_atk_d_spin.value != 0 or _atk_s_spin.value != 0 or _atk_t_spin.value != 0):
		_target_creature.definition.attack_ability = CardAbility.new()
	if _target_creature.definition.attack_ability:
		_target_creature.definition.attack_ability.damage_modifier = int(_atk_d_spin.value)
		_target_creature.definition.attack_ability.shield_modifier = int(_atk_s_spin.value)
		_target_creature.definition.attack_ability.speed_modifier = int(_atk_t_spin.value)
		_target_creature.definition.attack_ability.attack_type = _atk_type_dropdown.selected as Constants.AttackType

	# Defense ability modifiers
	if _target_creature.definition.defense_ability == null and (_def_d_spin.value != 0 or _def_s_spin.value != 0 or _def_t_spin.value != 0):
		_target_creature.definition.defense_ability = CardAbility.new()
	if _target_creature.definition.defense_ability:
		_target_creature.definition.defense_ability.damage_modifier = int(_def_d_spin.value)
		_target_creature.definition.defense_ability.shield_modifier = int(_def_s_spin.value)
		_target_creature.definition.defense_ability.speed_modifier = int(_def_t_spin.value)
		_target_creature.definition.defense_ability.attack_type = _def_type_dropdown.selected as Constants.AttackType

	# Passive ability keyword
	var passive_idx: int = _passive_keyword_dropdown.selected
	if passive_idx > 0:
		if _target_creature.definition.passive_ability == null:
			_target_creature.definition.passive_ability = CardAbility.new()
		var new_kw: StringName = Constants.KEYWORDS[passive_idx - 1]
		_target_creature.definition.passive_ability.keyword = new_kw
		if not _target_creature.definition.keywords.has(new_kw):
			_target_creature.definition.keywords.append(new_kw)
	else:
		if _target_creature.definition.passive_ability:
			var old_kw: StringName = _target_creature.definition.passive_ability.keyword
			_target_creature.definition.passive_ability.keyword = &""
			_target_creature.definition.keywords.erase(old_kw)

	creature_edited.emit()

func _on_destroy_pressed() -> void:
	if _target_creature == null:
		return
	creature_destroyed.emit(_target_creature)
