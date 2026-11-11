extends ProfileCreatorOverlay
## Existing profile: reuse the core starter carousel, artwork tiles and detail columns.
signal starter_chosen(element: int)
signal profile_invalidated
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
var catalog
var service
var profile_scope := ""
var _chosen_element := 1
var starter_choices:Array = range(1,13)
var starter_labels:Array = Catalog.ELEMENTS

func configure(source_catalog, source_service, choices:Array = [], labels:Array = []) -> void:
	if not choices.is_empty():starter_choices=choices.duplicate()
	if not labels.is_empty():starter_labels=labels.duplicate()
	catalog = source_catalog
	service = source_service
	profile_scope = ProfileMgr.get_profile_dir()
	allow_cancel = true
	collect_username = false
	confirm_text = "CHOOSE STARTER"
	preview_factory = func() -> CardDetailCreaturePanel: return Detail.new()
	deck_art_provider = func(definition:CardDefinition)->Texture2D:return Adapter.focused_card_art(definition.get_meta("iconic_elements",{}))

func _ready() -> void:
	for element: int in starter_choices:
		_guilds.append(element)
	_build_ui()
	_show_page(0)
	_confirm.grab_focus()
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: _profile_changed())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: _profile_changed())
	ProfileMgr.profile_deleted.connect(_profile_changed)
	var loader := get_node_or_null("/root/ModLoader")
	if loader != null:
		loader.mod_enabled_changed.connect(func(id: StringName, enabled: bool) -> void:
			if str(id) == "iconic_elements" and not enabled:
				canceled.emit())

func _show_page(index: int) -> void:
	_page = posmod(index, starter_choices.size())
	_chosen_element = int(starter_choices[_page])
	var source: Dictionary = catalog.starter_definition(_chosen_element)
	_selected_stem = str(source.id)
	_faction_title.text = "%s   (%d / %d)" % [starter_labels[_chosen_element], _page+1, starter_choices.size()]
	var mark:int=int(source.mark)
	var color := Adapter.element_text_color(mark)
	_faction_title.add_theme_color_override("font_color", color)
	MenuStyle.apply_popup_panel(_faction_panel, color)
	_clear(_picker_column)
	_clear(_detail_column)
	_deck_buttons.clear()
	var display := DeckDefinition.new()
	display.deck_name = str(source.name)
	var face: CardDefinition
	for id: String in source.cards:
		display.card_ids.append(StringName(id))
		if face == null and catalog.cards[id].kind == "creature":
			face = service.card_definition(id)
	var deck_button := _make_deck_button(_selected_stem, display, _chosen_element, face)
	deck_button.tooltip_text = str(source.name)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		deck_button.add_theme_stylebox_override(state, _faction_stylebox(Color(0.08, 0.08, 0.1), color))
	_picker_column.add_child(deck_button)
	_deck_buttons[_selected_stem] = deck_button
	deck_button.button_pressed = true
	Style.label(_detail_column, str(source.name), 42, color)
	var summary := RichTextLabel.new()
	summary.bbcode_enabled = true
	summary.fit_content = true
	summary.scroll_active = false
	summary.add_theme_font_size_override("normal_font_size", 24)
	summary.text = "%d cards · Mark %s" % [source.cards.size(), Adapter.quanta_bbcode(1, mark)]
	_detail_column.add_child(summary)
	var counts: Dictionary = service.count_cards(source.cards)
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_column.add_child(grid)
	var preview_id := ""
	for id: String in counts:
		var definition: CardDefinition = service.card_definition(id)
		definition.set_meta("detached_preview", true)
		var tile := _make_card_tile(definition, int(counts[id]))
		tile.tooltip_text = str(definition.card_name)
		grid.add_child(tile)
		if preview_id.is_empty() or catalog.cards[preview_id].kind != "creature" and catalog.cards[id].kind == "creature":
			preview_id = id
	if not preview_id.is_empty():
		_show_card(service.card_definition(preview_id))
	_refresh_confirm()

func _select_deck(_stem: String) -> void:
	_refresh_confirm()

func _show_card(definition: CardDefinition) -> void:
	if definition == null:
		return
	_set_preview_mode(false)
	_preview_panel.update_presentation(Adapter.presentation(definition.get_meta("iconic_elements", {})))

func _refresh_confirm() -> void:
	if _confirm == null:
		return
	_confirm.disabled = _selected_stem.is_empty() or not service.error.is_empty()
	_style_confirm(not _confirm.disabled)
	_status.text = service.error

func _on_confirm() -> void:
	if profile_scope != ProfileMgr.get_profile_dir():
		profile_invalidated.emit()
		return
	var result: Error = service.choose_starter(_chosen_element)
	if result != OK:
		_status.text = service.error if not service.error.is_empty() else "Unable to save this starter. Try again."
		return
	starter_chosen.emit(_chosen_element)

func _profile_changed() -> void:
	if profile_scope != ProfileMgr.get_profile_dir():
		profile_invalidated.emit()
