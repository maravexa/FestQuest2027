## DeckBuilderController — card browser with filter/sort and a stub deck panel.
## Launched from the Icons TCG main menu. Back button returns to the menu.
class_name DeckBuilderController
extends PanelContainer

signal back_requested

var _filter_type: int = -1          # -1 = all, or Constants.CardClass value
var _filter_rarity: int = -1        # -1 = all, or Constants.Rarity value
var _filter_guild: int = -1         # -1 = all, or Constants.GuildFaction value
var _sort_field: String = "name"    # name, guild, rarity, hp, dmg, shd, spd
var _sort_ascending: bool = true

# UI references
var _top_bar: HBoxContainer = null
var _title_label: Label = null
var _count_label: Label = null
var _back_button: Button = null
var _main_content: HBoxContainer = null
var _browser_panel: VBoxContainer = null
var _filter_bar: VBoxContainer = null
var _card_grid_scroll: ScrollContainer = null
var _card_grid: FlowContainer = null
var _deck_panel: PanelContainer = null
var _deck_title: Label = null
var _placeholder_label: Label = null

# Filter row references for highlight tracking
var _type_row: HBoxContainer = null
var _rarity_row: HBoxContainer = null
var _guild_row: HBoxContainer = null
var _sort_row: HBoxContainer = null

# Card preview
var _card_preview: CardPreviewController = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()
	_refresh_card_grid()

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 0)
	add_child(root_vbox)

	_setup_top_bar(root_vbox)
	_setup_main_content(root_vbox)
	_setup_card_preview()

func _setup_top_bar(parent: VBoxContainer) -> void:
	_top_bar = HBoxContainer.new()
	_top_bar.custom_minimum_size.y = 40
	_top_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_theme_constant_override("separation", 12)

	# Left margin
	var left_margin: Control = Control.new()
	left_margin.custom_minimum_size.x = 12
	_top_bar.add_child(left_margin)

	_title_label = Label.new()
	_title_label.text = "Deck Builder"
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", Color.WHITE)
	_title_label.add_theme_constant_override("outline_size", 2)
	_title_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_title_label)

	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 14)
	_count_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_count_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_child(spacer)

	_back_button = Button.new()
	_back_button.text = "Back"
	MenuStyle.style_menu_button(_back_button, 16, 100, 36)
	_back_button.pressed.connect(_on_back_pressed)
	_top_bar.add_child(_back_button)

	# Right margin
	var right_margin: Control = Control.new()
	right_margin.custom_minimum_size.x = 12
	_top_bar.add_child(right_margin)

	parent.add_child(_top_bar)

func _setup_main_content(parent: VBoxContainer) -> void:
	_main_content = HBoxContainer.new()
	_main_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_content.add_theme_constant_override("separation", 0)
	parent.add_child(_main_content)

	_setup_browser_panel()
	_setup_deck_panel()

func _setup_browser_panel() -> void:
	_browser_panel = VBoxContainer.new()
	_browser_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_browser_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_browser_panel.size_flags_stretch_ratio = 4.0
	_browser_panel.add_theme_constant_override("separation", 4)
	_main_content.add_child(_browser_panel)

	_setup_filter_bar()

	_card_grid_scroll = ScrollContainer.new()
	_card_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card_grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_card_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_browser_panel.add_child(_card_grid_scroll)

	_card_grid = FlowContainer.new()
	_card_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_grid.add_theme_constant_override("h_separation", 8)
	_card_grid.add_theme_constant_override("v_separation", 8)
	_card_grid_scroll.add_child(_card_grid)

func _setup_filter_bar() -> void:
	_filter_bar = VBoxContainer.new()
	_filter_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_bar.add_theme_constant_override("separation", 4)

	# Left padding wrapper
	var padded: MarginContainer = MarginContainer.new()
	padded.add_theme_constant_override("margin_left", 12)
	padded.add_theme_constant_override("margin_right", 12)
	padded.add_theme_constant_override("margin_top", 4)
	padded.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	padded.add_child(_filter_bar)
	_browser_panel.add_child(padded)

	# TYPE row
	_type_row = HBoxContainer.new()
	_type_row.add_theme_constant_override("separation", 4)
	var type_label: Label = _make_filter_label("Type:")
	_type_row.add_child(type_label)
	_add_filter_button(_type_row, "All", func(): _set_type_filter(-1))
	_add_filter_button(_type_row, "Icon", func(): _set_type_filter(Constants.CardClass.ICON))
	_add_filter_button(_type_row, "Minion", func(): _set_type_filter(Constants.CardClass.MINION))
	_add_filter_button(_type_row, "Gear", func(): _set_type_filter(Constants.CardClass.GEAR))
	_add_filter_button(_type_row, "Special", func(): _set_type_filter(Constants.CardClass.SPECIAL))
	_filter_bar.add_child(_type_row)

	# RARITY row
	_rarity_row = HBoxContainer.new()
	_rarity_row.add_theme_constant_override("separation", 4)
	var rarity_label: Label = _make_filter_label("Rarity:")
	_rarity_row.add_child(rarity_label)
	_add_filter_button(_rarity_row, "All", func(): _set_rarity_filter(-1))
	_add_rarity_button(_rarity_row, "Common", Constants.Rarity.COMMON, Color("#A46628"))
	_add_rarity_button(_rarity_row, "Odd", Constants.Rarity.ODD, Color("#999999"))
	_add_rarity_button(_rarity_row, "Rare", Constants.Rarity.RARE, Color("#CCAC00"))
	_add_rarity_button(_rarity_row, "Exotic", Constants.Rarity.EXOTIC, Color("#7C26CC"))
	_filter_bar.add_child(_rarity_row)

	# GUILD row
	_guild_row = HBoxContainer.new()
	_guild_row.add_theme_constant_override("separation", 4)
	var guild_label: Label = _make_filter_label("Guild:")
	_guild_row.add_child(guild_label)
	_add_filter_button(_guild_row, "All", func(): _set_guild_filter(-1))
	for guild: int in Constants.GuildFaction.values():
		var guild_name: String = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
		var guild_color: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
		_add_guild_button(_guild_row, guild_name, guild, guild_color)
	_filter_bar.add_child(_guild_row)

	# SORT row
	_sort_row = HBoxContainer.new()
	_sort_row.add_theme_constant_override("separation", 4)
	var sort_label: Label = _make_filter_label("Sort:")
	_sort_row.add_child(sort_label)
	for sort_opt: Array in [["Name", "name"], ["Guild", "guild"], ["Rarity", "rarity"], ["HP", "hp"], ["DMG", "dmg"], ["SHD", "shd"], ["SPD", "spd"]]:
		_add_sort_button(_sort_row, sort_opt[0], sort_opt[1])
	_filter_bar.add_child(_sort_row)

	# Apply initial highlights
	_highlight_active_filter(_type_row, 0)
	_highlight_active_filter(_rarity_row, 0)
	_highlight_active_filter(_guild_row, 0)
	_highlight_active_sort()

func _setup_deck_panel() -> void:
	_deck_panel = PanelContainer.new()
	_deck_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_deck_panel.size_flags_stretch_ratio = 1.0

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 0.9)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.border_width_left = 2
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	style.content_margin_left = 10
	style.content_margin_right = 10
	_deck_panel.add_theme_stylebox_override("panel", style)

	var deck_content: VBoxContainer = VBoxContainer.new()
	deck_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_content.add_theme_constant_override("separation", 8)
	_deck_panel.add_child(deck_content)

	_deck_title = Label.new()
	_deck_title.text = "Deck Builder"
	_deck_title.add_theme_font_size_override("font_size", 16)
	_deck_title.add_theme_color_override("font_color", Color.WHITE)
	_deck_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deck_content.add_child(_deck_title)

	_placeholder_label = Label.new()
	_placeholder_label.text = "Coming soon\n\nDrag cards from the\nbrowser to build\nyour deck"
	_placeholder_label.add_theme_font_size_override("font_size", 12)
	_placeholder_label.add_theme_color_override("font_color", Color(0.4, 0.4, 0.5))
	_placeholder_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placeholder_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	deck_content.add_child(_placeholder_label)

	_main_content.add_child(_deck_panel)

func _setup_card_preview() -> void:
	_card_preview = CardPreviewController.new()
	add_child(_card_preview)

# ---------------------------------------------------------------------------
# Filter button helpers
# ---------------------------------------------------------------------------

func _make_filter_label(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	label.custom_minimum_size.x = 60
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

func _add_filter_button(row: HBoxContainer, text: String, callback: Callable) -> void:
	var button: Button = Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 12)
	button.custom_minimum_size = Vector2(70, 30)
	button.pressed.connect(callback)

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.15, 0.2, 0.9)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = Color(0.25, 0.25, 0.35, 0.95)
	button.add_theme_stylebox_override("hover", hover)

	button.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(button)

func _add_rarity_button(row: HBoxContainer, text: String, rarity: int, rarity_color: Color) -> void:
	var button: Button = Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 12)
	button.custom_minimum_size = Vector2(80, 30)
	button.pressed.connect(func(): _set_rarity_filter(rarity))

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = rarity_color.lerp(Color.BLACK, 0.6)
	style.border_color = rarity_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = rarity_color.lerp(Color.BLACK, 0.4)
	button.add_theme_stylebox_override("hover", hover)

	button.add_theme_color_override("font_color", rarity_color)
	row.add_child(button)

func _add_guild_button(row: HBoxContainer, text: String, guild: int, guild_color: Color) -> void:
	var button: Button = Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 12)
	button.custom_minimum_size = Vector2(0, 30)
	button.pressed.connect(func(): _set_guild_filter(guild))

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = guild_color.lerp(Color.BLACK, 0.7)
	style.border_color = guild_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = guild_color.lerp(Color.BLACK, 0.5)
	button.add_theme_stylebox_override("hover", hover)

	button.add_theme_color_override("font_color", guild_color)
	row.add_child(button)

func _add_sort_button(row: HBoxContainer, label: String, field: String) -> void:
	var button: Button = Button.new()
	button.text = label
	button.add_theme_font_size_override("font_size", 12)
	button.custom_minimum_size = Vector2(55, 30)
	button.pressed.connect(func():
		if _sort_field == field:
			_sort_ascending = !_sort_ascending
		else:
			_sort_field = field
			_sort_ascending = true
		_highlight_active_sort()
		_refresh_card_grid()
	)

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.15, 0.2, 0.9)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = Color(0.25, 0.25, 0.35, 0.95)
	button.add_theme_stylebox_override("hover", hover)

	button.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(button)

# ---------------------------------------------------------------------------
# Active filter highlighting
# ---------------------------------------------------------------------------

func _highlight_active_filter(row: HBoxContainer, active_index: int) -> void:
	# Children: [0] = label, [1..] = buttons. active_index 0 = "All", 1+ = specific values
	for i: int in range(1, row.get_child_count()):
		var button: Button = row.get_child(i) as Button
		if button == null:
			continue
		var base_style: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
		if base_style == null:
			continue
		if i - 1 == active_index:
			var active_style: StyleBoxFlat = base_style.duplicate()
			active_style.bg_color = active_style.border_color.lerp(Color.BLACK, 0.3)
			active_style.set_border_width_all(2)
			button.add_theme_stylebox_override("normal", active_style)
		else:
			# Restore dim style
			var dim_style: StyleBoxFlat = base_style.duplicate()
			dim_style.bg_color = dim_style.border_color.lerp(Color.BLACK, 0.7)
			dim_style.set_border_width_all(1)
			button.add_theme_stylebox_override("normal", dim_style)

func _highlight_active_sort() -> void:
	var sort_fields: Array[String] = ["name", "guild", "rarity", "hp", "dmg", "shd", "spd"]
	for i: int in range(1, _sort_row.get_child_count()):
		var button: Button = _sort_row.get_child(i) as Button
		if button == null:
			continue
		var field_index: int = i - 1
		if field_index < sort_fields.size() and sort_fields[field_index] == _sort_field:
			var arrow: String = " ▲" if _sort_ascending else " ▼"
			var base_label: String = ["Name", "Guild", "Rarity", "HP", "DMG", "SHD", "SPD"][field_index]
			button.text = base_label + arrow
			var active_style: StyleBoxFlat = StyleBoxFlat.new()
			active_style.bg_color = Color(0.3, 0.3, 0.45, 0.95)
			active_style.border_color = Color(0.5, 0.5, 0.7, 0.9)
			active_style.set_border_width_all(2)
			active_style.set_corner_radius_all(4)
			active_style.content_margin_left = 6
			active_style.content_margin_right = 6
			active_style.content_margin_top = 4
			active_style.content_margin_bottom = 4
			button.add_theme_stylebox_override("normal", active_style)
		else:
			var base_label: String = ["Name", "Guild", "Rarity", "HP", "DMG", "SHD", "SPD"][field_index] if field_index < 7 else ""
			button.text = base_label
			var dim_style: StyleBoxFlat = StyleBoxFlat.new()
			dim_style.bg_color = Color(0.15, 0.15, 0.2, 0.9)
			dim_style.border_color = Color(0.3, 0.3, 0.4, 0.6)
			dim_style.set_border_width_all(1)
			dim_style.set_corner_radius_all(4)
			dim_style.content_margin_left = 6
			dim_style.content_margin_right = 6
			dim_style.content_margin_top = 4
			dim_style.content_margin_bottom = 4
			button.add_theme_stylebox_override("normal", dim_style)

# ---------------------------------------------------------------------------
# Filter setters
# ---------------------------------------------------------------------------

func _set_type_filter(type: int) -> void:
	_filter_type = type
	var active_index: int = 0 if type < 0 else type + 1
	_highlight_active_filter(_type_row, active_index)
	_refresh_card_grid()

func _set_rarity_filter(rarity: int) -> void:
	_filter_rarity = rarity
	var active_index: int = 0 if rarity < 0 else rarity + 1
	_highlight_active_filter(_rarity_row, active_index)
	_refresh_card_grid()

func _set_guild_filter(guild: int) -> void:
	_filter_guild = guild
	var active_index: int = 0 if guild < 0 else guild + 1
	_highlight_active_filter(_guild_row, active_index)
	_refresh_card_grid()

# ---------------------------------------------------------------------------
# Card grid
# ---------------------------------------------------------------------------

func _refresh_card_grid() -> void:
	# Clear existing
	for child: Node in _card_grid.get_children():
		_card_grid.remove_child(child)
		child.queue_free()

	# Get all cards from database
	var all_cards: Array[CardDefinition] = CardDatabase.get_all_cards()

	# Apply filters
	var filtered: Array[CardDefinition] = []
	for card_def: CardDefinition in all_cards:
		if _filter_type >= 0 and card_def.card_class != _filter_type:
			continue
		if _filter_rarity >= 0 and card_def.rarity != _filter_rarity:
			continue
		if _filter_guild >= 0 and card_def.faction != _filter_guild:
			continue
		filtered.append(card_def)

	# Apply sort
	filtered.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool:
		var result: bool
		match _sort_field:
			"name":
				result = a.card_name.to_lower() < b.card_name.to_lower()
			"guild":
				result = a.faction < b.faction
			"rarity":
				result = a.rarity < b.rarity
			"hp":
				result = a.hp > b.hp
			"dmg":
				result = a.attack > b.attack
			"shd":
				result = a.defense > b.defense
			"spd":
				result = a.speed > b.speed
			_:
				result = a.card_name < b.card_name
		return result if _sort_ascending else !result
	)

	# Create card instances and add to grid
	var hand_card_scene: PackedScene = preload("res://icons_tcg/ui/hand_card.tscn")
	for card_def: CardDefinition in filtered:
		var card_instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
		var hand_card: HandCard = hand_card_scene.instantiate()
		hand_card.custom_minimum_size = Vector2(120, 170)
		hand_card.mouse_filter = Control.MOUSE_FILTER_STOP
		_card_grid.add_child(hand_card)
		hand_card.setup(card_instance, -1)
		# Wire hover preview
		hand_card.hand_card_hovered.connect(_on_card_hovered.bind(card_instance, hand_card))
		hand_card.hand_card_hover_exited.connect(_on_card_hover_exited)

	# Update count label
	_count_label.text = "%d cards" % filtered.size()

func _on_card_hovered(_index: int, card_instance: TCGCardInstance, hand_card: HandCard) -> void:
	_card_preview.queue_preview(card_instance, hand_card.global_position, true)

func _on_card_hover_exited() -> void:
	_card_preview.hide_preview()

# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	back_requested.emit()
