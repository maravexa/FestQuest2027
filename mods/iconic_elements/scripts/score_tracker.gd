extends Control
## Full-screen campaign score history. Selecting a graph point reveals its saved match result.

signal closed

const Chart = preload("res://mods/iconic_elements/scripts/score_chart.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const GOLD := Color("e8c77c")
const LEVEL_NAMES := ["Level 0", "Level 1", "Level 2", "Level 3", "Level 4", "Top 50", "False God"]

var history: Array = []
var current_score := 0
var catalog: RefCounted
var _chart: Control
var _result_heading: Label
var _result_body: RichTextLabel
var _portrait: TextureRect

func configure(entries: Array, score: int, source_catalog: RefCounted = null) -> void:
	history = entries.duplicate(true)
	current_score = score
	catalog = source_catalog

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 120
	var backdrop := ColorRect.new()
	backdrop.color = Color("080b12")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var shell := Style.panel(margin, GOLD, 22)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 18)
	shell.add_child(layout)

	var header := Control.new()
	header.custom_minimum_size.y = 54
	layout.add_child(header)
	var title_slot := MarginContainer.new()
	title_slot.anchor_right = 1.0 / 3.0
	title_slot.anchor_bottom = 1.0
	header.add_child(title_slot)
	var title := Style.label(title_slot, "SCORE TRACKER", 42, GOLD)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var total := Style.label(header, "SCORE: %d" % current_score, 28, GOLD)
	total.name = "ScoreReadout"
	total.anchor_left = 1.0 / 3.0
	total.anchor_right = 2.0 / 3.0
	total.anchor_bottom = 1.0
	total.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	total.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var close_slot := MarginContainer.new()
	close_slot.anchor_left = 2.0 / 3.0
	close_slot.anchor_right = 1.0
	close_slot.anchor_bottom = 1.0
	header.add_child(close_slot)
	var close := Style.button(close_slot, "CLOSE", _close, Color("e5484d"), 54)
	close.name = "CloseButton"
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.custom_minimum_size.x = 150

	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 18)
	layout.add_child(content)
	var chart_panel := Style.panel(content, Color("59647a"), 14)
	chart_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chart_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var chart_column := VBoxContainer.new()
	chart_column.add_theme_constant_override("separation", 10)
	chart_panel.add_child(chart_column)
	var chart_controls := HBoxContainer.new()
	chart_controls.alignment = BoxContainer.ALIGNMENT_END
	chart_controls.add_theme_constant_override("separation", 10)
	chart_column.add_child(chart_controls)
	var type_label := Style.label(chart_controls, "CHART", 18, Color("aeb7c9"))
	type_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var chart_type := OptionButton.new()
	chart_type.name = "ChartType"
	chart_type.custom_minimum_size = Vector2(150, 44)
	for label: String in ["Line", "Candle", "Points"]:
		chart_type.add_item(label)
	chart_type.item_selected.connect(_on_chart_type_selected)
	chart_controls.add_child(chart_type)
	var chart_scroll := ScrollContainer.new()
	chart_scroll.name = "ChartScroll"
	chart_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	chart_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	chart_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chart_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chart_column.add_child(chart_scroll)
	_chart = Chart.new()
	_chart.name = "ScoreChart"
	# Preserve a useful hit target for every saved point; long histories scroll horizontally.
	_chart.custom_minimum_size = Vector2(maxi(520, history.size() * 36 + 104), 420)
	_chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chart_scroll.add_child(_chart)
	_chart.point_selected.connect(_show_result)

	var details := Style.panel(content, GOLD, 18)
	details.name = "MatchDetails"
	details.custom_minimum_size.x = 300
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var detail_column := VBoxContainer.new()
	detail_column.add_theme_constant_override("separation", 16)
	details.add_child(detail_column)
	_result_heading = Style.label(detail_column, "MATCH RESULTS", 28, GOLD)
	_result_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait = TextureRect.new()
	_portrait.name = "OpponentPortrait"
	_portrait.custom_minimum_size = Vector2(0, 116)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.visible = false
	detail_column.add_child(_portrait)
	_result_body = RichTextLabel.new()
	_result_body.bbcode_enabled = true
	_result_body.fit_content = false
	_result_body.scroll_active = true
	_result_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_body.add_theme_font_size_override("normal_font_size", 21)
	_result_body.add_theme_font_size_override("bold_font_size", 22)
	detail_column.add_child(_result_body)

	_chart.set_entries(history)
	if history.is_empty():
		_result_body.text = "Select a graph point to inspect that match.\n\nMatch-by-match tracking starts with the next settled Campaign result."
	else:
		_show_result(history.size() - 1)
		chart_scroll.set_deferred("scroll_horizontal", int(_chart.custom_minimum_size.x))

func _show_result(index: int) -> void:
	if index < 0 or index >= history.size():
		return
	var entry: Dictionary = history[index]
	var match_range := _match_range(index)
	_result_heading.text = "MATCH %d" % match_range.y if match_range.x == match_range.y else "MATCHES %d–%d" % [match_range.x, match_range.y]
	_set_portrait(str(entry.get("opponent_portrait_id", "")))
	if str(entry.get("kind", "detail")) == "rollup":
		_result_body.text = "[b]CONSOLIDATED HISTORY[/b]\n\n%d matches\nWins: %d\nLosses: %d\nScore: %d → %d\nRange: %d–%d" % [
			int(entry.get("match_count", 1)), int(entry.get("wins", 0)), int(entry.get("losses", 0)),
			int(entry.get("score_before", 0)), int(entry.get("score_after", 0)),
			int(entry.get("score_low", 0)), int(entry.get("score_high", 0))]
		return
	if str(entry.get("kind", "detail")) == "point":
		var point_delta := int(entry.get("score_delta", 0))
		_result_body.text = "[b]%s[/b]\n\nOlder match details were consolidated.\n\nScore change: %s%d\nScore: %d → %d" % [
			"VICTORY" if bool(entry.get("won", false)) else "DEFEAT",
			"+" if point_delta >= 0 else "", point_delta,
			int(entry.get("score_before", 0)), int(entry.get("score_after", 0))]
		return
	var level := clampi(int(entry.get("level", 0)), 0, LEVEL_NAMES.size() - 1)
	var delta := int(entry.get("score_delta", 0))
	var opponent := str(entry.get("opponent", "")).strip_edges()
	if opponent.is_empty():
		opponent = "Unknown opponent"
	var deck_name := str(entry.get("opponent_deck", opponent)).strip_edges()
	_result_body.text = "[b]%s[/b]\n\nChallenge: %s\nOpponent: %s\nDeck: %s\nMatch length: %s\nTurns: %d\nYour HP: %d / %d\nOpponent HP: %d / %d\nCards remaining: %d / %d\nScore change: %s%d\nScore: %d → %d\nPlayed: %s" % [
		"VICTORY" if bool(entry.get("won", false)) else "DEFEAT",
		LEVEL_NAMES[level], opponent, deck_name,
		_format_duration(int(entry.get("match_duration_seconds", 0))), int(entry.get("turns", 1)),
		int(entry.get("player_hp", 0)), int(entry.get("max_hp", 100)),
		int(entry.get("opponent_hp", 0)), int(entry.get("opponent_max_hp", 100)),
		int(entry.get("player_deck_remaining", 0)), int(entry.get("opponent_deck_remaining", 0)),
		"+" if delta >= 0 else "", delta,
		int(entry.get("score_before", 0)), int(entry.get("score_after", 0)),
		_format_time(int(entry.get("settled_at", 0))),
	]

func _on_chart_type_selected(index: int) -> void:
	_chart.set_chart_type([Chart.LINE, Chart.CANDLE, Chart.POINTS][clampi(index, 0, 2)])

func _match_range(index: int) -> Vector2i:
	var first := 1
	for cursor: int in index:
		first += int(history[cursor].get("match_count", 1))
	return Vector2i(first, first + int(history[index].get("match_count", 1)) - 1)

func _set_portrait(id: String) -> void:
	_portrait.texture = null
	if catalog != null and catalog.get("cards") is Dictionary:
		_portrait.texture = Adapter.card_art(catalog.cards.get(id, {}))
	_portrait.visible = _portrait.texture != null

func _format_duration(seconds: int) -> String:
	if seconds <= 0:
		return "Unknown"
	return "%d:%02d" % [seconds / 60, seconds % 60]

func _format_time(timestamp: int) -> String:
	if timestamp <= 0:
		return "Unknown"
	var date: Dictionary = Time.get_datetime_dict_from_unix_time(timestamp)
	return "%04d-%02d-%02d %02d:%02d UTC" % [date.year, date.month, date.day, date.hour, date.minute]

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	closed.emit()
