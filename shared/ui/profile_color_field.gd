## ProfileColorField — compact labelled color swatch with a mirrored hex value.
##
## Used by the Profile screen's Board and Banner Text editors so both surfaces expose the same
## square, opaque picker and exact-value readout instead of maintaining two lookalike implementations.
class_name ProfileColorField
extends HBoxContainer

signal color_changed(color: Color)

var picker: ColorPickerButton
var hex_label: Label

func setup(label_text: String, initial: Color, swatch_size: int = 54) -> void:
	add_theme_constant_override("separation", 10)

	var name_label: Label = Label.new()
	name_label.text = label_text
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(18))
	name_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.92))
	add_child(name_label)

	picker = ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(swatch_size, swatch_size)
	picker.edit_alpha = false
	picker.color = initial
	picker.color_changed.connect(_on_picker_changed)
	add_child(picker)

	hex_label = Label.new()
	hex_label.custom_minimum_size = Vector2(92, 0)
	hex_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hex_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	hex_label.add_theme_color_override("font_color", Color(0.82, 0.82, 0.9))
	add_child(hex_label)
	_refresh_hex()

func set_color(value: Color) -> void:
	picker.color = value
	_refresh_hex()

func set_editable(editable: bool, disabled_hint: String = "Enable custom colors to edit this swatch.") -> void:
	picker.disabled = not editable
	picker.tooltip_text = "" if editable else disabled_hint

func _on_picker_changed(value: Color) -> void:
	_refresh_hex()
	color_changed.emit(value)

func _refresh_hex() -> void:
	if picker != null and hex_label != null:
		hex_label.text = "#" + picker.color.to_html(false)
