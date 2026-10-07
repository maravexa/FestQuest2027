extends MarginContainer
## Shared deck/shop chrome. Hosts provide filters, catalogue, deck policy and shop actions.
signal side_page_changed(page: int)
const FILTERS := 0
const CONTROLS := 1
const SHOP_ACTION_FONT_SIZE := 24
var root_column: VBoxContainer
var main_content: HBoxContainer
var inventory_column: VBoxContainer
var detail_column: VBoxContainer
var filter_column: PanelContainer
var filter_scroll: ScrollContainer
var controls_scroll: ScrollContainer
var controls_host: VBoxContainer
var filters_button: Button
var controls_button: Button
var filter_wrap: CollapsiblePanel
var detail_wrap: DeckPanelExpander
var side_page := FILTERS

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		add_theme_constant_override("margin_" + side, 16)
	add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	add_theme_constant_override("margin_bottom", 12)
	root_column = _column(self, 8)
	main_content = HBoxContainer.new()
	main_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_content.add_theme_constant_override("separation", 8)
	root_column.add_child(main_content)
	_build_sidebar()
	inventory_column = _column(main_content, 4)
	detail_column = _column(main_content, 4)
	filter_wrap = CollapsiblePanel.wrap(filter_column, true)
	detail_wrap = DeckPanelExpander.wrap(detail_column)
	set_mode(false)

func _column(parent: Node, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", gap)
	parent.add_child(column)
	return column

func _build_sidebar() -> void:
	filter_column = PanelContainer.new()
	filter_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.14, 0.6)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(6)
	filter_column.add_theme_stylebox_override("panel", style)
	main_content.add_child(filter_column)
	var column := _column(filter_column, 6)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	column.add_child(tabs)
	filters_button = _side_button("FILTERS", tabs, FILTERS)
	controls_button = _side_button("CONTROLS", tabs, CONTROLS)
	filter_scroll = _scroll(column)
	filter_scroll.name = "FilterScroll"
	controls_scroll = _scroll(column)
	controls_host = _column(controls_scroll, 6)
	set_side_page(FILTERS)

func _scroll(parent: Node) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	return scroll

func _side_button(text: String, parent: Node, page: int) -> Button:
	var button := Button.new()
	button.text = text
	UITextStandard.attach(button, UITextStandard.Role.HEADER, {"base_size": 13, "keep_color": true})
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(0, UITouch.button_height(30))
	button.clip_text = true
	button.pressed.connect(func() -> void:
		set_side_page(page)
		side_page_changed.emit(page))
	parent.add_child(button)
	return button

func set_side_page(page: int) -> void:
	side_page = page
	filter_scroll.visible = page == FILTERS
	controls_scroll.visible = page == CONTROLS
	for entry: Array in [[filters_button, FILTERS], [controls_button, CONTROLS]]:
		var button: Button = entry[0]
		var active: bool = page == int(entry[1])
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.22, 0.22, 0.3, 0.95) if active else Color(0.12, 0.12, 0.16, 0.9)
		style.border_color = Color(0.55, 0.55, 0.7, 0.9) if active else Color(0.3, 0.3, 0.4, 0.6)
		style.set_border_width_all(2 if active else 1)
		style.set_corner_radius_all(4)
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		button.add_theme_stylebox_override("normal", style)
		var hover: StyleBoxFlat = style.duplicate()
		hover.bg_color = style.bg_color.lightened(0.1)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_color_override("font_color", Color.WHITE if active else Color(0.65, 0.65, 0.75))

func set_controls_available(available: bool) -> void:
	controls_button.visible = available
	filters_button.visible = available
	if not available:
		set_side_page(FILTERS)

func set_mode(shop: bool) -> void:
	inventory_column.size_flags_stretch_ratio = 5.0 if shop else 2.0
	detail_wrap.set_expanded_ratio(3.0 if shop else 2.0)
	filter_wrap.set_expanded_ratio(2.0 if shop else 1.0)
	detail_wrap.set_expansion_enabled(not shop)

static func make_shop_action(title: String, base_color: Color, on_press: Callable, currency_definition: Dictionary = {}) -> Array:
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Tall enough for the two matched lines (title over cost) plus their separation and margins.
	panel.custom_minimum_size = Vector2(0, SHOP_ACTION_FONT_SIZE * 2 + 22)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_meta("base_color", base_color)
	panel.set_meta("enabled", false)
	# Dispatched through meta rather than captured in the gui_input closure, so the Shop's CARD EDITOR
	# mode can repoint BUY / SELL at LOAD CARD / SAVE TO MOD without rebuilding the buttons.
	panel.set_meta("on_press", on_press)

	var content: VBoxContainer = VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 2)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(content)

	# Title and cost are one pair and read as one: same role, same authored size, same outline
	# weight. The cost used to be 15px against the title's 24 and looked like a footnote on the
	# button whose price it states.
	var title_label: Label = Label.new()
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# This row must never widen its column. A Label reports its full text width as a horizontal
	# minimum, and that minimum propagates PanelContainer -> HBox -> shop section -> right column, so
	# swapping BUY / SELL for the much longer LOAD CARD / SAVE TO MOD would push the card detail panel
	# to a different width in editor mode. clip_text drops the label's horizontal minimum to zero, so
	# the row is sized by the column it sits in rather than by whichever label happens to be longest —
	# a structural guarantee, not a font size that merely fits today. The ellipsis is the graceful
	# failure if a window is ever narrow enough to need it.
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UITextStandard.attach(title_label, UITextStandard.Role.TITLE,
		{"base_size": SHOP_ACTION_FONT_SIZE, "color": Color.WHITE})
	content.add_child(title_label)

	# Cost subtitle: the doubloon number followed by a gold coin with a black border.
	var cost_row: HBoxContainer = HBoxContainer.new()
	cost_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cost_row.add_theme_constant_override("separation", 6)
	cost_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(cost_row)

	var cost_label: Label = Label.new()
	cost_label.text = "0"
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(cost_label, UITextStandard.Role.TITLE,
		{"base_size": SHOP_ACTION_FONT_SIZE, "color": MenuStyle.COIN_GOLD})
	cost_row.add_child(cost_label)

	# Coin scaled to the cost text it follows, so the two stay a matched unit.
	if currency_definition.is_empty():
		cost_row.add_child(MenuStyle.make_coin(int(SHOP_ACTION_FONT_SIZE * 0.85), Color.BLACK, 1.0))
	else:
		var symbol: Control = preload("res://shared/ui/currency_symbol.gd").new()
		symbol.custom_minimum_size = Vector2.ONE * int(SHOP_ACTION_FONT_SIZE * 0.85)
		symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		symbol.configure(currency_definition)
		cost_row.add_child(symbol)

	panel.gui_input.connect(func(event: InputEvent) -> void:
		if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
			return
		if not panel.get_meta("enabled", false):
			return
		var action: Callable = panel.get_meta("on_press", Callable())
		if action.is_valid():
			action.call())
	panel.mouse_entered.connect(paint_shop_action.bind(panel, true))
	panel.mouse_exited.connect(paint_shop_action.bind(panel, false))
	paint_shop_action(panel, false)
	return [panel, cost_label, title_label]

## Paints a Buy/Sell button's fill from its base colour and current enabled/hover state, and
## dims it when disabled.
static func paint_shop_action(panel: PanelContainer, hovering: bool) -> void:
	var base: Color = panel.get_meta("base_color", Color.GRAY)
	var enabled: bool = panel.get_meta("enabled", false)
	var bg: Color
	if not enabled:
		bg = base.lerp(Color.BLACK, 0.6)
	elif hovering:
		bg = base.lightened(0.15)
	else:
		bg = base
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = bg.lightened(0.25)
	s.set_border_width_all(1)
	s.set_corner_radius_all(6)
	s.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", s)
	panel.modulate = Color.WHITE if enabled else Color(1, 1, 1, 0.5)
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if enabled else Control.CURSOR_ARROW

