extends Control
signal closed
var body: VBoxContainer
var controls: VBoxContainer
var columns: BoxContainer
var nested: VBoxContainer
var picker: Control
var _return_focus: Control
var _close_button: Button
var _title:Label
var scroll: ScrollContainer
var panel: PanelContainer
var _height := -1.0
var large_portrait:Button
func _init() -> void:
	set_meta("blocks_gameplay_input",true)
func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 120
	var shade := ColorRect.new(); shade.color = Color(0, 0, 0, 0.7)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(shade)
	panel = PanelContainer.new(); MenuStyle.apply_popup_panel(panel); add_child(panel)
	var style:StyleBoxFlat=panel.get_theme_stylebox("panel").duplicate();style.bg_color.a=0.98;panel.add_theme_stylebox_override("panel",style)
	var column := VBoxContainer.new(); panel.add_child(column)
	var header=preload("res://shared/ui/editor_popup_header.gd").new()
	header.configure("DECK CONFIG",func():closed.emit());column.add_child(header)
	_close_button=header.close_button;_title=header.title
	scroll = ScrollContainer.new(); scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(scroll)
	columns = BoxContainer.new(); columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 24); scroll.add_child(columns)
	controls = VBoxContainer.new(); controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL; controls.add_theme_constant_override("separation",12); columns.add_child(controls)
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
	columns.vertical = panel.size.x < 760
	columns.custom_minimum_size.y=maxf(0,panel.size.y-88)
	if is_instance_valid(large_portrait):
		var side:float=clampf(panel.size.y*0.25,144,240)
		large_portrait.custom_minimum_size=Vector2(side,side)
	controls.size_flags_stretch_ratio=0.85
	body.size_flags_stretch_ratio=1.15
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and scroll.is_ancestor_of(focus): _ensure_focus.call_deferred(focus)
func _unhandled_input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if event.is_action_pressed("ui_cancel"): get_viewport().set_input_as_handled(); back()

func back() -> void:
	if is_instance_valid(picker):
		picker.queue_free(); picker = null; nested.hide(); scroll.show()
		_title.text = "DECK CONFIG"
		if is_instance_valid(_return_focus): _return_focus.grab_focus.call_deferred()
	else: closed.emit()

func open_saved(entries: Array, current: String, selected: Callable, edit: Callable = Callable(), label: String = "") -> void:
	if is_instance_valid(picker): return
	_return_focus = get_viewport().gui_get_focus_owner()
	picker = preload("res://icons_tcg/ui/deck_picker_grid.gd").new()
	picker.catalog_label = label; picker.catalog_filters_visible = false; picker.current_key = current
	picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	picker.core_filter_enabled=true
	picker.edit_enabled=edit.is_valid()
	if edit.is_valid(): picker.entry_edit_requested.connect(func(entry):back();edit.call(entry))
	nested.add_child(picker); picker.configure_catalog(label, true, false); picker.set_entries(entries)
	var close := Button.new(); close.text = "BACK"
	MenuStyle.style_menu_button(close, 18, 90, 48); picker.footer.add_child(close)
	close.pressed.connect(back)
	picker.entry_picked.connect(func(entry: Dictionary) -> void: back(); selected.call(entry))
	scroll.hide(); nested.show(); _title.text = "LOAD DECK"; picker.focus_search()

func _ensure_focus(focus: Control) -> void:
	if is_instance_valid(focus) and is_instance_valid(scroll) and scroll.is_ancestor_of(focus):
		scroll.ensure_control_visible(focus)
