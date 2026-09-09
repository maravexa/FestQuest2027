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
const SHIPPED_EXOTIC_DIRS: Array[String] = [
	"res://shared/data/decks/exotic/",
	"res://shared/data/decks/s26/exotic/",
]

var current_deck_name: StringName = &""


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_build_ui()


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

	var panel := PanelContainer.new()
	panel.custom_minimum_size = POPUP_MIN_SIZE
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)

	var title := Label.new()
	title.text = "CHOOSE YOUR DECK"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UITouch.font_px(26))
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	column.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)

	var decks: Array[DeckDefinition] = available_decks()
	decks.sort_custom(func(a: DeckDefinition, b: DeckDefinition) -> bool:
		return String(a.deck_name) < String(b.deck_name))
	if decks.is_empty():
		var empty := Label.new()
		empty.text = "No saved decks — build one in the Deck Builder first."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty.add_theme_font_size_override("font_size", UITouch.font_px(18))
		empty.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		scroll.add_child(empty)
	else:
		var grid := GridContainer.new()
		grid.columns = COLUMN_COUNT
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		scroll.add_child(grid)
		var tiles: Array[Button] = []
		var focus_tile: Button = null
		for deck: DeckDefinition in decks:
			var tile := _make_deck_tile(deck)
			grid.add_child(tile)
			tiles.append(tile)
			if focus_tile == null or deck.deck_name == current_deck_name:
				focus_tile = tile
		grid.resized.connect(func() -> void: _resize_tiles(grid, tiles))
		_resize_tiles.call_deferred(grid, tiles)
		if focus_tile != null:
			focus_tile.grab_focus.call_deferred()

	var close := Button.new()
	close.text = "CLOSE"
	MenuStyle.style_menu_button(close, 18, 180, 44)
	close.pressed.connect(func() -> void: dismissed.emit())
	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	close_row.add_child(close)
	column.add_child(close_row)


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
	label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD if selected else alt)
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
