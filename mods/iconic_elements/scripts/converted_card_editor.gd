extends Control
## Dormant conversion-mode editor. Original entry points never instantiate this script.
## Edits the mod's conversion overrides; never writes authored core card resources.
signal closed
const Catalog = preload("res://mods/iconic_elements/scripts/converted_catalog.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const PAGE_SIZE := 12

var catalog
var selected_id := ""
var fields: Dictionary = {}
var card_ids: Array[String] = []
var _search: LineEdit
var _element_filter: OptionButton
var _kind_filter: OptionButton
var _grid: GridContainer
var _detail: Control
var _form: VBoxContainer
var _status: Label
var _page_label: Label
var _previous: Button
var _next: Button
var _preview: Control
var _draft: Dictionary = {}
var _page := 0
var _dirty := false
var _building := false
var _save_button: Button
var _reset_button: Button

func configure(source_catalog) -> void:
	catalog = source_catalog

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("080b12")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var frame := Style.margin(self, int(ProfileBar.BAR_BOTTOM + 20))
	var layout := Style.column(frame, 14)
	var header := HBoxContainer.new()
	layout.add_child(header)
	var heading := Style.column(header, 1)
	Style.label(heading, "CARD EDITOR", 42, MenuStyle.MOD_ORANGE)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(body)
	_build_library(body)
	_build_inspector(body)
	_status = Style.label(layout, "Select a card to customize its element, stats, and single ability.", 18, Style.MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var bar := ProfileBar.new()
	bar.game_context = DevCheats.Game.ICONIC_ELEMENTS
	bar.exit_action = _request_close
	add_child(bar)
	_preview = Preview.new()
	add_child(_preview)
	_filter_cards()
	if not card_ids.is_empty():
		_select_card(card_ids[0])

func _build_library(parent: Node) -> void:
	var col := Style.column(parent, 12)
	col.size_flags_stretch_ratio = 1.1
	_search = LineEdit.new()
	_search.placeholder_text = "Search card name or ID…"
	_search.custom_minimum_size.y = 46
	_search.add_theme_font_size_override("font_size", 21)
	_search.text_changed.connect(func(_text: String) -> void: _filter_cards())
	col.add_child(_search)
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 10)
	col.add_child(filters)
	_element_filter = ThemedDropdown.new()
	_element_filter.add_item("All elements", 0)
	for element: int in range(1, 13):
		_element_filter.add_icon_item(Adapter.element_icon(element), Catalog.ELEMENTS[element], element)
	_style_picker(_element_filter)
	_element_filter.item_selected.connect(func(_index: int) -> void: _filter_cards())
	filters.add_child(_element_filter)
	_kind_filter = ThemedDropdown.new()
	_kind_filter.add_item("All card types")
	for kind: String in Catalog.KINDS:
		_kind_filter.add_item(kind.capitalize())
	_style_picker(_kind_filter)
	_kind_filter.item_selected.connect(func(_index: int) -> void: _filter_cards())
	filters.add_child(_kind_filter)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_grid)
	var pages := HBoxContainer.new()
	pages.add_theme_constant_override("separation", 10)
	col.add_child(pages)
	_previous = Style.button(pages, "‹", _change_page.bind(-1), Style.MUTED, 44)
	_page_label = Style.label(pages, "", 19, Style.MUTED)
	_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_next = Style.button(pages, "›", _change_page.bind(1), Style.MUTED, 44)
	_previous.size_flags_horizontal = Control.SIZE_FILL
	_next.size_flags_horizontal = Control.SIZE_FILL
	_previous.custom_minimum_size.x = 60
	_next.custom_minimum_size.x = 60

func _build_inspector(parent: Node) -> void:
	var panel := Style.panel(parent, Color("514a3e"), 16)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.0
	var col := Style.column(panel, 12)
	Style.label(col, "LIVE MAPPING PREVIEW", 21, Style.GOLD)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 18)
	col.add_child(row)
	var preview_col := Style.column(row, 10)
	preview_col.size_flags_stretch_ratio = 1.0
	var aspect := AspectRatioContainer.new()
	aspect.ratio = 5.0 / 7.0
	aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	aspect.custom_minimum_size = Vector2(240, 336)
	preview_col.add_child(aspect)
	_detail = Detail.new()
	aspect.add_child(_detail)
	var hint := Style.label(preview_col, "Your original card art, with the current mod mapping. Each card has one ability.", 18, Style.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.0
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(scroll)
	_form = Style.column(scroll, 8)
	_form.custom_minimum_size.x = 270
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	col.add_child(actions)
	_save_button = Style.button(actions, "SAVE MAPPING", _save_card, Color("78d19e"), 54)
	_reset_button = Style.button(actions, "RESET TO AUTO", _reset_card, Style.MUTED, 54)

func _style_picker(picker: OptionButton) -> void:
	picker.custom_minimum_size.y = 43
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.add_theme_font_size_override("font_size", 20)
	picker.add_theme_constant_override("icon_max_width", 25)
	picker.fit_to_longest_item = false
	picker.get_popup().add_theme_font_size_override("font_size", 21)

func _filter_cards() -> void:
	card_ids.clear()
	var term := _search.text.strip_edges().to_lower()
	for id: String in catalog.cards:
		var card: Dictionary = catalog.cards[id]
		if card.kind == "pillar":
			continue
		if not term.is_empty() and not term in (id + " " + str(card.name)).to_lower():
			continue
		if _element_filter.selected > 0 and int(card.element) != _element_filter.get_selected_id():
			continue
		if _kind_filter.selected > 0 and card.kind != Catalog.KINDS[_kind_filter.selected - 1]:
			continue
		card_ids.append(id)
	card_ids.sort_custom(func(a: String, b: String) -> bool: return str(catalog.cards[a].name).nocasecmp_to(str(catalog.cards[b].name)) < 0)
	_page = 0
	_render_cards()

func _render_cards() -> void:
	_preview.hide_preview()
	Style.clear(_grid)
	var page_count := maxi(1, ceili(float(card_ids.size()) / PAGE_SIZE))
	_page = clampi(_page, 0, page_count - 1)
	for id: String in card_ids.slice(_page * PAGE_SIZE, (_page + 1) * PAGE_SIZE):
		var card: Dictionary = catalog.cards[id]
		var accent := Adapter.element_color(int(card.element))
		var button := Button.new()
		MenuStyle.style_menu_button(button, 16, 0, 200)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_contents = true
		var style := Adapter.panel_style(Color("141926"), Style.GOLD if selected_id == id else accent.darkened(0.2), 7, 2)
		button.add_theme_stylebox_override("normal", style)
		button.tooltip_text = "%s · %s · %s" % [card.name, Catalog.ELEMENTS[int(card.element)], card.kind]
		button.pressed.connect(_request_select.bind(id))
		_grid.add_child(button)
		var margin := Style.margin(button, 5, 5)
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var col := Style.column(margin, 3)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var art := Style.art(col, id, Vector2(0, 126), Adapter.element_icon(int(card.element)))
		art.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var name_label := Style.label(col, str(card.name), 17)
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var stats := Style.label(col, "%dQ  ·  %d/%d%s" % [card.cost, card.attack, card.hp, "  ★" if catalog.overrides.has(id) else ""], 16, accent.lightened(0.2))
		stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.mouse_entered.connect(func() -> void: _preview.queue_preview(Adapter.make_instance(card), button.global_position, true))
		button.mouse_exited.connect(func() -> void: _preview.hide_preview())
	_page_label.text = "%d cards · %d / %d" % [card_ids.size(), _page + 1, page_count]
	_previous.disabled = _page == 0
	_next.disabled = _page + 1 >= page_count
	if card_ids.is_empty():
		Style.label(_grid, "No cards match these filters.", 20, Style.MUTED)

func _change_page(delta: int) -> void:
	_page += delta
	_render_cards()

func _request_select(id: String) -> void:
	if _dirty and id != selected_id:
		_confirm_discard(_select_card.bind(id))
	else:
		_select_card(id)

func _select_card(id: String) -> void:
	_preview.hide_preview()
	selected_id = id
	_draft = catalog.cards[id].duplicate(true)
	_dirty = false
	_building = true
	fields.clear()
	Style.clear(_form)
	var name_label := Style.label(_form, str(_draft.name), 25, Style.GOLD)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var source := Style.label(_form, id, 15, Style.MUTED)
	source.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	Style.label(_form, "Element", 18, Style.MUTED)
	var element := ThemedDropdown.new()
	for i: int in range(1, 13):
		element.add_icon_item(Adapter.element_icon(i), Catalog.ELEMENTS[i], i)
	_style_picker(element)
	element.select(int(_draft.element) - 1)
	_form.add_child(element)
	fields.element = element
	element.item_selected.connect(func(_index: int) -> void: _update_draft())
	for key: String in ["kind", "ability"]:
		Style.label(_form, "Card type" if key == "kind" else "Single ability", 18, Style.MUTED)
		var picker := ThemedDropdown.new()
		var values: Array = Catalog.KINDS if key == "kind" else Catalog.ABILITIES
		for value: String in values:
			picker.add_item(value.capitalize() if key == "kind" else Adapter.ability_name(value))
		_style_picker(picker)
		picker.select(values.find(_draft[key]))
		_form.add_child(picker)
		fields[key] = picker
		picker.item_selected.connect(func(_index: int) -> void: _update_draft())
	var stats := GridContainer.new()
	stats.columns = 2
	stats.add_theme_constant_override("h_separation", 14)
	_form.add_child(stats)
	for key: String in ["cost", "attack", "hp", "block"]:
		Style.label(stats, {"cost": "Quanta cost", "attack": "Attack", "hp": "Health", "block": "Shield block"}[key], 18, Style.MUTED)
		var spin := SpinBox.new()
		spin.min_value = 1 if key == "hp" else 0
		spin.max_value = 99
		spin.value = int(_draft[key])
		spin.custom_minimum_size = Vector2(100, 42)
		spin.add_theme_font_size_override("font_size", 21)
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stats.add_child(spin)
		fields[key] = spin
		spin.value_changed.connect(func(_value: float) -> void: _update_draft())
	Style.label(_form, "SOURCE ABILITY", 16, Style.GOLD)
	var ability := Style.label(_form, str(_draft.source_ability), 17, Style.MUTED)
	ability.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var notes := Style.label(_form, str(_draft.notes), 16, Style.MUTED)
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_building = false
	_update_preview()
	_status.text = "Saved custom mapping." if catalog.overrides.has(id) else "Automatic mapping. Change a field to customize this card."
	_render_cards()

func _read_fields() -> Dictionary:
	var value := {}
	for key: String in fields:
		if key == "element":
			value[key] = fields[key].get_selected_id()
		elif key == "kind":
			value[key] = Catalog.KINDS[fields[key].selected]
		elif key == "ability":
			value[key] = Catalog.ABILITIES[fields[key].selected]
		else:
			value[key] = int(fields[key].value)
	return value

func _update_draft() -> void:
	if _building:
		return
	_draft.merge(_read_fields(), true)
	_dirty = false
	for key: String in fields:
		if _draft[key] != catalog.cards[selected_id][key]:
			_dirty = true
	_update_preview()
	_status.text = "Unsaved changes · Save mapping to use these values in future games." if _dirty else "Mapping matches the current saved values."

func _update_preview() -> void:
	_detail.update_card(Adapter.make_instance(_draft), true, null, true)
	_save_button.disabled = not _dirty
	_reset_button.disabled = not catalog.overrides.has(selected_id)
	fields.block.editable = _draft.kind == "shield"
	fields.attack.editable = _draft.kind in ["creature", "weapon"]
	fields.hp.editable = _draft.kind == "creature"

func _save_card() -> void:
	if selected_id.is_empty():
		return
	var previous: Dictionary = catalog.overrides.duplicate(true)
	catalog.overrides[selected_id] = _read_fields()
	var result: Error = catalog.save_overrides()
	if result != OK:
		catalog.overrides = previous
		_status.text = "Could not save mapping (%s). Your draft is still available." % error_string(result)
		return
	catalog.rebuild(CardDatabase.get_all_cards())
	_select_card(selected_id)
	_filter_cards()
	_status.text = "Saved %s. Future games use this mapping." % _draft.name

func _reset_card() -> void:
	if selected_id.is_empty():
		return
	var previous: Dictionary = catalog.overrides.duplicate(true)
	catalog.overrides.erase(selected_id)
	var result: Error = catalog.save_overrides()
	if result != OK:
		catalog.overrides = previous
		_status.text = "Could not reset mapping (%s)." % error_string(result)
		return
	catalog.rebuild(CardDatabase.get_all_cards())
	_select_card(selected_id)
	_filter_cards()
	_status.text = "Automatic mapping restored for %s." % _draft.name

func _confirm_discard(callback: Callable) -> void:
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Unsaved mapping", "Discard the unsaved changes to %s?" % _draft.name, "Discard changes")
	add_child(dialog)
	dialog.confirmed.connect(func() -> void:
		_dirty = false
		dialog.queue_free()
		callback.call())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

func _request_close() -> void:
	if _dirty:
		_confirm_discard(func() -> void: closed.emit())
	else:
		closed.emit()
