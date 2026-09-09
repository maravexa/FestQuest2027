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
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	if not label_text.is_empty():
		var name_label: Label = Label.new()
		name_label.text = label_text
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITextStandard.attach(name_label, UITextStandard.Role.BODY,
			{"base_size": 18, "color": UITextStandard.COLOR_SECONDARY})
		add_child(name_label)

	picker = ColorPickerButton.new()
	var side: float = UITouch.min_target(swatch_size)
	picker.custom_minimum_size = Vector2(side, side)
	picker.edit_alpha = false
	picker.color = initial
	picker.color_changed.connect(_on_picker_changed)
	add_child(picker)

	hex_label = Label.new()
	hex_label.custom_minimum_size = Vector2(92, 0)
	hex_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UITextStandard.attach(hex_label, UITextStandard.Role.HEADER,
		{"base_size": 16, "color": UITextStandard.COLOR_SECONDARY})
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
