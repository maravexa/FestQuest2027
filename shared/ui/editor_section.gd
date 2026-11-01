extends RefCounted
## Collapsible sections retain their controls and values when hidden.
static func add(parent: Node, title: String) -> VBoxContainer:
	var section := VBoxContainer.new(); section.size_flags_horizontal = Control.SIZE_EXPAND_FILL; parent.add_child(section)
	var heading := Button.new(); heading.text = title; heading.clip_text = true; heading.tooltip_text = title; heading.toggle_mode = true; heading.button_pressed = true
	MenuStyle.style_menu_button(heading, 20, 0, 48); heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL; section.add_child(heading)
	var body := VBoxContainer.new(); body.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.add_theme_constant_override("separation", 10); section.add_child(body)
	heading.toggled.connect(func(on: bool) -> void: body.visible = on)
	return body
