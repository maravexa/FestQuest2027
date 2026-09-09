## SavedDeckPickerPopup — reusable in-game modal for choosing one of the active profile's saved
## Standard decks.  It deliberately mirrors Quickplay's three-column, art-first deck grid while
## omitting Quickplay's Random tile and shipped-deck catalogue.  Developer profiles still see the
## Exotic decks DeckMgr seeds into their saved roster when dev tools are enabled.
class_name SavedDeckPickerPopup
extends Control

signal deck_picked(deck: DeckDefinition)
signal dismissed

const COLUMN_COUNT: int = 3
const TILE_MIN_SIZE: Vector2 = Vector2(150, 150)
const POPUP_MIN_SIZE: Vector2 = Vector2(660, 520)
const NAME_BAND_HEIGHT: float = 34.0
const VIEWPORT_FILL: float = 0.8
const SHIPPED_EXOTIC_DIRS: Array[String] = [
	"res://shared/data/decks/exotic/",
	"res://shared/data/decks/s26/exotic/",
]

var current_deck_name: StringName = &""
var _panel: PanelContainer = null
var _scroll: ScrollContainer = null
var _sort_buttons: Array[Button] = []
var _sort_by_faction: bool = false
var _decks: Array[DeckDefinition] = []
var _deck_tiles: Array[Button] = []


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_build_ui()
	resized.connect(_resize_popup)
	_resize_popup.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	dismissed.emit()


func _build_ui() -> void:
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.62)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			dismissed.emit())
	add_child(catcher)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = POPUP_MIN_SIZE
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(_panel)
	center.add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_panel.add_child(column)

	var title := Label.new()
	title.text = "CHOOSE YOUR DECK"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(title, UITextStandard.Role.TITLE,
		{"base_size": 26, "color": MenuStyle.POPUP_BORDER_GOLD})
	column.add_child(title)

	var sort_row := HBoxContainer.new()
	sort_row.alignment = BoxContainer.ALIGNMENT_CENTER
	sort_row.add_theme_constant_override("separation", 10)
	column.add_child(sort_row)
	for spec: Dictionary in [
		{"text": "A–Z", "faction": false},
		{"text": "FACTION", "faction": true},
	]:
		var sort_button := Button.new()
		sort_button.text = str(spec["text"])
		sort_button.toggle_mode = true
		sort_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		MenuStyle.style_menu_button(sort_button, 18, 0, 44)
		sort_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITextStandard.attach(sort_button, UITextStandard.Role.HEADER,
			{"base_size": 18, "keep_color": true})
		sort_button.pressed.connect(_set_sort_mode.bind(bool(spec["faction"])))
		sort_row.add_child(sort_button)
		_sort_buttons.append(sort_button)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_scroll)

	_decks = available_decks()
	_rebuild_grid()

	var close := Button.new()
	close.text = "CLOSE"
	MenuStyle.style_menu_button(close, 18, 180, 44)
	UITextStandard.attach(close, UITextStandard.Role.HEADER,
		{"base_size": 18, "keep_color": true})
	close.pressed.connect(func() -> void: dismissed.emit())
	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	close_row.add_child(close)
	column.add_child(close_row)


func _resize_popup() -> void:
	if _panel == null:
		return
	var available: Vector2 = size - Vector2(32, 32)
	_panel.custom_minimum_size = Vector2(
		minf(available.x, maxf(POPUP_MIN_SIZE.x, size.x * VIEWPORT_FILL)),
		minf(available.y, maxf(POPUP_MIN_SIZE.y, size.y * VIEWPORT_FILL)))


func _set_sort_mode(by_faction: bool) -> void:
	_sort_by_faction = by_faction
	_rebuild_grid()


func _rebuild_grid() -> void:
	if _scroll == null:
		return
	for child: Node in _scroll.get_children():
		_scroll.remove_child(child)
		child.queue_free()
	_deck_tiles.clear()
	for i: int in _sort_buttons.size():
		var active: bool = (i == 1) == _sort_by_faction
		_sort_buttons[i].button_pressed = active
		MenuStyle.style_tab_state(_sort_buttons[i], active)
	_decks.sort_custom(func(a: DeckDefinition, b: DeckDefinition) -> bool:
		if _sort_by_faction:
			var faction_a: int = MultiplayerSession.deck_guild_of(a)
			var faction_b: int = MultiplayerSession.deck_guild_of(b)
			if faction_a != faction_b:
				return faction_a < faction_b
		return String(a.deck_name).naturalnocasecmp_to(String(b.deck_name)) < 0)
	if _decks.is_empty():
		var empty := Label.new()
		empty.text = "No saved decks — build one in the Deck Builder first."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITextStandard.attach(empty, UITextStandard.Role.BODY,
			{"base_size": 18, "color": UITextStandard.COLOR_MUTED})
		_scroll.add_child(empty)
	else:
		var grid := GridContainer.new()
		grid.columns = COLUMN_COUNT
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		_scroll.add_child(grid)
		var tiles: Array[Button] = []
		var focus_tile: Button = null
		for deck: DeckDefinition in _decks:
			var tile := _make_deck_tile(deck)
			grid.add_child(tile)
			tiles.append(tile)
			_deck_tiles.append(tile)
			if focus_tile == null or deck.deck_name == current_deck_name:
				focus_tile = tile
		grid.resized.connect(func() -> void: _resize_tiles(grid, tiles))
		_resize_tiles.call_deferred(grid, tiles)
		if focus_tile != null:
			focus_tile.grab_focus.call_deferred()


## DeckMgr's roster is the saved/custom source of truth. Dev mode deliberately seeds shipped
## Exotic decks into that roster; when it is off, filter those exact shipped names back out even if
## they remain in a profile that previously enabled dev tools.
static func available_decks() -> Array[DeckDefinition]:
	var decks: Array[DeckDefinition] = DeckMgr.get_all_decks()
	if DevTools.is_dev_tools_enabled():
		return decks
	var shipped_names: Dictionary = {}
	for dir_path: String in SHIPPED_EXOTIC_DIRS:
		for path: String in ResourceLibrary.list_resource_paths(dir_path):
			var shipped: DeckDefinition = load(path) as DeckDefinition
			if shipped != null:
				shipped_names[StringName(shipped.deck_name)] = true
	return decks.filter(func(deck: DeckDefinition) -> bool:
		return not shipped_names.has(StringName(deck.deck_name)))


func _resize_tiles(grid: GridContainer, tiles: Array[Button]) -> void:
	if not is_instance_valid(grid):
		return
	var gap: float = float(grid.get_theme_constant("h_separation") * (COLUMN_COUNT - 1))
	var side: float = maxf(TILE_MIN_SIZE.x, floorf((grid.size.x - gap) / COLUMN_COUNT))
	for tile: Button in tiles:
		if is_instance_valid(tile):
			tile.custom_minimum_size = Vector2(side, side)


func _make_deck_tile(deck: DeckDefinition) -> Button:
	var guild: int = MultiplayerSession.deck_guild_of(deck)
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))
	var selected: bool = deck.deck_name == current_deck_name

	var tile := Button.new()
	tile.text = ""
	tile.clip_contents = true
	tile.custom_minimum_size = TILE_MIN_SIZE
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.add_theme_stylebox_override("normal", _tile_style(dark, alt, 5 if selected else 2))
	tile.add_theme_stylebox_override("hover", _tile_style(fill.darkened(0.5), Color.WHITE, 4))
	tile.add_theme_stylebox_override("pressed", _tile_style(fill.darkened(0.7), alt, 3))
	tile.add_theme_stylebox_override("focus", _tile_style(fill.darkened(0.55), Color.WHITE, 6))

	var picture := TextureRect.new()
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.offset_left = 4
	picture.offset_top = 4
	picture.offset_right = -4
	picture.offset_bottom = -4
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card_id: StringName = deck.get_profile_card_id(CardDatabase)
	picture.texture = CardDatabase.get_card_texture(card_id) if card_id != &"" else null
	picture.modulate = Color.WHITE if picture.texture != null else dark
	tile.add_child(picture)

	var band := PanelContainer.new()
	band.anchor_left = 0.0
	band.anchor_right = 1.0
	band.anchor_top = 1.0
	band.anchor_bottom = 1.0
	band.offset_left = 4
	band.offset_right = -4
	band.offset_top = -NAME_BAND_HEIGHT - 4.0
	band.offset_bottom = -4
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band_style := StyleBoxFlat.new()
	band_style.bg_color = Color(0, 0, 0, 0.72)
	band.add_theme_stylebox_override("panel", band_style)
	tile.add_child(band)

	var label := Label.new()
	label.text = ("✓ " if selected else "") + String(deck.deck_name)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UITextStandard.attach(label, UITextStandard.Role.HEADER,
		{"base_size": 16, "color": MenuStyle.POPUP_BORDER_GOLD if selected else alt})
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(label)

	tile.pressed.connect(func() -> void: deck_picked.emit(deck))
	return tile


func _tile_style(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(6)
	return style
