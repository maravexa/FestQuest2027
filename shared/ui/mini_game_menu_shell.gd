extends MarginContainer
## Opt-in geometry only. Hosts own title, controls, navigation and game state.
var body: VBoxContainer
var actions: HBoxContainer
var scroll: ScrollContainer
var preferred_width := 800.0
var width_ratio := 0.0

func _init(scroll_body := true) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	for edge: String in ["left", "right", "bottom"]:
		add_theme_constant_override("margin_" + edge, 24)
	var row := HBoxContainer.new()
	add_child(row)
	for index: int in 3:
		if index != 1:
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(spacer)
			continue
		var column := VBoxContainer.new()
		column.name = "Content"
		column.add_theme_constant_override("separation", 16)
		row.add_child(column)
		body = VBoxContainer.new()
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_theme_constant_override("separation", 16)
		if scroll_body:
			scroll = ScrollContainer.new()
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			scroll.follow_focus = true
			scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			column.add_child(scroll)
			scroll.add_child(body)
		else:
			body.size_flags_vertical = Control.SIZE_EXPAND_FILL
			column.add_child(body)
		actions = HBoxContainer.new()
		actions.add_theme_constant_override("separation", 16)
		column.add_child(actions)
	resized.connect(_fit)

func _ready() -> void:
	_fit()

func _fit() -> void:
	get_child(0).get_node("Content").custom_minimum_size.x = minf(preferred_width, minf(get_viewport().get_visible_rect().size.x * width_ratio if width_ratio > 0 else INF, maxf(0, get_viewport().get_visible_rect().size.x - 48)))
