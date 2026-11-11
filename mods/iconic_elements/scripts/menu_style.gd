extends RefCounted
## Shared mod panels retain the host game's MenuStyle and existing card artwork.
const INK := Color("11141e")
const MUTED := Color("aeb7c9")
const GOLD := Color("e8c77c")

static func panel(parent: Node, accent: Color = Color("434b60"), padding: int = 16) -> PanelContainer:
	var node := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = INK
	style.border_color = accent
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(padding)
	node.add_theme_stylebox_override("panel", style)
	parent.add_child(node)
	return node

static func label(parent: Node, text: String, font_size: int = 16, color: Color = Color.WHITE) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_font_size_override("font_size", font_size)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.add_theme_constant_override("line_spacing", 4)
	node.add_theme_color_override("font_color", color)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node

static func button(parent: Node, text: String, callback: Callable, accent: Color = Color("8997af"), height: int = 56) -> Button:
	var node := Button.new()
	node.text = text
	MenuStyle.style_menu_button(node, 28, 0, height)
	MenuStyle.style_navigation_button(node, accent)
	preload("res://shared/ui/design/compatibility.gd").action(node)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.pressed.connect(func() -> void:
		preload("res://mods/iconic_elements/scripts/semantic_av.gd").play_menu_click()
		callback.call())
	parent.add_child(node)
	return node

## Shared campaign actions use the same native component and single AudioMgr hook.
static func action_button(parent: Node, text: String, callback: Callable, accent: Color, height: int = 64) -> MenuActionButton:
	var node := MenuActionButton.make(text, callback, {"context":&"iconic_elements","intent":MenuActionButton.Intent.NAVIGATION,"accent":accent,"font_size":28,"min_height":height,"click_handler":_action_click})
	parent.add_child(node)
	return node

static func _action_click(sound: StringName) -> void:
	var av=preload("res://mods/iconic_elements/scripts/semantic_av.gd")
	if av.private_enabled(): av.play_menu_click()
	else: AudioMgr.play_sfx(sound)

static func margin(parent: Node, top: int = 20, edge: int = 24) -> MarginContainer:
	var node := MarginContainer.new()
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "bottom"]:
		node.add_theme_constant_override("margin_" + side, edge)
	node.add_theme_constant_override("margin_top", top)
	parent.add_child(node)
	return node

static func column(parent: Node, separation: int = 12) -> VBoxContainer:
	var node := VBoxContainer.new()
	node.add_theme_constant_override("separation", separation)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(node)
	return node

static func art(parent: Node, card_id: String, minimum: Vector2, fallback: Texture2D = null) -> TextureRect:
	var node := TextureRect.new()
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if fallback != null else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	node.texture = fallback
	node.custom_minimum_size = minimum
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.clip_contents = true
	parent.add_child(node)
	if not card_id.is_empty() and not card_id.begins_with("ie_pillar_"):
		var target: WeakRef = weakref(node)
		CardDatabase.get_active_card_texture_async(StringName(card_id), func(texture: Texture2D) -> void:
			var current := target.get_ref() as TextureRect
			if current != null and texture != null:
				current.texture = texture
				current.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	return node

static func clear(parent: Node) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
