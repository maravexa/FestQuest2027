extends MultiplayerBrowserController
## Brawl plugs its loadout and connection callbacks into the existing LAN browser.

signal closed
signal local_versus_requested

const FighterLoadout = preload("res://icon_brawl/scripts/ui/ib_fighter_loadout.gd")
const LanSession = preload("res://icon_brawl/scripts/net/ib_lan_session.gd")
const CONTEXT := &"brawl_menu"

var brawl: LanSession
var _entries: Array
var _selection := ""
var _stage: OptionButton
var _rules: OptionButton
var _address: LineEdit
var _start: Button
var _local: Button
var _fighter: Button
var _disconnect: Button
var _options: HBoxContainer
var _was_browsing := true


func configure(value: LanSession, entries: Array) -> void:
	brawl = value
	set_fighters(entries)
	brawl.changed.connect(_refresh_lobby)


func set_fighters(entries: Array) -> void:
	_entries = entries
	if brawl.state != LanSession.State.CLOSED:
		return
	if not _entries.any(func(entry: Dictionary) -> bool: return str(entry.key) == _selection):
		_selection = str(_entries[0].key) if not _entries.is_empty() else ""
	_refresh_action_state()


func _configure_discovery(scanner: LanDiscovery) -> void:
	LanSession.configure_discovery(scanner)


func _uses_deck_controls() -> bool:
	return false


func _browser_title() -> String:
	return "ICON BRAWL — LAN"


func _build_extra_controls(rail: VBoxContainer, content: VBoxContainer) -> void:
	_spectate_btn.hide()
	_client_identity.hide()
	_fighter = _make_button("")
	_fighter.pressed.connect(_open_fighters)
	rail.add_child(_fighter)
	_local = _make_button("LOCAL VERSUS")
	_local.pressed.connect(local_versus_requested.emit)
	rail.add_child(_local)
	_start = _make_button("START MATCH")
	_start.pressed.connect(brawl.start)
	rail.add_child(_start)
	_disconnect = _make_button("DISCONNECT")
	_disconnect.pressed.connect(brawl.close)
	rail.add_child(_disconnect)

	_options = HBoxContainer.new()
	_options.add_theme_constant_override("separation", 12)
	content.add_child(_options)
	_stage = ThemedDropdown.make(CONTEXT)
	for id: StringName in LanSession.STAGES:
		_stage.add_item(LanSession.STAGES[id].display_name)
		_stage.set_item_metadata(_stage.item_count - 1, id)
	_rules = ThemedDropdown.make(CONTEXT)
	_rules.add_item("Standard")
	_rules.add_item("Quick")
	_address = LineEdit.new()
	_address.placeholder_text = "Direct IP (optional)"
	_address.max_length = 45
	_address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	_address.text_changed.connect(func(_text: String) -> void: _refresh_action_state())
	_address.text_submitted.connect(func(_text: String) -> void: _on_join_pressed())
	for field: Control in [_stage, _rules, _address]:
		field.size_flags_horizontal = SIZE_EXPAND_FILL
		field.custom_minimum_size.y = 52
		UITextStandard.attach(field, UITextStandard.Role.BODY, {"context": CONTEXT})
		_options.add_child(field)
	_stage.tooltip_text = "Host stage"
	_rules.tooltip_text = "Host rules"
	_refresh_lobby()


func _layout_controls() -> void:
	super._layout_controls()
	for button: Button in [_fighter, _local, _start, _disconnect]:
		if button != null:
			button.custom_minimum_size.y = _host_btn.custom_minimum_size.y
			button.add_theme_font_size_override("font_size", _host_btn.get_theme_font_size("font_size"))


func _open_fighters() -> void:
	if _entries.is_empty():
		return
	close_loadout()
	_deck_popup = FighterLoadout.open(self, _fighter, _entries, _selection, func(entry: Dictionary) -> void:
		_selection = str(entry.key)
		_close_deck_popup()
		_refresh_action_state(), _close_deck_popup)


func _on_host_pressed() -> void:
	if _selection.is_empty() or _stage.selected < 0:
		return
	brawl.host(_selection, _stage.get_selected_metadata(), _rules.selected == 1)


func _on_join_pressed() -> void:
	if brawl.state != LanSession.State.CLOSED or _selection.is_empty():
		return
	var address := _address.text.strip_edges()
	var port := LanSession.PORT
	if address.is_empty():
		var selected := _server_list.get_selected_items()
		if selected.is_empty() or selected[0] >= _servers.size():
			return
		var server: Dictionary = _servers[selected[0]]
		if server.in_progress or int(server.players) >= int(server.max_players):
			return
		address = str(server.address)
		port = int(server.port)
	brawl.join(address, _selection, port)


func _on_back_pressed() -> void:
	if not close_loadout():
		if brawl.state == LanSession.State.CLOSED:
			closed.emit()
		else:
			brawl.close()


func handle_back() -> bool:
	_on_back_pressed()
	return true


func _refresh_lobby() -> void:
	if _options == null:
		return
	var browsing := brawl.state == LanSession.State.CLOSED
	if browsing != _was_browsing:
		_was_browsing = browsing
		if browsing:
			set_fighters(_entries)
		_servers.clear()
		_server_list.clear()
		if _discovery != null:
			if browsing:
				_start_scan()
				_host_btn.grab_focus()
			else:
				_discovery.stop()
				_disconnect.grab_focus()
	for control: Control in [_host_btn, _join_btn, _refresh_btn, _fighter, _local, _options]:
		control.visible = browsing
	_disconnect.visible = not browsing
	var was_start := _start.visible
	_start.visible = brawl.hosting and brawl.state == LanSession.State.LOBBY
	if _start.visible and not was_start:
		_start.grab_focus()
	if not browsing:
		_server_list.clear()
		for i: int in brawl.lobby_cards.size():
			_server_list.add_item("P%d · %s%s" % [i + 1, brawl.fighter_name(brawl.lobby_cards[i]), " · Host" if i == 0 else ""])
			_server_list.set_item_selectable(i, false)
	if not brawl.message.is_empty():
		_status.text = brawl.message
	_refresh_action_state()


func _refresh_action_state() -> void:
	if _address == null:
		return
	var busy := brawl.state != LanSession.State.CLOSED
	_host_btn.disabled = busy or _selection.is_empty()
	_fighter.disabled = busy or _entries.is_empty()
	_fighter.text = "SELECT FIGHTER"
	for entry: Dictionary in _entries:
		if str(entry.key) == _selection:
			_fighter.text = "FIGHTER · %s" % entry.label
			break
	var selected := _server_list.get_selected_items()
	var open := false
	if not selected.is_empty() and selected[0] < _servers.size():
		var row: Dictionary = _servers[selected[0]]
		open = not row.in_progress and int(row.players) < int(row.max_players)
	_join_btn.disabled = busy or _selection.is_empty() or (_address.text.strip_edges().is_empty() and not open)
	if _selection.is_empty():
		_status.text = "Add a built-in Season 25 Icon to your fighter roster."
