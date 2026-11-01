extends DeckHeader
## Reuses the shared deck header and its portrait popup for the Original element mark.
signal mark_selected(element: int)
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
var definitions: Dictionary = {}
var identity: Dictionary = {}

func refresh_elements(deck: Dictionary, cards: Dictionary) -> void:
	identity = deck.duplicate(true)
	definitions = cards
	_deck = DeckDefinition.new()
	_card_ids.clear()
	for id: String in deck.get("cards", []):
		_card_ids.append(StringName(id))
	var element := int(deck.get("mark", 1))
	count_button.text = ""
	count_button.icon = Adapter.pip_texture(element)
	count_button.expand_icon = true
	count_button.custom_minimum_size = Vector2.ONE * portrait_size
	count_button.add_theme_constant_override("icon_max_width", portrait_size - 10)
	MenuStyle.style_navigation_button(count_button, Adapter.element_text_color(element))
	count_button.tooltip_text = "Deck element: %s" % Catalog.ELEMENTS[element]
	var portrait_id := str(deck.get("portrait_card_id", ""))
	_portrait.texture = _portrait_art(definitions.get(portrait_id, {}))
	if _portrait.texture == null:
		_portrait.texture = Adapter.pip_texture(element)
	portrait_button.disabled = _card_ids.is_empty()
	if is_tray_open():
		_build_tray_content()

func icon_choices() -> Array[StringName]:
	var result: Array[StringName] = []
	for id: StringName in _card_ids:
		if definitions.has(str(id)) and not id in result:
			result.append(id)
	return result

func _build_tray_content() -> void:
	for child: Node in _content.get_children():
		child.free()
	var title := Label.new()
	title.text = "CHOOSE DECK PORTRAIT" if _picking_portrait else "CHOOSE DECK ELEMENT"
	UITextStandard.apply(title, UITextStandard.Role.TITLE)
	_content.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(scroll)
	_grid = GridContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(_grid)
	if _picking_portrait:
		for id: StringName in icon_choices():
			_grid.add_child(_portrait_tile(id))
	else:
		for element: int in range(1, 13):
			var button := Button.new()
			button.text = Catalog.ELEMENTS[element]
			button.icon = Adapter.pip_texture(element)
			button.expand_icon = true
			button.add_theme_constant_override("icon_max_width", 34)
			MenuStyle.style_menu_button(button, 19, 166, 76)
			MenuStyle.style_navigation_button(button, Adapter.element_text_color(element))
			button.pressed.connect(func() -> void:
				close_tray()
				mark_selected.emit(element))
			_grid.add_child(button)
	var close := Button.new()
	close.text = "CLOSE"
	MenuStyle.style_menu_button(close, 18, 0, 44)
	close.pressed.connect(close_tray)
	_content.add_child(close)
	_layout_tray()
	close.grab_focus()

func _portrait_tile(id: StringName) -> Button:
	var card: Dictionary = definitions[str(id)]
	var button := Button.new()
	button.custom_minimum_size = Vector2(144, 164)
	button.tooltip_text = card.name
	button.toggle_mode = true
	button.button_pressed = str(identity.get("portrait_card_id", "")) == str(id)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 5
	column.offset_top = 5
	column.offset_right = -5
	column.offset_bottom = -5
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(column)
	var art := TextureRect.new()
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.texture = _portrait_art(card)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(art)
	var caption := Label.new()
	caption.text = card.name
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_font_size_override("font_size", 16)
	column.add_child(caption)
	button.pressed.connect(func() -> void:
		close_tray()
		portrait_selected.emit(id))
	return button

func _layout_tray() -> void:
	if _panel == null:
		return
	var viewport := get_viewport_rect().size
	_panel.size = Vector2(740, 550 if _picking_portrait else 450).min(viewport - Vector2(32, 32))
	_panel.position = (viewport - _panel.size) * 0.5
	if _grid != null:
		_grid.columns = maxi(1, int((_panel.size.x - 32) / 156.0))

func _portrait_art(card: Dictionary) -> Texture2D:
	return Adapter.card_art(card)
