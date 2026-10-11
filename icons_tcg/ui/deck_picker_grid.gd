## Deck catalogue with a scrollable art grid, compact search, and optional full faction filters.
extends VBoxContainer

signal entry_picked(entry: Dictionary)
signal tiles_rebuilt
const COLUMN_COUNT: int = 4
const TILE_MIN_SIZE := Vector2(90, 90)
var current_key: String = ""
var catalog_label: String = ""
var show_catalog_heading := true
var catalog_filters_visible := true
var search_context_menu_enabled := true
var _entries: Array = []
var _search: LineEdit
var _scroll: ScrollContainer
var _filters: VBoxContainer
var _filter_toolbar: GridContainer
var _filter_toggle: Button
var _filters_expanded: bool = false
var footer: HBoxContainer
var _filter_scroll: ScrollContainer
var _faction_grids: Array[GridContainer] = []
var _size_buttons: Array[Button] = []
var _deck_size: int = -1
const FILTER_FONT_SIZE: int = 18
var _season: int = -1
var _guild: int = -1
var _buttons: Array[Button] = []
var _deck_tiles: Array[Button] = []

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_filter_toggle = Button.new()
	MenuStyle.style_menu_button(_filter_toggle, FILTER_FONT_SIZE, 0, 36)
	_filter_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_toggle.clip_text = true
	_filter_toggle.pressed.connect(func() -> void: set_filters_expanded(not _filters_expanded))
	add_child(_filter_toggle)
	_filter_scroll = ScrollContainer.new()
	_filter_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_filter_scroll.visible = false
	add_child(_filter_scroll)
	_filters = VBoxContainer.new()
	_filters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filters.add_theme_constant_override("separation", 8)
	_filter_scroll.add_child(_filters)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	footer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	add_child(footer)
	_search = LineEdit.new()
	_search.context_menu_enabled = search_context_menu_enabled
	_search.placeholder_text = "Search decks…"
	_search.custom_minimum_size.y = UITouch.button_height(40)
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_text: String) -> void: _rebuild_grid())
	_search.text_submitted.connect(func(_text: String) -> void:
		if not _deck_tiles.is_empty():
			entry_picked.emit(_deck_tiles[0].get_meta("entry")))
	footer.add_child(_search)
	_filter_toggle.visible = catalog_filters_visible
	resized.connect(_layout_filters)
	_scroll.resized.connect(_layout_catalog)
	refresh_filters()
	_rebuild_grid()

func set_entries(entries: Array) -> void:
	_entries.clear()
	for source: Dictionary in entries:
		var entry: Dictionary = source.duplicate()
		var deck: DeckDefinition = entry.get("deck")
		if deck == null:
			continue
		entry["xl"] = bool(entry.get("xl", deck.card_ids.size() > 40))
		# Dictionary.get evaluates its default before the call, which would run the core CardDatabase
		# fallback even for detached catalogues that supplied an explicit group.
		entry["guild"] = int(entry.group_key) if entry.has("group_key") else guild_of(deck)
		entry["seasons"] = deck.get_season_set(CardDatabase)
		_entries.append(entry)
	if is_node_ready():
		refresh_filters()
		_rebuild_grid()

func configure_catalog(title: String, show_heading: bool = true, filters_visible: bool = true) -> void:
	catalog_label = title
	show_catalog_heading = show_heading
	catalog_filters_visible = filters_visible
	if _filter_toggle != null:
		_filter_toggle.visible = filters_visible
		if not filters_visible:
			set_filters_expanded(false)

func focus_search() -> void:
	if _search != null:
		_search.grab_focus.call_deferred()

func set_search_context_menu_enabled(enabled: bool) -> void:
	search_context_menu_enabled = enabled
	if _search != null:
		_search.context_menu_enabled = enabled

func get_visible_entry_buttons() -> Array[Button]:
	return _deck_tiles.duplicate()

func refresh_catalog() -> void:
	_rebuild_grid()

func refresh_filters() -> void:
	for child: Node in _filters.get_children():
		_filters.remove_child(child)
		child.queue_free()
	_buttons.clear()
	_size_buttons.clear()
	_faction_grids.clear()
	var toolbar := GridContainer.new()
	_filter_toolbar = toolbar
	toolbar.columns = 4
	toolbar.add_theme_constant_override("h_separation", 8)
	toolbar.add_theme_constant_override("v_separation", 8)
	_filters.add_child(toolbar)
	var all := Button.new()
	all.text = "ALL FACTIONS"
	MenuStyle.style_menu_button(all, FILTER_FONT_SIZE, 0, 40)
	all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	all.pressed.connect(func() -> void: _set_filter(-1, -1))
	toolbar.add_child(all)
	for mode: int in ([-1, 0, 1] if catalog_label.is_empty() else []):
		var button := Button.new()
		button.text = "ALL DECKS" if mode < 0 else ("STANDARD" if mode == 0 else "XL")
		MenuStyle.style_menu_button(button, FILTER_FONT_SIZE, 0, 40)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.set_meta("mode", mode)
		button.pressed.connect(_set_size_filter.bind(mode))
		toolbar.add_child(button)
		_size_buttons.append(button)
	for season: int in [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]:
		if not _entries.any(func(entry: Dictionary) -> bool: return season in entry["seasons"]):
			continue
		var section := HBoxContainer.new()
		section.add_theme_constant_override("separation", 16)
		_filters.add_child(section)
		var title := Button.new()
		title.text = str(Constants.Season.keys()[season])
		MenuStyle.style_menu_button(title, FILTER_FONT_SIZE, 80, 40)
		title.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		title.set_meta("season", season)
		title.set_meta("guild", -1)
		title.pressed.connect(func() -> void: _set_filter(season, -1))
		section.add_child(title)
		_buttons.append(title)
		var factions := GridContainer.new()
		factions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		factions.add_theme_constant_override("h_separation", 8)
		factions.add_theme_constant_override("v_separation", 8)
		section.add_child(factions)
		_faction_grids.append(factions)
		for guild: int in Constants.GUILD_LOAD_ORDER:
			if Constants.GUILD_SEASON_MAP.get(guild, -1) != season:
				continue
			var button: Button = preload("res://icons_tcg/ui/faction_filter_button.gd").create(guild)
			button.add_theme_font_size_override("font_size", FILTER_FONT_SIZE)
			button.custom_minimum_size.y = UITouch.button_height(40)
			button.set_meta("season", season)
			button.set_meta("guild", guild)
			button.pressed.connect(func() -> void: _set_filter(season, guild))
			factions.add_child(button)
			_buttons.append(button)
	_update_filter_highlights()
	_layout_filters.call_deferred()

func set_filters_expanded(expanded: bool) -> void:
	_filters_expanded = expanded
	_filter_scroll.visible = expanded
	_update_filter_highlights()
	_layout_filters.call_deferred()


func _layout_filters() -> void:
	if _filter_scroll == null:
		return
	_filter_toolbar.columns = 4 if size.x >= 680 else 2
	var cell_width: float = 140
	for button: Button in _buttons:
		if int(button.get_meta("guild")) >= 0:
			cell_width = maxf(cell_width, button.get_theme_font("font").get_string_size(
				button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FILTER_FONT_SIZE).x + 24)
	var usable: float = maxf(1, size.x - 132)
	var columns: int = maxi(1, floori((usable + 8) / (cell_width + 8)))
	for grid: GridContainer in _faction_grids:
		for child: Node in grid.get_children():
			if not child is Button:
				grid.remove_child(child)
				child.queue_free()
		grid.columns = columns
		for button: Button in grid.get_children():
			button.custom_minimum_size.x = cell_width
		while grid.get_child_count() < columns:
			var spacer := Control.new()
			spacer.custom_minimum_size.x = cell_width
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(spacer)
	_filter_scroll.custom_minimum_size.y = minf(
		maxf(100, size.y * 0.35), _filters.get_combined_minimum_size().y)

func _set_size_filter(mode: int) -> void:
	_deck_size = mode
	_update_filter_highlights()
	_rebuild_grid()

func _update_filter_highlights() -> void:
	for button: Button in _buttons:
		var active: bool = int(button.get_meta("season")) == _season and int(button.get_meta("guild")) == _guild
		# Keep text at full contrast; indicate the selected filter with its border.
		var style: StyleBoxFlat = button.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		if style != null:
			style.set_border_width_all(3 if active else 1)
			style.border_color = Color.WHITE if active else button.get_meta("alt_color", MenuStyle.POPUP_BORDER_GOLD)
			button.add_theme_stylebox_override("normal", style)
	for button: Button in _size_buttons:
		button.add_theme_color_override("font_color", MenuStyle.ACTIVE_TAB_GOLD if int(button.get_meta("mode")) == _deck_size else Color.WHITE)
	var active: PackedStringArray = []
	if _season >= 0:
		active.append(str(Constants.Season.keys()[_season]))
	if _guild >= 0:
		active.append(str(Constants.GUILD_DISPLAY_NAMES.get(_guild, "Unknown faction")))
	if _deck_size >= 0:
		active.append("Standard" if _deck_size == 0 else "XL")
	_filter_toggle.text = "Hide filters" if _filters_expanded else "Show filters"
	if not active.is_empty():
		_filter_toggle.text += " · " + " · ".join(active)
	_filter_toggle.tooltip_text = _filter_toggle.text

func _set_filter(season: int, guild: int) -> void:
	_season = season
	_guild = guild
	_update_filter_highlights()
	_rebuild_grid()

func filtered_entries() -> Array:
	var query: String = _search.text.strip_edges().to_lower() if _search != null else ""
	return _entries.filter(func(entry: Dictionary) -> bool:
		var deck: DeckDefinition = entry["deck"]
		var text: String = str(entry.get("label", deck.deck_name)) + " " + str(entry.get("group_label", Constants.GUILD_DISPLAY_NAMES.get(entry["guild"], "")))
		return (_deck_size < 0 or int(entry["xl"]) == _deck_size) and (query.is_empty() or text.to_lower().contains(query)) and (_guild < 0 or entry["guild"] == _guild) and (_season < 0 or _season in entry["seasons"]))

func set_selection(key: String) -> void:
	current_key = key
	for tile: Button in _deck_tiles:
		var entry: Dictionary = tile.get_meta("entry")
		var selected: bool = str(entry["key"]) == key
		var label: Label = tile.get_child(1).get_child(0)
		label.text = ("✓ " if selected else "") + str(entry.get("label", entry["deck"].deck_name))
		label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD if selected else UITextStandard.COLOR_PRIMARY)

func _rebuild_grid() -> void:
	if _scroll == null:
		return
	for child: Node in _scroll.get_children():
		_scroll.remove_child(child)
		child.queue_free()
	_deck_tiles.clear()
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(content)
	var entries: Array = filtered_entries()
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["xl"] != b["xl"]:
			return not a["xl"]
		if a["guild"] != b["guild"]:
			return Constants.GUILD_LOAD_ORDER.find(a["guild"]) < Constants.GUILD_LOAD_ORDER.find(b["guild"])
		return str(a.get("label", a["deck"].deck_name)).naturalnocasecmp_to(str(b.get("label", b["deck"].deck_name))) < 0)
	var previous: int = -999
	var previous_size: int = -1
	var grid: GridContainer
	for entry: Dictionary in entries:
		var guild: int = entry["guild"]
		var deck_size: int = int(entry["xl"])
		if deck_size != previous_size:
			var size_heading := Label.new()
			size_heading.text = catalog_label if not catalog_label.is_empty() else ("XL DECKS" if deck_size == 1 else "STANDARD DECKS")
			size_heading.visible = show_catalog_heading
			UITextStandard.attach(size_heading, UITextStandard.Role.HEADER, {"context": &"tcg_menu"})
			size_heading.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
			content.add_child(size_heading)
			previous_size = deck_size
			previous = -999
		if guild != previous:
			var heading := Label.new()
			heading.text = str(entry.get("group_label", Constants.GUILD_DISPLAY_NAMES.get(guild, "Other")))
			heading.add_theme_color_override("font_color", ColorUtil.readable_on_dark(entry.get("accent", Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE))))
			UITextStandard.attach(heading, UITextStandard.Role.CAPTION, {"context": &"tcg_menu", "keep_color": true})
			content.add_child(heading)
			grid = GridContainer.new()
			grid.columns = COLUMN_COUNT
			grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_theme_constant_override("h_separation", 10)
			grid.add_theme_constant_override("v_separation", 10)
			content.add_child(grid)
			grid.resized.connect(_resize_group.bind(grid))
			previous = guild
		var tile: Button = _make_deck_tile(entry)
		grid.add_child(tile)
		_deck_tiles.append(tile)
		_resize_group.call_deferred(grid)
	if entries.is_empty():
		var empty := Label.new()
		empty.text = "No decks match these filters."
		content.add_child(empty)
	tiles_rebuilt.emit()

func _layout_catalog() -> void:
	if _scroll == null or _scroll.get_child_count() == 0:
		return
	for child: Node in _scroll.get_child(0).get_children():
		if child is GridContainer:
			_resize_group(child)


func _resize_group(grid: GridContainer) -> void:
	if not is_instance_valid(grid):
		return
	var columns: int = clampi(int((_scroll.size.x - 14) / 150.0), 2, COLUMN_COUNT)
	# On short canvases, reserve room for the size/faction headings and a complete art tile.
	var visible_side: float = maxf(TILE_MIN_SIZE.y, _scroll.size.y - 60.0)
	columns = clampi(maxi(columns, ceili((_scroll.size.x - 14) / (visible_side + 10))), 2, COLUMN_COUNT)
	if grid.columns != columns:
		grid.columns = columns
	for child: Node in grid.get_children():
		if not child is Button:
			grid.remove_child(child)
			child.queue_free()
	# Short faction groups keep the same column width as full groups.
	while grid.get_child_count() < columns:
		var spacer := Control.new()
		spacer.custom_minimum_size.x = TILE_MIN_SIZE.x
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(spacer)
	var tiles: Array[Button] = []
	for child: Node in grid.get_children():
		if child is Button:
			tiles.append(child as Button)
	_resize_tiles(grid, tiles)

static func guild_of(deck: DeckDefinition) -> int:
	var counts: Dictionary = {}
	for id: StringName in deck.card_ids:
		var card: CardDefinition = CardDatabase.get_card(id)
		if card != null:
			counts[card.faction] = int(counts.get(card.faction, 0)) + 1
	var best: int = Constants.GuildFaction.IMPERIAL_LEGION
	for guild: int in counts:
		if int(counts[guild]) > int(counts.get(best, 0)):
			best = guild
	return best

func _resize_tiles(grid: GridContainer, tiles: Array[Button]) -> void:
	if not is_instance_valid(grid):
		return
	for tile: Button in tiles:
		if is_instance_valid(tile):
			tile.custom_minimum_size.y = maxf(TILE_MIN_SIZE.y, tile.size.x)



func _make_deck_tile(entry: Dictionary) -> Button:
	var deck: DeckDefinition = entry["deck"]
	var guild: int = guild_of(deck)
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))
	alt = entry.get("accent", alt)
	var selected: bool = str(entry.get("key", deck.deck_name)) == current_key

	var tile := Button.new()
	tile.set_meta("entry", entry)
	tile.tooltip_text = str(entry.get("label", deck.deck_name))
	if not deck.resource_path.is_empty():
		tile.tooltip_text += "\n" + deck.resource_path.trim_prefix("res://shared/data/decks/")
	tile.text = ""
	tile.clip_contents = true
	tile.custom_minimum_size = TILE_MIN_SIZE
	tile.resized.connect(func() -> void:
		var side: float = maxf(TILE_MIN_SIZE.y, tile.size.x)
		if not is_equal_approx(tile.custom_minimum_size.y, side):
			tile.custom_minimum_size.y = side)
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
	var card_id: StringName = deck.get_profile_card_id(CardDatabase) if bool(deck.get_meta("use_local_portrait", false)) else DeckMgr.resolve_profile_card_id(deck, deck.card_ids.size() > 40)
	picture.texture = CardDatabase.get_card_texture(card_id) if card_id != &"" else null
	picture.modulate = Color.WHITE if picture.texture != null else dark
	tile.add_child(picture)

	var band := Panel.new()
	band.clip_contents = true
	band.anchor_left = 0.0
	band.anchor_right = 1.0
	band.anchor_top = 0.8
	band.anchor_bottom = 1.0
	band.offset_left = 4
	band.offset_right = -4
	band.offset_top = 0
	band.offset_bottom = -4
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band_style := StyleBoxFlat.new()
	band_style.bg_color = Color(0, 0, 0, 0.72)
	band.add_theme_stylebox_override("panel", band_style)
	tile.add_child(band)

	var label := Label.new()
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.text = ("✓ " if selected else "") + str(entry.get("label", deck.deck_name))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD if selected else UITextStandard.COLOR_PRIMARY)
	UITextStandard.attach(label, UITextStandard.Role.HEADER, {"context": &"tcg_menu", "keep_color": true, "outlined": true})
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(label)
	tile.resized.connect(_fit_caption_band.bind(tile, band, label))
	label.minimum_size_changed.connect(func() -> void: _fit_caption_band.call_deferred(tile, band, label))

	tile.pressed.connect(func() -> void: entry_picked.emit(entry))
	return tile


## Small tiles still need one complete caption line; larger art keeps the bottom-fifth band.
func _fit_caption_band(tile: Button, band: Panel, label: Label) -> void:
	if not is_instance_valid(tile) or not is_instance_valid(label):
		return
	var caption_height: float = label.get_combined_minimum_size().y + 8.0
	band.offset_top = minf(0.0, tile.size.y * 0.2 - caption_height - 4.0)


func _tile_style(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(6)
	return style
