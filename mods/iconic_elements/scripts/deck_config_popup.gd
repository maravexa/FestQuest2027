extends Control
signal closed
var body: VBoxContainer
var controls: VBoxContainer
var columns: BoxContainer
var nested: VBoxContainer
var picker: Control
var _return_focus: Control
var _close_button: Button
var scroll: ScrollContainer
var panel: PanelContainer
var _height := -1.0
func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 120
	var shade := ColorRect.new(); shade.color = Color(0, 0, 0, 0.7)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(shade)
	panel = PanelContainer.new(); MenuStyle.apply_popup_panel(panel); add_child(panel)
	var column := VBoxContainer.new(); panel.add_child(column)
	var close := Button.new(); _close_button = close; close.text = "DECK CONFIG • CLOSE"
	MenuStyle.style_menu_button(close, 22, 0, 48); close.pressed.connect(back)
	column.add_child(close)
	scroll = ScrollContainer.new(); scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(scroll)
	columns = BoxContainer.new(); columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 20); scroll.add_child(columns)
	controls = VBoxContainer.new(); controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL; columns.add_child(controls)
	body = VBoxContainer.new(); body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12); columns.add_child(body)
	nested = VBoxContainer.new(); nested.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(nested); nested.hide()
	resized.connect(_layout); _layout()
func _process(_delta: float) -> void:
	var height: float = preload("res://shared/ui/keyboard_viewport.gd").covered_height(self)
	if height != _height: _height = height; _layout()
func _layout() -> void:
	if panel == null: return
	var extent := get_viewport_rect().size
	panel.position = Vector2(12, 12)
	panel.size = Vector2(extent.x - 24, maxf(100, extent.y - maxf(0, _height) - 24))
	columns.vertical = panel.size.x < 900
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and scroll.is_ancestor_of(focus): _ensure_focus.call_deferred(focus)
func _unhandled_input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if event.is_action_pressed("ui_cancel"): get_viewport().set_input_as_handled(); back()

func back() -> void:
	if is_instance_valid(picker):
		picker.queue_free(); picker = null; nested.hide(); scroll.show()
		_close_button.text = "DECK CONFIG • CLOSE"
		if is_instance_valid(_return_focus): _return_focus.grab_focus.call_deferred()
	else: closed.emit()

func open_saved(entries: Array, current: String, selected: Callable) -> void:
	if is_instance_valid(picker): return
	_return_focus = get_viewport().gui_get_focus_owner()
	picker = preload("res://icons_tcg/ui/deck_picker_grid.gd").new()
	picker.catalog_label = "EtG"; picker.catalog_filters_visible = false; picker.current_key = current
	picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nested.add_child(picker); picker.configure_catalog("EtG", true, false); picker.set_entries(entries)
	var close := Button.new(); close.text = "BACK"
	MenuStyle.style_menu_button(close, 18, 90, 48); picker.footer.add_child(close)
	close.pressed.connect(back)
	picker.entry_picked.connect(func(entry: Dictionary) -> void: back(); selected.call(entry))
	scroll.hide(); nested.show(); _close_button.text = "SAVED DECKS • BACK"; picker.focus_search()

func _ensure_focus(focus: Control) -> void:
	if is_instance_valid(focus) and is_instance_valid(scroll) and scroll.is_ancestor_of(focus):
		scroll.ensure_control_visible(focus)
