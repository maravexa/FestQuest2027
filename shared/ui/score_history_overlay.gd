class_name ScoreHistoryOverlay
extends Control
## Responsive reusable score/rating history screen. Consumers supply a normalized ScoreHistory series
## plus optional detail and portrait providers; game-specific scoring and persistence never live here.

signal closed
signal sample_selected(sample_id: String)

const Chart = preload("res://shared/ui/charts/score_history_chart.gd")
const HistoryModel = preload("res://shared/util/score_history.gd")
const GOLD := Color("e8c77c")

var series: Dictionary = {
	"schema_version": HistoryModel.SCHEMA_VERSION,
	"current_value": 0,
	"represented_count": 0,
	"samples": [],
}
var options: Dictionary = {}
## Compatibility/detail-facing raw entries. For normalized series this contains each sample's opaque
## `details` dictionary, falling back to the sample itself.
var history: Array = []
var detail_provider: Callable
var portrait_provider: Callable

var _chart: Control
var _result_heading: Label
var _result_body: RichTextLabel
var _portrait: TextureRect
var _content: BoxContainer
var _details: PanelContainer
var _chart_panel: PanelContainer
var _chart_scroll: ScrollContainer
var _header: Control
var _close_button: Button
var _title: UIText
var _value_readout: UIText
var _period_days := 0
var _filter_note: Label
var _visible_samples: Array = []
var _closed := false
var _theme_context: StringName = &""
var _hint_popup: StyledConfirmDialog
var _help_mode := "auto"
var _detail_column: VBoxContainer
var _cluster_summary: GridContainer
var _cluster_scroll: ScrollContainer
var _cluster_matches: VBoxContainer


func set_series(
	p_series: Dictionary,
	p_options: Dictionary = {},
	p_detail_provider: Callable = Callable(),
	p_portrait_provider: Callable = Callable()
) -> Error:
	var problem: String = HistoryModel.validate(p_series)
	if not problem.is_empty():
		push_warning("ScoreHistoryOverlay: %s" % problem)
		return ERR_INVALID_DATA
	series = p_series.duplicate(true)
	options = p_options.duplicate(true)
	detail_provider = p_detail_provider
	portrait_provider = p_portrait_provider
	history.clear()
	for sample: Dictionary in series.get("samples", []):
		var detail: Variant = sample.get("details", sample)
		history.append(detail.duplicate(true) if detail is Dictionary else sample.duplicate(true))
	_theme_context = StringName(str(options.get("theme_context", "")))
	if is_node_ready():
		_refresh_view()
	return OK


func refresh(p_series: Dictionary) -> Error:
	return set_series(p_series, options, detail_provider, portrait_provider)


func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = int(options.get("z_index", 120))
	_build_ui()
	resized.connect(_layout_responsive)
	_refresh_view()
	_layout_responsive.call_deferred()


func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = options.get("background", Color("080b12"))
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var shell := PanelContainer.new()
	shell.name = "ScoreHistoryShell"
	MenuStyle.apply_popup_panel(shell, options.get("accent", GOLD))
	margin.add_child(shell)
	var shell_margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		shell_margin.add_theme_constant_override("margin_" + side, 12)
	shell.add_child(shell_margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	var outer_scroll := ScrollContainer.new()
	outer_scroll.name = "HistoryScreenScroll"
	outer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer_scroll.follow_focus = true
	shell_margin.add_child(outer_scroll)
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.custom_minimum_size.y = 520
	outer_scroll.add_child(layout)

	var header := Control.new()
	_header = header
	header.resized.connect(_layout_responsive)
	header.custom_minimum_size.y = 48
	layout.add_child(header)
	_title = UIText.make(UITextStandard.Role.TITLE, str(options.get("title", "SCORE HISTORY")),
		{"context": _theme_context, "color": options.get("accent", GOLD)})
	_title.custom_minimum_size = Vector2.ZERO
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_title)
	_value_readout = UIText.make(UITextStandard.Role.STAT, "", {"context": _theme_context,
		"color": options.get("accent", GOLD)})
	_value_readout.name = "ScoreReadout"
	_value_readout.custom_minimum_size = Vector2.ZERO
	_value_readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_value_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value_readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_value_readout)
	var close := Button.new()
	_close_button = close
	close.name = "CloseButton"
	close.text = str(options.get("close_label", "CLOSE"))
	close.custom_minimum_size = Vector2(150, 56)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	MenuStyle.style_menu_button(close, 20, 150, 48)
	preload("res://shared/ui/design/compatibility.gd").action(close)
	MenuStyle.style_exit_button(close)
	UITextStandard.attach(close,UITextStandard.Role.BODY,{"context":_theme_context,"base_size":20,"keep_color":true})
	close.pressed.connect(_close)
	header.add_child(close)

	_content = BoxContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 14)
	layout.add_child(_content)
	_chart_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_chart_panel, Color("59647a"))
	_chart_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chart_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(_chart_panel)
	var chart_margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		chart_margin.add_theme_constant_override("margin_" + side, 12)
	_chart_panel.add_child(chart_margin)
	var chart_column := VBoxContainer.new()
	chart_column.add_theme_constant_override("separation", 8)
	chart_margin.add_child(chart_column)
	var chart_controls := HFlowContainer.new()
	chart_controls.add_theme_constant_override("separation", 10)
	chart_column.add_child(chart_controls)
	var type_label := UIText.make(UITextStandard.Role.SECTION, "CHART", {"context": _theme_context})
	type_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chart_controls.add_child(type_label)
	var chart_type := ThemedDropdown.make(_theme_context)
	chart_type.name = "ChartType"
	chart_type.custom_minimum_size = Vector2(150, 56)
	for label: String in ["Line", "Candle", "Points"]:
		chart_type.add_item(label)
	chart_type.item_selected.connect(_on_chart_type_selected)
	chart_controls.add_child(chart_type)
	var period := ThemedDropdown.make(_theme_context)
	period.name = "HistoryPeriod"
	period.custom_minimum_size = Vector2(180, 56)
	for label: String in ["All history", "Past 24 hours", "Past 7 days", "Past 30 days", "Past 90 days"]: period.add_item(label)
	period.item_selected.connect(func(index: int) -> void:
		_period_days = [0, 1, 7, 30, 90][index]
		_apply_period())
	chart_controls.add_child(period)
	for label: String in ["−", "+", "Fit"]:
		var button := Button.new()
		button.text = label
		button.custom_minimum_size = Vector2(56, 56)
		button.pressed.connect(func() -> void:
			if label == "Fit": _chart.reset_view()
			else: _chart.zoom_at(1.5 if label == "+" else 1.0 / 1.5, _chart.size * 0.5))
		chart_controls.add_child(button)
	_filter_note = Label.new()
	_filter_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_filter_note.add_theme_font_size_override("font_size", 14)
	_filter_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chart_column.add_child(_filter_note)
	_filter_note.hide()
	var hint := Button.new()
	hint.name = "HistoryHint"
	hint.text = "?"
	hint.tooltip_text = "Chart help"
	hint.custom_minimum_size = Vector2(56, 56)
	hint.pressed.connect(_show_hint)
	chart_controls.add_child(hint)

	_chart_scroll = ScrollContainer.new()
	_chart_scroll.name = "ChartScroll"
	_chart_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chart_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chart_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chart_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chart_column.add_child(_chart_scroll)
	_chart = Chart.new()
	_chart.name = "ScoreChart"
	_chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chart.point_selected.connect(_show_result)
	_chart.bucket_selected.connect(_show_bucket)

	_chart.sample_selected.connect(func(id: String) -> void: sample_selected.emit(id))
	_chart_scroll.add_child(_chart)

	_details = PanelContainer.new()
	_details.name = "MatchDetails"
	MenuStyle.apply_popup_panel(_details, options.get("accent", GOLD))
	_details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(_details)
	var detail_margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		detail_margin.add_theme_constant_override("margin_" + side, 14)
	_details.add_child(detail_margin)
	var detail_column := VBoxContainer.new()
	_detail_column = detail_column
	detail_column.add_theme_constant_override("separation", 12)
	detail_margin.add_child(detail_column)
	_result_heading = UIText.make(UITextStandard.Role.TITLE, str(options.get("detail_title", "DETAILS")),
		{"context": _theme_context, "color": options.get("accent", GOLD)})
	_result_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail_column.add_child(_result_heading)
	_cluster_summary = GridContainer.new()
	_cluster_summary.name = "ClusterStats"
	_cluster_summary.columns = 2
	_cluster_summary.add_theme_constant_override("h_separation", 16)
	_cluster_summary.hide()
	detail_column.add_child(_cluster_summary)
	_cluster_scroll = ScrollContainer.new()
	_cluster_scroll.name = "ClusterMatches"
	_cluster_scroll.custom_minimum_size.y = 130
	_cluster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_cluster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cluster_scroll.hide()
	detail_column.add_child(_cluster_scroll)
	_cluster_matches = VBoxContainer.new()
	_cluster_matches.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cluster_scroll.add_child(_cluster_matches)
	_portrait = TextureRect.new()
	_portrait.name = "DetailPortrait"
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
	_result_body.add_theme_font_size_override("normal_font_size", 18)
	_result_body.add_theme_font_size_override("bold_font_size", 19)
	detail_column.add_child(_result_body)


func _refresh_view() -> void:
	if _chart == null:
		return
	_title.text = str(options.get("title", "SCORE HISTORY"))
	var value_label := str(options.get("value_label", series.get("value_name", "Score"))).to_upper()
	_value_readout.text = "%s: %s" % [value_label, _format_value(series.get("current_value", 0))]
	var samples: Array = series.get("samples", [])
	_chart.empty_text = str(options.get("empty_chart_text", "No score history recorded yet."))
	_chart.axis_label = str(options.get("axis_label", "MATCH"))
	_chart.gain_color = options.get("gain_color", Chart.WIN)
	_chart.loss_color = options.get("loss_color", Chart.LOSS)
	_chart.neutral_color = options.get("neutral_color", Chart.GOLD)
	_chart.custom_minimum_size = Vector2(0, 180)
	_apply_period()
	_layout_responsive()


func _apply_period(now: int = -1) -> void:
	if _chart == null: return
	if now < 0: now = int(Time.get_unix_time_from_system())
	_visible_samples = []
	var undated := 0
	for sample: Dictionary in series.get("samples", []):
		var timestamp := int(sample.get("timestamp", 0))
		if timestamp <= 0: undated += 1
		if _period_days == 0 or (timestamp > 0 and timestamp >= now - _period_days * 86400 and timestamp <= now):
			_visible_samples.append(sample)
	_chart.time_axis = true
	_chart.set_entries(_visible_samples)
	_filter_note.hide()
	if _visible_samples.is_empty():
		_result_heading.text = str(options.get("detail_title", "DETAILS"))
		_result_body.text = "No dated matches in this period." if _period_days > 0 else str(options.get("empty_detail_text", "Select a graph point to inspect it."))
		_portrait.visible = false
	else: _show_result(_visible_samples.size() - 1)


func _format_value(value: Variant) -> String:
	var formatter: Variant = options.get("value_formatter")
	if formatter is Callable and (formatter as Callable).is_valid():
		return str((formatter as Callable).call(value))
	return str(value)


func _show_result(index: int) -> void:
	var samples: Array = _chart.entries if _chart != null else _visible_samples
	if not samples.is_empty() and not samples[0].has("close"):
		samples = HistoryModel.from_legacy(samples, samples.back().get("score_after", 0)).samples
	# Compatibility with consumers that replace `history` and drive the public chart directly.
	if index >= samples.size() and index < history.size():
		samples = HistoryModel.from_legacy(history, history.back().get("score_after", 0)).samples
	if index < 0 or index >= samples.size():
		return
	_cluster_summary.hide()
	_cluster_scroll.hide()
	_result_body.show()
	var sample: Dictionary = samples[index]
	var presentation: Dictionary = _default_detail(sample)
	if detail_provider.is_valid():
		var provided: Variant = detail_provider.call(sample, index)
		if provided is Dictionary:
			presentation.merge(provided, true)
	_result_heading.text = str(presentation.get("heading", "DETAILS"))
	_result_body.text = str(presentation.get("body", ""))
	_set_portrait(sample, presentation)


func _default_detail(sample: Dictionary) -> Dictionary:
	var delta := float(sample.get("delta", float(sample.close) - float(sample.open)))
	var sign := "+" if delta >= 0 else ""
	return {
		"heading": "MATCH %d" % int(sample.get("x_end", 1)),
		"body": "[b]%s[/b]\n\n%s Δ: %s%s\n%s: %s → %s" % [
			str(sample.get("outcome", "result")).to_upper(),
			str(options.get("value_label", "Score")), sign, _format_value(delta),
			str(options.get("value_label", "Score")), _format_value(sample.open), _format_value(sample.close),
		],
	}


func _set_portrait(sample: Dictionary, presentation: Dictionary) -> void:
	_portrait.texture = null
	if portrait_provider.is_valid():
		var resolved: Variant = portrait_provider.call(sample, presentation)
		if resolved is Texture2D:
			_portrait.texture = resolved
	_portrait.visible = _portrait.texture != null


func _on_chart_type_selected(index: int) -> void:
	_chart.set_chart_type([Chart.LINE, Chart.CANDLE, Chart.POINTS][clampi(index, 0, 2)])


func _layout_responsive() -> void:
	if _content == null:
		return
	if _header != null and _close_button != null:
		var width := _header.size.x
		var narrow := size.x < 820.0
		_header.custom_minimum_size.y = 184 if narrow else 56
		_title.position = Vector2.ZERO
		_title.size = Vector2(width if narrow else width / 3.0, 44)
		_value_readout.position = Vector2(0, 64) if narrow else Vector2(width / 3.0, 0)
		_value_readout.size = Vector2(width if narrow else width / 3.0, 44)
		_close_button.position = Vector2(0, 128) if narrow else Vector2(width * 2.0 / 3.0 + 12, 0)
		_close_button.size = Vector2(width if narrow else width / 3.0 - 12, 56)
	var stacked := size.x < float(options.get("stack_breakpoint", 820.0)) and size.y >= 480
	_content.vertical = stacked
	_details.custom_minimum_size = Vector2(0, 170) if stacked else Vector2(minf(260,size.x*0.3), 0)
	_chart_panel.custom_minimum_size.y = 0
	if _chart != null:
		_chart.custom_minimum_size.y = (150 if size.y < 640 else 220) if stacked else (220 if size.y < 640 else 280)


func _unhandled_input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	if _closed: return
	_closed = true
	closed.emit()


func _show_hint() -> void:
	var popup := StyledConfirmDialog.new()
	_hint_popup = popup
	popup.setup("CHART HELP", _chart_help_text(), "CLOSE")
	popup._cancel_button.hide()
	popup._panel.custom_minimum_size.x = minf(660, maxf(1, size.x-64))
	MenuStyle.style_exit_button(popup._ok_button)
	UITextStandard.attach(popup._ok_button,UITextStandard.Role.BODY,{"context":_theme_context,"base_size":20,"keep_color":true})
	add_child(popup)
	popup.z_index = 140
	popup.confirmed.connect(popup.queue_free)
	popup.canceled.connect(popup.queue_free)
	popup.popup()


func _chart_help_text() -> String:
	var controls: String = preload("res://shared/ui/input_help.gd").chart(_help_mode)
	var extra := str(options.get("chart_help", ""))
	return controls + ("\n\n"+extra if not extra.is_empty() else "")

func _input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	var previous := _help_mode
	if event is InputEventScreenTouch or event is InputEventScreenDrag: _help_mode = "touch"
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > .25: _help_mode = "controller"
	elif event is InputEventKey or event is InputEventMouse and event.device != -1: _help_mode = "mouse"
	if previous != _help_mode and is_instance_valid(_hint_popup) and _hint_popup.visible:
		_hint_popup._message_label.text = _chart_help_text()

func _show_cluster_stats(sample: Dictionary) -> void:
	for child: Node in _cluster_summary.get_children(): child.free()
	for pair: Array in [["Open", "open"], ["High", "high"], ["Low", "low"], ["Close", "close"], ["Δ Delta", "delta"]]:
		var key := UIText.make(UITextStandard.Role.CAPTION, pair[0], {"context": _theme_context})
		var value := UIText.make(UITextStandard.Role.BODY, _format_value(sample.get(pair[1],0)), {"context": _theme_context})
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_cluster_summary.add_child(key); _cluster_summary.add_child(value)
	_cluster_summary.show()

func _show_bucket(sample: Dictionary) -> void:
	_result_heading.text = "%d OBSERVATIONS" % int(sample.count)
	_show_cluster_stats(sample)
	_portrait.hide(); _result_body.hide()
	for child: Node in _cluster_matches.get_children(): child.free()
	for index: int in sample.get("source_indices", []):
		var entry: Dictionary = _chart.entries[index]
		var button := Button.new()
		button.text = "MATCH %d" % int(entry.get("x_end", index+1)) if int(entry.get("count",1)) == 1 else "%d MATCHES" % int(entry.count)
		button.custom_minimum_size.y = 44
		button.pressed.connect(func() -> void:
			_chart.select_point(index)
			_show_cluster_stats(sample)
			_cluster_scroll.show())
		_cluster_matches.add_child(button)
	_cluster_scroll.show()
