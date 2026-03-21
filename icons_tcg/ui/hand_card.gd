## HandCard — a card in the player's hand, portrait-oriented for the drop-up panel.
class_name HandCard
extends PanelContainer

signal hand_card_clicked(hand_index: int)
signal hand_card_right_clicked(hand_index: int)
signal hand_card_hovered(hand_index: int)
signal hand_card_hover_exited()

var hand_index: int = -1
var _card: TCGCardInstance = null
var _dimmed: bool = false
var _selected: bool = false

var _base_style: StyleBoxFlat = null
var _art_panel: PanelContainer = null
var _art_rect: TextureRect = null
var _guild_fallback: ColorRect = null
var _hp_label: Label = null
var _d_label: Label = null
var _s_label: Label = null
var _t_label: Label = null
var _info_label: Label = null
var _stance_row: HBoxContainer = null
var _atk_cell: PanelContainer = null
var _atk_mod_label: Label = null
var _def_cell: PanelContainer = null
var _def_mod_label: Label = null

var _resize_timer: Timer = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	ResponsiveUI.make_children_mouse_passthrough(self)
	_update_font_sizes()
	_resize_timer = Timer.new()
	_resize_timer.one_shot = true
	_resize_timer.wait_time = 0.1
	_resize_timer.timeout.connect(_update_font_sizes)
	add_child(_resize_timer)
	get_viewport().size_changed.connect(_on_viewport_resized)

func _on_viewport_resized() -> void:
	_resize_timer.start()

func _update_font_sizes() -> void:
	if _hp_label == null:
		return
	var sz_medium: int = ResponsiveUI.font_medium()
	for lbl: Label in [_hp_label, _d_label, _s_label, _t_label]:
		lbl.add_theme_font_size_override("font_size", sz_medium)
	_info_label.add_theme_font_size_override("font_size", ResponsiveUI.font_tiny())
	if _atk_mod_label != null:
		var sz_stance: int = ResponsiveUI.scaled_font_dense(6.0)
		_atk_mod_label.add_theme_font_size_override("font_size", sz_stance)
		_def_mod_label.add_theme_font_size_override("font_size", sz_stance)

func _build_ui() -> void:
	custom_minimum_size = Vector2(100, 130)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = Color("#2A2A3E")
	_base_style.set_border_width_all(2)
	_base_style.border_color = Color("#444466")
	_base_style.set_corner_radius_all(3)
	_base_style.set_content_margin_all(2)
	add_theme_stylebox_override("panel", _base_style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 1)
	add_child(vbox)

	# Stats bar (top) — 4 bold color-coded numbers: HP/D/S/T
	var stats_row: HBoxContainer = HBoxContainer.new()
	stats_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_row.add_theme_constant_override("separation", 0)
	vbox.add_child(stats_row)

	_hp_label = _make_stat_label()
	_d_label = _make_stat_label()
	_s_label = _make_stat_label()
	_t_label = _make_stat_label()
	stats_row.add_child(_hp_label)
	stats_row.add_child(_d_label)
	stats_row.add_child(_s_label)
	stats_row.add_child(_t_label)

	# Art panel (middle, fills remaining space)
	_art_panel = PanelContainer.new()
	_art_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var art_style: StyleBoxFlat = StyleBoxFlat.new()
	art_style.bg_color = Color(0.2, 0.2, 0.3, 0.5)
	art_style.set_corner_radius_all(2)
	_art_panel.add_theme_stylebox_override("panel", art_style)
	vbox.add_child(_art_panel)

	_guild_fallback = ColorRect.new()
	_guild_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_guild_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)
	_art_panel.add_child(_guild_fallback)

	_art_rect = TextureRect.new()
	_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_rect.visible = false
	_art_panel.add_child(_art_rect)

	# Stance row (bottom — two element-colored cells with modifier numbers)
	_stance_row = HBoxContainer.new()
	_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.add_theme_constant_override("separation", 2)
	vbox.add_child(_stance_row)

	_atk_cell = PanelContainer.new()
	_atk_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.add_child(_atk_cell)

	_atk_mod_label = Label.new()
	_atk_mod_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_atk_mod_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_atk_mod_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atk_cell.add_child(_atk_mod_label)

	_def_cell = PanelContainer.new()
	_def_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.add_child(_def_cell)

	_def_mod_label = Label.new()
	_def_mod_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_def_mod_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_def_mod_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_def_cell.add_child(_def_mod_label)

	# Info row (bottom — class + cost)
	_info_label = Label.new()
	_info_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.clip_text = true
	_info_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(_info_label)

func _make_stat_label() -> Label:
	var lbl: Label = Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	return lbl

func setup(card: TCGCardInstance, index: int) -> void:
	_card = card
	hand_index = index
	if card == null:
		return

	var guild_color: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)

	# Stats bar: HP (green), D/attack (red), S/shield (blue), T/speed (purple)
	_hp_label.text = str(card.current_hp)
	_hp_label.add_theme_color_override("font_color", Color("#22CC22"))
	_d_label.text = str(card.get_effective_attack())
	_d_label.add_theme_color_override("font_color", Color("#CC2222"))
	_s_label.text = str(card.get_effective_shield())
	_s_label.add_theme_color_override("font_color", Color("#4488FF"))
	_t_label.text = str(card.current_speed)
	_t_label.add_theme_color_override("font_color", Color("#AA44FF"))

	# Rarity-colored border
	var rarity_color: Color = Constants.RARITY_COLORS.get(card.definition.rarity, Color("#22AA22"))
	_base_style.border_color = rarity_color
	_base_style.bg_color = Color("#2A2A3E").lerp(guild_color, 0.1)

	# Guild-tinted art background
	var art_style: StyleBoxFlat = StyleBoxFlat.new()
	art_style.bg_color = guild_color * Color(1, 1, 1, 0.15)
	art_style.set_corner_radius_all(2)
	_art_panel.add_theme_stylebox_override("panel", art_style)
	_guild_fallback.color = guild_color * Color(1, 1, 1, 0.3)

	# Info line: class + spawn cost (or type for gear/special)
	var class_names: Array[String] = ["ICON", "MINION", "GEAR", "SPECIAL"]
	var cls: String = class_names[card.definition.card_class] if card.definition.card_class < class_names.size() else "?"
	match card.definition.card_class:
		Constants.CardClass.ICON, Constants.CardClass.MINION:
			_info_label.text = "%s [%d SP]" % [cls, card.get_spawn_cost()]
		Constants.CardClass.GEAR:
			_info_label.text = "GEAR"
		Constants.CardClass.SPECIAL:
			_info_label.text = "SPECIAL"
	_info_label.add_theme_color_override("font_color", guild_color)

	# Card art
	var texture: Texture2D = CardDatabase.get_card_texture(card.definition.id)
	if texture:
		_art_rect.texture = texture
		_art_rect.visible = true
		_guild_fallback.visible = false
	else:
		_art_rect.visible = false
		_guild_fallback.visible = true

	_update_stance_cells(card)

func _update_stance_cells(card: TCGCardInstance) -> void:
	var atk_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var atk_mod: int = 0
	if card.definition.attack_ability != null:
		atk_element = card.definition.attack_ability.element
		atk_mod = card.definition.attack_ability.damage_modifier

	var def_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var def_mod: int = 0
	if card.definition.defense_ability != null:
		def_element = card.definition.defense_ability.element
		def_mod = card.definition.defense_ability.shield_modifier

	var atk_color: Color = Constants.ELEMENT_COLORS.get(atk_element, Color("#B09980"))
	var def_color: Color = Constants.ELEMENT_COLORS.get(def_element, Color("#B09980"))
	_style_cell(_atk_cell, _atk_mod_label, atk_color, atk_mod)
	_style_cell(_def_cell, _def_mod_label, def_color, def_mod)

func _style_cell(cell: PanelContainer, label: Label, element_color: Color, modifier: int) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = element_color
	style.corner_radius_top_left = 2
	style.corner_radius_top_right = 2
	style.corner_radius_bottom_left = 2
	style.corner_radius_bottom_right = 2
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	style.content_margin_left = 2
	style.content_margin_right = 2
	cell.add_theme_stylebox_override("panel", style)

	var sign_str: String = "+" if modifier >= 0 else ""
	label.text = "%s%d" % [sign_str, modifier]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var brightness: float = element_color.r * 0.299 + element_color.g * 0.587 + element_color.b * 0.114
	if brightness > 0.5:
		label.add_theme_color_override("font_color", Color("#1A1A1A"))
		label.add_theme_color_override("font_outline_color", Color("#BBBBBB"))
	else:
		label.add_theme_color_override("font_color", Color("#EEEEEE"))
		label.add_theme_color_override("font_outline_color", Color("#333333"))
	label.add_theme_constant_override("outline_size", 2)
	label.add_theme_font_size_override("font_size", ResponsiveUI.scaled_font_dense(6.0))

func set_dimmed(dimmed: bool) -> void:
	_dimmed = dimmed
	modulate = Color(0.5, 0.5, 0.5, 0.7) if dimmed else Color.WHITE

func set_selected(selected: bool) -> void:
	_selected = selected
	if selected:
		_base_style.border_color = Color.GOLD
		_base_style.set_border_width_all(3)
	else:
		var rarity_color: Color = Color("#22AA22")
		if _card != null:
			rarity_color = Constants.RARITY_COLORS.get(_card.definition.rarity, Color("#22AA22"))
		_base_style.border_color = rarity_color
		_base_style.set_border_width_all(2)

func _on_mouse_entered() -> void:
	hand_card_hovered.emit(hand_index)

func _on_mouse_exited() -> void:
	hand_card_hover_exited.emit()

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			hand_card_clicked.emit(hand_index)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			hand_card_right_clicked.emit(hand_index)
			accept_event()
