extends Button
## Square battlefield/hand card. Full rules use a compact tooltip; abilities sit below the square.
signal preview_requested(card: Dictionary, at: Vector2)
signal hover_preview_requested(card: Dictionary, at: Vector2)
signal hover_preview_ended
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const StatusPip = preload("res://mods/iconic_elements/scripts/status_pip.gd")
var data: Dictionary = {}
var compact := false
var playable := true
var selected := false
var targetable := false
var cost_outside := false
var show_cost := true
var ability_ready := false
var _art: TextureRect
var _title: Label
var _stats: RichTextLabel
var _cost: RichTextLabel
var _ability: RichTextLabel
var _status: Label
var _stack_count: Label
var _title_band: ColorRect
var _stat_band: ColorRect
var _status_pips: Dictionary = {}
var _presentation_signature: int = -1
var _hovered := false

func _request_preview() -> void:
	if not bool(data.get("hidden", false)):
		preview_requested.emit(data.duplicate(true), get_global_mouse_position())

func _gui_input(event: InputEvent) -> void:
	# Touch has no hover affordance, so a tap opens the full persistent inspection card.
	# Desktop clicks remain reserved for the gameplay action on this Button.
	if event is InputEventScreenTouch and event.pressed:
		_request_preview()
		accept_event()
	elif event is InputEventMouseButton and event.pressed:
		# A quick click after crossing a card must not leave a delayed hover card behind.
		_hovered = false
		hover_preview_ended.emit()

func configure(card: Dictionary, small: bool = false) -> void:
	data = card
	compact = small

## Update a retained field/hand button without replacing its focus or hovered control.
func refresh_presentation() -> void:
	if _art == null:
		return
	var signature := hash([data, compact, playable, selected, targetable, cost_outside, show_cost, ability_ready])
	if signature == _presentation_signature:
		return
	_presentation_signature = signature
	var hidden := bool(data.get("hidden", false))
	var color := Adapter.element_color(0 if hidden else int(data.get("element", 0)))
	var normal := Adapter.panel_style(Adapter.card_surface(0 if hidden else int(data.get("element", 0))), color.darkened(0.3), 2, 1)
	if ability_ready or selected or targetable:
		normal.border_color = Color("ffe0a0") if selected else Color("81ecc3") if targetable else Adapter.PLAYABLE_GOLD
		normal.set_border_width_all(3)
	add_theme_stylebox_override("normal", normal)
	add_theme_stylebox_override("hover", Adapter.panel_style(Adapter.card_surface(0 if hidden else int(data.get("element", 0))).lightened(0.08), normal.border_color if ability_ready or selected or targetable else color.lightened(0.3), 2, 2))
	_title_band.color = Adapter.text_surface(0.88)
	_stat_band.color = Adapter.text_surface(0.82)
	_art.texture = Adapter.card_art(data)
	_art.self_modulate = Color.WHITE if playable else Color(0.5, 0.5, 0.5)
	_title.text = "" if hidden else str(data.get("name", ""))
	_title.add_theme_color_override("font_color", Adapter.PLAYABLE_GOLD if bool(data.get("presentation_playable", false)) else Adapter.element_text_color(int(data.get("element", 0))))
	_stats.text = "" if hidden else Adapter.stats_bbcode(data)
	_cost.text = "" if hidden or not show_cost or cost_outside and int(data.get("cost", 0)) == 0 else Adapter.cost_bbcode(data)
	_ability.text = "" if hidden or str(data.get("kind", "")) == "pillar" else Adapter.ability_caption(data)
	_ability.add_theme_color_override("default_color", Color("dddddd") if playable else Color("999999"))
	var count := 0 if hidden else int(data.get("presentation_stack_count", data.get("charges", 0)))
	_stack_count.text = "×%d" % count if count > 1 else ""
	var native_status: Dictionary = data.get("status", {}) if data.get("status", {}) is Dictionary else {}
	for key: String in ["poison", "frozen"]:
		var amount := 0 if hidden else int(data.get(key, native_status.get(key, 0)))
		if amount != 0 and not _status_pips.has(key):
			var pip := StatusPip.new()
			pip.name = "PoisonPip" if key == "poison" else "FreezePip"
			add_child(pip)
			_status_pips[key] = pip
		if _status_pips.has(key):
			_status_pips[key].configure(key, amount)
	var other_statuses: Array[String] = []
	if not hidden:
		for key: String in ["delayed", "adrenaline", "dive"]:
			var amount := int(data.get(key, native_status.get(key, 0)))
			if amount != 0:
				other_statuses.append("%s %d" % [{"delayed": "Delay", "adrenaline": "Adren", "dive": "Dive"}[key], amount])
	if not hidden and bool(data.get("flooded", false)):
		other_statuses.append("FLOOD DANGER" if bool(data.get("flooding_danger", false)) else "Flood safe")
	_status.add_theme_color_override("font_color", Color("ff8b77") if bool(data.get("flooding_danger", false)) else Color.WHITE)
	_status.text = " · ".join(other_statuses)
	_status.tooltip_text = "" if hidden else " · ".join(Adapter.status_lines(data))
	_layout()
	if _hovered:
		if hidden:
			hover_preview_ended.emit()
		else:
			_request_hover_preview()

func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = false
	mouse_entered.connect(func() -> void:
		_hovered = true
		_request_hover_preview())
	mouse_exited.connect(func() -> void:
		_hovered = false
		hover_preview_ended.emit())
	add_theme_stylebox_override("pressed", Adapter.panel_style(Color(0.25, 0.25, 0.25, 0.9), Color("ffe0a0"), 2, 2))
	add_theme_stylebox_override("focus", Adapter.panel_style(Color(0, 0, 0, 0), Color("ffe0a0"), 2, 2))
	_art = TextureRect.new()
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(_art)
	_title_band = _band(Adapter.text_surface(0.88))
	_title = Label.new()
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_title)
	_stat_band = _band(Adapter.text_surface(0.82))
	_stats = _rich("")
	_cost = _rich("")
	_ability = _rich("")
	_ability.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status = Label.new()
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.add_theme_color_override("font_color", Color("ffe1a0"))
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 3)
	_status.clip_text = true
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_status)
	_stack_count = Label.new()
	_stack_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stack_count.add_theme_color_override("font_color", Color.WHITE)
	_stack_count.add_theme_color_override("font_outline_color", Color.BLACK)
	_stack_count.add_theme_constant_override("outline_size", 4)
	add_child(_stack_count)
	tooltip_text = ""
	resized.connect(_layout)
	refresh_presentation()

func _request_hover_preview() -> void:
	if not bool(data.get("hidden", false)) and not UITouch.is_touch_device():
		hover_preview_requested.emit(data.duplicate(true), get_global_mouse_position())

func _band(color: Color) -> ColorRect:
	var band := ColorRect.new()
	band.color = color
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(band)
	return band

func _rich(value: String) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.text = value
	label.scroll_active = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 2)
	add_child(label)
	return label

func _layout() -> void:
	if _title == null:
		return
	var point := clampi(roundi(size.x * 0.115), 13, 17)
	var title_height := maxi(19, point + 5)
	_art.position = Vector2(2, 2)
	_art.size = size - Vector2(4, 4)
	_title_band.position = Vector2(2, 2)
	_title_band.size = Vector2(size.x - 4, title_height)
	_title.position = Vector2(5, 2)
	_title.size = Vector2(size.x - (55 if show_cost else 10), title_height)
	_title.add_theme_font_size_override("font_size", point)
	var stats_point := clampi(roundi(size.x * 0.24), 28, 34)
	var stats_height := stats_point + 8
	_stat_band.position = Vector2(2, size.y - stats_height - 2)
	_stat_band.size = Vector2(size.x - 4, stats_height)
	_stat_band.visible = not _stats.text.is_empty()
	_stats.position = _stat_band.position + Vector2(1, 0)
	_stats.size = _stat_band.size - Vector2(2, 0)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Hand costs belong inside the top-right corner. Keeping the badge outside made
	# the enlarged Android hand crop both the number and its playable highlight.
	_cost.position = Vector2(size.x - 48, 2) if cost_outside else Vector2(5, title_height + 4)
	_cost.size = Vector2(43, title_height + 2)
	_ability.position = Vector2(-3, size.y + 2)
	_ability.size = Vector2(size.x + 6, 20)
	var pip_edge := clampf(size.x * 0.3, 26, 42)
	var pip_y := _stat_band.position.y - pip_edge - 2
	var pip_index := 0
	for pip: Control in _status_pips.values():
		if not pip.visible:
			continue
		pip.position = Vector2(3 + pip_index * (pip_edge + 2), pip_y)
		pip.size = Vector2.ONE * pip_edge
		pip_index += 1
	if pip_index > 0:
		var status_x := 3.0 + pip_index * (pip_edge + 2.0)
		_status.position = Vector2(status_x, pip_y)
		_status.size = Vector2(maxf(0.0, size.x - status_x - 4.0), pip_edge)
	else:
		_status.position = Vector2(5, title_height + 3)
		_status.size = Vector2(size.x - 10 - (26 if not _stack_count.text.is_empty() else 0), maxi(0, pip_y - title_height - 4))
	_status.add_theme_font_size_override("font_size", maxi(12, point - 1))
	_stack_count.position = Vector2(3, title_height + 3)
	_stack_count.size = Vector2(size.x - 9, 24)
	_stack_count.add_theme_font_size_override("font_size", maxi(16, point))
	for label: RichTextLabel in [_stats, _cost, _ability]:
		label.add_theme_font_size_override("normal_font_size", stats_point if label == _stats else point if label == _cost else maxi(12, point - 1))
	queue_redraw()

func _process(_delta: float) -> void:
	if bool(data.get("presentation_playable", false)):
		queue_redraw()

func _draw() -> void:
	# A hand card's playable affordance frames only its title and reserved cost slot.
	if not bool(data.get("presentation_playable", false)):
		return
	var title_height := maxi(19, clampi(roundi(size.x * 0.115), 13, 17) + 5)
	var width := size.x - 4.0
	var rect := Rect2(2, 2, width, title_height)
	var pulse := 0.65 + 0.35 * sin(Time.get_ticks_msec() / 300.0)
	var bright := Adapter.PLAYABLE_GOLD.lightened(0.2).lerp(Color.WHITE, pulse * 0.22)
	draw_rect(rect.grow(2), Adapter.PLAYABLE_GOLD.darkened(0.35), false, 2.0)
	draw_rect(rect, bright, false, 2.0 + pulse * 2.0)
