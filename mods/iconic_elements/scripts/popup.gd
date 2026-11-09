extends StyledConfirmDialog
## Bounded modal with a scrolling body; title and dismissal remain inside the viewport.

static func open_content(parent: Node, title: String, content: Control, extent := Vector2(800, 620)) -> StyledConfirmDialog:
	var popup = load("res://mods/iconic_elements/scripts/popup.gd").new()
	popup.setup(title, "", "CLOSE")
	popup._message_label.hide()
	popup._cancel_button.hide()
	MenuStyle.style_menu_button(popup._ok_button, 18, 160, 44)
	popup.z_index = 120
	parent.add_child(popup)
	var scroll := ScrollContainer.new()
	scroll.name = "PopupBodyScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.custom_minimum_size = Vector2.ZERO
	scroll.add_child(content)
	popup.set_custom_content(scroll)
	var fit := func() -> void:
		if not popup.is_inside_tree(): return
		var viewport: Vector2 = popup.get_viewport_rect().size
		var width := minf(extent.x, maxf(1, viewport.x - 88))
		var height := minf(extent.y, maxf(1, viewport.y - 200))
		popup._panel.custom_minimum_size.x = 0
		scroll.custom_minimum_size = Vector2(width, height)
	popup.resized.connect(fit)
	fit.call()
	popup.confirmed.connect(popup.queue_free)
	popup.canceled.connect(popup.queue_free)
	popup.popup()
	popup._ok_button.grab_focus.call_deferred()
	return popup

static func information(parent: Node, title: String, message: String) -> StyledConfirmDialog:
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.scroll_active = false
	text.mouse_filter = Control.MOUSE_FILTER_PASS
	text.text = message.replace("[b]", "[b][color=#e8c77c]").replace("[/b]", "[/color][/b]")
	text.add_theme_font_size_override("normal_font_size", 22)
	text.add_theme_font_size_override("bold_font_size", 24)
	return open_content(parent, title, text, Vector2(900, 620))
