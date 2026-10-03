## Compact deck identity: count tray and an automatically saved Icon portrait choice.
class_name DeckHeader
extends HBoxContainer

signal portrait_selected(card_id: StringName)

var portrait_size: int = int(ProfileBar.PORTRAIT_SIZE)

var count_button: Button
var portrait_button: Button
var _portrait: TextureRect
var _deck: DeckDefinition
var _card_ids: Array[StringName] = []
var _limit: int = 40
var _layer: CanvasLayer
var _overlay: Control
var _panel: PanelContainer
var _content: VBoxContainer
var _grid: GridContainer
var _picking_portrait: bool = false
var _focus_before: Control

func _ready() -> void:
	add_theme_constant_override("separation", 10)
	count_button = Button.new()
	MenuStyle.style_menu_button(count_button, int(portrait_size * 0.62), 0, portrait_size)
	count_button.size_flags_vertical = Control.SIZE_FILL
	count_button.tooltip_text = "Deck composition"
	count_button.pressed.connect(_open_tray.bind(false))
	add_child(count_button)
	portrait_button = Button.new()
	portrait_button.custom_minimum_size = Vector2.ONE * portrait_size
	portrait_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait_button.tooltip_text = "Choose a deck portrait"
	portrait_button.pressed.connect(_open_tray.bind(true))
	add_child(portrait_button)
	_portrait = TextureRect.new()
	_portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait.offset_left = 6
	_portrait.offset_top = 6
	_portrait.offset_right = -6
	_portrait.offset_bottom = -6
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_button.add_child(_portrait)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			close_tray())
	refresh(_card_ids, _limit, _deck)

func refresh(ids: Array[StringName], limit: int, deck: DeckDefinition) -> void:
	_card_ids = ids.duplicate()
	_limit = limit
	_deck = deck.duplicate(false) as DeckDefinition if deck != null else null
	if _deck != null:
		_deck.card_ids = _card_ids.duplicate()
	if count_button == null:
		return
	count_button.text = "%d/%d" % [_card_ids.size(), _limit]
	var color := Color.WHITE
	if _card_ids.size() == _limit:
		color = Color("#66CC66")
	elif _card_ids.size() > _limit:
		color = Color("#CCAA33")
	for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		count_button.add_theme_color_override(state, color)
	var profile: StringName = _deck.get_profile_card_id(CardDatabase) if _deck != null else &""
	var texture: Texture2D = CardDatabase.get_card_texture(profile) if profile != &"" else null
	var card: CardDefinition = CardDatabase.get_card(profile) if profile != &"" else null
	var fill: Color = Constants.GUILD_FILL_COLORS.get(card.faction, Color.GRAY) if card != null else Color.GRAY
	_portrait.texture = texture if texture != null else DropdownBadgeFactory.color_swatch(fill)
	portrait_button.disabled = deck == null
	portrait_button.tooltip_text = "Choose a deck portrait" if deck != null else "Save or select a deck to choose its portrait"
	if is_tray_open():
		_build_tray_content()

func icon_choices() -> Array[StringName]:
	var out: Array[StringName] = []
	if _deck == null:
		return out
	for id: StringName in _card_ids:
		var card: CardDefinition = CardDatabase.get_card(id)
		if card != null and card.card_class == Constants.CardClass.ICON and id not in out:
			out.append(id)
	return out

func class_counts() -> Dictionary:
	var counts: Dictionary = {"Icons": 0, "Minions": 0, "Gear": 0, "Specials": 0, "Unknown": 0}
	var names: Array[String] = ["Icons", "Minions", "Gear", "Specials"]
	for id: StringName in _card_ids:
		var card: CardDefinition = CardDatabase.get_card(id)
		var name: String = names[card.card_class] if card != null and card.card_class < names.size() else "Unknown"
		counts[name] += 1
	return counts

func is_tray_open() -> bool:
	return _overlay != null and _overlay.visible

func _input(event: InputEvent) -> void:
	if is_tray_open() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_tray()

func close_tray() -> void:
	if _overlay != null:
		_overlay.hide()
	if is_instance_valid(_focus_before) and _focus_before.is_visible_in_tree():
		_focus_before.grab_focus()
	_focus_before = null

func _open_tray(portrait: bool) -> void:
	if portrait and _deck == null:
		return
	_picking_portrait = portrait
	_focus_before = get_viewport().gui_get_focus_owner()
	if _overlay == null:
		_layer = CanvasLayer.new()
		_layer.layer = 100
		add_child(_layer)
		_overlay = Control.new()
		_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_layer.add_child(_overlay)
		var shade := ColorRect.new()
		shade.color = Color(0, 0, 0, 0.55)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		shade.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.pressed:
				close_tray())
		_overlay.add_child(shade)
		_panel = PanelContainer.new()
		MenuStyle.apply_popup_panel(_panel)
		var panel_style: StyleBoxFlat = _panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
		panel_style.bg_color.a = 0.98
		_panel.add_theme_stylebox_override("panel", panel_style)
		_overlay.add_child(_panel)
		_content = VBoxContainer.new()
		_content.add_theme_constant_override("separation", 14)
		_panel.add_child(_content)
		_overlay.resized.connect(_layout_tray)
	_overlay.show()
	_build_tray_content()

func _build_tray_content() -> void:
	for child: Node in _content.get_children():
		child.free()
	_grid = null
	var title := Label.new()
	title.text = "Choose Deck Portrait" if _picking_portrait else "Deck Composition"
	UITextStandard.apply(title, UITextStandard.Role.TITLE)
	_content.add_child(title)
	if _picking_portrait:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_content.add_child(scroll)
		_grid = GridContainer.new()
		_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_grid.add_theme_constant_override("h_separation", 12)
		_grid.add_theme_constant_override("v_separation", 12)
		scroll.add_child(_grid)
		for id: StringName in icon_choices():
			_grid.add_child(_portrait_tile(id))
		if _grid.get_child_count() == 0:
			var empty := Label.new()
			empty.text = "This deck has no Icons to choose from."
			UITextStandard.apply(empty, UITextStandard.Role.BODY)
			_grid.add_child(empty)
	else:
		var counts: Dictionary = class_counts()
		for name: String in counts:
			if name == "Unknown" and counts[name] == 0:
				continue
			var label := Label.new()
			label.text = "%s: %d" % [name, counts[name]]
			UITextStandard.apply(label, UITextStandard.Role.SUBTITLE)
			_content.add_child(label)
	var close := Button.new()
	close.text = "Close"
	MenuStyle.style_menu_button(close, 18, 0, 44)
	close.pressed.connect(close_tray)
	_content.add_child(close)
	_layout_tray()
	close.grab_focus()

func _portrait_tile(id: StringName) -> Button:
	var card: CardDefinition = CardDatabase.get_card(id)
	var button := Button.new()
	button.custom_minimum_size = Vector2(160, 200)
	button.tooltip_text = card.card_name
	button.toggle_mode = true
	button.button_pressed = _deck.get_profile_card_id(CardDatabase) == id
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 6
	column.offset_top = 6
	column.offset_right = -6
	column.offset_bottom = -6
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(column)
	var art := TextureRect.new()
	art.custom_minimum_size.y = 140
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.texture = CardDatabase.get_card_texture(id)
	if art.texture == null:
		art.texture = DropdownBadgeFactory.color_swatch(Constants.GUILD_FILL_COLORS.get(card.faction, Color.GRAY))
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(art)
	var caption := Label.new()
	caption.text = card.card_name
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.apply(caption, UITextStandard.Role.BODY)
	column.add_child(caption)
	button.pressed.connect(func() -> void:
		close_tray()
		portrait_selected.emit(id))
	return button

func _layout_tray() -> void:
	if _panel == null:
		return
	var viewport: Vector2 = get_viewport_rect().size
	var desired := Vector2(740, 540) if _picking_portrait else Vector2(360, 320)
	_panel.size = desired.min(viewport - Vector2(32, 32))
	_panel.position = (viewport - _panel.size) * 0.5
	if _grid != null:
		_grid.columns = maxi(1, int((_panel.size.x - 32) / 172.0))
