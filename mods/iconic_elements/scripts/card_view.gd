extends Button
## Square battlefield/hand card. Full rules use the shared floating preview;
## field ability captions hang immediately below their source square.
signal hover_preview_requested(card: Dictionary, at: Vector2)
signal hover_preview_ended
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const StatusPip = preload("res://mods/iconic_elements/scripts/status_pip.gd")
const StateOverlay = preload("res://mods/iconic_elements/scripts/state_overlay.gd")
var data: Dictionary = {}
var compact := false
var playable := true
var selected := false
var targetable := false
var target_color := Adapter.PLAYABLE_GOLD
var cost_outside := false
var show_cost := true
var ability_ready := false
var _art: TextureRect
var _title: Label
var _stats: RichTextLabel
var _cost: RichTextLabel
var _ability: RichTextLabel
var _status: Label
var _active_count: Label
var _stack_count: Label
var _title_band: ColorRect
var _stat_band: ColorRect
const COUNTED_STATES = ["poison", "adrenaline", "dive", "lives", "neuro", "sosa",
	"steam", "storedpower", "nova", "nova2", "gpull", "mode", "shardgolem"]
var _generation_orb: TextureRect
var _status_pips: Dictionary = {}
var _state_overlays: Dictionary = {}
var battlefield_instance := false
var _presentation_signature: int = -1
var _style_signature: int = -1
var _font_layout_signature := Vector2i(-1, -1)
var _hovered := false
var _touch_origin := Vector2.ZERO
var _touch_dragged := false
var _active_touch_index := -1

func pointer_activation_allowed() -> bool:
	return not _touch_dragged

func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_accept"): _touch_dragged = false
	# Touch mirrors desktop hover for exactly the lifetime of the press. Do not
	# accept the event: Button still owns the release-driven play/target action.
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _active_touch_index < 0:
			_touch_dragged = false
			_touch_origin = get_global_transform()*touch.position
			_active_touch_index = touch.index
			_hovered = true
			_emit_hover_preview(get_global_transform() * touch.position)
		elif not touch.pressed and touch.index == _active_touch_index:
			_end_touch_hover()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _active_touch_index and not Rect2(Vector2.ZERO, size).has_point(drag.position):
			_end_touch_hover()
	elif event is InputEventMouseButton and event.pressed and _active_touch_index < 0:
		if event.device != -1: _touch_dragged = false
		# A quick click after crossing a card must not leave a delayed hover card behind.
		_hovered = false
		hover_preview_ended.emit()

func _emit_hover_preview(at: Vector2) -> void:
	if not bool(data.get("hidden", false)):
		hover_preview_requested.emit(data.duplicate(true), at)

func _end_touch_hover() -> void:
	_active_touch_index = -1
	_hovered = false
	hover_preview_ended.emit()

func _input(event: InputEvent) -> void:
	if _active_touch_index < 0:
		return
	if event is InputEventScreenTouch and event.index == _active_touch_index and (not event.pressed or event.canceled):
		_end_touch_hover()
	elif event is InputEventScreenDrag and event.index == _active_touch_index:
		if event.position.distance_to(_touch_origin) > UITouch.LONG_PRESS_SLOP_PX:
			_touch_dragged = true
			_end_touch_hover()
		if _active_touch_index >= 0 and not get_global_rect().has_point(event.position): _end_touch_hover()

func _exit_tree() -> void:
	if _hovered:
		_end_touch_hover()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _hovered:
		_end_touch_hover()

func configure(card: Dictionary, small: bool = false) -> void:
	data = card
	compact = small

## Update a retained field/hand button without replacing its focus or hovered control.
func refresh_presentation() -> void:
	if _art == null:
		return
	var signature := hash([data, compact, playable, selected, targetable, target_color, cost_outside, show_cost, ability_ready])
	if signature == _presentation_signature:
		return
	_presentation_signature = signature
	var hidden := bool(data.get("hidden", false))
	var color := Adapter.element_color(0 if hidden else int(data.get("element", 0)))
	var surface := Adapter.card_surface(0 if hidden else int(data.get("element", 0)), 1.0)
	var style_signature := hash([surface, color, ability_ready, selected, targetable, target_color])
	if style_signature != _style_signature:
		_style_signature = style_signature
		var normal := Adapter.panel_style(surface, color.darkened(0.3), 2, 1)
		if ability_ready or selected or targetable:
			normal.border_color = target_color if targetable else Color("ffe0a0") if selected else Adapter.PLAYABLE_GOLD
			normal.set_border_width_all(5)
			normal.shadow_color = Color(normal.border_color, 0.5)
			normal.shadow_size = 5
		add_theme_stylebox_override("normal", normal)
		var hover := normal.duplicate() as StyleBoxFlat
		hover.bg_color = surface.lightened(0.08)
		if not (ability_ready or selected or targetable): hover.border_color = color.lightened(0.3)
		add_theme_stylebox_override("hover", hover)
	_title_band.color = Adapter.title_surface(int(data.get("element",0)))
	_stat_band.color = Adapter.text_surface(0.82)
	_art.texture = Adapter.focused_card_art(data)
	_art.self_modulate = Color.WHITE if playable else Color(0.5, 0.5, 0.5)
	var permanent_square := bool(data.get("presentation_permanent_square", false))
	_title.visible = not permanent_square
	_title_band.visible = not permanent_square
	_title.text = "" if hidden else str(data.get("name", ""))
	_title.add_theme_color_override("font_color", Adapter.title_color(_title_band.color,Adapter.PLAYABLE_GOLD if bool(data.get("presentation_playable", false)) else Adapter.element_text_color(int(data.get("element", 0)))))
	_stats.text = "" if hidden else Adapter.stats_bbcode(data)
	_cost.text = "" if hidden or not show_cost or cost_outside and int(data.get("cost", 0)) == 0 else Adapter.cost_bbcode(data)
	_ability.text = "" if hidden or str(data.get("kind", "")) == "pillar" or bool(data.get("presentation_equipment", false)) and str(data.get("kind", "")) == "shield" else Adapter.ability_caption(data)
	_ability.visible = not _ability.text.is_empty()
	_ability.add_theme_color_override("default_color", Color("dddddd") if playable else Color("999999"))
	var count := 0 if hidden else int(data.get("presentation_stack_count", data.get("charges", 0)))
	_stack_count.text = "×%d" % count if count > 1 and not (bool(data.get("presentation_equipment", false)) and str(data.get("kind", "")) == "shield") else ""
	_active_count.visible = not hidden and permanent_square and bool(data.get("presentation_has_activation", false))
	_active_count.text = str(int(data.get("presentation_active_count", 0)))
	_active_count.modulate.a = 1.0 if int(data.get("presentation_active_count", 0)) > 0 else 0.45
	var native_status: Dictionary = data.get("status", {}) if data.get("status", {}) is Dictionary else {}
	for key: String in COUNTED_STATES:
		var amount := 0 if hidden else int(data.get(key, native_status.get(key, 0)))
		if amount != 0 and not _status_pips.has(key):
			var pip := StatusPip.new()
			pip.name = key.capitalize().replace(" ", "") + "Pip"
			add_child(pip)
			_status_pips[key] = pip
		if _status_pips.has(key):
			_status_pips[key].configure(key, amount)
	_generation_orb.visible = not hidden and Adapter._has_skill(data, "pend")
	var next_element := int(data.get("presentation_mark", data.get("element", 0))) if "pendstate" in data.get("flags", []) else int(data.get("element", 0))
	_generation_orb.texture = Adapter.pip_texture(next_element) if next_element != 0 else load("res://assets/element_symbols/svg/chroma.svg")
	_generation_orb.tooltip_text = "Next generation: " + Adapter.Catalog.ELEMENTS[next_element]
	var flags: Array = data.get("flags", []) if data.get("flags", []) is Array else []
	var display_flags := ["immaterial", "momentum", "airborne", "aquatic", "nocturnal", "poisonous",
		"ranged", "gravity_pull", "reflective", "cloak", "aflatoxin", "neuro", "psionic", "patience",
		"appeased", "drawlock", "golem", "mutant", "precognition", "protectdeck",
		"ready", "sabbath", "sanctuary", "tunnel", "vindicated", "bug"]
	for key: String in display_flags:
		if key == "neuro" and int(data.get("neuro", native_status.get("neuro", 0))) != 0:
			continue
		var active := not hidden and (key in flags or bool(data.get(key, native_status.get(key, false))))
		if active and not _status_pips.has(key):
			var pip := StatusPip.new()
			pip.name = key.capitalize().replace(" ", "") + "Pip"
			add_child(pip)
			_status_pips[key] = pip
		if _status_pips.has(key):
			_status_pips[key].configure(key, 1 if active else 0)
	for key: String in ["burrowed", "frozen", "delayed"]:
		var amount := int(data.get(key, native_status.get(key, 0))) if key != "burrowed" else int(key in flags or bool(data.get(key, false)))
		if hidden:
			amount = 0
		if key == "burrowed" and not battlefield_instance: amount = 0
		if amount != 0 and not _state_overlays.has(key):
			var overlay := StateOverlay.new()
			overlay.name = key.capitalize().replace(" ", "") + "Overlay"
			overlay.z_index = 20
			add_child(overlay)
			_state_overlays[key] = overlay
		if _state_overlays.has(key):
			_state_overlays[key].configure(key, amount)
	var other_statuses: Array[String] = []
	if not hidden and bool(data.get("flooded", false)):
		other_statuses.append("FLOOD DANGER" if bool(data.get("flooding_danger", false)) else "Flood safe")
	_status.add_theme_color_override("font_color", Color("ff8b77") if bool(data.get("flooding_danger", false)) else Color.WHITE)
	_status.text = " · ".join(other_statuses)
	_status.tooltip_text = "" if hidden else " · ".join(Adapter.status_lines(data))
	_layout()
	if _hovered:
		if hidden:
			hover_preview_ended.emit()
		elif _active_touch_index >= 0:
			_emit_hover_preview(get_global_rect().get_center())
		else:
			_request_hover_preview()

func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = false
	mouse_entered.connect(func() -> void:
		if not UITouch.is_touch_device():
			_hovered = true
			_request_hover_preview())
	mouse_exited.connect(func() -> void:
		# Screen drag/release owns the touch lifetime. Emulated mouse exits must not
		# dismiss a held preview merely because its floating panel appeared nearby.
		if _active_touch_index >= 0:
			return
		_hovered = false
		hover_preview_ended.emit())
	add_theme_stylebox_override("pressed", Adapter.panel_style(Color(0.25, 0.25, 0.25, 0.9), Color("ffe0a0"), 2, 2))
	add_theme_stylebox_override("focus", Adapter.panel_style(Color(0, 0, 0, 0), Color("ffe0a0"), 2, 2))
	_art = TextureRect.new()
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(_art)
	_generation_orb = TextureRect.new()
	_generation_orb.name = "GenerationOrb"
	_generation_orb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_generation_orb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_generation_orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_generation_orb)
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
	_ability.autowrap_mode = TextServer.AUTOWRAP_OFF
	# The external caption floats as outlined text only; a backing panel reads as a detached black
	# board bar once the creature is placed between the tightly packed field rows.
	_ability.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_status = Label.new()
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.add_theme_color_override("font_color", Color("ffe1a0"))
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 3)
	_status.clip_text = true
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_status)
	_active_count = Label.new()
	_active_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_count.add_theme_color_override("font_color", Adapter.PLAYABLE_GOLD)
	_active_count.add_theme_color_override("font_outline_color", Color("6b4900"))
	_active_count.add_theme_constant_override("outline_size", 5)
	_active_count.add_theme_color_override("font_shadow_color", Color("e8bd49"))
	_active_count.add_theme_constant_override("shadow_outline_size", 4)
	add_child(_active_count)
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
		_emit_hover_preview(get_global_mouse_position())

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
	var title_height := 0 if bool(data.get("presentation_permanent_square", false)) else maxi(19, point + 5)
	_art.position = Vector2(2, 2)
	_art.size = size - Vector2(4, 4)
	_title_band.position = Vector2(2, 2)
	_title_band.size = Vector2(size.x - 4, title_height)
	_title.position = Vector2(5, 2)
	_title.size = Vector2(size.x - (55 if show_cost else 10), title_height)
	var stats_point := clampi(roundi(size.x * 0.24), 22, 34)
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
	_ability.position = Vector2(-8, size.y + 2)
	_ability.size = Vector2(size.x + 16, 24)
	var badge_pips: Array[Control] = []
	var counted_pips: Array[Control] = []
	for key: String in _status_pips:
		var pip: Control = _status_pips[key]
		if pip.visible:
			if key in COUNTED_STATES:
				counted_pips.append(pip)
			else:
				badge_pips.append(pip)
	var pip_y := _stat_band.position.y
	var pip_index := badge_pips.size() + counted_pips.size()
	for row: Array in [badge_pips, counted_pips]:
		var counted := row == counted_pips
		var available := size.x - 8 if counted else size.x * 0.42 - 4
		var edge := minf(stats_height - 6.0, clampf((available - maxi(0, row.size() - 1) * 2) / maxi(1, row.size()), 12, 26))
		for index in row.size():
			var pip: Control = row[index]
			pip.position = Vector2(4 + index * (edge + 2), pip_y - edge - 2 if counted else pip_y + (stats_height - edge) * 0.5)
			pip.size = Vector2.ONE * edge
	_generation_orb.position = Vector2(4, size.y - 30)
	_generation_orb.size = Vector2(26, 26)
	var overlay_index := 0
	for overlay: Control in _state_overlays.values():
		if not overlay.visible:
			continue
		var overlay_edge := size.x * 0.90
		overlay.size = Vector2.ONE * overlay_edge
		overlay.position = Vector2((size.x - overlay_edge) * 0.5 + overlay_index * 5.0,
			(size.y - overlay_edge) * 0.5)
		overlay_index += 1
	if pip_index > 0:
		_status.position = Vector2(5, title_height + 3)
		_status.size = Vector2(size.x - 10, maxi(0, _stat_band.position.y - title_height - 5))
	else:
		_status.position = Vector2(5, title_height + 3)
		_status.size = Vector2(size.x - 10 - (26 if not _stack_count.text.is_empty() else 0), maxi(0, pip_y - title_height - 4))
	_active_count.position = Vector2(5, size.y - 32)
	_active_count.size = Vector2(size.x - 10, 30)
	_active_count.add_theme_font_size_override("font_size", maxi(22, point + 5))
	_stack_count.position = Vector2(3, title_height + 3)
	_stack_count.size = Vector2(size.x - 9, 24)
	var font_signature := Vector2i(point, stats_point)
	if font_signature != _font_layout_signature:
		_font_layout_signature = font_signature
		_title.add_theme_font_size_override("font_size", point)
		_status.add_theme_font_size_override("font_size", maxi(12, point - 1))
		_stack_count.add_theme_font_size_override("font_size", maxi(16, point))
		for label: RichTextLabel in [_stats, _cost, _ability]:
			label.add_theme_font_size_override("normal_font_size", stats_point if label == _stats else point if label == _cost else maxi(12, point - 1))
	queue_redraw()

func _process(_delta: float) -> void:
	if bool(data.get("presentation_playable", false)) or ability_ready:
		queue_redraw()

func _draw() -> void:
	var pulse := 0.65 + 0.35 * sin(Time.get_ticks_msec() / 300.0)
	if ability_ready:
		var glow := Adapter.PLAYABLE_GOLD.lightened(0.18).lerp(Color.WHITE, pulse * 0.28)
		var card_rect := Rect2(Vector2(1, 1), size - Vector2(2, 2))
		# Layered translucent strokes read as a glow while the sharp inner stroke
		# keeps the available activation boundary unambiguous.
		draw_rect(card_rect.grow(4.0 + pulse * 2.0), Color(glow, 0.16 + pulse * 0.10), false, 3.0)
		draw_rect(card_rect.grow(1.0), glow, false, 2.0 + pulse * 2.0)
	# A hand card's playable affordance frames only its title and reserved cost slot.
	if not bool(data.get("presentation_playable", false)):
		return
	var title_height := maxi(19, clampi(roundi(size.x * 0.115), 13, 17) + 5)
	var width := size.x - 4.0
	var rect := Rect2(2, 2, width, title_height)
	var bright := Adapter.PLAYABLE_GOLD.lightened(0.2).lerp(Color.WHITE, pulse * 0.22)
	draw_rect(rect.grow(2), Adapter.PLAYABLE_GOLD.darkened(0.35), false, 2.0)
	draw_rect(rect, bright, false, 2.0 + pulse * 2.0)
