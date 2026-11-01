extends StyledConfirmDialog
## Mod content hosted by the project's Control-based popup chrome.

static func open_content(parent: Node, title: String, content: Control, extent := Vector2(800, 620)) -> StyledConfirmDialog:
	var popup = load("res://mods/iconic_elements/scripts/popup.gd").new()
	popup.setup(title, "", "CLOSE")
	popup._message_label.hide()
	popup._cancel_button.hide()
	popup.z_index = 120
	parent.add_child(popup)
	var fit := func() -> void:
		if not popup.is_inside_tree(): return
		var available: Vector2 = (popup.get_viewport_rect().size - Vector2(64, 160)).max(Vector2.ONE)
		content.custom_minimum_size = Vector2(minf(extent.x, available.x), minf(extent.y, available.y))
	popup.resized.connect(fit)
	fit.call()
	popup.set_custom_content(content)
	popup.confirmed.connect(popup.queue_free)
	popup.canceled.connect(popup.queue_free)
	popup.popup()
	popup._ok_button.grab_focus.call_deferred()
	return popup

static func information(parent: Node, title: String, message: String) -> StyledConfirmDialog:
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.text = message
	text.add_theme_font_size_override("normal_font_size", 22)
	text.add_theme_font_size_override("bold_font_size", 24)
	return open_content(parent, title, text, Vector2(900, 620))
