extends HBoxContainer
## Bounded slider plus exact numeric entry; no quantization of authored off-step values.
static func wrap(spin: SpinBox) -> Control:
	var row := new();row.add_theme_constant_override("separation",12)
	var slider := HSlider.new();slider.min_value=spin.min_value;slider.max_value=spin.max_value;slider.step=spin.step
	slider.value=spin.value;slider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;slider.custom_minimum_size.x=80
	spin.custom_minimum_size.x=120;spin.size_flags_horizontal=Control.SIZE_FILL
	row.add_child(slider);row.add_child(spin)
	slider.value_changed.connect(func(v):spin.value=v)
	spin.value_changed.connect(func(v):slider.set_value_no_signal(v))
	return row
