## ListBuilder — helpers for the procedurally rebuilt list UIs.
## The clear-children + re-populate pattern (and its Button/Label boilerplate)
## was repeated across the FestQuest, FF27, and CyberGIRL controllers; build
## those rows through these statics instead.
class_name ListBuilder


## Queues every child of `container` for deletion.
static func clear_children(container: Node) -> void:
	for child: Node in container.get_children():
		child.queue_free()


## Creates a list-row Button with the shared defaults and wires `on_pressed`.
## font_size 0 keeps the theme default.
static func make_button(text: String, on_pressed: Callable, min_height: int = 36, font_size: int = 0) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.custom_minimum_size.y = min_height
	if font_size > 0:
		btn.add_theme_font_size_override("font_size", font_size)
	btn.pressed.connect(on_pressed)
	return btn


## Creates a list-row Label. dim=true applies the shared half-gray modulate
## used for defeated/KO/unaffordable rows. font_size 0 keeps the theme default.
static func make_label(text: String, font_size: int = 0, dim: bool = false) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	if font_size > 0:
		lbl.add_theme_font_size_override("font_size", font_size)
	if dim:
		lbl.modulate = Color(0.5, 0.5, 0.5)
	return lbl
