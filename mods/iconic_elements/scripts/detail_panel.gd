extends CardDetailCreaturePanel
## Shared responsive detail panel displaying the native card's complete text and runtime state.
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const StatusPip = preload("res://mods/iconic_elements/scripts/status_pip.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
var _rules_bbcode := ""
var _presentation: Variant
var _art_stats: RichTextLabel
var _badge_row: RichTextLabel
var _badge_text := ""
## Browser tiles render this panel at a fraction of its authored size. They crop
## overflowing prose instead of creating tiny nested scroll regions.
var compact_mode := false
var defer_artwork := false
var _elements_scaled_height := -1.0

func update_card(card: TCGCardInstance, is_hand_card: bool = false, board_state: TCGBoardState = null, is_player: bool = true) -> void:
	_presentation = null
	super.update_card(card, is_hand_card, board_state, is_player)
	var data: Dictionary = card.definition.get_meta("iconic_elements", {})
	if data.is_empty():
		return
	_apply_presentation(data)

func update_presentation(model: Variant) -> void:
	if model == null:
		return
	_presentation = model
	_current_card = null
	_apply_presentation(model.payload)

func get_presentation() -> Variant:
	return _presentation

func _apply_presentation(data: Dictionary) -> void:
	_elements_scaled_height = -1.0
	var element := int(data.get("element", 4))
	var color := Adapter.element_text_color(element)
	if bool(data.get("hidden", false)):
		_configure_top_bar({}, color)
		var old_footer := _footer_panel.get_node_or_null("ElementsFooter")
		if old_footer != null:
			old_footer.hide()
		if _art_stats != null:
			_art_stats.hide()
		if _badge_row != null: _badge_row.hide()
		_rules_bbcode = ""
		_atk_ability_text.text = ""
		_card_name_label.text = ""
		for label: Label in [_hp_stat, _dmg_stat, _shd_stat, _spd_stat, _hp_sub, _dmg_sub, _shd_sub, _spd_sub]:
			label.text = ""
		_art_rect.texture = null
		_art_rect.hide()
		_art_fallback.hide()
		return
	# Original cards may carry several triggers; prose has the larger share of the card.
	set_section_proportions(0.9 if inspection_font_roles else 1.2, 1.1 if inspection_font_roles else 0.8, 1.0)
	add_theme_stylebox_override("panel", Adapter.panel_style(Adapter.card_surface(element, 0.94), color, 9, 2))
	for frame: PanelContainer in [_name_panel, _footer_panel]:
		var frame_style := Adapter.panel_style(Adapter.text_surface(0.88), color.darkened(0.3), 3)
		frame_style.content_margin_top = 2
		frame_style.content_margin_bottom = 2
		frame.add_theme_stylebox_override("panel", frame_style)
	_configure_top_bar(data, color)
	_configure_footer(data)
	_configure_art_stats(data)
	# The shared numeric/caption rows are replaced by the compact Elements header.
	for label: Label in [_hp_stat, _dmg_stat, _shd_stat, _spd_stat, _hp_sub, _dmg_sub, _shd_sub, _spd_sub]:
		label.hide()
	_def_ability_cell.hide()
	_passive_ability_cell.hide()
	set_primary_attack_icon_visible(false)
	for optional: Control in [_living_type_icon_bg, _living_type_spacer, _season_badge_bg, _season_spacer]:
		if optional != null:
			optional.hide()
	for optional: Control in [_flavor_text_label, _rarity_label]:
		if optional != null:
			optional.hide()
	_name_panel.hide()
	_card_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_name_label.max_lines_visible = 2
	_name_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_footer_panel.size_flags_vertical = Control.SIZE_SHRINK_END
	_atk_ability_cell.show()
	var ability_style := Adapter.panel_style(Adapter.text_surface(0.84), color.darkened(0.35), 5)
	ability_style.content_margin_left = 5
	ability_style.content_margin_right = 5
	ability_style.content_margin_top = 3
	ability_style.content_margin_bottom = 3
	_atk_ability_cell.add_theme_stylebox_override("panel", ability_style)
	_rules_bbcode = Adapter.formatted_rules(data)
	var conditions := Adapter.status_lines_bbcode(data).filter(func(line: String) -> bool: return not line.contains("Charges "))
	_badge_text = "  ".join(conditions)
	if _badge_row == null:
		var column := VBoxContainer.new()
		_atk_ability_cell.remove_child(_atk_ability_text)
		_atk_ability_cell.add_child(column)
		column.add_child(_atk_ability_text)
		_atk_ability_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_badge_row = RichTextLabel.new()
		_badge_row.name = "ElementsStatusRow"
		_badge_row.bbcode_enabled = true
		_badge_row.autowrap_mode = TextServer.AUTOWRAP_OFF
		_badge_row.scroll_active = false
		_badge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(_badge_row)
		_badge_row.resized.connect(_fit_badges)
	_badge_row.visible = not inspection_font_roles and not _badge_text.is_empty()
	_badge_row.tooltip_text = " · ".join(Adapter.status_lines(data))
	_fit_badges()
	_atk_ability_text.scroll_active = not compact_mode
	_atk_ability_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_atk_ability_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_atk_ability_text.mouse_filter = Control.MOUSE_FILTER_IGNORE if compact_mode else Control.MOUSE_FILTER_STOP
	_atk_ability_text.scroll_to_line(0)
	var full_art := Adapter.detail_art(data) if not defer_artwork else null
	if full_art == null:
		_art_rect.texture = Adapter.element_icon(element)
		_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_art_rect.self_modulate = color
		_art_rect.material = Adapter.icon_material()
		_art_rect.show()
		_art_fallback.hide()
	else:
		_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_art_rect.self_modulate = Color.WHITE
		_art_rect.material = null
		_art_rect.texture = full_art
		_art_rect.show()
		_art_fallback.hide()
	_art_container_style.border_color = color
	_scale_fonts()

func apply_browser_artwork(texture: Texture2D) -> void:
	if _presentation != null and _presentation.hidden:
		_art_rect.texture = null
		_art_rect.hide()
		_art_fallback.hide()
		return
	_art_rect.texture = texture
	_art_rect.visible = texture != null
	_art_rect.material = null
	_art_rect.self_modulate = Color.WHITE
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_fallback.visible = texture == null

func release_art() -> void:
	_presentation = null
	super.release_art()

func _configure_top_bar(data: Dictionary, color: Color) -> void:
	var bar := _stats_area.get_node_or_null("ElementsTopBar") as PanelContainer
	if bar == null:
		bar = PanelContainer.new()
		bar.name = "ElementsTopBar"
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var row := HBoxContainer.new()
		row.name = "Row"
		row.add_theme_constant_override("separation", 8)
		bar.add_child(row)
		var name := Label.new()
		name.name = "Name"
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(name)
		var cost := RichTextLabel.new()
		cost.name = "Cost"
		cost.bbcode_enabled = true
		cost.scroll_active = false
		cost.autowrap_mode = TextServer.AUTOWRAP_OFF
		cost.fit_content = true
		cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cost.custom_minimum_size.x = 96
		row.add_child(cost)
		_stats_area.add_child(bar)
	bar.add_theme_stylebox_override("panel", Adapter.panel_style(Adapter.title_surface(int(data.get("element",0))), color.darkened(0.3), 3))
	var name_label := bar.get_node("Row/Name") as Label
	name_label.text = str(data.get("name", ""))
	name_label.add_theme_color_override("font_color", Adapter.title_color(Adapter.title_surface(int(data.get("element",0)))))
	name_label.add_theme_font_size_override("font_size", 28)
	var cost_label := bar.get_node("Row/Cost") as RichTextLabel
	cost_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	var has_card := not data.is_empty()
	cost_label.visible = has_card
	var orb_path := Adapter.pip_path(Adapter.cost_element(data))
	if orb_path.is_empty():
		orb_path = "res://assets/element_symbols/svg/chroma.svg"
	var amount := int(data.get("cost", 0))
	cost_label.text = ("[color=#%s]%d[/color] " % [Adapter.element_text_color(Adapter.cost_element(data)).to_html(false), amount] if amount > 0 else "") + "[img=34x34]%s[/img]" % orb_path if has_card else ""
	cost_label.custom_minimum_size.x = 96 if amount > 0 else 38
	cost_label.add_theme_font_size_override("normal_font_size", 24)

func _configure_footer(data: Dictionary) -> void:
	for child: Node in _footer_panel.get_children():
		if child is Control:
			child.hide()
	var footer := _footer_panel.get_node_or_null("ElementsFooter") as HBoxContainer
	if footer == null:
		footer = HBoxContainer.new()
		footer.name = "ElementsFooter"
		footer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		footer.add_theme_constant_override("separation", 8)
		_footer_panel.add_child(footer)
		var badges := HFlowContainer.new()
		badges.name = "Badges"
		badges.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		badges.add_theme_constant_override("h_separation", 4)
		badges.add_theme_constant_override("v_separation", 4)
		footer.add_child(badges)
		var star := Label.new()
		star.name = "UpgradeStar"
		star.custom_minimum_size.x = 34
		star.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		star.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		star.add_theme_font_size_override("font_size", 26)
		star.add_theme_color_override("font_color", Color("ffd75a"))
		footer.add_child(star)
	footer.show()
	var badges := footer.get_node("Badges") as HFlowContainer
	for child: Node in badges.get_children():
		badges.remove_child(child)
		child.queue_free()
	# Status badges and labels live only in the description bottom row.
	badges.hide()
	(footer.get_node("UpgradeStar") as Label).text = "★" if bool(data.get("upgraded", false)) else ""

func _configure_art_stats(data: Dictionary) -> void:
	if _art_stats == null:
		_art_stats = RichTextLabel.new()
		_art_stats.name = "ElementsArtStats"
		_art_stats.bbcode_enabled = true
		_art_stats.scroll_active = false
		_art_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_art_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_art_stats.add_theme_color_override("font_outline_color", Color.BLACK)
		_art_stats.add_theme_constant_override("outline_size", 4)
		_art_rect.add_child(_art_stats)
		_art_stats.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		_art_stats.offset_left = -150
		_art_stats.offset_top = -42
		_art_stats.offset_right = -6
		_art_stats.offset_bottom = -4
	_art_stats.text = Adapter.stats_bbcode(data)
	_art_stats.visible = not _art_stats.text.is_empty()
	_art_stats.add_theme_font_size_override("normal_font_size", 28)

func apply_guild_style(guild: Constants.GuildFaction) -> void:
	if _current_card == null or not _current_card.definition.has_meta("iconic_elements"):
		super.apply_guild_style(guild)

func _scale_fonts(explicit_height: float = -1.0) -> void:
	# The compact face receives resize and deferred callbacks for the same height.
	# A new presentation invalidates this guard, including newly created quanta labels.
	if _presentation == null and _current_card == null: return
	var height := explicit_height if explicit_height > 0 else size.y
	if height <= 0 or height == _elements_scaled_height: return
	super._scale_fonts(explicit_height)
	if _atk_ability_text == null:
		return
	_elements_scaled_height = height
	var factor := clampf((explicit_height if explicit_height > 0 else size.y) / 420.0, 0.8, 1.5)
	var elements_bar := _stats_area.get_node_or_null("ElementsTopBar") as PanelContainer
	if elements_bar != null:
		var header_name := elements_bar.get_node("Row/Name") as Label
		var header_cost := elements_bar.get_node("Row/Cost") as RichTextLabel
		var header_point := clampi(roundi(26 * factor), 18, 34)
		var cost_point := clampi(roundi(22 * factor), 16, 30)
		header_name.add_theme_font_size_override("font_size", header_point)
		header_cost.add_theme_font_size_override("normal_font_size", cost_point)
		# Multi-digit and Chroma costs must remain one line even in a scaled Bazaar tile.
		header_cost.custom_minimum_size.x = maxf(86.0, cost_point * 3.8) if not header_cost.text.begins_with("[img") else 38.0
		var row := elements_bar.get_node("Row") as HBoxContainer
		row.add_theme_constant_override("separation", maxi(3, roundi(8 * factor)))
	if _art_stats != null:
		_art_stats.add_theme_font_size_override("normal_font_size", roundi(28 * factor))
		_art_stats.offset_top = -roundi(38 * factor)
	for stat: Label in [_hp_stat, _dmg_stat, _shd_stat, _spd_stat]:
		stat.add_theme_font_size_override("font_size", roundi(22 * factor))
	for sub: Label in [_hp_sub, _dmg_sub, _shd_sub, _spd_sub]:
		sub.add_theme_font_size_override("font_size", roundi(22 * factor))
	_card_name_label.add_theme_font_size_override("font_size", roundi(32 * factor))
	for footer: Label in [_guild_label, _type_label, _subclass_label]:
		footer.add_theme_font_size_override("font_size", roundi(26 * factor))
	# Keep dense Original rule prose one step below the card-name scale.
	var point := ceili(UITextStandard.size_for(UITextStandard.Role.CAPTION,self)/maxf(.01,inspection_render_scale)) if inspection_font_roles else 2 * mini(17, roundi(14 * factor))
	for key: String in ["normal_font_size", "bold_font_size"]:
		_atk_ability_text.add_theme_font_size_override(key, point)
	var rules := _rules_bbcode.replace("14x14", "%dx%d" % [point - 2, point - 2])
	if _atk_ability_text.text != rules:
		_atk_ability_text.text = rules
	for stat: Label in [_shd_stat, _spd_stat]:
		var value := stat.get_node_or_null("QuantaValue") as RichTextLabel
		if value != null:
			_update_quanta_size(stat, value)

func scroll_rules(direction: float) -> void:
	# Floating previews also accept the wheel while the cursor remains on the card.
	if compact_mode:
		return
	var bar := _atk_ability_text.get_v_scroll_bar()
	bar.value += direction * _atk_ability_text.get_theme_font_size("normal_font_size") * 3

func _quanta_stat(holder: Label, data: Dictionary, casting := false) -> void:
	# Keep the shared stat cell's layout/measurement while drawing the mod's gradient pip.
	holder.text = Adapter.cost_text(data, casting)
	holder.add_theme_color_override("font_color", Color.TRANSPARENT)
	var previous := holder.get_node_or_null("QuantaValue")
	if previous != null:
		holder.remove_child(previous)
		previous.queue_free()
	var value := RichTextLabel.new()
	value.name = "QuantaValue"
	value.bbcode_enabled = true
	value.scroll_active = false
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.set_meta("quanta_bbcode", Adapter.cost_bbcode(data, casting))
	_update_quanta_size(holder, value)
	holder.add_child(value)
	value.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _update_quanta_size(holder: Label, value: RichTextLabel) -> void:
	var point := holder.get_theme_font_size("font_size")
	value.add_theme_font_size_override("normal_font_size", point)
	value.text = str(value.get_meta("quanta_bbcode", "")).replace("14x14", "%dx%d" % [maxi(14, point - 4), maxi(14, point - 4)])

func _fit_badges() -> void:
	if _badge_row == null or _badge_text.is_empty(): return
	var point := 22
	while point > 1:
		_badge_row.add_theme_font_size_override("normal_font_size", point)
		_badge_row.text = _badge_text.replace("14x14", "%dx%d" % [point, point])
		if _badge_row.get_content_width() <= _badge_row.size.x: break
		point -= 1
	_badge_row.custom_minimum_size.y = point + 4

func set_inspection_scale(value: float) -> void:
	if is_equal_approx(value,inspection_render_scale): return
	_elements_scaled_height = -1
	super.set_inspection_scale(value)
