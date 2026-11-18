extends "res://shared/ui/mini_game_menu_shell.gd"

signal closed
signal local_versus_requested

const LanSession = preload("res://icon_brawl/scripts/net/ib_lan_session.gd")
const CONTEXT := &"brawl_menu"

var session: LanSession
var _picker: Control
var _selection := ""
var _picker_rows := 1
var _setup_fields: GridContainer
var _stage: OptionButton
var _rules: OptionButton
var _address: LineEdit
var _host: Button
var _join: Button
var _start: Button
var _local: Button
var _back: Button
var _status: Label
var _touch_targets: Array[Control] = []


func configure(value: LanSession, entries: Array) -> void:
	session = value
	preferred_width = 760.0
	body.add_theme_constant_override("separation", 10)
	var title := _label("LAN Multiplayer", UITextStandard.Role.TITLE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(title)

	_status = _label("", UITextStandard.Role.BODY)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_picker = preload("res://icon_brawl/scripts/ui/ib_fighter_picker.gd").new()
	_picker.configure_catalog("", false, false)
	body.add_child(_picker)
	_picker._search.hide()
	_picker.footer.hide()
	_picker.entry_picked.connect(_choose_entry)
	if not entries.is_empty():
		_selection = str(entries[0].key)
	_picker.current_key = _selection
	_picker.set_entries(entries, true)
	_picker_rows = maxi(1, ceili(float(entries.size()) / 4.0))
	_picker.resized.connect(_fit_picker)
	_fit_picker()

	_stage = ThemedDropdown.make(CONTEXT)
	for id: StringName in LanSession.STAGES:
		var stage: IBStageDef = LanSession.STAGES[id]
		_stage.add_item(stage.display_name)
		_stage.set_item_metadata(_stage.item_count - 1, id)
	_stage.selected = 0
	_rules = ThemedDropdown.make(CONTEXT)
	_rules.add_item("Standard · 3 stocks · 3 min")
	_rules.add_item("Quick · 1 stock · 1 min")
	_setup_fields = GridContainer.new()
	var setup := _setup_fields
	setup.columns = 2
	setup.add_theme_constant_override("h_separation", 20)
	setup.add_theme_constant_override("v_separation", 8)
	body.add_child(setup)
	_add_field(setup, "Host stage", _stage)
	_add_field(setup, "Host rules", _rules)
	_address = LineEdit.new()
	_address.placeholder_text = "e.g. 192.168.1.25"
	_address.max_length = 45
	_address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	_address.text_changed.connect(func(_value: String) -> void: _refresh())
	_address.text_submitted.connect(func(_value: String) -> void: _join_game())
	_add_field(setup, "Host IP", _address)
	body.add_child(_status)

	_host = _button(actions, "Host", _host_game)
	_join = _button(actions, "Join", _join_game)
	_local = _button(actions, "Local Versus", local_versus_requested.emit)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	_back = _button(actions, "Back", _go_back)
	_start = _button(actions, "Start Match", session.start)
	MenuStyle.style_start_button(_start)
	session.changed.connect(_refresh)
	get_viewport().size_changed.connect(_fit_touch_targets)
	_fit_touch_targets()
	_refresh()
	_back.grab_focus()


func _fit_picker() -> void:
	var side := maxf(90.0, (maxf(390.0, _picker.size.x - 4.0) - 30.0) / 4.0)
	_picker.custom_minimum_size.y = _picker_rows * (side + 10.0)


func _fit_touch_targets() -> void:
	var target := ceilf(48.0 / maxf(UITextStandard.canvas_shrink(self), 0.5))
	for control: Control in _touch_targets:
		control.custom_minimum_size.y = target


func _add_field(grid: GridContainer, name_text: String, field: Control) -> void:
	var label := _label(name_text, UITextStandard.Role.BODY)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	grid.add_child(label)
	UITextStandard.attach(field, UITextStandard.Role.BODY, {"context": CONTEXT})
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	grid.add_child(field)
	_touch_targets.append(field)


func _label(value: String, role: UITextStandard.Role) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(label, role, {"context": CONTEXT})
	return label


func _button(parent: Container, value: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = value
	MenuStyle.style_menu_button(button, 22, 0, 48)
	UITextStandard.attach(button, UITextStandard.Role.BODY, {"context": CONTEXT, "keep_color": true})
	button.pressed.connect(callback)
	parent.add_child(button)
	_touch_targets.append(button)
	return button


func _choose_entry(entry: Dictionary) -> void:
	if session.state != LanSession.State.CLOSED:
		return
	_selection = str(entry.key)
	_picker.set_selection(_selection)
	_refresh()


func _refresh() -> void:
	if _host == null:
		return
	var idle := session.state == LanSession.State.CLOSED
	var can_start := session.hosting and session.state == LanSession.State.LOBBY
	_picker.visible = idle
	_setup_fields.visible = idle
	_host.visible = idle
	_join.visible = idle
	_local.visible = idle
	_host.disabled = not idle or _selection.is_empty()
	_join.disabled = not idle or _selection.is_empty() or _address.text.strip_edges().is_empty()
	_start.visible = can_start
	_back.text = "Back" if idle else "Disconnect"
	if can_start:
		_start.grab_focus()
	elif not idle:
		_back.grab_focus()

	_status.text = session.message
	if idle and _status.text.is_empty() and _selection.is_empty():
		_status.text = "Add a built-in Season 25 Icon to your fighter roster."
	elif session.hosting:
		var addresses := PackedStringArray()
		for ip: String in IP.get_local_addresses():
			if not ip.contains(":") and not ip.begins_with("127.") and not ip.begins_with("169.254."):
				addresses.append(ip)
		if not addresses.is_empty():
			_status.text += "\nHost IP  %s" % "  ·  ".join(addresses)
	_status.visible = not _status.text.is_empty()


func _host_game() -> void:
	session.host(_selection, _stage.get_selected_metadata(), _rules.selected == 1)


func _join_game() -> void:
	if not _join.disabled:
		session.join(_address.text.strip_edges(), _selection)


func _go_back() -> void:
	if session.state == LanSession.State.CLOSED:
		closed.emit()
	else:
		session.close()
		_back.grab_focus()


func handle_back() -> bool:
	_go_back()
	return true
