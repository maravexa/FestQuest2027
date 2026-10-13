## ChartLegend — the reusable key for the chart family (DonutChart / BarChart / WindroseChart /
## LineChart). Each row is a small colour swatch + a label (and an optional right-aligned value), so
## a chart's segments/series read without crowding the plot itself. No theme or scene dependency —
## build it, call set_items(), drop it next to (or under) a chart.
##
## Standard params (shared across the family): `items` is an Array of
##   { "label": String, "color": Color, "value": String|float (optional) }
## `options` keys:
##   "vertical" (bool, default true)   — stack rows vertically, else flow horizontally
##   "font_size" (int, default 16)
##   "swatch" (int, default 14)        — swatch square edge in px
##   "label_color" (Color)             — overrides the default soft-grey label colour
##   "show_values" (bool, default true when any item carries a "value")
class_name ChartLegend
extends Control

const DEFAULT_LABEL_COLOR: Color = Color(0.82, 0.82, 0.9)

var _container: BoxContainer = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## Populates the legend. Rebuilds its rows each call so it can be re-driven when a chart changes.
func set_items(items: Array, options: Dictionary = {}) -> void:
	var vertical: bool = bool(options.get("vertical", true))
	var font_size: int = int(options.get("font_size", 16))
	var swatch: int = int(options.get("swatch", 14))
	var label_color: Color = options.get("label_color", DEFAULT_LABEL_COLOR)
	var any_value: bool = false
	for it: Dictionary in items:
		if it.has("value"):
			any_value = true
			break
	var show_values: bool = bool(options.get("show_values", any_value))

	if _container != null and is_instance_valid(_container):
		_container.queue_free()
	if vertical:
		_container = VBoxContainer.new()
	else:
		_container = HBoxContainer.new()
	_container.add_theme_constant_override("separation", 6 if vertical else 14)
	_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)

	for it: Dictionary in items:
		_container.add_child(_make_row(it, font_size, swatch, label_color, show_values, vertical))

## One legend row: a colour swatch, the label, and (optionally) the value pushed to the right.
func _make_row(it: Dictionary, font_size: int, swatch: int, label_color: Color, show_values: bool, vertical: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if vertical:
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var chip := ColorRect.new()
	chip.color = it.get("color", Color.WHITE)
	chip.custom_minimum_size = Vector2(swatch, swatch)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(chip)

	var label := Label.new()
	label.text = String(it.get("label", ""))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", label_color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if vertical:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)

	if show_values and it.has("value"):
		var value := Label.new()
		var raw: Variant = it["value"]
		value.text = raw if raw is String else str(raw)
		value.add_theme_font_size_override("font_size", font_size)
		value.add_theme_color_override("font_color", Color.WHITE)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(value)

	return row
