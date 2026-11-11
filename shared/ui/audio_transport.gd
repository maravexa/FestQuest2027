extends HBoxContainer
## Shared native action chrome. Playback ownership stays with its controller.
static func button(label: String, hint: String, action: Callable, intent: MenuActionButton.Intent = MenuActionButton.Intent.AUTO) -> Button:
	var control := MenuActionButton.make(label,action,{"context":&"tcg_menu","intent":intent,"min_width":48,"min_height":48,"font_size":20,"compact":true})
	control.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
	control.tooltip_text=hint
	return control
