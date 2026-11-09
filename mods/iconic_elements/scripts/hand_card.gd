extends HandCard
## Shared hand tile showing original card statistics, independent quanta cost, and trigger summary.
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
var _quanta_value: RichTextLabel
var _trigger_summary: RichTextLabel
var _presentation: Variant

func setup(card: TCGCardInstance, index: int, display_spawn_cost: int = -1) -> void:
	_presentation = null
	super.setup(card, index, display_spawn_cost)
	var data: Dictionary = card.definition.get_meta("iconic_elements", {})
	_apply_elements_style(data)
	_base_style.set_border_width_all(2)

func setup_presentation(model: Variant, index: int = -1, display_spawn_cost: int = -1) -> void:
	_presentation = model
	_card = null
	hand_index = index
	_display_spawn_cost = display_spawn_cost
	if model == null:
		release_art()
		return
	if _resolve_content_scale():
		_update_font_sizes()
	var data: Dictionary = model.payload
	_apply_elements_style(data)
	_update_stat_data(data)
	_bind_presentation_art(data)
	_name_label.text = "" if model.hidden else model.title
	_update_type_data(data)
	_update_bottom_data(data)
	_selected = false
	_violation = false
	if _violation_wash != null:
		_violation_wash.visible = false

func _apply_elements_style(data: Dictionary) -> void:
	var tint := Adapter.element_color(int(data.get("element", 0)))
	_guild_accent = tint
	_guild_color = tint
	_base_style.bg_color = Adapter.card_surface(int(data.get("element", 0)))
	_base_style.border_color = tint
	_stats_panel_style.bg_color = Adapter.text_surface(0.82)
	_stats_panel_style.border_color = tint
	_name_panel_style.bg_color = Adapter.title_surface(int(data.get("element", 0)))
	_name_label.add_theme_color_override("font_color", Adapter.title_color(_name_panel_style.bg_color))
	_name_panel_style.border_color = tint
	_art_panel.add_theme_stylebox_override("panel", Adapter.panel_style(Color(0, 0, 0, 0.1), tint, 3))

func get_presentation() -> Variant:
	return _presentation

func _apply_content_scale() -> void:
	if _presentation == null:
		super._apply_content_scale()
		return
	_update_font_sizes()
	var data: Dictionary = _presentation.payload
	_update_stat_data(data)
	_update_type_data(data)
	_update_bottom_data(data)

func _bind_card_art(card: TCGCardInstance) -> void:
	var data: Dictionary = card.definition.get_meta("iconic_elements", {})
	_bind_presentation_art(data)

func _bind_presentation_art(data: Dictionary) -> void:
	_art_rect.texture = null
	if bool(data.get("hidden", false)):
		_art_rect.hide()
		_guild_fallback.hide()
		_fallback_name_label.text = ""
		return
	if browser_art_managed:
		apply_browser_artwork(null)
		return
	var texture: Texture2D = Adapter.focused_card_art(data)
	if texture == null:
		texture = Adapter.element_icon(int(data.get("element", 0)))
		_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_art_rect.self_modulate = Adapter.element_color(int(data.get("element", 0)))
	else:
		_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_art_rect.self_modulate = Color.WHITE
	_art_rect.texture = texture
	_art_rect.show()
	_guild_fallback.hide()
	_fallback_name_label.text = ""

func apply_browser_artwork(texture: Texture2D) -> void:
	var data: Dictionary = _presentation.payload if _presentation != null else _card.definition.get_meta("iconic_elements", {}) if _card != null else {}
	if bool(data.get("hidden", false)):
		texture = null
	var focused := ArtFocus.make_atlas(texture, Adapter.card_focus(data), 1.0) if texture != null else null
	_art_rect.texture = focused
	_art_rect.visible = focused != null
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.self_modulate = Color.WHITE
	_guild_fallback.visible = focused == null and not bool(data.get("hidden", false))

func _update_stat_labels(card: TCGCardInstance) -> void:
	var data: Dictionary = card.definition.get_meta("iconic_elements", {})
	_update_stat_data(data)

func _update_stat_data(data: Dictionary) -> void:
	var kind := str(data.get("kind", "creature"))
	for index in 4:
		(_stat_num[index].get_parent() as Control).visible = index < 2
	_set_stat(STAT_HP, int(data.get("hp", 0)), -999999)
	_set_stat(STAT_DMG, int(data.get("block", 0) if kind == "shield" else data.get("attack", 0)), -999999)
	_stat_num[STAT_HP].text = "%d HP" % int(data.get("hp", 0)) if kind == "creature" else kind.capitalize()
	_stat_num[STAT_DMG].text = "%d %s" % [data.get("block", 0) if kind == "shield" else data.get("attack", 0), "BLK" if kind == "shield" else "ATK"] if kind in ["creature", "weapon", "shield"] else ""
	if bool(data.get("hidden", false)):
		_stat_num[STAT_HP].text = ""
		_stat_num[STAT_DMG].text = ""
	for index in 2:
		_set_font_size(_stat_num[index], _scaled(21))

func _update_type_row(card: TCGCardInstance) -> void:
	var data: Dictionary = card.definition.get_meta("iconic_elements", {})
	_update_type_data(data)

func _update_type_data(data: Dictionary) -> void:
	var element := int(data.get("element", 0))
	var color := Adapter.element_text_color(element)
	_type_label.text = Catalog.ELEMENTS[element]
	_type_label.add_theme_color_override("font_color", color)
	_type_label.add_theme_font_size_override("font_size", _scaled(23))
	var visible_cost := not bool(data.get("hidden", false)) and int(data.get("cost", 0)) != 0
	_spawn_cost_label.text = Adapter.cost_text(data) if visible_cost else ""
	_spawn_cost_label.visible = visible_cost
	_spawn_cost_label.add_theme_color_override("font_color", Color.TRANSPARENT)
	_spawn_cost_label.add_theme_font_size_override("font_size", _scaled(23))
	if _quanta_value == null:
		_quanta_value = _rich_overlay(_spawn_cost_label)
	var point := _scaled(23)
	var pip_edge := maxi(10, point)
	var prefix := "%d " % int(data.get("cost", 0))
	var width := _spawn_cost_label.get_theme_font("font").get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, point).x
	_spawn_cost_label.custom_minimum_size.x = width + pip_edge + 2 if visible_cost else 0.0
	_quanta_value.add_theme_font_size_override("normal_font_size", point)
	_quanta_value.text = Adapter.cost_bbcode(data).replace("14x14", "%dx%d" % [pip_edge, pip_edge]) if visible_cost else ""

	_type_row_panel.add_theme_stylebox_override("panel", Adapter.panel_style(Adapter.text_surface(0.82), color, 3))
	if bool(data.get("hidden", false)):
		_type_label.text = ""
		_spawn_cost_label.hide()
	elif bool(data.get("upgraded", false)):
		_type_label.text += " ↑"

func _update_bottom_row(card: TCGCardInstance) -> void:
	var data: Dictionary = card.definition.get_meta("iconic_elements", {})
	_update_bottom_data(data)

func _update_bottom_data(data: Dictionary) -> void:
	_atk_cell.hide()
	_def_cell.hide()
	_gear_type_label.show()
	_gear_type_label.text = Adapter.short_rules(data)
	_gear_type_label.add_theme_font_size_override("font_size", _scaled(20))
	_gear_type_label.add_theme_color_override("font_color", Color.TRANSPARENT)
	if _trigger_summary == null:
		_trigger_summary = _rich_overlay(_gear_type_label)
		_trigger_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_trigger_summary.add_theme_font_size_override("normal_font_size", _scaled(20))
	_trigger_summary.add_theme_color_override("default_color", Adapter.element_text_color(int(data.get("element", 0))))
	_trigger_summary.text = Adapter.ability_caption(data)
	if bool(data.get("hidden", false)):
		_gear_type_label.text = ""
		_trigger_summary.text = ""

func release_art() -> void:
	_presentation = null
	super.release_art()

func _rich_overlay(holder: Label) -> RichTextLabel:
	# Retain the shared label's measurement, but hide its glyphs and outlines only.
	# self_modulate leaves the rich-text child visible across shared scale refreshes.
	holder.self_modulate = Color.TRANSPARENT
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.scroll_active = false
	text.autowrap_mode = TextServer.AUTOWRAP_OFF
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	holder.add_child(text)
	text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return text
