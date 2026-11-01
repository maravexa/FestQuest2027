extends HBoxContainer
## Shared compact transport chrome. Playback ownership stays with its controller.
static func button(label: String, hint: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = label; b.tooltip_text = hint; b.custom_minimum_size = Vector2(56,56)
	b.add_theme_font_size_override("font_size",24)
	b.pressed.connect(action)
	return b
