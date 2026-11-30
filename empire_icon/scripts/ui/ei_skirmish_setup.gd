extends MarginContainer
## Skirmish presentation only; the controller retains admission, saves and match configuration.
signal play_requested

var faction: OptionButton
var map: OptionButton
var opponents: OptionButton
var personality: OptionButton
# Handsets use a larger UI scale: their logical canvas can be 540–720 high even
# at 1080p or higher. Never use the already-expanded Container's own size here.
const SHORT_CANVAS_HEIGHT := 1000
var _wide: VBoxContainer
var _compact := VBoxContainer.new()
var _compact_values: Array[Button] = []
var _compact_actions := HBoxContainer.new()
var _settings: VBoxContainer
var _play: Button
var _summary: Label
var _map_buttons: Array[Button] = []
var _faction_buttons: Array[Button] = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "right", "bottom"]:
		add_theme_constant_override("margin_" + edge, 24)
	add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	add_child(root)
	_wide = root
	root.add_child(UIText.make(UITextStandard.Role.TITLE, "SKIRMISH", {"context": &"empire_menu"}))
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 24)
	root.add_child(columns)
	var factions := _column(columns, "FACTION")
	var maps := _column(columns, "BATTLEFIELD")
	var settings := _column(columns, "MATCH SETUP")
	_settings = settings
	# Keep the controller's established selection API; the visible choices are full-width buttons.
	faction = ThemedDropdown.make(&"empire_menu")
	faction.hide()
	root.add_child(faction)
	for guild: int in EILibrary.S25_GUILDS:
		var definition := EILibrary.faction_def(guild)
		faction.add_item(definition.display_name, guild)
		var button := _choice(factions, definition.display_name, definition.edge_color.lightened(0.65))
		var index := faction.item_count - 1
		button.pressed.connect(func(): faction.select(index); _refresh())
		_faction_buttons.append(button)
	faction.select(maxi(0, EILibrary.S25_GUILDS.find(EmpireIconSaveManager.get_faction())))
	map = ThemedDropdown.make(&"empire_menu")
	map.hide()
	root.add_child(map)
	var entries := EILibrary.maps()
	for index in entries.size():
		map.add_item(str(entries[index].display_name), index)
		var button := _choice(maps, str(entries[index].display_name), MenuStyle.COIN_GOLD)
		button.pressed.connect(func(): map.select(index); _refresh())
		_map_buttons.append(button)
	settings.add_child(UIText.make(UITextStandard.Role.BODY, "Opponents"))
	opponents = ThemedDropdown.make(&"empire_menu")
	for count in range(1, EILibrary.S25_GUILDS.size()):
		opponents.add_item("%d opponent%s" % [count, "" if count == 1 else "s"], count)
	settings.add_child(opponents)
	opponents.item_selected.connect(func(_i): _refresh())
	settings.add_child(UIText.make(UITextStandard.Role.BODY, "AI strategy"))
	personality = ThemedDropdown.make(&"empire_menu")
	personality.add_item("Random strategies")
	personality.set_item_metadata(0, -1)
	for mode in Constants.AIPersonalityMode.values():
		personality.add_item(str(Constants.AIPersonalityMode.keys()[mode]).capitalize())
		personality.set_item_metadata(personality.item_count - 1, mode)
	settings.add_child(personality)
	personality.item_selected.connect(func(_i): _refresh())
	_summary = UIText.make(UITextStandard.Role.BODY, "", {"context": &"empire_menu"})
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings.add_child(_summary)
	var play := Button.new()
	play.text = "PLAY"
	MenuStyle.style_menu_button(play, 30, 0, 64)
	MenuStyle.style_start_button(play)
	UITextStandard.attach(play, UITextStandard.Role.HEADER, {
		"base_size": 30, "keep_color": true, "context": &"empire_menu",
	})
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play.pressed.connect(func(): play_requested.emit())
	settings.add_child(play)
	_play = play
	_build_compact()
	get_viewport().size_changed.connect(_fit_to_viewport)
	_fit_to_viewport()
	_refresh()

## Short landscape: four labelled cycling buttons keep every option reachable without
## scrolling, while leaving a guaranteed row for the same Play and admission callback.
## Both presentations read and write the original OptionButtons, including item metadata.
func _build_compact() -> void:
	add_child(_compact)
	_compact.add_theme_constant_override("separation", 6)
	_compact.add_child(_compact_actions)
	var title := UIText.make(UITextStandard.Role.TITLE, "SKIRMISH", {"context": &"empire_menu"})
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_compact_actions.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 4)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_compact.add_child(grid)
	for data: Array in [["FACTION", faction], ["BATTLEFIELD", map], ["OPPONENTS", opponents], ["AI STRATEGY", personality]]:
		var selector: OptionButton = data[1]
		var group := VBoxContainer.new()
		group.add_theme_constant_override("separation", 2)
		group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		group.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_child(group)
		group.add_child(UIText.make(UITextStandard.Role.HEADER, data[0], {"context": &"empire_menu"}))
		var button := _choice(group, "", MenuStyle.COIN_GOLD, 20)
		button.toggle_mode = false
		button.pressed.connect(func():
			selector.select((selector.selected + 1) % selector.item_count)
			_refresh())
		_compact_values.append(button)

func _fit_to_viewport() -> void:
	var short := get_viewport_rect().size.y < SHORT_CANVAS_HEIGHT
	add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM) + (4 if short else 16))
	_wide.visible = not short
	_compact.visible = short
	var owner_box: BoxContainer = _compact_actions if short else _settings
	if _play.get_parent() != owner_box:
		_play.reparent(owner_box, false)

func _column(parent: Control, title: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuStyle.apply_popup_panel(panel)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	column.add_child(UIText.make(UITextStandard.Role.HEADER, title, {"context": &"empire_menu"}))
	return column

func _choice(parent: Control, text: String, color: Color, base_font := 24) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	MenuStyle.style_menu_button(button, base_font, 0, 64)
	MenuStyle.style_navigation_button(button, color)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITextStandard.attach(button, UITextStandard.Role.BODY, {
		"base_size": base_font, "keep_color": true, "context": &"empire_menu",
	})
	var active := button.get_theme_stylebox("pressed").duplicate() as StyleBoxFlat
	active.bg_color = color.darkened(0.85)
	active.border_color = Color.WHITE
	active.set_border_width_all(4)
	button.add_theme_stylebox_override("pressed", active)
	parent.add_child(button)
	return button

func _refresh() -> void:
	var selectors: Array[OptionButton] = [faction, map, opponents, personality]
	for index in _compact_values.size():
		var selector := selectors[index]
		var full := selector.get_item_text(selector.selected)
		var caption := full
		if selector == map:
			caption = full.get_slice(" (", 0)
		elif selector == opponents:
			caption = str(selector.get_selected_id())
		elif selector == personality and selector.selected == 0:
			caption = "Random"
		var button := _compact_values[index]
		button.text = "%s  ▶" % caption
		button.tooltip_text = full
		button.accessibility_name = "%s: %s. Next option" % [["Faction", "Battlefield", "Opponents", "AI strategy"][index], full]
	for index in _faction_buttons.size():
		_faction_buttons[index].set_pressed_no_signal(index == faction.selected)
	for index in _map_buttons.size():
		_map_buttons[index].set_pressed_no_signal(index == map.selected)
	var entry: Dictionary = EILibrary.maps()[map.selected]
	var guild: int = faction.get_selected_id()
	var heroes: int = CardDatabase.get_all_cards().filter(func(card: CardDefinition) -> bool:
		return card.season == Constants.Season.S25 and int(card.faction) == guild \
			and card.card_class == Constants.CardClass.ICON and card.rarity >= Constants.Rarity.RARE).size()
	_summary.text = "%s\n\n%s\n%d × %d world units\n%d rivals from distinct factions\n\n%d faction heroes in the card pool. Your saved faction loadout is used; an empty loadout uses the existing automatic roster." % [
		faction.get_item_text(faction.selected), str(entry.display_name),
		int(entry.half_size) * 2, int(entry.half_size) * 2, opponents.get_selected_id(), heroes,
	]
