extends "res://shared/ui/score_history_overlay.gd"
## Currency observations use the same tracker shell and chart as score history.
signal score_requested
const Ledger = preload("res://shared/util/currency_ledger.gd")
const Games = preload("res://shared/util/game_currency.gd")
var current: Dictionary = {}
var account_id := "doubloons"
var show_score_tab := false
var _accounts: OptionButton
var _games: OptionButton
var _group: OptionButton
var _from: LineEdit
var _until: LineEdit
var _first: SpinBox
var _last: SpinBox
var _log: RichTextLabel
var _status: Label
var _rows: Array = []
var _filtered: Array = []
var _transaction_scroll: ScrollContainer
var _transaction_entries: VBoxContainer

func configure(info: Dictionary) -> void:
	current = info.duplicate(true)
	account_id = str(info.currency_id)

func _ready() -> void:
	options = {"title": "CURRENCY TRACKER", "value_label": str(current.get("currency_label", "Balance")), "theme_context": &"tcg_menu"}
	super._ready()
	_log = _result_body
	var column := _header.get_parent()
	var filters := VBoxContainer.new()
	filters.name = "CurrencyFilters"
	column.add_child(filters)
	column.move_child(filters, _header.get_index()+1)
	if show_score_tab:
		var tabs := HBoxContainer.new()
		filters.add_child(tabs)
		var score := Button.new(); score.text = "SCORE"; score.custom_minimum_size = Vector2(140,44)
		score.pressed.connect(func() -> void: score_requested.emit()); tabs.add_child(score)
		var currency := Button.new(); currency.text = "CURRENCY"; currency.toggle_mode = true; currency.button_pressed = true
		currency.custom_minimum_size = Vector2(140,44); tabs.add_child(currency)
	var row := HFlowContainer.new()
	row.name = "AccountFilters"
	filters.add_child(row)
	_accounts = OptionButton.new(); _accounts.name = "AccountSelector"; _accounts.fit_to_longest_item = false; _accounts.clip_text = true
	_accounts.custom_minimum_size = Vector2(210,44); row.add_child(_accounts)
	for game: StringName in PluginLoader.get_all_game_ids():
		var info: Dictionary = PluginLoader.get_ui_descriptor(game, false)
		if str(info.currency_id) not in ["doubloons", "credits"]:
			CurrencyMgr.register_currency(info.currency_id, {"name":info.currency_label, "icon_path":info.currency_icon})
	var ids: Array = CurrencyMgr.account_ids()
	if account_id not in ids: ids.append(account_id)
	for id: String in ids:
		var definition: Dictionary = CurrencyMgr.get_currency_definition(id)
		_accounts.add_item(str(definition.get("name", current.get("currency_label", id))) + " [" + id + "]")
		_accounts.set_item_metadata(_accounts.item_count-1,id)
		if id == account_id: _accounts.select(_accounts.item_count-1)
	_accounts.item_selected.connect(func(index: int) -> void: account_id = str(_accounts.get_item_metadata(index)); _load_account())
	_games = OptionButton.new(); _games.custom_minimum_size = Vector2(180,44); row.add_child(_games)
	_games.item_selected.connect(func(_i: int) -> void: _refresh())
	_group = OptionButton.new(); _group.custom_minimum_size = Vector2(160,44); row.add_child(_group)
	for label: String in ["Auto grouping", "Each transaction", "5 transactions", "10 transactions", "UTC hourly", "UTC daily", "UTC weekly"]: _group.add_item(label)
	_group.item_selected.connect(func(_i: int) -> void: _refresh())
	# Less common range controls fold away; exact UTC seconds are accepted as well as dates.
	var advanced := VBoxContainer.new(); advanced.name = "CurrencyRange"; advanced.hide(); filters.add_child(advanced)
	var range_button := Button.new(); range_button.text = "RANGE…"; range_button.custom_minimum_size = Vector2(120,44)
	range_button.pressed.connect(func() -> void: advanced.visible = not advanced.visible); row.add_child(range_button)
	var range_row := HFlowContainer.new(); advanced.add_child(range_row)
	_from = LineEdit.new(); _from.placeholder_text = "From UTC date/time"; _from.custom_minimum_size = Vector2(210,44); range_row.add_child(_from)
	_until = LineEdit.new(); _until.placeholder_text = "Until UTC date/time"; _until.custom_minimum_size = Vector2(210,44); range_row.add_child(_until)
	for title: String in ["First transaction", "Last (0 = all)"]:
		var pair := HBoxContainer.new(); range_row.add_child(pair)
		var label := Label.new(); label.text = title; pair.add_child(label)
		var spin := SpinBox.new(); spin.min_value = 0; spin.max_value = 10000000; spin.custom_minimum_size = Vector2(100,44); pair.add_child(spin)
		if _first == null: _first = spin; spin.value = 1
		else: _last = spin
	var apply := Button.new(); apply.text = "APPLY"; apply.custom_minimum_size = Vector2(120,44); apply.pressed.connect(_refresh); range_row.add_child(apply)
	_status = Label.new(); _status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; _status.add_theme_font_size_override("font_size",16); filters.add_child(_status)
	_load_account()
	_chart.set_chart_type(&"candle")
	var type: OptionButton = find_child("ChartType",true,false)
	if type != null: type.select(1)

func _load_account() -> void:
	var result: Error = CurrencyMgr.ensure_currency_history(account_id)
	_rows = CurrencyMgr.get_currency_history(account_id)
	_games.clear(); _games.add_item("All games"); _games.set_item_metadata(0, "")
	var origins: Array = Games.games_for(account_id)
	for entry: Dictionary in _rows:
		var game := str(entry.get("game_id", ""))
		if not game.is_empty() and game not in origins: origins.append(game)
	for game: String in origins:
		_games.add_item(game); _games.set_item_metadata(_games.item_count-1,game)
	_first.value = 1; _last.value = 0
	_refresh()
	if result != OK:
		_status.text = "History could not be saved."; _status.show()

func _date(text: String) -> int:
	if text.is_empty(): return 0
	var parts := text.split("T")
	var date := str(parts[0])
	if date.length() != 10 or parts.size() > 2: return -1
	var fields := date.split("-")
	if fields.size() != 3: return -1
	for field: String in fields:
		if not field.is_valid_int(): return -1
	var year := int(fields[0]); var month := int(fields[1]); var day := int(fields[2])
	if year < 1970 or month < 1 or month > 12: return -1
	var days := [31,29 if year%4 == 0 and (year%100 != 0 or year%400 == 0) else 28,31,30,31,30,31,31,30,31,30,31]
	if day < 1 or day > days[month-1]: return -1
	var clock := "00:00:00" if parts.size() == 1 else str(parts[1]).trim_suffix("Z")
	var time := clock.split(":")
	if time.size() != 3: return -1
	for field: String in time:
		if field.length() != 2 or not field.is_valid_int(): return -1
	if int(time[0]) > 23 or int(time[1]) > 59 or int(time[2]) > 59: return -1
	return Time.get_unix_time_from_datetime_string(date + "T" + clock)

func _refresh() -> void:
	var first := _date(_from.text.strip_edges()); var last := _date(_until.text.strip_edges())
	if first < 0 or last < 0 or (last > 0 and last <= first):
		_status.text = "Enter valid UTC dates/times, with Until after From."; _status.show(); return
	var game := str(_games.get_item_metadata(_games.selected))
	_filtered = Ledger.select(_rows,account_id,maxi(int(_first.value)-1,0),int(_last.value)-1,first,last,game)
	var name := str(CurrencyMgr.get_currency_definition(account_id).get("name",account_id))
	# Validate the complete account series. A game filter is explicitly a set of balance observations.
	set_series(HistoryModel.from_legacy(_rows,CurrencyMgr.get_currency(account_id),name), {
		"title":"CURRENCY TRACKER", "value_label":name, "axis_label":"TRANSACTION", "detail_title":"TRANSACTIONS", "theme_context":&"tcg_menu",
		"chart_help":"Range uses UTC; Until is exclusive. Game filters show account balance observations.",
		"value_formatter":func(value: Variant) -> String: return str(int(value))
	})
	var problem := Ledger.reconcile(_rows,account_id,CurrencyMgr.get_currency(account_id))
	_status.text = problem
	_status.visible = not problem.is_empty()

func _apply_period(now: int = -1) -> void:
	if _chart == null or _games == null: return
	if now < 0: now = int(Time.get_unix_time_from_system())
	var rows: Array = []
	for entry: Dictionary in _filtered:
		var stamp := int(entry.get("settled_at",0))
		if _period_days == 0 or (stamp > 0 and stamp >= now-_period_days*86400 and stamp <= now): rows.append(entry)
	var index := _group.selected
	var samples := Ledger.candles(rows,account_id,[1,1,5,10,1,1,1][index],[0,0,0,0,3600,86400,604800][index])
	_chart.time_axis = true
	_chart.continuous_candles = true
	_chart.set_entries(samples)
	_filter_note.hide()
	_result_heading.text = "TRANSACTIONS · NEWEST FIRST"
	_cluster_summary.hide(); _cluster_scroll.hide()
	_show_transactions(rows)
	_portrait.visible = false

func _transaction_text(rows: Array) -> String:
	var lines := PackedStringArray()
	for i: int in range(rows.size()-1,-1,-1):
		var row: Dictionary = rows[i]
		var delta := int(row.score_delta)
		var amount := "%+d" % delta
		if delta != 0: amount = "[color=#%s]%s[/color]" % ["67d47a" if delta > 0 else "e5484d",amount]
		lines.append("%s  %s  %s" % [amount,_escape(str(row.reason)),_transaction_time(int(row.settled_at))])
	return "\n\n".join(lines) if not lines.is_empty() else "No transactions in this range."

func _show_result(index: int) -> void:
	if index < 0 or index >= _chart.entries.size(): return
	var sample: Dictionary = _chart.entries[index]
	_result_heading.text = "%d TRANSACTIONS" % int(sample.count)
	_cluster_summary.hide(); _cluster_scroll.hide()
	_show_transactions(sample.get("details",{}).get("rows",[]))

func _show_bucket(sample: Dictionary) -> void:
	var rows: Array = []
	for index: int in sample.source_indices: rows.append_array(_chart.entries[index].get("details",{}).get("rows",[]))
	_result_heading.text = "%d TRANSACTIONS" % int(sample.count)
	_show_cluster_stats(sample)
	_show_transactions(rows)

func _show_transactions(rows: Array) -> void:
	_log.text = _transaction_text(rows)
	_log.hide()
	if _transaction_scroll == null:
		_transaction_scroll = ScrollContainer.new()
		_transaction_scroll.name = "CurrencyTransactions"
		_transaction_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_transaction_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_transaction_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_detail_column.add_child(_transaction_scroll)
		_transaction_entries = VBoxContainer.new()
		_transaction_entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_transaction_scroll.add_child(_transaction_entries)
	for child: Node in _transaction_entries.get_children(): child.free()
	for index: int in range(rows.size()-1,-1,-1):
		var row: Dictionary = rows[index]
		var item := VBoxContainer.new()
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_transaction_entries.add_child(item)
		var button := Button.new()
		button.name = "TransactionSummary"
		MenuStyle.style_menu_button(button,18,0,100)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.add_child(button)
		var summary := VBoxContainer.new()
		summary.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		summary.offset_left = 10; summary.offset_right = -10; summary.offset_top = 6; summary.offset_bottom = -6
		summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(summary)
		var delta := RichTextLabel.new()
		delta.bbcode_enabled = true; delta.fit_content = true; delta.scroll_active = false; delta.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var amount := int(row.score_delta)
		delta.text = "Δ [color=#%s]%+d[/color]" % ["67d47a" if amount > 0 else "e5484d" if amount < 0 else "ffffff",amount]
		UITextStandard.attach(delta,UITextStandard.Role.BODY,{"context":_theme_context,"keep_color":true})
		summary.add_child(delta)
		for text: String in [str(row.get("reason","")),_transaction_time(int(row.get("settled_at",0)))]:
			var label := UIText.make(UITextStandard.Role.CAPTION,text,{"context":_theme_context})
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			summary.add_child(label)
		var refit := func() -> void: button.custom_minimum_size.y = maxf(100.0,summary.get_combined_minimum_size().y+12.0)
		summary.minimum_size_changed.connect(refit)
		button.resized.connect(refit)
		var metadata := GridContainer.new()
		metadata.name = "TransactionMetadata"
		metadata.columns = 2; metadata.size_flags_horizontal = Control.SIZE_EXPAND_FILL; metadata.hide(); item.add_child(metadata)
		button.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventScreenTouch and event.pressed or event is InputEventMouseButton and event.pressed and event.device != -1 or event.is_action_pressed(&"ui_accept"):
				button.set_meta("touch_drift",0.0)
			elif event is InputEventScreenDrag: button.set_meta("touch_drift",float(button.get_meta("touch_drift",0.0))+event.relative.length()))
		button.pressed.connect(func() -> void:
			if float(button.get_meta("touch_drift",0.0)) > UITouch.LONG_PRESS_SLOP_PX: return
			if metadata.get_child_count() == 0:
				for key: Variant in row:
					var caption := UIText.make(UITextStandard.Role.CAPTION,str(key).replace("_"," ").capitalize(),{"context":_theme_context})
					var value := UIText.make(UITextStandard.Role.CAPTION,str(row[key]),{"context":_theme_context})
					for label: Label in [caption,value]:
						label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					metadata.add_child(caption); metadata.add_child(value)
			metadata.visible = not metadata.visible)
	if rows.is_empty():
		_transaction_entries.add_child(UIText.make(UITextStandard.Role.CAPTION,"No transactions"))

func _transaction_time(timestamp: int) -> String:
	return Time.get_datetime_string_from_unix_time(timestamp,true)+" UTC" if timestamp > 0 else "—"

func _escape(text: String) -> String:
	return text.replace("[","[lb]")
