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
var _title: UIText
var _value_readout: UIText
var _theme_context: StringName = &""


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
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var shell := PanelContainer.new()
	shell.name = "ScoreHistoryShell"
	MenuStyle.apply_popup_panel(shell, options.get("accent", GOLD))
	margin.add_child(shell)
	var shell_margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		shell_margin.add_theme_constant_override("margin_" + side, 18)
	shell.add_child(shell_margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	shell_margin.add_child(layout)

	var header := Control.new()
	header.custom_minimum_size.y = 58
	layout.add_child(header)
	_title = UIText.make(UITextStandard.Role.TITLE, str(options.get("title", "SCORE HISTORY")),
		{"context": _theme_context, "color": options.get("accent", GOLD)})
	_title.anchor_right = 1.0 / 3.0
	_title.anchor_bottom = 1.0
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_title)
	_value_readout = UIText.make(UITextStandard.Role.STAT, "", {"context": _theme_context,
		"color": options.get("accent", GOLD)})
	_value_readout.name = "ScoreReadout"
	_value_readout.anchor_left = 1.0 / 3.0
	_value_readout.anchor_right = 2.0 / 3.0
	_value_readout.anchor_bottom = 1.0
	_value_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value_readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_value_readout)
	var close := Button.new()
	close.name = "CloseButton"
	close.text = str(options.get("close_label", "CLOSE"))
	close.anchor_left = 2.0 / 3.0
	close.anchor_right = 1.0
	close.anchor_bottom = 1.0
	close.offset_left = 12
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	MenuStyle.style_menu_button(close, 20, 150, 48)
	MenuStyle.style_back_button(close)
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
	var chart_controls := HBoxContainer.new()
	chart_controls.alignment = BoxContainer.ALIGNMENT_END
	chart_controls.add_theme_constant_override("separation", 10)
	chart_column.add_child(chart_controls)
	var type_label := UIText.make(UITextStandard.Role.SECTION, "CHART", {"context": _theme_context})
	type_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chart_controls.add_child(type_label)
	var chart_type := ThemedDropdown.make(_theme_context)
	chart_type.name = "ChartType"
	chart_type.custom_minimum_size = Vector2(150, 44)
	for label: String in ["Line", "Candle", "Points"]:
		chart_type.add_item(label)
	chart_type.item_selected.connect(_on_chart_type_selected)
	chart_controls.add_child(chart_type)
	_chart_scroll = ScrollContainer.new()
	_chart_scroll.name = "ChartScroll"
	_chart_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_chart_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_chart_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chart_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chart_column.add_child(_chart_scroll)
	_chart = Chart.new()
	_chart.name = "ScoreChart"
	_chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chart.point_selected.connect(_show_result)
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
	detail_column.add_theme_constant_override("separation", 12)
	detail_margin.add_child(detail_column)
	_result_heading = UIText.make(UITextStandard.Role.TITLE, str(options.get("detail_title", "DETAILS")),
		{"context": _theme_context, "color": options.get("accent", GOLD)})
	_result_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail_column.add_child(_result_heading)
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
	_chart.gain_color = options.get("gain_color", Chart.WIN)
	_chart.loss_color = options.get("loss_color", Chart.LOSS)
	_chart.neutral_color = options.get("neutral_color", Chart.GOLD)
	_chart.custom_minimum_size = Vector2(maxi(520, int(series.get("represented_count", samples.size())) * 12 + 104), 320)
	_chart.set_entries(samples)
	if samples.is_empty():
		_result_heading.text = str(options.get("detail_title", "DETAILS"))
		_result_body.text = str(options.get("empty_detail_text", "Select a graph point to inspect it."))
		_portrait.visible = false
	else:
		_show_result(samples.size() - 1)
		_chart_scroll.set_deferred("scroll_horizontal", int(_chart.custom_minimum_size.x))
	_layout_responsive()


func _format_value(value: Variant) -> String:
	var formatter: Variant = options.get("value_formatter")
	if formatter is Callable and (formatter as Callable).is_valid():
		return str((formatter as Callable).call(value))
	return str(value)


func _show_result(index: int) -> void:
	var samples: Array = series.get("samples", [])
	# Compatibility with consumers that replace `history` and drive the public chart directly.
	if index >= samples.size() and index < history.size():
		samples = HistoryModel.from_legacy(history, history.back().get("score_after", 0)).samples
	if index < 0 or index >= samples.size():
		return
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
		"body": "[b]%s[/b]\n\n%s change: %s%s\n%s: %s → %s" % [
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
	var stacked := size.x < float(options.get("stack_breakpoint", 820.0)) or size.y < 680.0
	_content.vertical = stacked
	_details.custom_minimum_size = Vector2(0, 170) if stacked else Vector2(300, 0)
	_chart_panel.custom_minimum_size.y = 260 if stacked else 0
	if _chart != null:
		_chart.custom_minimum_size.y = 240 if stacked else maxf(280.0, size.y - 220.0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	closed.emit()
