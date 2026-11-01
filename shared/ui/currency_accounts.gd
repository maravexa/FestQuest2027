extends Control
signal closed
const Ledger = preload("res://shared/util/currency_ledger.gd")
const Games = preload("res://shared/util/game_currency.gd")
var current: Dictionary = {}
var account_id := "doubloons"
var _accounts: OptionButton
var _games: OptionButton
var _group: OptionButton
var _from: LineEdit
var _until: LineEdit
var _first: SpinBox
var _last: SpinBox
var _chart: Control
var _log: RichTextLabel
var _status: Label
var _rows: Array = []
var _filtered: Array = []
func configure(info: Dictionary) -> void:
	current = info.duplicate(true)
	account_id = str(info.currency_id)
func _ready() -> void:
	theme = Theme.new()
	theme.default_font_size = 32
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new(); backdrop.color = Color("080b12"); backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(backdrop)
	var margin := MarginContainer.new(); margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge: String in ["left", "right", "top", "bottom"]: margin.add_theme_constant_override("margin_" + edge, 16)
	add_child(margin)
	var scroll := ScrollContainer.new(); scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; margin.add_child(scroll)
	var column := VBoxContainer.new(); column.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.add_child(column)
	var header := HBoxContainer.new(); column.add_child(header)
	var title := Label.new(); title.text = "ACCOUNTS"; title.add_theme_font_size_override("font_size", 32); title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; header.add_child(title)
	var close := Button.new(); close.text = "CLOSE"; close.custom_minimum_size = Vector2(120, 52); close.pressed.connect(func() -> void: closed.emit()); header.add_child(close)
	_accounts = OptionButton.new(); _accounts.name = "AccountSelector"; _accounts.fit_to_longest_item = false; _accounts.clip_text = true; _accounts.custom_minimum_size.y = 52; column.add_child(_accounts)
	for game: StringName in PluginLoader.get_all_game_ids():
		var info: Dictionary = PluginLoader.get_ui_descriptor(game, false)
		if str(info.currency_id) not in ["doubloons", "credits"]:
			CurrencyMgr.register_currency(info.currency_id, {"name": info.currency_label, "icon_path": info.currency_icon})
	var ids: Array = CurrencyMgr.account_ids()
	if account_id not in ids: ids.append(account_id)
	for id: String in ids:
		var definition: Dictionary = CurrencyMgr.get_currency_definition(id)
		var label := str(current.currency_label) if id == account_id else str(definition.get("name", id))
		_accounts.add_item("%s [%s] — %s" % [label, id, ", ".join(Games.games_for(id))])
		_accounts.set_item_metadata(_accounts.item_count-1, id)
		if id == account_id: _accounts.select(_accounts.item_count-1)
	_accounts.item_selected.connect(func(index: int) -> void: account_id = str(_accounts.get_item_metadata(index)); _load_account())
	var controls := HFlowContainer.new(); column.add_child(controls)
	_games = OptionButton.new(); _games.custom_minimum_size = Vector2(180,52); controls.add_child(_games); _games.item_selected.connect(func(_i: int) -> void: _refresh())
	_group = OptionButton.new(); _group.custom_minimum_size = Vector2(180,52); controls.add_child(_group)
	for label: String in ["Each transaction", "5 transactions", "10 transactions", "UTC hourly", "UTC daily", "UTC weekly"]: _group.add_item(label)
	_group.item_selected.connect(func(_i: int) -> void: _refresh())
	var type := OptionButton.new(); type.custom_minimum_size = Vector2(120,52); controls.add_child(type)
	for label: String in ["Candles", "Line", "Points"]: type.add_item(label)
	type.item_selected.connect(func(i: int) -> void: _chart.set_chart_type([&"candle",&"line",&"points"][i]))
	_from = LineEdit.new(); _from.placeholder_text = "From YYYY-MM-DD (UTC)"; _from.custom_minimum_size = Vector2(410,52); controls.add_child(_from)
	_until = LineEdit.new(); _until.placeholder_text = "Until YYYY-MM-DD (UTC)"; _until.custom_minimum_size = Vector2(410,52); controls.add_child(_until)
	for label: String in ["First transaction", "Last (0 = all)"]:
		var pair := HBoxContainer.new(); controls.add_child(pair)
		var text := Label.new(); text.text = label; pair.add_child(text)
		var spin := SpinBox.new(); spin.min_value = 0; spin.max_value = 10000000; spin.custom_minimum_size = Vector2(140,52); pair.add_child(spin)
		if _first == null: _first = spin; spin.value = 1
		else: _last = spin
	var apply := Button.new(); apply.text = "APPLY RANGE"; apply.custom_minimum_size.y = 52; apply.pressed.connect(_refresh); controls.add_child(apply)
	_status = Label.new(); _status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; column.add_child(_status)
	_chart = preload("res://shared/ui/charts/score_history_chart.gd").new(); _chart.axis_font_size = 28; _chart.custom_minimum_size = Vector2(0,360); _chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _chart.axis_label = "TRANSACTION"; column.add_child(_chart); _chart.set_chart_type(&"candle")
	_log = RichTextLabel.new(); _log.custom_minimum_size = Vector2(0,260); _log.bbcode_enabled = false; _log.add_theme_font_size_override("normal_font_size",28); column.add_child(_log)
	_load_account()
func _load_account() -> void:
	var result: Error = CurrencyMgr.ensure_currency_history(account_id)
	_rows = CurrencyMgr.get_currency_history(account_id)
	_games.clear(); _games.add_item("All originating games"); _games.set_item_metadata(0, "")
	var origins: Array = Games.games_for(account_id)
	for row: Dictionary in _rows:
		var game := str(row.get("game_id", ""))
		if not game.is_empty() and game not in origins: origins.append(game)
	for game: String in origins:
		_games.add_item(game); _games.set_item_metadata(_games.item_count-1, game)
	_first.value = 1; _last.value = 0
	_refresh()
	if result != OK: _status.text += " • History could not be saved; retry after storage recovers."
func _date(text: String) -> int:
	if text.is_empty(): return 0
	if text.length() != 10: return -1
	var parts := text.split("-")
	if parts.size() != 3 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int(): return -1
	var year := int(parts[0]); var month := int(parts[1]); var day := int(parts[2])
	if year < 1970 or month < 1 or month > 12: return -1
	var days := [31,29 if year % 4 == 0 and (year % 100 != 0 or year % 400 == 0) else 28,31,30,31,30,31,31,30,31,30,31]
	if day < 1 or day > days[month-1]: return -1
	var seconds := Time.get_unix_time_from_datetime_string(text + "T00:00:00")
	return seconds if Time.get_date_string_from_unix_time(seconds) == text else -1
func _refresh() -> void:
	var from_time := _date(_from.text.strip_edges()); var until_time := _date(_until.text.strip_edges())
	if from_time < 0 or until_time < 0 or (until_time > 0 and until_time <= from_time):
		_status.text = "Enter valid UTC dates with Until later than From."; return
	var game := str(_games.get_item_metadata(_games.selected))
	_filtered = Ledger.select(_rows, account_id, maxi(int(_first.value)-1,0), int(_last.value)-1, from_time, until_time, game)
	var index := _group.selected
	var samples := Ledger.candles(_filtered, account_id, [1,5,10,1,1,1][index], [0,0,0,3600,86400,604800][index])
	_chart.set_entries(samples)
	var problem := Ledger.reconcile(_rows, account_id, CurrencyMgr.get_currency(account_id))
	_status.text = "%s: %d • %s • %d selected transactions\nOHLC shows account balances. Game filters show selected balance observations, not separate game balances. Until date is exclusive. Empty intervals omitted. Scroll/pinch to zoom; drag to pan." % [account_id, CurrencyMgr.get_currency(account_id), "Reconciled" if problem.is_empty() else problem, _filtered.size()]
	var lines := PackedStringArray()
	for row: Dictionary in _filtered:
		lines.append("%s UTC | %s | %+d | %d → %d | %s" % [Time.get_datetime_string_from_unix_time(int(row.settled_at), true), str(row.get("game_id", "")) if not str(row.get("game_id", "")).is_empty() else "Origin unknown", int(row.score_delta), int(row.score_before), int(row.score_after), str(row.reason)])
	_log.text = "\n".join(lines) if not lines.is_empty() else "No transactions in this range."
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled(); closed.emit()
