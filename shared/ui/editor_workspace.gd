extends Control
## Shared adaptive editor chrome. Game adapters own data, persistence and preview contents.
signal section_selected(index: int)
signal save_requested
signal back_requested
var form: VBoxContainer
var preview: VBoxContainer
var actions: VBoxContainer
var sections: OptionButton
var _nav: HBoxContainer
var _toolbar: HBoxContainer
var _root: VBoxContainer
var _content: HBoxContainer
var _preview_requested := false
var _actions_requested := false
var _keyboard := -1.0
var top_inset := 0.0
func _ready() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL; size_flags_vertical = SIZE_EXPAND_FILL
	_root = VBoxContainer.new(); _root.set_anchors_and_offsets_preset(PRESET_FULL_RECT); _root.add_theme_constant_override("separation", 16); add_child(_root)
	var nav := HBoxContainer.new(); _nav = nav; _root.add_child(nav)
	sections = preload("res://shared/ui/editor_asset_choice.gd").new(); sections.size_flags_horizontal = SIZE_EXPAND_FILL; nav.add_child(sections)
	sections.item_selected.connect(func(index: int) -> void: _preview_requested = false; _actions_requested = false; layout(); section_selected.emit(index))
	_button(nav, "Preview", func() -> void: _preview_requested = not _preview_requested; _actions_requested = false; layout())
	var toolbar := HBoxContainer.new(); _toolbar = toolbar; _root.add_child(toolbar)
	_button(toolbar, "Save", func() -> void: save_requested.emit())
	_button(toolbar, "Actions", func() -> void: _actions_requested = not _actions_requested; _preview_requested = false; layout())
	_button(toolbar, "Back", func() -> void: back_requested.emit())
	_content = HBoxContainer.new(); _content.size_flags_vertical = SIZE_EXPAND_FILL; _content.add_theme_constant_override("separation", 16); _root.add_child(_content)
	actions = VBoxContainer.new(); _content.add_child(actions)
	form = VBoxContainer.new(); form.size_flags_horizontal = SIZE_EXPAND_FILL; form.size_flags_vertical = SIZE_EXPAND_FILL; _content.add_child(form)
	preview = VBoxContainer.new(); preview.size_flags_horizontal = SIZE_EXPAND_FILL; preview.size_flags_vertical = SIZE_EXPAND_FILL; _content.add_child(preview)
	resized.connect(layout); layout()
func _button(parent: Node, title: String, action: Callable) -> void:
	var button := Button.new(); button.text = title; button.size_flags_horizontal = SIZE_EXPAND_FILL
	MenuStyle.style_menu_button(button, 18, 0, 56); preload("res://shared/ui/design/compatibility.gd").action(button); button.pressed.connect(action); parent.add_child(button)
	UITextStandard.attach(button, UITextStandard.Role.BODY, {"base_size": 18, "keep_color": true})
func set_sections(labels: Array) -> void:
	sections.clear()
	for label in labels: sections.add_item(label)
func layout() -> void:
	if _content == null: return
	var one_row := size.x >= 700 and size.y < 480
	var toolbar_parent: Node = _nav if one_row else _root
	if _toolbar.get_parent() != toolbar_parent:
		_toolbar.reparent(toolbar_parent, false)
		if not one_row: _root.move_child(_toolbar, 1)
	_bind_action_text(actions)
	var compact := size.x < 760 or size.y - top_inset - maxf(0, _keyboard) < 480
	var wide := size.x >= 1200 and not compact
	actions.visible = _actions_requested or wide
	preview.visible = _preview_requested or (not compact and not _actions_requested)
	form.visible = not (compact and (_preview_requested or _actions_requested))
	actions.size_flags_horizontal = SIZE_EXPAND_FILL if compact else SIZE_FILL
	actions.custom_minimum_size.x = 0 if compact else 190
	preview.custom_minimum_size.x = 0 if compact else minf(360, size.x * 0.3)
	preview.size_flags_stretch_ratio = 0.65
	var safe := preload("res://shared/ui/design/safe_region.gd").insets(self)
	_root.offset_left = safe.x
	_root.offset_right = -safe.z
	_root.offset_top = top_inset + safe.y
	_root.offset_bottom = -maxf(safe.w, maxf(0, _keyboard))
func _process(_delta: float) -> void:
	var height: float = preload("res://shared/ui/keyboard_viewport.gd").covered_height(self)
	if height != _keyboard:
		_keyboard = height; layout(); _reveal_focus.call_deferred()
func _reveal_focus() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus == null or not is_ancestor_of(focus): return
	var parent := focus.get_parent()
	while parent != null and parent != self:
		if parent is ScrollContainer: parent.ensure_control_visible(focus); return
		parent = parent.get_parent()

func _bind_action_text(node: Node) -> void:
	for child: Node in node.get_children():
		if child is Button and not child is OptionButton:
			UITextStandard.attach(child, UITextStandard.Role.BODY, {"base_size": 18, "keep_color": true})
		_bind_action_text(child)
