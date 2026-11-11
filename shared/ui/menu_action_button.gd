class_name MenuActionButton
extends Button
## Native activation/focus with shared semantic chrome and passive, owned end widgets.

enum Intent { AUTO, CONTEXT, CLOSE, MOD, NAVIGATION }
@export var theme_context: StringName = &"tcg_menu"
@export var intent: Intent = Intent.AUTO
@export var accent: Color = Color.TRANSPARENT
@export var base_font_size := 22
@export var minimum_width := 0.0
@export var minimum_height := 56.0
@export var text_role: UITextStandard.Role = UITextStandard.Role.BODY
@export var sound_enabled := true
@export var click_sound: StringName = &""
@export var max_widget_width := 160.0
@export var max_label_width := 480.0
@export var compact := false
var click_handler: Callable
var _start: Control
var _end: Control
var _start_widget: Control
var _end_widget: Control
var _padding_h := 20.0
var _padding_v := 8.0
var _styling := false
var _layout_pending := false
var _applied_intent := Intent.AUTO
var _last_label := ""
var _reserved := -1.0
var _vertical_padding := -1.0

static func make(label: String, action: Callable = Callable(), options: Dictionary = {}) -> MenuActionButton:
	var button := MenuActionButton.new()
	button.text = label
	button.configure(options)
	if action.is_valid(): button.pressed.connect(action)
	return button

func _init() -> void:
	set_meta("design_main_action", true)
	alignment = HORIZONTAL_ALIGNMENT_CENTER
	clip_text = true
	focus_mode = Control.FOCUS_ALL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start = _slot("StartWidget")
	_end = _slot("EndWidget")
	resized.connect(_queue_layout)
	minimum_size_changed.connect(_metrics_changed)

func _slot(label: String) -> Control:
	var node := Control.new()
	node.name = label
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.clip_contents = true
	add_child(node)
	return node

func configure(options: Dictionary) -> void:
	for key: String in options:
		match key:
			"context": theme_context = StringName(options[key])
			"intent": intent = int(options[key]) as Intent
			"accent": accent = options[key]
			"font_size": base_font_size = maxi(12, int(options[key]))
			"min_width": minimum_width = maxf(0, float(options[key]))
			"min_height": minimum_height = maxf(48, float(options[key]))
			"role": text_role = int(options[key]) as UITextStandard.Role
			"alignment": alignment = int(options[key]) as HorizontalAlignment
			"sound_enabled": sound_enabled = bool(options[key])
			"click_sound": click_sound = StringName(options[key])
			"click_handler": click_handler = options[key]
			"max_widget_width": max_widget_width = clampf(float(options[key]), 0, 512)
			"max_label_width": max_label_width = clampf(float(options[key]), 0, 2048)
			"compact": compact = bool(options[key])
			"start_widget": set_start_widget(options[key])
			"end_widget": set_end_widget(options[key])
			_: push_warning("MenuActionButton: unknown option '" + key + "'")
	if is_node_ready(): refresh_style()
	else: _configure_audio()

func _ready() -> void:
	preload("res://shared/ui/menu_input_defaults.gd").ensure_pad_defaults()
	if not UIThemeMgr.theme_changed.is_connected(_theme_changed): UIThemeMgr.theme_changed.connect(_theme_changed)
	refresh_style()

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready() and not _styling: _queue_layout()

func _theme_changed(context: StringName) -> void:
	if context == theme_context: refresh_style()

func effective_intent() -> Intent:
	var first := text.strip_edges().to_lower().split(" ", false)
	if intent == Intent.CLOSE or text.strip_edges() in ["×", "✕", "X"] or not first.is_empty() and first[0] in ["back", "close", "cancel", "exit", "quit", "return"]:
		return Intent.CLOSE
	var words := text.to_lower().replace("_", " ").replace("-", " ").split(" ", false)
	if intent == Intent.MOD: return Intent.MOD
	for word: String in words:
		if word in ["mod", "mods", "modpack", "modpacks"]: return Intent.MOD
	return Intent.NAVIGATION if intent == Intent.NAVIGATION else Intent.CONTEXT

func refresh_style() -> void:
	if _styling: return
	_styling = true
	if has_meta(MenuStyle.SEMANTIC_COLOR_META): remove_meta(MenuStyle.SEMANTIC_COLOR_META)
	var layout_flags := size_flags_horizontal
	MenuStyle.style_menu_button(self, base_font_size, 0, roundi(minimum_height))
	MenuStyle.apply_button_theme(self, UIThemeMgr.get_theme(theme_context))
	_applied_intent = effective_intent()
	_last_label = text
	match _applied_intent:
		Intent.CLOSE: MenuStyle.style_exit_button(self)
		Intent.MOD: MenuStyle.style_mod_button(self)
		_:
			if accent.a > 0: MenuStyle.style_navigation_button(self, accent)
	var normal := get_theme_stylebox("normal") as StyleBoxFlat
	_padding_h = 8.0 if compact else normal.content_margin_left
	_padding_v = 4.0 if compact else normal.content_margin_top
	var disabled_style := normal.duplicate() as StyleBoxFlat
	disabled_style.bg_color = disabled_style.bg_color.darkened(0.25)
	add_theme_stylebox_override("disabled", disabled_style)
	add_theme_color_override("font_disabled_color", get_theme_color("font_color").darkened(0.35))
	add_theme_color_override("font_focus_color", get_theme_color("font_hover_color"))
	UITextStandard.attach(self, text_role, {"context":theme_context,"base_size":base_font_size,"keep_color":true})
	# Theme refresh must retain the host's layout flags.
	size_flags_horizontal = layout_flags
	_reserved = -1.0
	_vertical_padding = -1.0
	_styling = false
	_configure_audio()
	_queue_layout()

func _audio() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("AudioMgr") if tree != null else null

func _configure_audio() -> void:
	var audio := _audio()
	if audio == null: return
	var id := click_sound
	if id == &"" and effective_intent() == Intent.CLOSE: id = &"ui_back"
	audio.configure_button_click(self, sound_enabled, id, click_handler)

func _process(_delta: float) -> void:
	# Button.text has no change signal when clipping keeps its minimum width fixed.
	if text == _last_label: return
	_last_label = text
	if effective_intent() != _applied_intent: refresh_style()
	else: _queue_layout()

func _metrics_changed() -> void:
	if _styling: return
	if is_node_ready() and effective_intent() != _applied_intent: refresh_style()
	_queue_layout()

func _queue_layout() -> void:
	if _layout_pending: return
	_layout_pending = true
	_layout_slots.call_deferred()

func _layout_slots() -> void:
	_layout_pending = false
	if not is_node_ready() or _styling: return
	var left := _widget_extent(_start_widget)
	var right := _widget_extent(_end_widget)
	var reserve := _padding_h + (maxf(left.x, right.x) + 8.0 if left.x > 0 or right.x > 0 else 0.0)
	_styling = true
	if reserve != _reserved or _padding_v != _vertical_padding:
		_reserved = reserve
		_vertical_padding = _padding_v
		for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
			var style := get_theme_stylebox(state).duplicate() as StyleBox
			style.set_content_margin(SIDE_LEFT, reserve)
			style.set_content_margin(SIDE_RIGHT, reserve)
			style.set_content_margin(SIDE_TOP, _padding_v)
			style.set_content_margin(SIDE_BOTTOM, _padding_v)
			add_theme_stylebox_override(state, style)
	var label_width := get_theme_font("font").get_string_size(tr(text), HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x
	var content_width := minf(max_label_width, ceilf(label_width) + 2.0)
	custom_minimum_size = Vector2(maxf(minimum_width, 2*reserve + content_width), maxf(UITouch.button_height(roundi(minimum_height)), maxf(left.y,right.y)+2*_padding_v))
	_start.position = Vector2(_padding_h, (size.y-left.y)*0.5)
	_start.size = left
	_end.position = Vector2(maxf(_padding_h,size.x-_padding_h-right.x), (size.y-right.y)*0.5)
	_end.size = right
	_styling = false

func _widget_extent(widget: Control) -> Vector2:
	if not is_instance_valid(widget) or not widget.visible: return Vector2.ZERO
	var extent := widget.get_combined_minimum_size()
	return Vector2(minf(max_widget_width,extent.x),minf(128,extent.y))

## Ownership transfers only from a fresh parentless widget. Failed transfers leave it untouched.
func set_start_widget(widget: Control) -> bool:
	return _replace_widget(true, widget)

func set_end_widget(widget: Control) -> bool:
	return _replace_widget(false, widget)

func _replace_widget(start: bool, widget: Control) -> bool:
	var previous := _start_widget if start else _end_widget
	if widget == previous: return true
	if widget != null and (not is_instance_valid(widget) or widget.get_parent()!=null or widget.is_queued_for_deletion() or widget==self): return false
	if is_instance_valid(previous):
		previous.get_parent().remove_child(previous)
		previous.queue_free()
	if start: _start_widget=widget
	else: _end_widget=widget
	if widget != null:
		(_start if start else _end).add_child(widget)
		_passive(widget)
		widget.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		widget.minimum_size_changed.connect(_queue_layout)
		widget.visibility_changed.connect(_queue_layout)
	_queue_layout()
	return true

func _passive(node: Node) -> void:
	if not node.child_entered_tree.is_connected(_passive): node.child_entered_tree.connect(_passive)
	if node is Control:
		node.mouse_filter=Control.MOUSE_FILTER_IGNORE
		node.focus_mode=Control.FOCUS_NONE
	for child: Node in node.get_children(): _passive(child)

func _draw() -> void:
	var tint := Color(1,1,1,0.55 if disabled else 1.0)
	_start.modulate=tint
	_end.modulate=tint
