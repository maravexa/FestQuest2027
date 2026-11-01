extends HBoxContainer
## Non-interactive title and independent, reachable close action for authoring popups.
var title:Label
var close_button:Button
func configure(text:String, close:Callable)->void:
	add_theme_constant_override("separation",16)
	title=Label.new();title.text=text;title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size",26);title.add_theme_color_override("font_color",MenuStyle.POPUP_BORDER_GOLD)
	title.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;title.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;add_child(title)
	close_button=Button.new();close_button.text="×";close_button.tooltip_text="Close "+text.to_lower()
	MenuStyle.style_menu_button(close_button,30,56,56);MenuStyle.style_exit_button(close_button)
	close_button.pressed.connect(close);add_child(close_button)
